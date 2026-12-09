#
# ~/.bashrc
#

# If not running interactively, don't do anything
[[ $- != *i* ]] && return

alias ls='ls --color=auto'
alias grep='grep --color=auto'
PS1='[\u@\h \W]\$ '
export PATH="$HOME/.local/bin:$PATH"

# Prompt: starship (themed from the wallpaper by matugen); plain PS1 if missing
command -v starship >/dev/null && eval "$(starship init bash)"

# fastfetch greeting in new kitty windows (not in nested shells, e.g. yazi's shell
# or `bash` typed inside a terminal; not in the small tui-float windows from Waybar)
if command -v fastfetch >/dev/null && [[ $TERM == xterm-kitty && -z $YAZI_LEVEL && -z $FASTFETCH_SHOWN ]]; then
    export FASTFETCH_SHOWN=1
    fetch   # ~/.local/bin/fetch: logo size follows the terminal width
fi
