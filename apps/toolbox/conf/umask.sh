# Applies $UMASK to login shells, so `docker exec ... bash -l` gets it too.
# UMASK=002 makes new files group-writable, for apps that share a group.
case ${UMASK:-} in
    '') ;;
    *[!0-7]* | ?????*) printf 'umask.sh: UMASK must be up to 4 octal digits, got %s\n' "${UMASK}" >&2 ;;
    *) umask "${UMASK}" ;;
esac
