# Config files (~/.config)

**New computer?** Run this on Ubuntu 24.04 or newer (WSL or not) to install everything:

```bash
curl -fsSL https://raw.githubusercontent.com/Amxgh/.config/main/install.sh | bash
```

[What it does, and what is left to do by hand](#set-up-on-a-new-computer)

| Path | What it configures |
| --- | --- |
| `nvim/` | Neovim (below) |
| `zsh/zshrc`, `bash/bashrc`, `bash/aliases` | zsh and bash |
| `install.sh` | sets all of this up on a new computer |
| `starship.toml` | the Starship prompt, in both shells |
| `kitty/` | the kitty terminal |
| `clangd/` | clangd, the C and C++ language server; `clangd/clang-format` is the C/C++ formatting style |
| `git/config` | git: name, email and the Windows credential helper (git reads it from here; no `~/.gitconfig` needed) |
| `opencode/tui.json` | opencode |

## Set up on a new computer

The command at the top asks for your `sudo` password, then installs everything: the Ubuntu
packages, this repository into `~/.config`, Neovim with its plugins, language
servers and parsers, Starship, the Nerd Font for kitty, opencode and Claude Code. It also
points `~/.bashrc` and `~/.zshrc` at the files here and makes zsh the default
shell. Expect about 5 minutes and 3 GB.

- Files of yours that it has to replace are moved to `~/.config-backup-<date>`.
- If something fails, the rest still installs and the failures are listed at
  the end. Run `~/.config/install.sh` to try them again; it skips what is done.
- WakaTime's "API Key not found" messages during the install are harmless.
- To have it install another Ubuntu package, add it to `APT_PACKAGES` in
  `install.sh`.

Some things it can't do for you:

- **Windows**: it lists what is missing at the end (Git for Windows, PowerToys,
  a Nerd Font for Windows Terminal).
- **Logins**: Claude Code, opencode and WakaTime each ask on first use.

## Neovim

`install.sh` does all of this up front. Without it (on Windows, say), on first start:

- **lazy.nvim** installs itself and every plugin, at the versions pinned in `lazy-lock.json`.
- **Mason** installs the language servers and tools in the background: clangd, jdtls,
  lua-language-server, basedpyright, Ruff, tree-sitter CLI, Checkstyle and others (see
  `nvim/lua/config/core.lua`). `:Mason` shows their progress.
- **Tree-sitter** parsers build the first time you open each kind of file.

On Windows (PowerShell), Neovim reads its config from `$env:LOCALAPPDATA\nvim`.
Clone this repository anywhere and link its `nvim` folder there:

```powershell
New-Item -ItemType Junction -Path $env:LOCALAPPDATA\nvim -Target <clone>\nvim
```

### Needs installing first

`install.sh` installs these on Ubuntu. Anywhere else:

- Neovim 0.12 or newer. Ubuntu's `apt` version is too old: use a release from
  https://github.com/neovim/neovim/releases (or `brew install neovim`, `winget install Neovim.Neovim`).
- `git`, `curl`, `unzip`, `tar`, `gzip`, which lazy.nvim and Mason use to download things
- A C compiler (`gcc` or `clang`), which builds the Tree-sitter parsers
- Java 25 or newer, for jdtls and Checkstyle (jdtls exits at startup on Java 21)
- Node.js 18 or newer, for Prettier and markdownlint
- Python 3 with its `venv` module, which Mason installs basedpyright into
  (Ubuntu leaves `venv` out of Python: it comes in the `python3-venv` package)
- A [Nerd Font](https://www.nerdfonts.com) set as the terminal font, for file icons
- `ripgrep`, which Telescope searches text in files with
- Optional: `pdftotext` (poppler-utils), to open PDFs as text

### Caps Lock (oil and Telescope)

Oil and Telescope keys start with Caps Lock, which [PowerToys](https://learn.microsoft.com/windows/powertoys/)
Keyboard Manager remaps to F13 (Windows Terminal sends nothing for F21 to F24, so don't pick
those).

WakaTime asks for its API key on first start (it is stored in `~/.wakatime.cfg`, outside this repo).

## Keeping computers in sync

All of these run in `~/.config`.

- After changing a config: run `git status` first. Apps also write their own files into
  `~/.config`, and anything private (logins, tokens) belongs in `.gitignore`, not the
  repository. Then `git add -A && git commit -m "..." && git push`.
- On another computer: `git pull`, then `:Lazy restore` in Neovim if `nvim/lazy-lock.json` changed
- To update plugins: `:Lazy update`, then commit the new `nvim/lazy-lock.json`
- To update language servers and tools: change the Mason registry release in
  `nvim/lua/config/core.lua`, then `:MasonToolsUpdate`
- To update Neovim for new computers: change `NVIM_VERSION` in `install.sh`
