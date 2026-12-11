#! /usr/bin/env bash

_manage_ssh_agents() {
    # 1. Find the sockets we manage and read any settings the shell inherited.
    # ${VAR:-fallback} uses the fallback when VAR is unset or empty. wslkit
    # uses /run/user/<user ID> when XDG_RUNTIME_DIR is not set.
    local _ssh_dir="$HOME/.ssh"
    local _local_socket="$_ssh_dir/ssh-agent-local.sock"
    local _bitwarden_socket="$HOME/.bitwarden-ssh-agent.sock"
    local _wslkit_socket="${XDG_RUNTIME_DIR:-/run/user/$UID}/wslkit/ssh-agent.sock"
    local _agent_socket="${SSH_AUTH_SOCK:-}"
    local _agent_pid="${SSH_AGENT_PID:-}"
    local _agent_env_file

    # Create the directory if needed. `|| return` stops setup if a command fails.
    mkdir --parents -- "$_ssh_dir" || return

    # 2. Keep an inherited socket if it's forwarded over SSH or supplied by
    # another application. Otherwise, choose wslkit, then Linux Bitwarden,
    # then the local OpenSSH agent. This rechecks the preference order even
    # when a parent shell previously selected one of our managed sockets.
    #
    # `-S` checks that the path exists and is a Unix socket. `-ef` checks
    # whether two paths refer to the same file, even through a symlink.
    # `!` reverses a check, and `&&` requires all checks to pass.
    if [[ -S "$_agent_socket" &&
          ! "$_agent_socket" -ef "$_local_socket" &&
          ! "$_agent_socket" -ef "$_bitwarden_socket" &&
          ! "$_agent_socket" -ef "$_wslkit_socket" ]]; then
        # Follow any symlinks first. A child shell might have inherited
        # ~/.ssh/ssh-agent.sock, and we must not point that link back at itself.
        _agent_socket="$(readlink --canonicalize-existing -- "$_agent_socket")" || return

        # is_ssh_session checks for SSH connection variables. Save an agent
        # received in an SSH session separately from other inherited agents.
        if is_ssh_session; then
            _agent_env_file="$_ssh_dir/ssh-agent-remote.env"
        else
            _agent_env_file="$_ssh_dir/ssh-agent-inherited.env"
        fi
    elif [[ -S "$_wslkit_socket" ]]; then
        # wslkit bridges the Windows agent. A Linux agent PID does not apply.
        _agent_socket="$_wslkit_socket"
        _agent_env_file="$_ssh_dir/wslkit-ssh-agent.env"
        _agent_pid=
    elif [[ -S "$_bitwarden_socket" ]]; then
        # Use Linux Bitwarden only when there is no wslkit socket.
        _agent_socket="$_bitwarden_socket"
        _agent_env_file="$_ssh_dir/bitwarden-ssh-agent.env"
        _agent_pid=
    else
        # Reuse an OpenSSH agent from an earlier shell if it is still running.
        _agent_socket="$_local_socket"
        _agent_env_file="$_ssh_dir/ssh-agent-local.env"

        # $(...) runs in a separate shell and captures its output. Clear the
        # inherited settings there so only the saved local settings are checked.
        _agent_pid="$(
            unset SSH_AUTH_SOCK SSH_AGENT_PID

            # `-f` checks for a regular file. `source` runs the saved exports.
            if [[ -f "$_agent_env_file" ]]; then
                # shellcheck source=/dev/null
                source "$_agent_env_file"
            fi

            # Start a new agent if either check fails: the saved socket must
            # refer to our local socket, and `kill -0` must find an accessible
            # process at the saved PID. Signal 0 checks without stopping it.
            if [[ ! "${SSH_AUTH_SOCK:-}" -ef "$_local_socket" ]] ||
               ! kill -0 "${SSH_AGENT_PID:-}" 2>/dev/null; then
                # Remove a stale socket before binding the new agent to the path.
                rm --force -- "$_local_socket" || exit

                # `ssh-agent -s` prints shell assignments. Apply them here and
                # suppress the status message so only the PID is captured below.
                local _agent_output
                _agent_output="$(ssh-agent -a "$_local_socket" -s)" || exit
                eval "$_agent_output" >/dev/null
            fi
            printf '%s' "$SSH_AGENT_PID"
        )" || return
    fi

    # 3. Save the selected agent's settings. `%q` quotes the values so they
    # can be read back by Bash, even if a socket path contains spaces.
    local _env_contents
    local _temporary_env_file
    printf -v _env_contents 'export SSH_AUTH_SOCK=%q\nexport SSH_AGENT_PID=%q' "$_agent_socket" "$_agent_pid"

    # Write only if the file is missing or its contents differ. Write to a
    # temporary file first, then move it into place so another shell sourcing
    # the settings never reads a partially written file.
    if [[ ! -f "$_agent_env_file" || $(<"$_agent_env_file") != "$_env_contents" ]]; then
        _temporary_env_file="$(mktemp -- "$_agent_env_file.XXXXXX")" || return
        if ! printf '%s\n' "$_env_contents" > "$_temporary_env_file" ||
           ! mv --force --no-target-directory -- "$_temporary_env_file" "$_agent_env_file"; then
            rm --force -- "$_temporary_env_file"
            return 1
        fi
    fi

    # 4. Repoint the stable paths that other shells and tools use. Exporting
    # the same settings here also makes them available to commands started
    # from this Bash session.
    ln --symbolic --force --no-target-directory -- "$_agent_socket" "$_ssh_dir/ssh-agent.sock" || return
    ln --symbolic --force --no-target-directory -- "$_agent_env_file" "$_ssh_dir/ssh-agent.env" || return
    export SSH_AUTH_SOCK="$_agent_socket" SSH_AGENT_PID="$_agent_pid"
}

# The profile sources this file. Run the setup once, then remove the function
# from the shell; the exported settings stay available.
_manage_ssh_agents
unset -f _manage_ssh_agents
