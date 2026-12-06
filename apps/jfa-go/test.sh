#!/usr/bin/env bash
# Smoke test a built jfa-go image.
#
#   apps/jfa-go/test.sh <image>
#
# Runs the image the way a deployment does: a read-only root filesystem, an
# arbitrary non-root uid (not the image's default user), tmpfs /tmp and an empty
# /config. Then checks that the first-run setup page answers, that the app kept
# its one write under /config, that its embedded frontend is served, and that
# PID 1 and the app run as the given user. Prints PASS at the end.
#
# The image has no shell (distroless), so the app is observed from outside: the
# published port is probed with the host's curl, and the process through
# `docker top`, which reads the daemon's own process table.

set -euo pipefail

app_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo_root=$(cd -- "${app_dir}/../.." && pwd)
version=$("${repo_root}/hack/app-version.sh" "$(basename -- "${app_dir}")")

image="${1:-}"
if [[ -z ${image} ]]; then
    printf 'usage: %s <image>\n' "${0##*/}" >&2
    exit 2
fi

port=8056
uid=12345
name="jfa-go-smoke-$$"
cfg=$(mktemp -d)
chmod 0777 "${cfg}"

cleanup() {
    docker rm -f "${name}" >/dev/null 2>&1 || true
    rm -rf "${cfg}" 2>/dev/null || true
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
[[ ${entrypoint} == '["/opt/jfa-go/jfa-go"]' ]] \
    && ok "entrypoint is /opt/jfa-go/jfa-go" \
    || bad "entrypoint is /opt/jfa-go/jfa-go (got: ${entrypoint})"

cmd=$(docker image inspect -f '{{json .Config.Cmd}}' "${image}")
[[ ${cmd} == '["-data","/config"]' ]] \
    && ok "default args are -data /config" \
    || bad "default args are -data /config (got: ${cmd})"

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
    -p "127.0.0.1::${port}" \
    "${image}" >/dev/null

hostport=$(docker inspect -f "{{(index (index .NetworkSettings.Ports \"${port}/tcp\") 0).HostPort}}" "${name}")
if [[ -z ${hostport} ]]; then
    bad "the container published ${port}/tcp"
    docker logs "${name}" >&2 || true
    exit 1
fi
base="http://127.0.0.1:${hostport}"

# A fresh /config is the first-run setup wizard: nothing is configured, so `/`
# is the setup page and the server listens on 0.0.0.0:8056 (main.go:596-611 at
# v0.6.0; the configured branch reads [ui] port instead).
ready=0
for _ in $(seq 1 60); do
    if curl -fsS -o /dev/null --max-time 5 "${base}/" 2>/dev/null; then
        ready=1
        break
    fi
    if [[ $(docker inspect -f '{{.State.Running}}' "${name}") != 'true' ]]; then
        break
    fi
    sleep 1
done
if ((ready == 1)); then
    ok "the setup page answers 200 on ${base}/"
else
    bad "the setup page answers 200 on ${base}/"
    printf '\n--- container logs ---\n' >&2
    docker logs "${name}" >&2 || true
    printf '\n1 check(s) failed\n' >&2
    exit 1
fi

page=$(curl -fsS --max-time 5 "${base}/")
if grep -qi 'jfa-go' <<<"${page}"; then
    ok "the page served is jfa-go's own"
else
    bad "the page served is jfa-go's own"
fi

# The frontend is embedded in the binary (the Makefile's internal build), so an
# asset the page names is the proof that the image carries all of it.
css=$(grep -oE '/css/[^"]+bundle\.css' <<<"${page}" | head -n 1)
if [[ -n ${css} ]] && curl -fsS -o /dev/null --max-time 5 "${base}${css}"; then
    ok "the embedded stylesheet ${css} is served"
else
    bad "the embedded stylesheet ${css:-none named by the page} is served"
fi

reported=$(docker logs "${name}" 2>&1 | grep -m 1 'jfa-go version:' || true)
if grep -qF "jfa-go version: ${version}" <<<"${reported}"; then
    ok "the app reports version ${version}"
else
    bad "the app reports version ${version} (got: ${reported:-nothing})"
fi

# --------------------------------------------------------------------------
# process
# --------------------------------------------------------------------------
top=$(docker top "${name}" -eo pid,comm,uid | awk 'NR > 1 { print $1, $2, $3 }')
lines=$(grep -c . <<<"${top}" || true)
[[ ${lines} -eq 1 ]] \
    && ok "the container's only process is jfa-go" \
    || bad "the container's only process is jfa-go (got ${lines}: ${top//$'\n'/, })"

read -r _ comm owner <<<"${top}"
[[ ${comm} == 'jfa-go' ]] \
    && ok "the process is jfa-go itself, PID 1" \
    || bad "the process is jfa-go itself, PID 1 (got: ${comm:-nothing})"
[[ ${owner} == "${uid}" ]] \
    && ok "jfa-go runs as uid ${uid}" \
    || bad "jfa-go runs as uid ${uid} (got: ${owner:-nothing})"

# --------------------------------------------------------------------------
# filesystem
# --------------------------------------------------------------------------
ro=$(docker inspect -f '{{.HostConfig.ReadonlyRootfs}}' "${name}")
[[ ${ro} == 'true' ]] \
    && ok "root filesystem is read-only" \
    || bad "root filesystem is read-only (got: ${ro})"

diff=$(docker diff "${name}" | grep -v '^C /etc$\|^C /etc/hosts$\|^C /etc/hostname$\|^C /etc/resolv.conf$' || true)
[[ -z ${diff} ]] \
    && ok "nothing was written to the container's own filesystem" \
    || bad "nothing was written to the container's own filesystem (got: ${diff//$'\n'/, })"

# config.ini is the one file a first start creates, in the data path alone.
# Each start after it also makes the badger store under db/ (main.go:316-318 at
# v0.6.0), and the app never writes outside the data path and /tmp.
entries=$(cd "${cfg}" && find . -mindepth 1 -maxdepth 1 -printf '%P\n' | sort)
[[ ${entries} == 'config.ini' ]] \
    && ok "/config holds only config.ini after a first start" \
    || bad "/config holds only config.ini after a first start (got: ${entries//$'\n'/, })"

if grep -qE '^first_run[[:space:]]*=[[:space:]]*true$' "${cfg}/config.ini" 2>/dev/null; then
    ok "config.ini was written with first_run = true"
else
    bad "config.ini was written with first_run = true"
fi

if grep -qE '^port[[:space:]]*=[[:space:]]*8056$' "${cfg}/config.ini" 2>/dev/null; then
    ok "config.ini names the default port ${port}"
else
    bad "config.ini names the default port ${port}"
fi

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
