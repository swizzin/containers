#!/usr/bin/env bash
# Smoke test a built Deluge image: apps/deluge/test.sh <image>.
# Runs the daemon and web UI read-only as an arbitrary uid and checks the web UI,
# the JSON API, the session preset, both libtorrent lines. Prints PASS at the end.

set -euo pipefail

app_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo_root=$(cd -- "${app_dir}/../.." && pwd)
version=$("${repo_root}/hack/app-version.sh" "$(basename -- "${app_dir}")")

image="${1:-}"
if [[ -z ${image} ]]; then
    printf 'usage: %s <image>\n' "${0##*/}" >&2
    exit 2
fi

port=8112
rpc=58846
uid=12345
daemon="deluge-daemon-smoke-$$"
web="deluge-web-smoke-$$"
cfg=$(mktemp -d)
chmod 0777 "${cfg}"

cleanup() {
    docker rm -f "${web}" >/dev/null 2>&1 || true
    docker rm -f "${daemon}" >/dev/null 2>&1 || true
    docker run --rm --user 0 -v "${cfg}:/cfg" --entrypoint /bin/sh "${image}" \
        -c 'find /cfg -mindepth 1 -delete' >/dev/null 2>&1 || true
    rmdir "${cfg}" 2>/dev/null || true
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
[[ ${entrypoint} == '["/sbin/tini","--","/usr/local/bin/with-umask"]' ]] \
    && ok "entrypoint is tini -> with-umask" \
    || bad "entrypoint is tini -> with-umask (got: ${entrypoint})"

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

cmd=$(docker image inspect -f '{{json .Config.Cmd}}' "${image}")
[[ ${cmd} == '["/usr/local/bin/deluged","-d","-c","/config"]' ]] \
    && ok "default command is deluged -d -c /config" \
    || bad "default command is deluged -d -c /config (got: ${cmd})"

exposed=$(docker image inspect -f '{{json .Config.ExposedPorts}}' "${image}")
if [[ $(python3 -c "import json,sys; print(' '.join(sorted(json.loads(sys.argv[1]).keys())))" "${exposed}") == "$(printf '%s\n%s\n' "${port}/tcp" "${rpc}/tcp" | sort | tr '\n' ' ' | sed 's/ $//')" ]]; then
    ok "exposes ${port}/tcp and ${rpc}/tcp"
else
    bad "exposes ${port}/tcp and ${rpc}/tcp (got: ${exposed})"
fi

printf 'image: %s\n\n' "${image}"

# The image is the proof of which libtorrent it carries: the binding is
# compiled into it, and the build already refused anything but the ARG. Read it
# back here so the checks below compare the daemon against the image, not
# against a hardcoded release, and so both variants share one test.
lt_full=$(docker run --rm "${image}" python -c \
    'import libtorrent; print(libtorrent.__version__)' 2>/dev/null || true)
if [[ ${lt_full} =~ ^1\.2\.20\.[0-9]+$ || ${lt_full} =~ ^2\.1\.[0-9]+\.[0-9]+$ ]]; then
    ok "image imports libtorrent ${lt_full}"
else
    bad "image imports libtorrent 1.2.20.x or 2.1.x (got: ${lt_full:-nothing})"
fi

if docker run --rm "${image}" sh -c \
    'find /usr/local/lib /usr/local/lib/python3.12 -name "libboost*" | grep -q .'; then
    bad "the runtime carries no Boost shared library"
else
    ok "the runtime carries no Boost shared library"
fi

# The Extractor plugin shells out to `unrar` on PATH for .rar.
unrar_out=$(docker run --rm "${image}" unrar 2>&1 || true)
grep -q 'UNRAR' <<<"${unrar_out}" \
    && ok "unrar runs" \
    || bad "unrar runs (got: $(head -2 <<<"${unrar_out}"))"

# The chart enables SessionSettings in core.conf and writes the preset file;
# this is the same first start, with the plugin's own setting one the test can
# read back and one no libtorrent line knows (which must be skipped).
cat >"${cfg}/core.conf" <<'JSON'
{"format": 1, "file": 1}
{"enabled_plugins": ["SessionSettings"]}
JSON
cat >"${cfg}/session-settings.json" <<'JSON'
{"send_buffer_watermark": 1048576, "not_a_libtorrent_setting": true}
JSON
chmod 0666 "${cfg}/core.conf" "${cfg}/session-settings.json"

# Presence of the library is not enough: MIMALLOC_VERBOSE=1 makes the allocator
# say it initialized inside the process that runs deluged, which is the image's
# LD_PRELOAD at work and not a file that happens to be in the image.
mimalloc_out=$(timeout 5 docker run --rm --read-only \
    --user "${uid}:${uid}" \
    --tmpfs /tmp:rw,size=64m,mode=1777 \
    --tmpfs /config:rw,size=16m,mode=1777 \
    -e MIMALLOC_VERBOSE=1 \
    "${image}" /usr/local/bin/deluged -d -c /config 2>&1 || true)
if grep -q 'mimalloc: process init' <<<"${mimalloc_out}"; then
    ok "mimalloc is the live allocator (MIMALLOC_VERBOSE=1)"
else
    bad "mimalloc is the live allocator (MIMALLOC_VERBOSE=1)"
    head -20 <<<"${mimalloc_out}" >&2
fi

# --------------------------------------------------------------------------
# the daemon
# --------------------------------------------------------------------------
docker run -d --name "${daemon}" \
    --read-only \
    --user "${uid}:${uid}" \
    --tmpfs /tmp:rw,size=64m,mode=1777 \
    -v "${cfg}:/config" \
    "${image}" /usr/local/bin/deluged -d -c /config >/dev/null

# The auth file is what the web UI reads to log in as localclient, so the web
# container starts only once the daemon has created it. It is 0400 to the uid
# that wrote it, so it is read inside the container, not from the host side of
# the bind mount.
attached=0
for _ in $(seq 1 60); do
    if docker exec "${daemon}" grep -q '^localclient:' /config/auth 2>/dev/null; then
        attached=1
        break
    fi
    if [[ $(docker inspect -f '{{.State.Running}}' "${daemon}") != 'true' ]]; then
        break
    fi
    sleep 1
done
if ((attached == 1)); then
    ok "deluged created /config/auth with the localclient line"
else
    bad "deluged created /config/auth with the localclient line"
    printf '\n--- daemon logs ---\n' >&2
    docker logs "${daemon}" >&2 || true
    printf '\n1 check(s) failed\n' >&2
    exit 1
fi

if docker exec "${daemon}" python -c "
import socket, sys
s = socket.socket()
s.settimeout(5)
try:
    s.connect(('127.0.0.1', ${rpc}))
except OSError:
    sys.exit(1)
" >/dev/null 2>&1; then
    ok "deluged answers on 127.0.0.1:${rpc}"
else
    bad "deluged answers on 127.0.0.1:${rpc}"
fi

# --------------------------------------------------------------------------
# the web UI, in the daemon's network namespace and sharing /config
# --------------------------------------------------------------------------
docker run -d --name "${web}" \
    --network "container:${daemon}" \
    --read-only \
    --user "${uid}:${uid}" \
    --tmpfs /tmp:rw,size=64m,mode=1777 \
    -v "${cfg}:/config" \
    "${image}" /usr/local/bin/deluge-web -d -c /config >/dev/null

probe() {
    docker exec "${web}" python -c "
import sys, urllib.request, urllib.error
try:
    status = urllib.request.urlopen('http://127.0.0.1:${port}/', timeout=5).status
except urllib.error.HTTPError as error:
    status = error.code
except Exception:
    sys.exit(1)
sys.exit(0 if status == 200 else 1)
" >/dev/null 2>&1
}

wait_web() {
    local ready=0
    for _ in $(seq 1 60); do
        if probe; then
            ready=1
            break
        fi
        if [[ $(docker inspect -f '{{.State.Running}}' "${web}") != 'true' ]]; then
            break
        fi
        sleep 1
    done
    ((ready == 1))
}

if wait_web; then
    ok "web UI answers 200 on 127.0.0.1:${port}"
else
    bad "web UI answers 200 on 127.0.0.1:${port}"
    printf '\n--- web logs ---\n' >&2
    docker logs "${web}" >&2 || true
    printf '\n--- daemon logs ---\n' >&2
    docker logs "${daemon}" >&2 || true
    printf '\n1 check(s) failed\n' >&2
    exit 1
fi

# --------------------------------------------------------------------------
# the JSON API
# --------------------------------------------------------------------------
# With auth_bypass_subnets empty (the default) a call carries no session and
# must be refused. This is the upstream behaviour the patch leaves alone.
unauth=$(docker exec -i "${web}" python - "${port}" <<'PY' 2>/dev/null || true
import json
import sys
import urllib.request

base = f'http://127.0.0.1:{sys.argv[1]}/json'
body = json.dumps({'method': 'web.connected', 'params': [], 'id': 1}).encode()
request = urllib.request.Request(base, body, {'Content-Type': 'application/json'})
with urllib.request.urlopen(request, timeout=20) as response:
    reply = json.load(response)
print('denied' if reply.get('error') is not None else 'allowed')
PY
)
grep -qx 'denied' <<<"${unauth}" \
    && ok "an empty auth_bypass_subnets still needs a login" \
    || bad "an empty auth_bypass_subnets still needs a login (got: ${unauth:-nothing})"

json=$(docker exec -i "${web}" python - "${port}" <<'PY' 2>/dev/null || true
import http.cookiejar
import json
import sys
import time
import urllib.request

base = f'http://127.0.0.1:{sys.argv[1]}/json'
jar = http.cookiejar.CookieJar()
opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(jar))


def call(method, params):
    body = json.dumps({'method': method, 'params': params, 'id': 1}).encode()
    request = urllib.request.Request(
        base, body, {'Content-Type': 'application/json'}
    )
    with opener.open(request, timeout=30) as response:
        return json.load(response)


def result(method, params):
    reply = call(method, params)
    if reply.get('error') is not None:
        print(f'{method}: {reply["error"]}')
        sys.exit(1)
    return reply['result']


if result('auth.login', ['deluge']) is not True:
    print('auth.login with the default password did not return true')
    sys.exit(1)

hosts = result('web.get_hosts', [])
if not hosts:
    print('web.get_hosts returned no host')
    sys.exit(1)
host_id, host, host_port, username = hosts[0][:4]
print(f'host {host}:{host_port} as {username}')

result('web.connect', [host_id])
if result('web.connected', []) is not True:
    print('web.connected is not true after web.connect')
    sys.exit(1)
print('connected')

print('libtorrent ' + result('core.get_libtorrent_version', []))

# The SessionSettings plugin reads /config/session-settings.json when it is
# enabled; the chart's preset file is what this read-back proves was applied.
settings = result('sessionsettings.get_session_settings', [['send_buffer_watermark']])
print(f'setting {settings.get("send_buffer_watermark")}')

# Turning the plugin off and on again from the web UI is the runtime path, which
# starts it as a component; core.conf only exercises the startup path.
result('core.disable_plugin', ['SessionSettings'])
off = 'SessionSettings' not in result('core.get_enabled_plugins', [])
on = result('core.enable_plugin', ['SessionSettings']) is True
on = on and 'SessionSettings' in result('core.get_enabled_plugins', [])
if off and on:
    print('runtime enable')

# An added magnet makes libtorrent raise alerts, which is what exercises
# Deluge's alert thread on this line: on 2.1 wait_for_alert returns bool, so
# the alert queue is drained without the 1.2-only crash, and an import or
# binding mismatch shows up as a dead thread or a traceback in the log.
magnet = 'magnet:?xt=urn:btih:' + '0123456789abcdef' * 2 + '01234567&dn=deluge-smoke'
torrent_id = result('core.add_torrent_magnet', [magnet, {}])
if not torrent_id:
    print('core.add_torrent_magnet returned no torrent id')
    sys.exit(1)
print(f'torrent {torrent_id}')

seen = None
for _ in range(20):
    status = result('core.get_torrents_status', [{}, ['name']])
    if torrent_id in status:
        seen = status[torrent_id].get('name')
        break
    time.sleep(0.5)
if not seen:
    print('the added torrent never appeared in core.get_torrents_status')
    sys.exit(1)
print(f'name {seen}')

time.sleep(2)
if result('web.connected', []) is not True:
    print('web.connected is not true after adding a torrent')
    sys.exit(1)
print('alive')
PY
)

grep -q '^host 127\.0\.0\.1:58846 as localclient$' <<<"${json}" \
    && ok "a fresh /config lists the local daemon as localclient" \
    || bad "a fresh /config lists the local daemon as localclient (got: ${json:-nothing})"

grep -qx 'connected' <<<"${json}" \
    && ok "web.connect reaches the daemon and web.connected is true" \
    || bad "web.connect reaches the daemon and web.connected is true (got: ${json:-nothing})"

grep -qx "libtorrent ${lt_full}" <<<"${json}" \
    && ok "core.get_libtorrent_version matches the image (${lt_full})" \
    || bad "core.get_libtorrent_version matches the image (${lt_full}) (got: ${json:-nothing})"

grep -qx 'setting 1048576' <<<"${json}" \
    && ok "SessionSettings applied send_buffer_watermark from the preset file" \
    || bad "SessionSettings applied send_buffer_watermark from the preset file (got: ${json:-nothing})"

grep -qx 'runtime enable' <<<"${json}" \
    && ok "SessionSettings can be turned off and on again at runtime" \
    || bad "SessionSettings can be turned off and on again at runtime (got: ${json:-nothing})"

grep -q '^name deluge-smoke$' <<<"${json}" \
    && ok "the added magnet appears in core.get_torrents_status" \
    || bad "the added magnet appears in core.get_torrents_status (got: ${json:-nothing})"

grep -qx 'alive' <<<"${json}" \
    && ok "the daemon and its alert thread survive adding a torrent" \
    || bad "the daemon and its alert thread survive adding a torrent (got: ${json:-nothing})"

daemon_log=$(docker logs "${daemon}" 2>&1 || true)
if grep -q 'Traceback' <<<"${daemon_log}"; then
    bad "the daemon's log has no traceback"
    printf '%s\n' "${daemon_log}" >&2
else
    ok "the daemon's log has no traceback"
fi

reported=$(docker exec "${web}" deluged --version 2>/dev/null || true)
if grep -qF "deluged ${version}" <<<"${reported}"; then
    ok "deluged --version reports ${version}"
else
    bad "deluged --version reports ${version} (got: ${reported:-nothing})"
fi
webreported=$(docker exec "${web}" deluge-web --version 2>/dev/null || true)
if grep -qF "deluge-web ${version}" <<<"${webreported}"; then
    ok "deluge-web --version reports ${version}"
else
    bad "deluge-web --version reports ${version} (got: ${webreported:-nothing})"
fi

# --------------------------------------------------------------------------
# auth_bypass_subnets
# --------------------------------------------------------------------------
# The chart's own login fronts the box; a request from its subnet is an admin
# session, so the second UI does not ask again. The web process reads web.conf
# at start, so the key arrives with a restart.
docker rm -f "${web}" >/dev/null 2>&1 || true
cat >"${cfg}/web.conf" <<'JSON'
{"format": 1, "file": 2}
{"auth_bypass_subnets": ["127.0.0.0/8"]}
JSON
chmod 0666 "${cfg}/web.conf"

docker run -d --name "${web}" \
    --network "container:${daemon}" \
    --read-only \
    --user "${uid}:${uid}" \
    --tmpfs /tmp:rw,size=64m,mode=1777 \
    -v "${cfg}:/config" \
    "${image}" /usr/local/bin/deluge-web -d -c /config >/dev/null

bypass=""
if wait_web; then
    bypass=$(docker exec -i "${web}" python - "${port}" <<'PY' 2>/dev/null || true
import json
import sys
import urllib.request

base = f'http://127.0.0.1:{sys.argv[1]}/json'


def call(method, params):
    body = json.dumps({'method': method, 'params': params, 'id': 1}).encode()
    request = urllib.request.Request(
        base, body, {'Content-Type': 'application/json'}
    )
    with urllib.request.urlopen(request, timeout=20) as response:
        reply = json.load(response)
    if reply.get('error') is not None:
        print(f'{method}: {reply["error"]}')
        sys.exit(1)
    return reply['result']


print('session ' + str(call('auth.check_session', [])))
hosts = call('web.get_hosts', [])
call('web.connect', [hosts[0][0]])
print('connected ' + str(call('web.connected', [])))
print('login ' + str(call('auth.login', ['deluge'])))
PY
    )
fi

grep -qx 'session True' <<<"${bypass}" \
    && ok "a listed subnet has an admin session without a cookie" \
    || bad "a listed subnet has an admin session without a cookie (got: ${bypass:-nothing})"
grep -qx 'connected True' <<<"${bypass}" \
    && ok "a listed subnet connects to the daemon without a login" \
    || bad "a listed subnet connects to the daemon without a login (got: ${bypass:-nothing})"
grep -qx 'login True' <<<"${bypass}" \
    && ok "auth.login still succeeds from a listed subnet" \
    || bad "auth.login still succeeds from a listed subnet (got: ${bypass:-nothing})"

# --------------------------------------------------------------------------
# process
# --------------------------------------------------------------------------
for container in "${daemon}" "${web}"; do
    comm=$(docker exec "${container}" cat /proc/1/comm)
    [[ ${comm} == 'tini' ]] \
        && ok "pid 1 is tini in ${container}" \
        || bad "pid 1 is tini in ${container} (got: ${comm})"

    owners=$(docker exec "${container}" sh -c '
        for p in /proc/[0-9]*; do
            [ -r "${p}/status" ] || continue
            grep -Eq "^Name:[[:space:]]*(deluged|deluge-web|python[0-9.]*)$" "${p}/status" || continue
            awk "/^Uid:/{print \$2}" "${p}/status"
        done' | sort -u)
    [[ ${owners} == "${uid}" ]] \
        && ok "deluge runs as uid ${uid} in ${container}" \
        || bad "deluge runs as uid ${uid} in ${container} (got: ${owners:-nothing})"
done

# --------------------------------------------------------------------------
# filesystem
# --------------------------------------------------------------------------
for container in "${daemon}" "${web}"; do
    ro=$(docker inspect -f '{{.HostConfig.ReadonlyRootfs}}' "${container}")
    [[ ${ro} == 'true' ]] \
        && ok "root filesystem is read-only in ${container}" \
        || bad "root filesystem is read-only in ${container} (got: ${ro})"

    if docker exec "${container}" touch /deluge-smoke-probe >/dev/null 2>&1; then
        bad "writing outside /config and /tmp is refused in ${container}"
    else
        ok "writing outside /config and /tmp is refused in ${container}"
    fi
done

for file in auth core.conf hostlist.conf; do
    [[ -f ${cfg}/${file} ]] \
        && ok "/config/${file} was created" \
        || bad "/config/${file} was created"
done

# The web UI reads the daemon's generated localclient password out of the auth
# file; a copy in hostlist.conf with the same password is what makes the
# first run connect. The read-only root is what keeps everything else unwritten;
# /tmp is the one writable scratch space and holds only the egg cache.
for container in "${daemon}" "${web}"; do
    scratch=$(docker exec "${container}" sh -c \
        'find /tmp -mindepth 1 -maxdepth 1 ! -name python-eggs -print')
    [[ -z ${scratch} ]] \
        && ok "/tmp holds only the egg cache in ${container}" \
        || bad "/tmp holds only the egg cache in ${container} (found: ${scratch})"
done

# --------------------------------------------------------------------------
# still alive
# --------------------------------------------------------------------------
sleep 2
for container in "${daemon}" "${web}"; do
    if [[ $(docker inspect -f '{{.State.Running}}' "${container}") == 'true' ]]; then
        ok "${container} is still running"
    else
        bad "${container} is still running"
        docker logs "${container}" >&2 || true
    fi
done

printf '\n'
if ((failures > 0)); then
    printf '%d check(s) failed\n' "${failures}" >&2
    printf '\n--- daemon logs ---\n' >&2
    docker logs "${daemon}" >&2 || true
    printf '\n--- web logs ---\n' >&2
    docker logs "${web}" >&2 || true
    exit 1
fi
printf 'PASS\n'
