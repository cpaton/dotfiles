# NeoVIM

[NeoVIM](https://neovim.io/)

## Resources

- *Learn Vim Progressively*:
https://yannesposito.com/Scratch/en/blog/Learn-Vim-Progressively/
- *Learning Vim in 2014*:
https://benmccormick.org/learning-vim-in-2014/
- *Vimcasts*:
http://vimcasts.org/
- *Vim Video-Tutorials by Derek Wyatt*:
http://derekwyatt.org/vim/tutorials/
- *Learn Vimscript the Hard Way*:
https://learnvimscriptthehardway.stevelosh.com/
- *7 Habits of Effective Text Editing*:
https://www.moolenaar.net/habits.html
- *vim-galore*:
https://github.com/mhinz/vim-galore
- *Install on windows*:
  - https://blog.nikfp.com/how-to-install-and-set-up-neovim-on-windows
  - https://medium.com/nerd-for-tech/neovim-but-its-in-windows-f39f181afaf9
- *Online tutorial*:
[Interactive Vim tutorial (openvim.com)](https://openvim.com/)
- *Cheatsheets*:
  - [Vim cheatsheet (devhints.io)](https://devhints.io/vim)
  - [vim-commands-cheat-sheet-by-pnap.pdf (phoenixnap.com)](https://phoenixnap.com/kb/wp-content/uploads/2021/11/vim-commands-cheat-sheet-by-pnap.pdf)

## Windows Setup

### Prerequisites

- [Neovim](https://neovim.io/) 0.12+
- [tree-sitter CLI](https://github.com/tree-sitter/tree-sitter) 0.26+ (installed via mise)
- Visual Studio 2022+ with the **Desktop development with C++** workload, or at minimum:
  - MSVC C++ compiler (cl.exe)
  - **Windows SDK** (provides C runtime headers like `stdlib.h`)

### Treesitter Parser Compilation

Treesitter parsers are compiled from C source code and require a C compiler. On Windows the tree-sitter CLI defaults to MSVC's `cl.exe`. Alternative compilers (gcc via MinGW, zig) have known issues on Windows — MinGW's linker cannot handle the `\\?\` extended path prefix that the tree-sitter CLI generates, and zig doesn't understand the MSVC target triple that tree-sitter passes.

The `CC` environment variable must **not** be set (or must be empty) so that tree-sitter uses its default cl.exe detection.

#### Compiling Parsers

cl.exe requires the MSVC developer environment (INCLUDE, LIB, PATH) to be active. Since you probably don't want those variables in every shell session, compile parsers as a one-off step using `vcvarsall.bat`:

```powershell
cmd /c '"C:\Program Files\Microsoft Visual Studio\18\Community\VC\Auxiliary\Build\vcvarsall.bat" x64 >nul 2>&1 && set CC= && nvim --headless -c "lua require(''nvim-treesitter'').install(''bash'', ''c_sharp'', ''css'', ''csv'', ''dockerfile'', ''editorconfig'', ''git_config'', ''git_rebase'', ''gitattributes'', ''gitcommit'', ''gitignore'', ''go'', ''gomod'', ''gosum'', ''gotmpl'', ''groovy'', ''hcl'', ''helm'', ''html'', ''javascript'', ''json'', ''lua'', ''markdown'', ''markdown_inline'', ''powershell'', ''python'', ''regex'', ''requirements'', ''sql'', ''ssh_config'', ''terraform'', ''typescript'', ''vim'', ''yaml'')" -c "sleep 60" -c "qa!"'
```

Adjust the `vcvarsall.bat` path to match your Visual Studio installation. The compiled `.so` files are placed in `%LOCALAPPDATA%\nvim-data\site\parser\` and persist across Neovim sessions.

#### When to Recompile

You only need to re-run the command above when:

- Updating the nvim-treesitter plugin
- Adding new languages to the install list
- Upgrading Neovim to a new major version

#### Troubleshooting

- **Stale lock files** — if builds fail with "lock file appears stale", delete `%LOCALAPPDATA%\tree-sitter\lock\*.lock`
- **Stale cache directories** — if downloads fail with EPERM rename errors, delete the relevant `%USERPROFILE%\.cache\nvim\tree-sitter-<language>*` directories
- **`stdlib.h` not found** — the Windows SDK is not installed; add it via the Visual Studio Installer (Individual Components → Windows 11 SDK)
- **`cl.exe` not found** — either `vcvarsall.bat` wasn't run or `CC` is set to something else; ensure `CC` is unset