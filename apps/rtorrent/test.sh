#!/usr/bin/env bash
# Smoke test a built rtorrent image.
#
#   apps/rtorrent/test.sh <image>
#
# Runs the image as an arbitrary non-root uid with a read-only root filesystem,
# an empty /config and an empty socket directory, then checks that rTorrent
# answers system.client_version over its SCGI socket, that mimalloc is the live
# allocator, that PHP's CLI runs, and that every process runs as the given uid.
# Prints PASS at the end.

set -euo pipefail

app_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
rtorrent_version=$(sed -n 's/^ARG RTORRENT_VERSION=//p' "${app_dir}/Dockerfile" | head -n 1)

image="${1:-}"
if [[ -z ${image} ]]; then
    printf 'usage: %s <image>\n' "${0##*/}" >&2
    exit 2
fi
if [[ -z ${rtorrent_version} ]]; then
    printf 'no ARG RTORRENT_VERSION= in %s/Dockerfile\n' "${app_dir}" >&2
    exit 2
fi

uid=12345
gid=12345
work=$(mktemp -d)
rt="rtorrent-smoke-rt-$$"

mkdir -p "${work}/config" "${work}/data/downloads" "${work}/run-rtorrent" "${work}/check"
chmod 0777 "${work}/config" "${work}/data" "${work}/data/downloads" \
    "${work}/run-rtorrent" "${work}/check"

cleanup() {
    docker rm -f "${rt}" >/dev/null 2>&1 || true
    docker run --rm --user 0 -v "${work}:/w" --entrypoint /bin/sh "${image}" \
        -c 'find /w -mindepth 1 -delete' >/dev/null 2>&1 || true
    rm -rf "${work}"
}
trap cleanup EXIT

failures=0
ok() { printf 'ok    %s\n' "$*"; }
bad() { printf 'FAIL  %s\n' "$*" >&2; failures=$((failures + 1)); }

# --------------------------------------------------------------------------
# image metadata
# --------------------------------------------------------------------------
configured_user=$(docker image inspect -f '{{.Config.User}}' "${image}")
[[ ${configured_user} == '65534:65534' ]] \
    && ok "image user is 65534:65534" \
    || bad "image user is 65534:65534 (got: ${configured_user:-none})"

entrypoint=$(docker image inspect -f '{{json .Config.Entrypoint}}' "${image}")
[[ ${entrypoint} == '["/sbin/tini","--","/usr/local/bin/with-umask","/usr/local/bin/rtorrent"]' ]] \
    && ok "entrypoint is tini -> with-umask -> rtorrent" \
    || bad "entrypoint is tini -> with-umask -> rtorrent (got: ${entrypoint})"

# UMASK and TZ, for people running the image without the chart.
got=$(docker run --rm --entrypoint /usr/local/bin/with-umask -e UMASK=002 "${image}" sh -c umask 2>&1)
[[ ${got} == 0002 ]] \
    && ok "UMASK=002 sets the umask" \
    || bad "UMASK=002 sets the umask (got: ${got})"
got=$(docker run --rm --entrypoint /usr/local/bin/with-umask -e UMASK=9 "${image}" true 2>&1) \
    && bad "UMASK=9 is refused" \
    || ok "UMASK=9 is refused"
got=$(docker run --rm --entrypoint /usr/local/bin/with-umask -e TZ=Europe/Paris "${image}" date +%Z 2>&1)
[[ ${got} == CET || ${got} == CEST ]] \
    && ok "TZ=Europe/Paris is honoured" \
    || bad "TZ=Europe/Paris is honoured (got: ${got})"

exposed=$(docker image inspect -f '{{json .Config.ExposedPorts}}' "${image}")
[[ ${exposed} == '{"51413/tcp":{},"51413/udp":{}}' ]] \
    && ok "exposes 51413/tcp and 51413/udp" \
    || bad "exposes 51413/tcp and 51413/udp (got: ${exposed})"

printf 'image: %s\n\n' "${image}"

# One SCGI exchange with the daemon, the frame ruTorrent's transport sends.
cat > "${work}/check/scgi.php" <<'PHP'
<?php
$body = '<?xml version="1.0"?><methodCall><methodName>system.client_version</methodName><params></params></methodCall>';
$header = "CONTENT_LENGTH\x00" . strlen($body) . "\x00CONTENT_TYPE\x00text/xml\x00"
    . "SCGI\x001\x00UNTRUSTED_CONNECTION\x000\x00";
$socket = stream_socket_client('unix:///run/rtorrent/rpc.sock', $errno, $error, 10);
if ($socket === false) {
    fwrite(STDERR, "connect: ${error}\n");
    exit(1);
}
stream_set_timeout($socket, 10);
fwrite($socket, strlen($header) . ':' . $header . ',' . $body);
echo stream_get_contents($socket);
PHP

docker run -d --name "${rt}" \
    --read-only \
    --user "${uid}:${gid}" \
    --tmpfs "/tmp:rw,size=64m,mode=1777" \
    -e MIMALLOC_VERBOSE=1 \
    -v "${work}/config:/config" \
    -v "${work}/data:/data" \
    -v "${work}/run-rtorrent:/run/rtorrent" \
    -v "${work}/check:/check:ro" \
    "${image}" >/dev/null

wait_for() { # wait_for <what> <command...>
    local what="$1"
    shift
    for _ in $(seq 1 60); do
        if "$@" >/dev/null 2>&1; then
            return 0
        fi
        sleep 1
    done
    printf 'timed out waiting for %s\n' "${what}" >&2
    return 1
}

if wait_for "rTorrent's SCGI socket" test -S "${work}/run-rtorrent/rpc.sock"; then
    ok "rTorrent created /run/rtorrent/rpc.sock"
else
    bad "rTorrent created /run/rtorrent/rpc.sock"
fi

# --------------------------------------------------------------------------
# rTorrent over its own socket
# --------------------------------------------------------------------------
rpc_check=$(docker exec "${rt}" php /check/scgi.php 2>&1 || true)
if grep -q '<methodResponse>' <<<"${rpc_check}" \
    && grep -q "<string>${rtorrent_version}</string>" <<<"${rpc_check}"; then
    ok "system.client_version is ${rtorrent_version} over the SCGI socket"
else
    bad "system.client_version is ${rtorrent_version} over the SCGI socket (got: ${rpc_check:-nothing})"
fi

# --------------------------------------------------------------------------
# the runtime
# --------------------------------------------------------------------------
if docker exec "${rt}" sh -c "strings /usr/local/bin/rtorrent | grep -q mimalloc"; then
    ok "mimalloc is compiled into rtorrent"
else
    bad "mimalloc is compiled into rtorrent"
fi

verbose=$(docker logs "${rt}" 2>&1 | grep -m1 'mimalloc: process init' || true)
if [[ -n ${verbose} ]]; then
    ok "MIMALLOC_VERBOSE=1 shows mimalloc as the live allocator"
else
    bad "MIMALLOC_VERBOSE=1 shows mimalloc as the live allocator"
fi

php_version=$(docker exec "${rt}" php -r 'echo PHP_MAJOR_VERSION . "." . PHP_MINOR_VERSION;' 2>/dev/null || true)
[[ ${php_version} == '8.4' ]] \
    && ok "PHP CLI runs" \
    || bad "PHP CLI runs (got: ${php_version:-nothing})"

# The rTorrent-side ruTorrent scripts decode UTF-8 with mbstring.
modules=$(docker exec "${rt}" php -m 2>/dev/null || true)
if grep -qx 'mbstring' <<<"${modules}"; then
    ok "PHP CLI loads mbstring"
else
    bad "PHP CLI loads mbstring"
fi

if docker exec "${rt}" test -d /app/rutorrent; then
    bad "the image carries no ruTorrent tree"
else
    ok "the image carries no ruTorrent tree"
fi

comm=$(docker exec "${rt}" cat /proc/1/comm)
[[ ${comm} == 'tini' ]] \
    && ok "pid 1 is tini" \
    || bad "pid 1 is tini (got: ${comm})"

owners=$(docker exec "${rt}" sh -c '
    for p in /proc/[0-9]*; do
        [ -r "${p}/status" ] || continue
        grep -Eq "^Name:[[:space:]]*(rtorrent|tini)$" "${p}/status" || continue
        awk "/^Uid:/{print \$2}" "${p}/status"
    done' | sort -u)
[[ ${owners} == "${uid}" ]] \
    && ok "rTorrent runs as uid ${uid}" \
    || bad "rTorrent runs as uid ${uid} (got: ${owners:-nothing})"

ro=$(docker inspect -f '{{.HostConfig.ReadonlyRootfs}}' "${rt}")
[[ ${ro} == 'true' ]] \
    && ok "root filesystem is read-only" \
    || bad "root filesystem is read-only (got: ${ro})"

if docker exec "${rt}" touch /app/rtorrent-smoke-probe >/dev/null 2>&1; then
    bad "writing to /app is refused"
else
    ok "writing to /app is refused"
fi

rpc_mode=$(docker exec "${rt}" stat -c '%a' /run/rtorrent/rpc.sock 2>/dev/null || true)
[[ ${rpc_mode} == '660' ]] \
    && ok "the RPC socket is mode 0660" \
    || bad "the RPC socket is mode 0660 (got: ${rpc_mode:-nothing})"

sleep 2
if [[ $(docker inspect -f '{{.State.Running}}' "${rt}") == 'true' ]]; then
    ok "rTorrent is still running"
else
    bad "rTorrent is still running"
    docker logs "${rt}" >&2 || true
fi

printf '\n'
if ((failures > 0)); then
    printf '%d check(s) failed\n' "${failures}" >&2
    docker logs "${rt}" >&2 || true
    exit 1
fi
printf 'PASS\n'
