# shellcheck shell=sh
# The toolbox's login banner. /etc/profile sources every file here, so this runs
# for a login shell and not for `box shell -- <command>`, whose output must stay
# the command's own: interactive shells only, and only on a terminal.

interactive=0
case $- in
    *i*) interactive=1 ;;
esac

if [ "${interactive}" -eq 1 ] && [ -t 1 ]; then
    printf "\ns5n toolbox: the box's files are under /data, %s is writable.\n\n" "${HOME:-/tmp}"
    toolbox-help
    printf '\nThis list again: toolbox-help\n'
fi
