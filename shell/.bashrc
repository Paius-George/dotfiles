#
# ~/.bashrc
#

# If not running interactively, don't do anything
[[ $- != *i* ]] && return

alias ls='ls --color=auto'
alias ll='ls -lh --color=auto'
alias la='ls -lah --color=auto'
# eza, bat and delta use the terminal's 16 colors, so they follow the wallpaper by themselves.
# Greys, with the accent on folders; green / yellow / red only for git.
if command -v eza >/dev/null; then
    export EZA_COLORS='di=1;34:ex=1:ln=36:or=31:ur=90:uw=90:ux=90:ue=90:gr=90:gw=90:gx=90:tr=90:tw=90:tx=90:sn=37:sb=90:da=90:uu=90:un=90:gu=90:gn=90:hd=90:xx=90:ga=32:gm=33:gd=31:gv=33:im=0:vi=0:mu=0:lo=0:do=0:co=0:cr=0:tm=90:bu=0:sc=0'
    unalias ls ll la
    # Only straight in a terminal and for options both know: in pipes and scripts eza waits
    # for names on stdin, and `ls -ltr` means something else to it.
    function ls {
        local o
        [[ -t 0 && -t 1 ]] || { command ls "$@"; return; }
        for o; do [[ $o == -[!-]* && $o == *[!-alhdrR1F]* ]] && { command ls --color=auto "$@"; return; }; done
        eza --icons=auto --group-directories-first --git --no-user --time-style=relative "$@"
    }
    function ll { ls -lh "$@"; }
    function la { ls -lah "$@"; }
    function tree { eza --tree --icons=auto --group-directories-first --level=3 "${@:-.}"; }
fi
if command -v bat >/dev/null; then
    export BAT_THEME=ansi
    function cat {
        if [[ -t 1 && $# -gt 0 && " $*" != *" -"* ]]; then bat --style=plain --paging=never "$@"; else command cat "$@"; fi
    }
fi
command -v delta >/dev/null && export GIT_PAGER=delta   # looks: [delta] in ~/.config/git/config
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
    # previews: the file's text (bat) for Ctrl+T, the folder's tree (eza) for Alt+C; not in narrow terminals
    command -v fd >/dev/null && export FZF_ALT_C_COMMAND='fd --type d --hidden --exclude .git'
    command -v bat >/dev/null && export FZF_CTRL_T_OPTS="--preview 'bat --color=always --style=plain --line-range=:200 -- {}' --preview-window='right,55%,border-left,<30(hidden)'"
    command -v eza >/dev/null && export FZF_ALT_C_OPTS="--preview 'eza --tree --level=2 --icons=always --color=always --group-directories-first -- {} | head -100' --preview-window='right,55%,border-left,<30(hidden)'"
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
