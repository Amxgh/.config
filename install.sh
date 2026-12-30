#!/usr/bin/env bash
#
# Sets up everything this configuration needs on Ubuntu (WSL or not):
#
#   curl -fsSL https://raw.githubusercontent.com/Amxgh/.config/main/install.sh | bash
#
# or, from a clone, ~/.config/install.sh. It is safe to run again: whatever is
# already in place is skipped, and files it has to move are kept in a backup
# folder. If one step fails the others still run, and it lists the failures.

REPO="${DOTFILES_REPO:-https://github.com/Amxgh/.config.git}"
CONFIG="$HOME/.config"
BACKUP="$HOME/.config-backup-$(date +%Y%m%d-%H%M%S)"

# To install something else from apt, add it here
APT_PACKAGES=(
    # Downloading and unpacking
    ca-certificates curl git gzip tar unzip wget xz-utils
    # Shells
    bash-completion fzf zoxide zsh zsh-autosuggestions zsh-syntax-highlighting
    # Languages. Neovim's tools need these too: gcc builds the Tree-sitter
    # parsers, Java runs jdtls (25 or newer) and Checkstyle, Python's venv holds
    # basedpyright, and Node runs Prettier and markdownlint
    build-essential gdb openjdk-25-jdk python3 python3-venv nodejs npm
    # Neovim: text search, PDFs as text, opening files in other apps
    ripgrep poppler-utils xdg-utils
    # kitty and OpenGL
    fontconfig kitty mesa-utils libglu1-mesa-dev freeglut3-dev mesa-common-dev
)

# The Neovim version lazy-lock.json is known to work with, and the oldest
# version this configuration accepts if one is already installed
NVIM_VERSION=0.13.0
NVIM_OLDEST=0.12.0

# Parsers for the languages in nvim/lua/config/languages, and the shells.
# Neovim builds any others the first time it opens such a file.
PARSERS="'bash', 'c', 'cpp', 'java', 'lua', 'make', 'markdown', 'markdown_inline', 'python'"

FAILED=()

say() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m%s\033[0m\n' "$*" >&2; }
die() { printf '\033[1;31m%s\033[0m\n' "$*" >&2; exit 1; }
has() { type -P "$1" >/dev/null; } # programs only, not the functions below
fetch() { curl -fsSL --retry 5 --retry-all-errors --connect-timeout 20 -o "$2" "$1"; }

as_root() {
    if [ "$(id -u)" -eq 0 ]; then "$@"; else sudo "$@"; fi
}

# step "Description" function: runs the function, stopping it at its first
# error, and remembers whether it failed. Check $? on the next line rather than
# writing `if step`, `step ||` or `step &&`: those turn set -e off inside it.
step() {
    say "$1"
    (set -e -o pipefail; "$2") </dev/null
    local status=$?
    if [ "$status" -ne 0 ]; then
        warn "Failed: $1"
        FAILED+=("$1")
    fi
    return "$status"
}

# ==========================================
# Steps
# ==========================================

apt_packages() {
    local package missing=()
    for package in "${APT_PACKAGES[@]}"; do
        [ "$(dpkg-query -W -f='${db:Status-Status}' "$package" 2>/dev/null)" = installed ] \
            || missing+=("$package")
    done
    if [ "${#missing[@]}" -eq 0 ]; then
        echo "Already installed"
        return
    fi
    echo "Installing: ${missing[*]}"
    as_root apt-get update
    as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y "${missing[@]}"
}

# Puts the repository in ~/.config, which usually exists already and may hold
# other apps' files. Files the repository also has are moved to the backup.
config_files() {
    if [ -e "$CONFIG/.git" ]; then
        if [ ! -f "$CONFIG/nvim/init.vim" ] || [ ! -f "$CONFIG/zsh/zshrc" ]; then
            echo "$CONFIG is a different or unfinished git repository; move it away first" >&2
            return 1
        fi
        echo "Already in $CONFIG (git pull updates it)"
        return
    fi

    git clone --no-checkout "$REPO" "$TMP/repo"
    mkdir -p "$CONFIG"
    git -C "$TMP/repo" ls-tree -r -z --name-only HEAD > "$TMP/files"
    local file
    while IFS= read -r -d '' file; do
        if [ -e "$CONFIG/$file" ] || [ -L "$CONFIG/$file" ]; then
            mkdir -p "$BACKUP/$(dirname "$file")"
            mv "$CONFIG/$file" "$BACKUP/$file"
            echo "Moved your existing $file to $BACKUP"
        fi
    done < "$TMP/files"
    mv "$TMP/repo/.git" "$CONFIG/.git"
    git -C "$CONFIG" reset --hard --quiet
}

# source_from ~/.bashrc bash/bashrc: makes the first load the second. It stays
# a separate file, so installers that add lines to it don't edit the repository.
source_from() {
    local rc="$1" config="$2"
    if [ -f "$rc" ] && grep -q "\.config/$config" "$rc" \
        || [ "$(readlink -f "$rc")" = "$(readlink -f "$CONFIG/$config")" ]; then
        echo "$rc already loads $config"
        return
    fi
    # Ubuntu's untouched default is replaced; anything else is added to
    if [ -f "$rc" ] && cmp -s "$rc" "/etc/skel/$(basename "$rc")"; then
        rm "$rc"
    fi
    # Finish a last line that has no newline, so ours doesn't join onto it
    if [ -s "$rc" ] && [ -n "$(tail -c 1 "$rc")" ]; then echo >> "$rc"; fi
    printf 'source "$HOME/.config/%s"\n' "$config" >> "$rc"
    echo "$rc now loads $config"
}

shell_files() {
    source_from "$HOME/.bashrc" bash/bashrc
    source_from "$HOME/.zshrc" zsh/zshrc

    local format="$HOME/.clang-format"
    if [ "$(readlink -f "$format")" != "$(readlink -f "$CONFIG/clangd/clang-format")" ]; then
        if [ -e "$format" ] || [ -L "$format" ]; then
            mkdir -p "$BACKUP"
            mv "$format" "$BACKUP/.clang-format"
            echo "Moved your existing .clang-format to $BACKUP"
        fi
        ln -s .config/clangd/clang-format "$format"
    fi
}

default_shell() {
    local user zsh
    user="$(id -un)"
    zsh="$(command -v zsh)"
    if [ "$(getent passwd "$user" | cut -d: -f7)" = "$zsh" ]; then
        echo "Already zsh"
    else
        as_root usermod --shell "$zsh" "$user"
    fi
}

neovim() {
    local current arch name
    if has nvim; then
        current="$(nvim --version | sed -n '1s/^NVIM v\([0-9.]*\).*/\1/p')"
        if [ "$(printf '%s\n' "$NVIM_OLDEST" "$current" | sort -V | head -n1)" = "$NVIM_OLDEST" ]; then
            echo "Already installed: $current"
            return
        fi
    fi
    case "$(uname -m)" in
        x86_64) arch=x86_64 ;;
        aarch64) arch=arm64 ;;
        *) echo "Neovim has no release for $(uname -m)" >&2; return 1 ;;
    esac
    name="nvim-linux-$arch"
    fetch "https://github.com/neovim/neovim/releases/download/v$NVIM_VERSION/$name.tar.gz" "$TMP/nvim.tar.gz"
    tar -xzf "$TMP/nvim.tar.gz" -C "$TMP"
    as_root rm -rf "/opt/$name"
    as_root cp -r "$TMP/$name" "/opt/$name"
    # The shells only look in the x86_64 folder
    [ "$arch" = x86_64 ] || ln -sf "/opt/$name/bin/nvim" "$HOME/.local/bin/nvim"
}

starship_prompt() {
    if has starship; then echo "Already installed"; return; fi
    fetch https://starship.rs/install.sh "$TMP/starship.sh"
    sh "$TMP/starship.sh" --yes --bin-dir "$HOME/.local/bin"
}

nerd_font() {
    local fonts="$HOME/.local/share/fonts/CaskaydiaMono"
    # Read all of fc-list's output: grep -q would stop it early
    if fc-list | grep "CaskaydiaMono Nerd Font Mono" >/dev/null; then
        echo "Already installed"
        return
    fi
    fetch https://github.com/ryanoasis/nerd-fonts/releases/latest/download/CascadiaMono.tar.xz "$TMP/font.tar.xz"
    mkdir -p "$fonts"
    tar -xJf "$TMP/font.tar.xz" -C "$fonts"
    fc-cache -f "$fonts"
}

opencode() {
    if has opencode; then echo "Already installed"; return; fi
    fetch https://opencode.ai/install "$TMP/opencode.sh"
    bash "$TMP/opencode.sh" --no-modify-path
}

claude_code() {
    if has claude; then echo "Already installed"; return; fi
    fetch https://claude.ai/install.sh "$TMP/claude.sh"
    bash "$TMP/claude.sh"
    has claude # its installer can exit with 0 without installing anything
}

neovim_plugins() {
    # The first start installs lazy.nvim's newest version and records that in
    # the lockfile. Put the lockfile back, then install exactly what it says.
    local lock="$CONFIG/nvim/lazy-lock.json"
    cp "$lock" "$TMP/lazy-lock.json"
    timeout 900 nvim --headless +qa
    cp "$TMP/lazy-lock.json" "$lock"
    timeout 900 nvim --headless '+Lazy! restore' +qa
    cp "$TMP/lazy-lock.json" "$lock"
    echo
}

neovim_tools() {
    # Neovim exits with 0 even if a tool failed, so look at what it printed
    local try
    for try in 1 2; do
        if timeout 900 nvim --headless +MasonToolsInstallSync +qa 2>&1 | tee "$TMP/mason.log" \
            && ! grep -q 'failed to install' "$TMP/mason.log"; then
            echo
            return
        fi
        echo
        echo "Attempt $try did not install everything"
    done
    return 1
}

neovim_parsers() {
    cat > "$TMP/parsers.lua" <<LUA
local wanted = { $PARSERS }
local treesitter = require('nvim-treesitter')
treesitter.install(wanted, { summary = true }):wait(600000)
local installed = treesitter.get_installed('parsers')
for _, parser in ipairs(wanted) do
    if not vim.list_contains(installed, parser) then
        print('Missing parser: ' .. parser)
        vim.cmd('cquit 1')
    end
end
LUA
    timeout 900 nvim --headless "+luafile $TMP/parsers.lua" +qa
    echo
}

# ==========================================
# What is left to do on Windows
# ==========================================

# This script only installs things in Linux, so it lists what Windows lacks
windows_steps() {
    grep -qi microsoft /proc/version && [ -d /mnt/c/Windows ] || return 0
    local steps=()
    [ -e "/mnt/c/Program Files/Git/mingw64/bin/git-credential-manager.exe" ] \
        || steps+=("winget install Git.Git               (git push signs in to GitHub through it)")
    compgen -G '/mnt/c/Program Files/PowerToys/PowerToys.exe' >/dev/null \
        || compgen -G '/mnt/c/Users/*/AppData/Local/PowerToys/PowerToys.exe' >/dev/null \
        || steps+=("winget install Microsoft.PowerToys   (then remap Caps Lock to F13 in Keyboard Manager)")
    compgen -G '/mnt/c/Windows/Fonts/*NerdFont*' >/dev/null \
        || compgen -G '/mnt/c/Users/*/AppData/Local/Microsoft/Windows/Fonts/*NerdFont*' >/dev/null \
        || steps+=("Install a Nerd Font from https://www.nerdfonts.com and pick it in Windows Terminal")
    [ "${#steps[@]}" -gt 0 ] || return 0
    say "Still to do on Windows (in PowerShell)"
    printf '  %s\n' "${steps[@]}"
}

# ==========================================
# Run everything
# ==========================================

# In a function, so that bash has read the whole script before running any of
# it: with curl | bash, a dropped connection can't leave half a script running
main() {
    has apt-get || die "This needs Ubuntu (or another system with apt)."
    has sudo || [ "$(id -u)" -eq 0 ] || die "This needs sudo."

    TMP="$(mktemp -d)"
    trap 'rm -rf "$TMP"' EXIT
    export PATH="$HOME/.local/bin:/opt/nvim-linux-x86_64/bin:$HOME/.opencode/bin:$PATH"
    mkdir -p "$HOME/.local/bin"

    # Everything else depends on these two (see step for why this checks $?)
    step "Ubuntu packages" apt_packages
    [ $? -eq 0 ] || die "Fix the error above, then run this again."
    step "Config files" config_files
    [ $? -eq 0 ] || die "Fix the error above, then run this again."

    step "Neovim" neovim
    step "zsh as the default shell" default_shell
    step "Shell startup files" shell_files
    step "Starship prompt" starship_prompt
    step "Nerd Font (for kitty)" nerd_font
    step "opencode" opencode
    step "Claude Code" claude_code
    step "Neovim plugins" neovim_plugins
    step "Neovim language servers and tools (takes a few minutes)" neovim_tools
    step "Neovim Tree-sitter parsers" neovim_parsers

    windows_steps

    if [ "${#FAILED[@]}" -gt 0 ]; then
        say "Finished, but these failed"
        printf '  %s\n' "${FAILED[@]}"
        echo "Run ~/.config/install.sh to try them again."
        exit 1
    fi
    say "Done. Open a new terminal to start using it."
}

main "$@"
