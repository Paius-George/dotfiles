#
# ~/.bashrc
#

# If not running interactively, don't do anything
[[ $- != *i* ]] && return

alias ls='ls --color=auto'
alias ll='ls -lh --color=auto'
alias la='ls -lah --color=auto'
alias grep='grep --color=auto'
alias ..='cd ..'
alias ...='cd ../..'
alias dots='cd "$HOME/dotfiles"'
alias update='yay -Syu && sync-pkgs'

PS1='[\u@\h \W]\$ '
export PATH="$HOME/.local/bin:$PATH"

# History: larger buffer, skip duplicates and commands starting with a space
HISTSIZE=10000
HISTFILESIZE=20000
HISTCONTROL=ignoreboth:erasedups
shopt -s histappend

# fzf: Ctrl+R = fuzzy command history, Ctrl+T = fuzzy file picker, Alt+C = fuzzy cd
if command -v fzf >/dev/null; then
    command -v fd >/dev/null && export FZF_DEFAULT_COMMAND='fd --type f --hidden --exclude .git'
    export FZF_CTRL_T_COMMAND="${FZF_DEFAULT_COMMAND:-}"
    export FZF_DEFAULT_OPTS='--height=45% --layout=reverse --border=rounded --margin=1 --padding=0,1 --info=inline-right --color=bg+:-1,gutter:-1,hl:4,hl+:4:bold,pointer:4,prompt:4,marker:2,border:8'
    eval "$(fzf --bash)"
fi

# zoxide: smarter cd (`z <partial-name>` jumps to frequent folders, `zi` = interactive picker)
command -v zoxide >/dev/null && eval "$(zoxide init bash)"

# yazi: `y` launches yazi and cd's the shell to the directory you exit in
if command -v yazi >/dev/null; then
    y() {
        local tmp cwd
        tmp="$(mktemp -t "yazi-cwd.XXXXXX")"
        yazi "$@" --cwd-file="$tmp"
        IFS= read -r -d '' cwd < "$tmp"
        [[ -n $cwd && $cwd != "$PWD" ]] && builtin cd -- "$cwd"
        rm -f -- "$tmp"
    }
fi

# Prompt: starship (themed from the wallpaper by matugen); plain PS1 if missing
command -v starship >/dev/null && eval "$(starship init bash)"

# fastfetch greeting in new kitty windows (not in nested shells, e.g. yazi's shell
# or `bash` typed inside a terminal; not in the small tui-float windows from Waybar)
if command -v fastfetch >/dev/null && [[ $TERM == xterm-kitty && -z $YAZI_LEVEL && -z $FASTFETCH_SHOWN ]]; then
    export FASTFETCH_SHOWN=1
    fetch   # ~/.local/bin/fetch: logo size follows the terminal width
fi
