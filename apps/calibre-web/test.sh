#!/usr/bin/env bash
# Smoke test a built Calibre-Web image: apps/calibre-web/test.sh <image>.
# Runs it read-only as an arbitrary uid and checks the app, its writes and the
# shipped empty library. Prints PASS at the end.

set -euo pipefail

app_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo_root=$(cd -- "${app_dir}/../.." && pwd)
version=$("${repo_root}/hack/app-version.sh" "$(basename -- "${app_dir}")")

image="${1:-}"
if [[ -z ${image} ]]; then
    printf 'usage: %s <image>\n' "${0##*/}" >&2
    exit 2
fi

port=8083
uid=12345
name="calibre-web-smoke-$$"
cfg=$(mktemp -d)
chmod 0777 "${cfg}"

cleanup() {
    docker rm -f "${name}" >/dev/null 2>&1 || true
    docker run --rm --user 0 -v "${cfg}:/cfg" --entrypoint /bin/sh "${image}" \
        -c 'find /cfg -mindepth 1 -delete' >/dev/null 2>&1 || true
    rmdir "${cfg}" 2>/dev/null || true
}
trap cleanup EXIT

failures=0
ok() { printf 'ok    %s\n' "$*"; }
bad() { printf 'FAIL  %s\n' "$*" >&2; failures=$((failures + 1)); }
skip() { printf 'skip  %s\n' "$*"; }

configured_user=$(docker image inspect -f '{{.Config.User}}' "${image}")
[[ ${configured_user} == '65534:65534' ]] \
    && ok "image user is 65534:65534" \
    || bad "image user is 65534:65534 (got: ${configured_user:-none})"

entrypoint=$(docker image inspect -f '{{json .Config.Entrypoint}}' "${image}")
[[ ${entrypoint} == '["/usr/bin/tini","--","/usr/local/bin/with-umask","/usr/local/bin/cps"]' ]] \
    && ok "entrypoint is tini -> with-umask -> cps" \
    || bad "entrypoint is tini -> with-umask -> cps (got: ${entrypoint})"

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
[[ ${exposed} == "{\"${port}/tcp\":{}}" ]] \
    && ok "exposes ${port}/tcp" \
    || bad "exposes ${port}/tcp (got: ${exposed})"

printf 'image: %s\n\n' "${image}"

docker run -d --name "${name}" \
    --read-only \
    --user "${uid}:${uid}" \
    --tmpfs /tmp:rw,size=64m,mode=1777 \
    -v "${cfg}:/config" \
    "${image}" >/dev/null

# The app answers /login with 200 once the server is up. It is the only page
# that needs no session; `/` redirects to the first-run wizard.
probe() {
    docker exec "${name}" python -c "
import sys, urllib.request, urllib.error
try:
    status = urllib.request.urlopen('http://127.0.0.1:${port}/login', timeout=5).status
except urllib.error.HTTPError as error:
    status = error.code
except Exception:
    sys.exit(1)
sys.exit(0 if status == 200 else 1)
" >/dev/null 2>&1
}

ready=0
for _ in $(seq 1 60); do
    if probe; then
        ready=1
        break
    fi
    if [[ $(docker inspect -f '{{.State.Running}}' "${name}") != 'true' ]]; then
        break
    fi
    sleep 1
done
if ((ready == 1)); then
    ok "login page answers 200 on 127.0.0.1:${port}"
else
    bad "login page answers 200 on 127.0.0.1:${port}"
    printf '\n--- container logs ---\n' >&2
    docker logs "${name}" >&2 || true
    printf '\n1 check(s) failed\n' >&2
    exit 1
fi

# A fresh instance has no library configured, so the root route sends the
# browser to the first-run database page rather than to a book list.
first_run=$(docker exec "${name}" python -c "
import sys, urllib.request, urllib.error
class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None
opener = urllib.request.build_opener(NoRedirect)
try:
    opener.open('http://127.0.0.1:${port}/', timeout=5)
    print('200')
except urllib.error.HTTPError as error:
    print(error.code, error.headers.get('Location', ''))
" 2>/dev/null || true)
if grep -Eq '^302 .*/admin/dbconfig$' <<<"${first_run}"; then
    ok "/ redirects to /admin/dbconfig on a fresh /config"
else
    bad "/ redirects to /admin/dbconfig on a fresh /config (got: ${first_run:-nothing})"
fi

reported=$(docker exec "${name}" /usr/local/bin/cps --version 2>/dev/null || true)
if grep -qF "Calibre-Web version: ${version}" <<<"${reported}"; then
    ok "cps --version reports ${version}"
else
    bad "cps --version reports ${version} (got: ${reported:-nothing})"
fi

# The empty library is the one thing the app cannot create itself. Calibre-Web's
# own check is the proof that what the image ships is a library it reads.
library=$(
    docker exec "${name}" python -c "
from calibreweb.cps.db import CalibreDB
valid, changed = CalibreDB.check_valid_db(
    '/usr/share/calibre-web/empty-library', '/config/app.db', 'not-the-library-uuid')
print('valid' if valid else 'invalid')
" 2>/dev/null || true
)
[[ ${library} == 'valid' ]] \
    && ok "the shipped empty library is accepted by Calibre-Web" \
    || bad "the shipped empty library is accepted by Calibre-Web (got: ${library:-nothing})"

# --------------------------------------------------------------------------
# process
# --------------------------------------------------------------------------
comm=$(docker exec "${name}" cat /proc/1/comm)
[[ ${comm} == 'tini' ]] \
    && ok "pid 1 is tini" \
    || bad "pid 1 is tini (got: ${comm})"

owners=$(docker exec "${name}" sh -c '
    for p in /proc/[0-9]*; do
        [ -r "${p}/status" ] || continue
        grep -Eq "^Name:[[:space:]]*(cps|python[0-9.]*)$" "${p}/status" || continue
        awk "/^Uid:/{print \$2}" "${p}/status"
    done' | sort -u)
[[ ${owners} == "${uid}" ]] \
    && ok "Calibre-Web runs as uid ${uid}" \
    || bad "Calibre-Web runs as uid ${uid} (got: ${owners:-nothing})"

# --------------------------------------------------------------------------
# filesystem
# --------------------------------------------------------------------------
ro=$(docker inspect -f '{{.HostConfig.ReadonlyRootfs}}' "${name}")
[[ ${ro} == 'true' ]] \
    && ok "root filesystem is read-only" \
    || bad "root filesystem is read-only (got: ${ro})"

if docker exec "${name}" touch /calibre-web-smoke-probe >/dev/null 2>&1; then
    bad "writing outside /config and /tmp is refused"
else
    ok "writing outside /config and /tmp is refused"
fi

for file in app.db gdrive.db calibre-web.log; do
    [[ -f ${cfg}/${file} ]] \
        && ok "/config/${file} was created" \
        || bad "/config/${file} was created"
done
cache=$(docker exec "${name}" python -c \
    'from calibreweb.cps.constants import CACHE_DIRECTORY; print(CACHE_DIRECTORY)' \
    2>/dev/null || true)
[[ ${cache} == '/config/cache' ]] \
    && ok "the app's cache directory is /config/cache" \
    || bad "the app's cache directory is /config/cache (got: ${cache:-nothing})"

# --------------------------------------------------------------------------
# still alive
# --------------------------------------------------------------------------
sleep 2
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
