# Dotfiles management with just
# Run `just --list` to see all available commands
# Stow packages to manage

STOW_PACKAGES := "sh bash zsh clang-format macos ripgrep starship lldb ghostty"
HOME_TARGET := env_var('HOME')
BIN_TARGET := "/usr/local/bin"

# Show all available commands
default:
    @just --list

# Initial setup - install dotfiles and configure git
setup: check restow git-conf install-git-scripts
    @echo "✅ Dotfiles setup complete!"
    @echo "Now run: source ~/.zshrc"

# Update dotfiles to latest version
update: git-pull setup

# Configure git with personal settings
git-conf:
    ./bin/git-configure.sh

# Install git scripts
install-git-scripts: check
    pushd git-scripts && sudo ./install.sh && popd

# Install Homebrew formulae from formulae.txt
install-formulae: check
    @echo "Installing Homebrew formulae..."
    @if command -v brew >/dev/null 2>&1; then \
        brew install $(cat formulae.txt | tr '\n' ' '); \
    else \
        echo "Homebrew not found. Please install Homebrew first."; \
    fi

# Install Homebrew casks from casks.txt
install-casks: check
    @echo "Installing Homebrew casks..."
    @if command -v brew >/dev/null 2>&1; then \
        brew install --cask $(cat casks.txt | tr '\n' ' '); \
    else \
        echo "Homebrew not found. Please install Homebrew first."; \
    fi

# Install both formulae and casks
install-all: install-formulae install-casks

# Pull latest changes from git
git-pull:
    git pull --rebase --recurse-submodules origin master

# Stow dotfiles (link configuration files)
stow: check
    mkdir -p ~/.config/
    stow -t {{ HOME_TARGET }} -S {{ STOW_PACKAGES }}
    sudo stow -t {{ BIN_TARGET }} -S bin

# Unstow dotfiles (remove symlinks)
unstow: check
    stow -t {{ HOME_TARGET }} -D {{ STOW_PACKAGES }}
    sudo stow -t {{ BIN_TARGET }} -D bin

# Restow dotfiles (remove and relink)
restow: check
    stow -t {{ HOME_TARGET }} -R {{ STOW_PACKAGES }}
    sudo stow -t {{ BIN_TARGET }} -R bin

# Check what files would be linked (dry run)
dry-run: git-conf
    stow -t {{ HOME_TARGET }} -n -S {{ STOW_PACKAGES }}
    stow -t {{ BIN_TARGET }} -n -S bin

# Show broken symlinks (safe - only lists them)
check-broken-links:
    @echo "Finding broken symlinks in home directory..."
    @find ~ -maxdepth 3 -type l ! -exec test -e {} \; -print 2>/dev/null

# Clean up broken symlinks (WARNING: actually deletes them)
delete-broken-links: check-broken-links
    @echo "Cleaning up broken symlinks in home directory..."
    @find ~ -maxdepth 3 -type l ! -exec test -e {} \; -print -delete 2>/dev/null

# Check if all required tools are installed
check:
    @echo "Checking required tools..."
    @printf "stow: "; command -v stow >/dev/null && echo "✓" || echo "✗ not found"
    @printf "brew: "; command -v brew >/dev/null && echo "✓" || echo "✗ not found"
    @printf "git: "; command -v git >/dev/null && echo "✓" || echo "✗ not found"
    @printf "zsh: "; command -v zsh >/dev/null && echo "✓" || echo "✗ not found"
    @printf "jq: "; command -v jq >/dev/null && echo "✓" || echo "✗ not found"
    @printf "hjson: "; command -v hjson >/dev/null && echo "✓" || echo "✗ not found"

# Show status of dotfiles
status: check
    @echo "=== Git Status ==="
    @git status --short
    @echo "\n=== Stow Status ==="
    @stow -t {{ HOME_TARGET }} -n -S {{ STOW_PACKAGES }} 2>&1 | grep -E "(LINK|UNLINK)" || echo "All files are properly linked"
    @stow -t {{ BIN_TARGET }} -n -S bin 2>&1 | grep -E "(LINK|UNLINK)" || echo "bin/ -> {{ BIN_TARGET }} properly linked"

# Load the launch agents (run from a terminal in the login session)
load-agents:
    @for p in macos/Library/LaunchAgents/*.plist; do \
        label=$(basename $p .plist); \
        echo "Loading $label..."; \
        launchctl bootout gui/$(id -u)/$label 2>/dev/null; \
        launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/$label.plist \
            && launchctl print gui/$(id -u)/$label | grep -E "^[[:space:]]+(path|state|last exit code) =" \
            && echo "✅ $label loaded" \
            || echo "❌ $label failed to load"; \
    done

# Merge vscode/settings.json into the VSCode user settings (repo values win)
vscode: check
    #!/usr/bin/env bash
    set -euo pipefail
    dst="{{ HOME_TARGET }}/Library/Application Support/Code/User/settings.json"
    mkdir -p "$(dirname "$dst")"
    [ -s "$dst" ] || echo '{}' > "$dst"
    current=$(hjson -preserveKeyOrder -j "$dst" | jq --indent 4 .)
    merged=$(jq --indent 4 -s '.[0] * .[1]' <(echo "$current") <(hjson -j vscode/settings.json))
    if [ "$merged" = "$current" ]; then
        echo "✅ VSCode settings already up to date"
        exit 0
    fi
    cp "$dst" "$dst.bak"
    echo "$merged" > "$dst"
    echo "✅ Merged vscode/settings.json into $dst (backup: $dst.bak)"
    jq -rn --argjson old "$current" --argjson new "$merged" \
        '$new | to_entries[] | .key as $k | select($old[$k] != .value)
         | "  \($k): \(if $old | has($k) then $old[$k] | tojson else "<unset>" end) -> \(.value | tojson)"'
