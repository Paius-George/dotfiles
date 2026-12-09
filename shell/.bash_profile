#
# ~/.bash_profile
#

[[ -f ~/.bashrc ]] && . ~/.bashrc

# Start Hyprland automatically on login on TTY1 (via uwsm)
if [[ -z $WAYLAND_DISPLAY && $(tty) == /dev/tty1 ]] && uwsm check may-start; then
    exec uwsm start hyprland-uwsm.desktop
fi
