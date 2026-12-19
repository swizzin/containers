#!/usr/bin/env bash
# Smoke test a built rtorrent image.
#
#   apps/rtorrent/test.sh <image>
#
# Runs the image as an arbitrary non-root uid with a read-only root filesystem,
# a fresh /config and an empty socket directory, then checks that rTorrent
# answers system.client_version over its SCGI socket, loads and completes
# torrents at the default and a child directory, that mimalloc is the live
# allocator, that PHP's CLI runs, and that every process runs as the given uid.
# Prints PASS at the end.

set -euo pipefail

app_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

image="${1:-}"
if [[ -z ${image} ]]; then
    printf 'usage: %s <image>\n' "${0##*/}" >&2
    exit 2
fi
if [[ ${image##*:} =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    rtorrent_version=${image##*:}
else
    rtorrent_version=$(sed -n 's/^ARG RTORRENT_VERSION=//p' "${app_dir}/Dockerfile" | head -n 1)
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

cat > "${work}/check/make_torrent.php" <<'PHP'
<?php
if ($argc !== 3) {
    fwrite(STDERR, "usage: make_torrent.php <data-file> <torrent-out>\n");
    exit(2);
}
$data = file_get_contents($argv[1]);
if ($data === false) {
    fwrite(STDERR, "cannot read {$argv[1]}\n");
    exit(1);
}
$name = basename($argv[1]);
$piece = 16384;
$pieces = '';
for ($offset = 0; $offset < strlen($data); $offset += $piece) {
    $pieces .= sha1(substr($data, $offset, $piece), true);
}
$info = 'd'
    . '6:lengthi' . strlen($data) . 'e'
    . '4:name' . strlen($name) . ':' . $name
    . '12:piece lengthi' . $piece . 'e'
    . '6:pieces' . strlen($pieces) . ':' . $pieces
    . '7:privatei1e'
    . 'e';
if (file_put_contents($argv[2], 'd4:info' . $info . 'e') === false) {
    fwrite(STDERR, "cannot write {$argv[2]}\n");
    exit(1);
}
PHP

# One SCGI exchange with the daemon, the frame ruTorrent's transport sends.
cat > "${work}/check/rpc.php" <<'PHP'
<?php
if ($argc < 3) {
    fwrite(STDERR, "usage: rpc.php <target> <method> [args...]\n");
    exit(2);
}
$escape = static fn(string $value): string => htmlspecialchars($value, ENT_XML1 | ENT_QUOTES, 'UTF-8');
$params = '<param><value><string>' . $escape($argv[1]) . '</string></value></param>';
for ($i = 3; $i < $argc; $i++) {
    $params .= '<param><value><string>' . $escape($argv[$i]) . '</string></value></param>';
}
$body = '<?xml version="1.0"?><methodCall><methodName>' . $escape($argv[2]) . '</methodName><params>'
    . $params . '</params></methodCall>';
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

mkdir -p "${work}/data/downloads/rtorrent" "${work}/data/downloads/tv"
chmod 0777 "${work}/data/downloads/rtorrent" "${work}/data/downloads/tv"
printf 'rtorrent smoke default payload\n' > "${work}/data/downloads/rtorrent/smoke-default.bin"
printf 'rtorrent smoke child payload\n' > "${work}/data/downloads/tv/smoke-child.bin"
chmod 0666 "${work}/data/downloads/rtorrent/smoke-default.bin" \
    "${work}/data/downloads/tv/smoke-child.bin"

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
rpc_raw() { docker exec "${rt}" php /check/rpc.php "$@" 2>&1 || true; }

rpc_check=$(rpc_raw "" system.client_version)
if grep -q '<methodResponse>' <<<"${rpc_check}" \
    && grep -q "<string>${rtorrent_version}</string>" <<<"${rpc_check}"; then
    ok "system.client_version is ${rtorrent_version} over the SCGI socket"
else
    bad "system.client_version is ${rtorrent_version} over the SCGI socket (got: ${rpc_check:-nothing})"
fi

# --------------------------------------------------------------------------
# torrent loads
# --------------------------------------------------------------------------
rpc_string() {
    local xml value
    xml=$(rpc_raw "$@")
    if grep -q '<string></string>\|<string/>' <<<"${xml}"; then
        return 0
    fi
    value=$(sed -n 's:.*<string>\(.*\)</string>.*:\1:p' <<<"${xml}")
    printf '%s' "${value}"
}

rpc_i8() {
    local xml
    xml=$(rpc_raw "$@")
    sed -n 's:.*<i8>\(-\{0,1\}[0-9][0-9]*\)</i8>.*:\1:p' <<<"${xml}"
}

torrent_hash() {
    local name="$1" hash xml
    xml=$(rpc_raw "" download_list)
    for hash in $(grep -o '<string>[0-9a-fA-F]\{40\}</string>' <<<"${xml}" | sed 's/<[^>]*>//g' || true); do
        if [[ $(rpc_string "${hash}" d.name) == "${name}" ]]; then
            printf '%s\n' "${hash}"
            return 0
        fi
    done
    return 1
}

wait_hash() {
    local name="$1" hash
    for _ in $(seq 1 30); do
        hash=$(torrent_hash "${name}" || true)
        if [[ -n ${hash} ]]; then
            printf '%s\n' "${hash}"
            return 0
        fi
        sleep 1
    done
    return 1
}

torrent_ready() {
    local hash="$1" done_ size_ left_
    [[ $(rpc_i8 "${hash}" d.complete) == 1 ]] || return 1
    [[ $(rpc_i8 "${hash}" d.hashing) == 0 ]] || return 1
    done_=$(rpc_i8 "${hash}" d.bytes_done)
    size_=$(rpc_i8 "${hash}" d.size_bytes)
    left_=$(rpc_i8 "${hash}" d.left_bytes)
    [[ -n ${done_} && ${done_} == "${size_}" && ${left_} == 0 ]]
}

check_torrent() { # check_torrent <label> <name> <torrent> <expected-dir> [dir-command]
    local label="$1" name="$2" torrent="$3" expected_dir="$4" dir_command="${5:-}"
    local load_response hash dir msg complete hashing bytes_done size_bytes left_bytes

    if [[ -n ${dir_command} ]]; then
        load_response=$(rpc_raw "" load.start "${torrent}" "${dir_command}")
    else
        load_response=$(rpc_raw "" load.start "${torrent}")
    fi
    if grep -q '<methodResponse>' <<<"${load_response}" && ! grep -q '<fault>' <<<"${load_response}"; then
        ok "${label}: load.start accepted ${name}"
    else
        bad "${label}: load.start accepted ${name} (got: ${load_response:-nothing})"
    fi

    if hash=$(wait_hash "${name}" || true) && [[ -n ${hash} ]]; then
        ok "${label}: torrent appears in download_list"
    else
        bad "${label}: torrent appears in download_list"
        return 0
    fi

    if wait_for "${label} torrent to finish hashing" torrent_ready "${hash}"; then
        ok "${label}: torrent completes"
    else
        bad "${label}: torrent completes"
    fi

    dir=$(rpc_string "${hash}" d.directory)
    [[ ${dir} == "${expected_dir}" ]] \
        && ok "${label}: d.directory is ${expected_dir}" \
        || bad "${label}: d.directory is ${expected_dir} (got: ${dir:-nothing})"

    msg=$(rpc_string "${hash}" d.message)
    [[ -z ${msg} ]] \
        && ok "${label}: d.message is empty" \
        || bad "${label}: d.message is empty (got: ${msg})"

    complete=$(rpc_i8 "${hash}" d.complete)
    [[ ${complete} == '1' ]] \
        && ok "${label}: d.complete=1" \
        || bad "${label}: d.complete=1 (got: ${complete:-nothing})"

    hashing=$(rpc_i8 "${hash}" d.hashing)
    [[ ${hashing} == '0' ]] \
        && ok "${label}: d.hashing=0" \
        || bad "${label}: d.hashing=0 (got: ${hashing:-nothing})"

    bytes_done=$(rpc_i8 "${hash}" d.bytes_done)
    size_bytes=$(rpc_i8 "${hash}" d.size_bytes)
    [[ -n ${bytes_done} && ${bytes_done} == "${size_bytes}" ]] \
        && ok "${label}: d.bytes_done == d.size_bytes (${size_bytes})" \
        || bad "${label}: d.bytes_done == d.size_bytes (got: ${bytes_done:-nothing} vs ${size_bytes:-nothing})"

    left_bytes=$(rpc_i8 "${hash}" d.left_bytes)
    [[ ${left_bytes} == '0' ]] \
        && ok "${label}: d.left_bytes=0" \
        || bad "${label}: d.left_bytes=0 (got: ${left_bytes:-nothing})"
}

if docker exec "${rt}" php /check/make_torrent.php \
    /data/downloads/rtorrent/smoke-default.bin /config/smoke-default.torrent; then
    ok "generated default-directory torrent"
else
    bad "generated default-directory torrent"
fi
if docker exec "${rt}" php /check/make_torrent.php \
    /data/downloads/tv/smoke-child.bin /config/smoke-child.torrent; then
    ok "generated child-directory torrent"
else
    bad "generated child-directory torrent"
fi

check_torrent "default" "smoke-default.bin" /config/smoke-default.torrent /data/downloads/rtorrent
check_torrent "child" "smoke-child.bin" /config/smoke-child.torrent /data/downloads/tv \
    d.directory.set=/data/downloads/tv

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
