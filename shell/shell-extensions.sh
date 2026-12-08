#!/bin/sh

CURRENT_SHELL=$(basename $SHELL)

export CONFIG_PATH=$HOME/Development/.config

# Custom Keybinds
alias ll="eza -lah --git"

echo "current path:"
echo $PATH

# Enable fancy prompt
eval "$(oh-my-posh init $CURRENT_SHELL --config ~/Development/.config/omp/theme.omp.toml)"

# Bash integration
if [ -n "$BASH_VERSION" ]; then
    eval "$(fzf --bash)"
    fd --gen-completions bash > ~/.local/share/bash-completion/completions/fd
fi

# Zsh integration
if [ -n "$ZSH_VERSION" ]; then
    source <(fzf --zsh)
    fd --gen-completions zsh > ~/.zfunc/_fd
fi

# Install custom scripts
export PATH=$CONFIG_PATH/scripts:$PATH

# Complete gssh like ssh (hosts from ~/.ssh/config, known_hosts, ...)
if [ -n "$ZSH_VERSION" ]; then
    (( $+functions[compdef] )) && compdef gssh=ssh
elif [ -n "$BASH_VERSION" ] && type _comp_load >/dev/null 2>&1; then
    _comp_load ssh && complete -F _comp_cmd_ssh gssh 2>/dev/null
fi

# Ghostty: a new tab/split opened from a `gssh` session reconnects to the same
# host (see scripts/gssh)
case "$PWD" in
    "$HOME/.cache/ghostty-ssh/"*)
        _gssh_marker="$PWD"
        cd "$(cat "$_gssh_marker/cwd" 2>/dev/null)" 2>/dev/null || cd
        # Only reconnect if the originating session is still alive (not e.g.
        # a stale marker restored after a crash)
        if [ "$TERM_PROGRAM" = ghostty ] && kill -0 "$(cat "$_gssh_marker/pid" 2>/dev/null)" 2>/dev/null; then
            gssh --resume "$_gssh_marker"
        fi
        unset _gssh_marker
        ;;
esac
