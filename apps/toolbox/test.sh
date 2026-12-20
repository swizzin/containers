#!/usr/bin/env bash
# Smoke test a built toolbox image: apps/toolbox/test.sh <image>.
# Runs it read-only as an arbitrary uid and checks every tool, the archive and
# torrent helpers, the login banner and the writable paths. Prints PASS at the end.

set -euo pipefail

app_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

image="${1:-}"
if [[ -z ${image} ]]; then
    printf 'usage: %s <image>\n' "${0##*/}" >&2
    exit 2
fi

uid=12345
name="toolbox-smoke-$$"
rpc_url="http://127.0.0.1:9/RPC2"

cleanup() {
    docker rm -f "${name}" >/dev/null 2>&1 || true
}
trap cleanup EXIT

failures=0
ok() { printf 'ok    %s\n' "$*"; }
bad() { printf 'FAIL  %s\n' "$*" >&2; failures=$((failures + 1)); }

configured_user=$(docker image inspect -f '{{.Config.User}}' "${image}")
[[ ${configured_user} == '65534:65534' ]] \
    && ok "image user is 65534:65534" \
    || bad "image user is 65534:65534 (got: ${configured_user:-none})"

entrypoint=$(docker image inspect -f '{{json .Config.Entrypoint}}' "${image}")
[[ ${entrypoint} == '["/sbin/tini","--"]' ]] \
    && ok "entrypoint is tini" \
    || bad "entrypoint is tini (got: ${entrypoint})"

# UMASK reaches login shells, docker exec ones included.
got=$(docker run --rm -e UMASK=002 "${image}" bash -lc umask 2>/dev/null | tail -n 1)
[[ ${got} == 0002 ]] \
    && ok "UMASK=002 sets a login shell's umask" \
    || bad "UMASK=002 sets a login shell's umask (got: ${got})"

cmd=$(docker image inspect -f '{{json .Config.Cmd}}' "${image}")
[[ ${cmd} == '["bash","-l"]' ]] \
    && ok "default command is a login shell" \
    || bad "default command is a login shell (got: ${cmd})"

exposed=$(docker image inspect -f '{{json .Config.ExposedPorts}}' "${image}")
[[ ${exposed} == 'null' ]] \
    && ok "no port is exposed" \
    || bad "no port is exposed (got: ${exposed})"

printf 'image: %s\n\n' "${image}"

# tini is PID 1 and the default command is a sleep here, so every check below
# runs against one container rather than a fresh one per tool.
docker run -d --name "${name}" \
    --read-only \
    --user "${uid}:${uid}" \
    --tmpfs /tmp:rw,size=64m,mode=1777 \
    --tmpfs "/home/toolbox:rw,size=8m,mode=1777" \
    -v "${app_dir}/testdata:/testdata:ro" \
    -e "RTORRENT_RPC_URL=${rpc_url}" \
    "${image}" bash -lc 'sleep 600' >/dev/null

run() { docker exec "${name}" sh -c "$1" 2>&1 || true; }

# --------------------------------------------------------------------------
# every tool answers its version
# --------------------------------------------------------------------------
# name|command|a string the output must contain
tools=(
    'bash|bash --version|GNU bash'
    'tini|tini --version|tini version'
    'tmux|tmux -V|tmux '
    'git|git --version|git version'
    'nano|nano --version|GNU nano'
    'vim|vim --version|VIM - Vi IMproved'
    'less|less --version|less '
    'file|file --version|file-'
    'tree|tree --version|tree v'
    'fd|fd --version|fd '
    'ripgrep|rg --version|ripgrep'
    'jq|jq --version|jq-'
    'yq|yq --version|yq '
    'sqlite|sqlite3 --version|[0-9]+\.[0-9]+\.[0-9]+'
    'ncdu|ncdu --version|ncdu'
    'htop|htop --version|htop '
    'btop|btop --version|btop'
    'python|python3 --version|Python 3'
    'curl|curl --version|curl '
    'wget|wget --version|GNU Wget'
    'ssh|ssh -V|OpenSSH_'
    'rsync|rsync --version|rsync  version'
    'lftp|lftp --version|LFTP \| Version'
    'aria2|aria2c --version|aria2 version'
    'rclone|rclone version|rclone v'
    '7zip|7z i|7-Zip'
    'unzip|unzip -v|UnZip'
    'unrar|unrar|UNRAR [0-9]'
    'zstd|zstd --version|Zstandard CLI'
    'xz|xz --version|XZ Utils'
    'flac|flac --version|flac '
    'sox|sox --version|SoX v'
    'ffmpeg|ffmpeg -version|ffmpeg version'
    'ffprobe|ffprobe -version|ffprobe version'
    'mkvmerge|mkvmerge --version|mkvmerge v'
    'mkvinfo|mkvinfo --version|mkvinfo v'
    'mkvextract|mkvextract --version|mkvextract v'
    'mkvpropedit|mkvpropedit --version|mkvpropedit v'
    'mediainfo|mediainfo --version|MediaInfoLib'
    'imagemagick|magick --version|ImageMagick'
    'par2|par2 --version|par2cmdline'
    'mkbrr|mkbrr version|mkbrr version'
    'rtcontrol|rtcontrol --version|rtcontrol'
    'rtxmlrpc|rtxmlrpc --version|rtxmlrpc'
    'lstor|lstor --version|lstor'
    'chtor|chtor --version|chtor'
    'mktor|mktor --version|mktor'
    'pyroadmin|pyroadmin --version|pyroadmin'
)
for row in "${tools[@]}"; do
    IFS='|' read -r tool command want <<<"${row}"
    out=$(run "${command}")
    if grep -Eq -- "${want}" <<<"${out}"; then
        ok "${tool} answers its version"
    else
        bad "${tool} answers its version (${command} printed: ${out:-nothing})"
    fi
done

# --------------------------------------------------------------------------
# torrents
# --------------------------------------------------------------------------
out=$(run 'printf "toolbox fixture\n" > /tmp/fixture.txt && mkbrr create /tmp/fixture.txt -o /tmp/fixture.torrent --private && mkbrr inspect /tmp/fixture.torrent')
if grep -qF 'fixture.txt' <<<"${out}" && grep -qF 'Hash:' <<<"${out}"; then
    ok "mkbrr creates a torrent in /tmp and inspects it"
else
    bad "mkbrr creates a torrent in /tmp and inspects it (got: ${out:-nothing})"
fi

# The wrapper is the proof: rtcontrol reads PYRO_SCGI_URL, and the image maps
# RTORRENT_RPC_URL onto it, so the failed connection names the chart's URL.
out=$(run 'rtcontrol list')
if grep -qF "${rpc_url}" <<<"${out}"; then
    ok "rtcontrol takes its URL from RTORRENT_RPC_URL"
else
    bad "rtcontrol takes its URL from RTORRENT_RPC_URL (got: ${out:-nothing})"
fi

out=$(run '/opt/pyrosimple/bin/python /testdata/move-guard.py')
if [[ ${out} == 'move guard ok' ]]; then
    ok "rtcontrol and PathMover refuse moves to the default directory and its parents"
else
    bad "rtcontrol and PathMover refuse moves to the default directory and its parents (got: ${out:-nothing})"
fi

# --------------------------------------------------------------------------
# archives, and a recovery set
# --------------------------------------------------------------------------
out=$(run '7z l /testdata/fixture.zip')
grep -qF 'fixture.txt' <<<"${out}" \
    && ok "7z lists the fixture archive" \
    || bad "7z lists the fixture archive (got: ${out:-nothing})"

out=$(run 'unzip -l /testdata/fixture.zip')
grep -qF 'fixture.txt' <<<"${out}" \
    && ok "unzip lists the fixture archive" \
    || bad "unzip lists the fixture archive (got: ${out:-nothing})"

out=$(run 'unrar l /testdata/fixture.rar')
grep -qF 'fixture.txt' <<<"${out}" \
    && ok "unrar lists the fixture archive" \
    || bad "unrar lists the fixture archive (got: ${out:-nothing})"

out=$(run 'printf "toolbox fixture\n" > /tmp/par2-fixture.txt && cd /tmp && par2 create -q par2-set.par2 par2-fixture.txt >/dev/null && par2 verify par2-set.par2')
grep -qF 'All files are correct' <<<"${out}" \
    && ok "par2 creates and verifies a recovery set in /tmp" \
    || bad "par2 creates and verifies a recovery set in /tmp (got: ${out:-nothing})"

# --------------------------------------------------------------------------
# transfer
# --------------------------------------------------------------------------
# OpenSSH's programs call getpwuid and exit when /etc/passwd has no entry for
# the uid, which is why the image wraps them (openssh-nss). A key generated as
# the arbitrary uid is the proof the wrapper works.
out=$(run 'ssh-keygen -t ed25519 -N "" -f /tmp/id -q && head -c 11 /tmp/id.pub')
[[ ${out} == 'ssh-ed25519' ]] \
    && ok "ssh-keygen works as uid ${uid}" \
    || bad "ssh-keygen works as uid ${uid} (got: ${out:-nothing})"

# --------------------------------------------------------------------------
# filesystem and process
# --------------------------------------------------------------------------
ro=$(docker inspect -f '{{.HostConfig.ReadonlyRootfs}}' "${name}")
[[ ${ro} == 'true' ]] \
    && ok "root filesystem is read-only" \
    || bad "root filesystem is read-only (got: ${ro})"

if docker exec "${name}" touch /toolbox-smoke-probe >/dev/null 2>&1; then
    bad "writing outside /data, \$HOME and /tmp is refused"
else
    ok "writing outside /data, \$HOME and /tmp is refused"
fi

if docker exec "${name}" sh -c 'echo probe > "$HOME/probe" && echo probe > /tmp/probe' >/dev/null 2>&1; then
    ok "\$HOME and /tmp are writable"
else
    bad "\$HOME and /tmp are writable"
fi

comm=$(docker exec "${name}" cat /proc/1/comm)
[[ ${comm} == 'tini' ]] \
    && ok "pid 1 is tini" \
    || bad "pid 1 is tini (got: ${comm})"

uid_of_pid=$(docker exec "${name}" sh -c 'awk "/^Uid:/{print \$2}" /proc/self/status')
[[ ${uid_of_pid} == "${uid}" ]] \
    && ok "commands run as uid ${uid}" \
    || bad "commands run as uid ${uid} (got: ${uid_of_pid})"

# --------------------------------------------------------------------------
# the login banner
# --------------------------------------------------------------------------
# The banner is for a person at a terminal, so this needs a pseudo-terminal:
# python3's pty.fork gives bash one, and the banner's own `[ -t 1 ]` then holds.
banner=$(docker exec "${name}" python3 -c '
import os, pty, sys
pid, fd = pty.fork()
if pid == 0:
    os.execvp("bash", ["bash", "-il"])
os.write(fd, b"exit\n")
out = b""
while True:
    try:
        chunk = os.read(fd, 4096)
    except OSError:
        break
    if not chunk:
        break
    out += chunk
sys.stdout.write(out.decode(errors="replace"))
' 2>&1 || true)
if grep -qF 'mkbrr' <<<"${banner}" && grep -qF 'unrar' <<<"${banner}"; then
    ok "a login shell shows the tool list"
else
    bad "a login shell shows the tool list (got: ${banner:-nothing})"
fi

# A command run through the session must not carry the banner into its output.
out=$(run 'bash -lc "echo only-this"')
if [[ ${out} == 'only-this' ]]; then
    ok "a non-interactive login shell prints no banner"
else
    bad "a non-interactive login shell prints no banner (got: ${out:-nothing})"
fi

# --------------------------------------------------------------------------
# still alive
# --------------------------------------------------------------------------
if [[ $(docker inspect -f '{{.State.Running}}' "${name}") == 'true' ]]; then
    ok "container is still running"
else
    bad "container is still running"
    docker logs "${name}" >&2 || true
fi

printf '\n'
if ((failures > 0)); then
    printf '%d check(s) failed\n' "${failures}" >&2
    printf '\n--- container logs ---\n' >&2
    docker logs "${name}" >&2 || true
    exit 1
fi
printf 'PASS\n'
