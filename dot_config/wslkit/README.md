# wslkit: Windows agents in WSL

This setup uses [wslkit](https://github.com/wslkit/wslkit) to bring Bitwarden's
SSH agent and Gpg4win's GPG agent into `Ubuntu-26.04`. Private keys stay on
Windows. The restricted GPG socket is also available for forwarding over SSH.

## 1. Check the prerequisites

1. Install `wslkit` and `gpg4win` from the
   [Scoop package list](../scoop/README.md). Check `wslkit version` and
   `scoop prefix gpg4win`. This setup was verified with wslkit `0.4.0`.
2. Enable the SSH agent in Bitwarden Desktop and leave the Windows **OpenSSH
   Authentication Agent** service stopped and disabled. Bitwarden listens on
   the standard `\\.\pipe\openssh-ssh-agent` pipe. Windows OpenSSH uses it
   without `SSH_AUTH_SOCK`; run `ssh-add -l` in PowerShell and check that it
   lists your Bitwarden fingerprints.
3. Use a WSL 2 distro running systemd. Check the registered name with
   `wsl --list --verbose` and look for WSL version `2`. Substitute the name
   for `Ubuntu-26.04` below if needed. Ubuntu needs the `openssh-client` and
   `gnupg` packages.

## 2. Install the guest agent

Run in **Windows PowerShell**. The first check should print `systemd`; after
installation, the service should report `active` and `wslkit agent status`
should show the Windows daemon and the connected guest.

```powershell
$distro = 'Ubuntu-26.04'
wsl -d $distro --exec ps -p 1 -o comm=
wslkit agent install -d $distro --autostart
wsl -d $distro --exec systemctl is-active wslkit-agent.service
wslkit agent status
```

If the guest hasn't connected yet, rerun `wslkit agent status` after a few
seconds.

## 3. Bridge the Bitwarden SSH agent

Run in **PowerShell**. Restart the Windows daemon after adding a preset.
wslkit 0.4.0 loads its allowed targets at startup, so an already running
daemon can reject newly enabled sockets until restarted.

```powershell
wslkit sock enable ssh-agent -d $distro
wslkit agent stop
wslkit agent start
wslkit sock status -d $distro
```

Status should show `ssh-agent` pointing at `\\.\pipe\openssh-ssh-agent`.
Open a fresh **Ubuntu login shell** so `/etc/profile.d/99-wslkit-sock.sh`
can set `SSH_AUTH_SOCK`, then run:

```bash
printf '%s\n' "$SSH_AUTH_SOCK"
ssh-add -l
```

The path should end in `/wslkit/ssh-agent.sock`, and the fingerprints should
match the Windows check.

## 4. Check Gpg4win's sockets on Windows

In the same **PowerShell** session, start Gpg4win's agent and check its
version and socket files:

```powershell
$gpgBin = Join-Path (scoop prefix gpg4win) 'GnuPG\bin'
$gpgConnect = Join-Path $gpgBin 'gpg-connect-agent.exe'
& $gpgConnect /bye
& $gpgConnect --no-autostart 'GETINFO version' /bye
$socketDir = & (Join-Path $gpgBin 'gpgconf.exe') --list-dirs socketdir
Test-Path -LiteralPath (Join-Path $socketDir 'S.gpg-agent')
Test-Path -LiteralPath (Join-Path $socketDir 'S.gpg-agent.extra')
```

The agent should report its version and `OK`; both `Test-Path` checks should
return `True`.

## 5. Bridge and verify each GPG socket

On this machine Gpg4win stores its keyring under `AppData\Roaming` but puts
its sockets under `AppData\Local`. wslkit 0.4.0 looks in `%APPDATA%\gnupg`
by default, so use the actual socket directory as `GNUPGHOME` only while
enabling the preset.

Run this block in **PowerShell** first with `gpg-agent`, then repeat it with
`gpg-agent-extra` after verifying the first socket. `wslkit sock status`
should show the chosen preset and its Windows socket path.

```powershell
$preset = 'gpg-agent' # Second run: 'gpg-agent-extra'
$previousHome = $env:GNUPGHOME
try {
    $env:GNUPGHOME = $socketDir
    wslkit sock enable $preset -d $distro
} finally {
    $env:GNUPGHOME = $previousHome
}

wslkit agent stop
wslkit agent start
wslkit sock status -d $distro
```

After enabling `gpg-agent`, run in **Ubuntu**:

```bash
gpg-connect-agent --no-autostart 'GETINFO version' /bye
```

After enabling `gpg-agent-extra`, test the restricted socket directly in
**Ubuntu**:

```bash
gpg-connect-agent --raw-socket "$(gpgconf --list-dirs agent-extra-socket)" \
  'GETINFO version' /bye
```

Both checks should return the Windows agent's version and `OK`. Import the
corresponding public keys into Ubuntu's GnuPG keyring to sign or decrypt there.

If the socket exists but requests fail, check `wslkit sock status -d Ubuntu-26.04`
on Windows and `journalctl -u wslkit-agent.service` in Ubuntu. A
`target not allowed` message after enabling a preset means the Windows daemon
needs to reload its allowed targets via the stop/start above.

## 6. Forward onward over SSH

Run `gpgconf --create-socketdir` and `gpgconf --list-dirs agent-socket` as
the destination user on the SSH server. In Ubuntu, get the restricted socket
path with `gpgconf --list-dirs agent-extra-socket`. In Ubuntu's `~/.ssh/config`,
add these options to the trusted host's block:

```sshconfig
Host your-host
    ForwardAgent yes
    RemoteForward /run/user/REMOTE_UID/gnupg/S.gpg-agent /run/user/1000/gnupg/S.gpg-agent.extra
    ExitOnForwardFailure yes
```

Use the actual paths from both commands. The first path is the remote
listener; the second is Ubuntu's restricted GPG socket. Before connecting,
run `ssh -G your-host` in Ubuntu and check that `forwardagent` is `yes` and
`remoteforward` lists both paths in that order. Then connect from Ubuntu
with `ssh your-host` and run on the **remote host**:

```bash
ssh-add -l
gpg-connect-agent --no-autostart 'GETINFO version' /bye
```

Expect the same Bitwarden fingerprints and Windows GPG agent version as in
Ubuntu. Import the public keys on the remote host too if you need to sign or
decrypt.

If a local GPG agent already owns the remote socket, use a separate GnuPG
home or deliberately switch the remote account to the forwarded agent.
For `root` on `bee`, the usual socket is `/run/user/0/gnupg/S.gpg-agent`.
To make forwarding the default there, run the following as **root on `bee`**:

```bash
systemctl --user disable --now gpg-agent{,-browser,-extra,-ssh}.socket
systemctl --user stop gpg-agent.service
systemctl --user list-sockets 'gpg-agent*'
```

Check that none of the GPG agent sockets are listening. Add `no-autostart`
to `/root/.gnupg/gpg.conf`; an active tunnel is then required for root's GPG
signing and decryption.

`bee` leaves forwarded Unix socket files behind after disconnect. Once the
local agent is out of the way, add `StreamLocalBindUnlink yes` under
`Match User root` at the end of `/etc/ssh/sshd_config` so `sshd` can replace
the stale socket. Validate and reload on `bee` with
`sshd -t && systemctl reload ssh`. Reconnect from Ubuntu and repeat the
`ssh-add` and `gpg-connect-agent` checks on `bee`.
