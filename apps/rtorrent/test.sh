#!/usr/bin/env bash
# Smoke test a built rTorrent + ruTorrent image.
#
#   apps/rtorrent/test.sh <image>
#
# Runs the image the way the chart does. Two containers from the same image
# (rTorrent as the default command, PHP-FPM as a command override) share an
# arbitrary non-root uid, an empty /config, an empty /data and two socket
# directories; nginxinc/nginx-unprivileged serves a copy of ruTorrent's tree
# (as the chart's init step makes one) from a third container. Then checks that rTorrent answers XML-RPC over the
# web tier's /RPC2 route with the pinned version, that ruTorrent answers under
# a path prefix, that PHP reaches rTorrent over the same socket the UI uses,
# that every process runs as the given uid, and that only /config was written.
# Prints PASS at the end.

set -euo pipefail

app_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
rtorrent_version=$(sed -n 's/^ARG RTORRENT_VERSION=//p' "${app_dir}/Dockerfile" | head -n 1)

# The web tier is the chart's container; this is the smoke test's fixture only.
nginx_image=docker.io/nginxinc/nginx-unprivileged:1.31.7-alpine3.24@sha256:b5047b9b76845eac124358373c6852377c52e4b05834a47647e955dd91cb8f1e

image="${1:-}"
if [[ -z ${image} ]]; then
    printf 'usage: %s <image>\n' "${0##*/}" >&2
    exit 2
fi
if [[ -z ${rtorrent_version} ]]; then
    printf 'no ARG RTORRENT_VERSION= in %s/Dockerfile\n' "${app_dir}" >&2
    exit 2
fi

# The two images share this test; the tag names the variant (the CI tag is
# <version>-<variant>-<arch>). A hand-built tag without one skips the check.
variant=
case ${image} in
    *-full-* | *:*-full | *:full) variant=full ;;
    *-slim-* | *:*-slim | *:slim) variant=slim ;;
esac

uid=12345
gid=12345
work=$(mktemp -d)
net="rtorrent-smoke-$$"
rt="rtorrent-smoke-rt-$$"
php="rtorrent-smoke-php-$$"
web="rtorrent-smoke-web-$$"

mkdir -p "${work}/config" "${work}/data/downloads/rtorrent" \
    "${work}/data/downloads/create-src" \
    "${work}/run-rtorrent" "${work}/run-php" "${work}/tree"
# A small, known input for the create plugin: a 64 KiB file, hashed with 32 KiB
# pieces, so the result has two pieces and a piece length of 32768 (mkbrr's
# smallest exponent is 15).
dd if=/dev/zero of="${work}/data/downloads/create-src/test.bin" bs=1024 count=64 status=none
chmod 0777 "${work}/config" "${work}/data" "${work}/data/downloads" \
    "${work}/data/downloads/rtorrent" "${work}/data/downloads/create-src" \
    "${work}/run-rtorrent" "${work}/run-php" "${work}/tree"

cleanup() {
    docker rm -f "${rt}" "${php}" "${web}" >/dev/null 2>&1 || true
    docker network rm "${net}" >/dev/null 2>&1 || true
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
[[ ${entrypoint} == '["/sbin/tini","--","/usr/local/bin/rtorrent"]' ]] \
    && ok "entrypoint is tini -> rtorrent" \
    || bad "entrypoint is tini -> rtorrent (got: ${entrypoint})"

exposed=$(docker image inspect -f '{{json .Config.ExposedPorts}}' "${image}")
[[ ${exposed} == '{"51413/tcp":{},"51413/udp":{}}' ]] \
    && ok "exposes 51413/tcp and 51413/udp" \
    || bad "exposes 51413/tcp and 51413/udp (got: ${exposed})"

printf 'image: %s\n\n' "${image}"

# Take the tree out of the image the way the chart's init step does, and serve
# that copy at /rutorrent; nothing may depend on the image's /app path.
tree_id=$(docker create "${image}")
docker cp "${tree_id}:/app/rutorrent/." "${work}/tree" >/dev/null
docker rm "${tree_id}" >/dev/null

# A user's plugins.ini replaces the image's (parse_ini_file) and is read first
# through the tree's conf/users link. This one is the image's file with
# diskspace turned off, which is how a user edits it.
mkdir -p "${work}/config/rutorrent/users/tester"
chmod 0777 "${work}/config/rutorrent" "${work}/config/rutorrent/users"
{ cat "${work}/tree/conf/plugins.ini"; printf '\n[diskspace]\nenabled = no\n'; } \
    > "${work}/config/rutorrent/users/tester/plugins.ini"

# The XML-RPC names ruTorrent 5.x sends to an rTorrent 0.16 daemon: the
# settings dialog's getter batch, a d.multicall listing and a ratio-group set.
# A rename the pinned pair does not know answers with a fault and fails here.
cat > "${work}/rpc-check.php" <<'PHP'
<?php
// Runs inside the PHP-FPM container, against the daemon over the same socket
// the WebUI uses. ruTorrent's own classes supply the alias tables.
chdir('/rutorrent');
require '/rutorrent/php/settings.php';

$settings = rTorrentSettings::get(true);
$problems = [];

// js/rtorrent.js theRequestManager.stg.commands, in order. The three hash_*
// names are UI-only since rTorrent 0.9: the browser sends "cat" for them.
$names = [
    'check_hash', 'bind', 'dht_port', 'directory', 'download_rate',
    'hash_interval', 'hash_max_tries', 'hash_read_ahead', 'http_cacert', 'http_capath',
    'http_proxy', 'ip', 'max_downloads_div', 'max_downloads_global', 'max_file_size',
    'max_memory_usage', 'max_open_files', 'max_open_http', 'max_peers', 'max_peers_seed',
    'max_uploads', 'max_uploads_global', 'min_peers_seed', 'min_peers', 'peer_exchange',
    'port_open', 'upload_rate', 'port_random', 'port_range', 'preload_min_size',
    'preload_required_rate', 'preload_type', 'proxy_address', 'receive_buffer_size', 'safe_sync',
    'scgi_dont_route', 'send_buffer_size', 'session', 'session_lock', 'session_on_completion',
    'split_file_size', 'split_suffix', 'timeout_safe_sync', 'timeout_sync', 'tracker_numwant',
    'use_udp_trackers', 'max_uploads_div', 'max_open_sockets',
];
$hashOnly = ['hash_interval', 'hash_max_tries', 'hash_read_ahead'];
$commands = [new rXMLRPCCommand('dht_statistics')];
foreach ($names as $name) {
    $commands[] = in_array($name, $hashOnly, true)
        ? new rXMLRPCCommand('cat')
        : new rXMLRPCCommand('get_' . $name);
}
$request = new rXMLRPCRequest($commands);
$request->run();
if ($request->fault) {
    $problems[] = 'settings batch: ' . $request->faultString;
}

// The list view's call and the field commands it asks for.
$fields = [
    getCmd('d.get_hash='), getCmd('d.get_name='), getCmd('d.get_state='),
    getCmd('d.get_down_rate='), getCmd('d.get_up_rate='),
];
$request = new rXMLRPCRequest(new rXMLRPCCommand('d.multicall', array_merge(['main'], $fields)));
$request->run();
if ($request->fault) {
    $problems[] = 'd.multicall: ' . $request->faultString;
}

$request = new rXMLRPCRequest(new rXMLRPCCommand('system.listMethods'));
$listed = $request->run() ? $request->val : [];
foreach (['d.hash', 'd.name', 'd.state', 'd.down.rate', 'd.up.rate'] as $method) {
    if (!in_array($method, $listed, true)) {
        $problems[] = 'system.listMethods lacks ' . $method;
    }
}

// A ratio group's limits. 0.16 takes (target, value) on group.*.set; the
// built-in seeding group exists before any plugin creates one.
$request = new rXMLRPCRequest([
    $settings->getRatioGroupCommand('seeding', 'ratio.min.set', 1.5),
    $settings->getRatioGroupCommand('seeding', 'ratio.max.set', 3.0),
    $settings->getRatioGroupCommand('seeding', 'ratio.upload.set', 1024),
]);
$request->run();
if ($request->fault) {
    $problems[] = 'ratio group: ' . $request->faultString;
}

if ($problems) {
    fwrite(STDERR, implode("\n", $problems) . "\n");
    exit(1);
}
echo "ok\n";
PHP

# --------------------------------------------------------------------------
# the web tier's fixture configuration (the chart owns the real one)
# --------------------------------------------------------------------------
cat > "${work}/nginx.conf" <<'CONF'
worker_processes 1;
error_log /dev/stderr warn;
pid /tmp/nginx.pid;

events {
    worker_connections 256;
}

http {
    include /etc/nginx/mime.types;
    default_type application/octet-stream;
    access_log off;
    client_body_temp_path /tmp/client_body;
    proxy_temp_path /tmp/proxy;
    fastcgi_temp_path /tmp/fastcgi;
    uwsgi_temp_path /tmp/uwsgi;
    scgi_temp_path /tmp/scgi;

    server {
        listen 8080;
        server_name _;
        root /;
        index index.html;

        # ruTorrent's own tree is served under a prefix; its relative URLs
        # resolve under it.
        location /rutorrent/ {
            try_files $uri $uri/ =404;
        }

        # What ruTorrent's README says a web server must hide: the profile,
        # the configuration and the tests.
        location ~ ^/rutorrent/(conf|share|tests)/ {
            deny all;
        }

        location ~ ^/rutorrent/.*\.php$ {
            include /etc/nginx/fastcgi_params;
            fastcgi_param SCRIPT_FILENAME $document_root$fastcgi_script_name;
            # The chart forwards the box login's user here.
            fastcgi_param REMOTE_USER tester;
            fastcgi_pass unix:/run/php/fpm.sock;
        }

        # The Arrs' XML-RPC door. It is SCGI, never HTTP, to rTorrent.
        location = /RPC2 {
            include /etc/nginx/scgi_params;
            scgi_pass unix:/run/rtorrent/rpc.sock;
        }
    }
}
CONF
chmod 0644 "${work}/nginx.conf"

docker network create "${net}" >/dev/null

# --------------------------------------------------------------------------
# the three containers
# --------------------------------------------------------------------------
run_common=(
    --network "${net}"
    --read-only
    --user "${uid}:${gid}"
    --tmpfs "/tmp:rw,size=64m,mode=1777"
    -v "${work}/config:/config"
    -v "${work}/data:/data"
    -v "${work}/run-rtorrent:/run/rtorrent"
    -v "${work}/run-php:/run/php"
    -v "${work}/tree:/rutorrent:ro"
)

docker run -d --name "${rt}" -e MIMALLOC_VERBOSE=1 "${run_common[@]}" "${image}" >/dev/null

docker run -d --name "${php}" "${run_common[@]}" \
    -v "${work}/rpc-check.php:/check/rpc-check.php:ro" \
    --entrypoint /sbin/tini \
    "${image}" -- /usr/local/bin/php-fpm --nodaemonize >/dev/null

docker run -d --name "${web}" \
    --network "${net}" \
    --read-only \
    --user "101:${gid}" \
    --tmpfs "/tmp:rw,size=16m,mode=1777" \
    -v "${work}/nginx.conf:/etc/nginx/nginx.conf:ro" \
    -v "${work}/tree:/rutorrent:ro" \
    -v "${work}/run-rtorrent:/run/rtorrent:ro" \
    -v "${work}/run-php:/run/php:ro" \
    --entrypoint nginx \
    "${nginx_image}" -g 'daemon off;' >/dev/null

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

http_get() { # http_get <path>; prints the body, fails unless 200
    docker exec "${rt}" curl -fsS "http://${web}:8080$1"
}

if wait_for "rTorrent's SCGI socket" test -S "${work}/run-rtorrent/rpc.sock"; then
    ok "rTorrent created /run/rtorrent/rpc.sock"
else
    bad "rTorrent created /run/rtorrent/rpc.sock"
fi

# mimalloc is linked into the daemon: compiled in, and the live allocator at
# process start (MIMALLOC_VERBOSE is set for this container only).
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

if wait_for "PHP-FPM's socket" test -S "${work}/run-php/fpm.sock"; then
    ok "PHP-FPM created /run/php/fpm.sock"
else
    bad "PHP-FPM created /run/php/fpm.sock"
fi

if wait_for "the web tier" http_get /rutorrent/; then
    ok "the ruTorrent tree answers under /rutorrent/"
else
    bad "the ruTorrent tree answers under /rutorrent/"
    printf '\n--- container logs ---\n' >&2
    docker logs "${rt}" >&2 || true
    docker logs "${php}" >&2 || true
    docker logs "${web}" >&2 || true
fi

# --------------------------------------------------------------------------
# rTorrent over the web tier's XML-RPC door
# --------------------------------------------------------------------------
rpc='<?xml version="1.0"?><methodCall><methodName>system.client_version</methodName><params></params></methodCall>'
answer=$(docker exec "${rt}" curl -fsS -X POST -H 'Content-Type: text/xml' \
    --data-binary "${rpc}" "http://${web}:8080/RPC2" 2>/dev/null || true)
if grep -q '<methodResponse>' <<<"${answer}" && grep -q "<string>${rtorrent_version}</string>" <<<"${answer}"; then
    ok "/RPC2 answers system.client_version with ${rtorrent_version}"
else
    bad "/RPC2 answers system.client_version with ${rtorrent_version} (got: ${answer:-nothing})"
fi

# The UI's own transport, from the PHP-FPM container, over the same socket.
php_probe=$(docker exec "${php}" php -r '
require "/rutorrent/php/scgitransport.php";
require "/rutorrent/conf/config.php";
$payload = "<?xml version=\"1.0\"?><methodCall><methodName>system.client_version</methodName><params></params></methodCall>";
$answer = rSCGITransport::sendConfigured($payload, true, [], $failure);
if ($answer === null) {
    fwrite(STDERR, "scgi failure: " . $failure . "\n");
    exit(1);
}
echo $answer;
' 2>/dev/null || true)
if grep -q "<string>${rtorrent_version}</string>" <<<"${php_probe}"; then
    ok "PHP-FPM answers system.client_version over the SCGI socket"
else
    bad "PHP-FPM answers system.client_version over the SCGI socket (got: ${php_probe:-nothing})"
fi

# What the 0.16 renames break: the settings dialog's batch, a d.multicall
# listing, the field commands, and a ratio-group set.
rpc_check=$(docker exec "${php}" php /check/rpc-check.php 2>&1 || true)
if [[ ${rpc_check} == 'ok' ]]; then
    ok "the settings batch, d.multicall and a ratio group answer without a fault"
else
    bad "the settings batch, d.multicall and a ratio group answer without a fault"
    printf '%s\n' "${rpc_check}" >&2
fi

# A rename also shows in a log: rTorrent logs the faultString and ruTorrent
# logs a refused command. Any such line fails the test.
for name in "${rt}" "${php}"; do
    renamed=$(docker logs "${name}" 2>&1 | grep -Ei "method '[^']+' not defined" || true)
    if [[ -z ${renamed} ]]; then
        ok "${name}'s log has no \"Method ... not defined\""
    else
        bad "${name}'s log has no \"Method ... not defined\""
        printf '%s\n' "${renamed}" >&2
    fi
done

# --------------------------------------------------------------------------
# ruTorrent
# --------------------------------------------------------------------------
page=$(http_get /rutorrent/ 2>/dev/null || true)
if grep -q 'js/rtorrent.js' <<<"${page}"; then
    ok "the index page is ruTorrent's"
else
    bad "the index page is ruTorrent's (got: $(head -c 120 <<<"${page}"))"
fi

settings=$(http_get /rutorrent/php/getsettings.php 2>/dev/null || true)
if grep -q '^{' <<<"${settings}"; then
    ok "php/getsettings.php answers JSON"
else
    bad "php/getsettings.php answers JSON (got: $(head -c 120 <<<"${settings}"))"
fi

plugins=$(http_get /rutorrent/php/getplugins.php 2>/dev/null || true)
if grep -q 'plugin.load' <<<"${plugins}" \
    && ! grep -Eqi "(php (binary )?not found|can't run|not found in PATH)" <<<"${plugins}"; then
    ok "php/getplugins.php loads the plugins with no missing-program error"
else
    bad "php/getplugins.php loads the plugins with no missing-program error"
    printf '%s\n' "${plugins}" | grep -Eoi '.{0,80}(not found|cannot run|can.t run).{0,80}' >&2 || true
fi

if grep -Eq 'badTempPath|worldWritableTempPath' <<<"${plugins}"; then
    bad "ruTorrent's temp directory passed its own check"
else
    ok "ruTorrent's temp directory passed its own check"
fi

# REMOTE_USER makes the tree's conf/users link read the user's plugins.ini.
if ! grep -q "new rPlugin('diskspace'" <<<"${plugins}"; then
    ok "the user's plugins.ini turns a default-on plugin off"
else
    bad "the user's plugins.ini turns a default-on plugin off"
fi

block=$(grep -oE "new rPlugin\('theme'[^;]*;[^;]*" <<<"${plugins}" | head -n 1 || true)
if [[ -n ${block} && ${block} != *'plugin.disable()'* ]]; then
    ok "a default-on plugin stays on for the user"
else
    bad "a default-on plugin stays on for the user (got: ${block:-nothing})"
fi

missing=$(docker exec "${rt}" sh -c '
    for p in mktorrent; do
        command -v "${p}" >/dev/null 2>&1 || printf "%s " "${p}"
    done' 2>/dev/null || true)
[[ -z ${missing} ]] \
    && ok "mktorrent is installed" \
    || bad "mktorrent is installed (missing: ${missing})"

# UnRAR runs, and the unpack plugin finds it where its conf.local.php says.
unrar_out=$(docker exec "${rt}" unrar 2>&1 || true)
if grep -q 'UNRAR' <<<"${unrar_out}"; then
    ok "unrar runs"
else
    bad "unrar runs (got: $(head -c 120 <<<"${unrar_out}"))"
fi
unrar_path=$(docker exec "${php}" php -r '
chdir("/rutorrent");
require "php/util.php";
require "php/which.php";
eval(FileUtil::getPluginConf("unpack"));
echo findEXE("unrar");
' 2>/dev/null || true)
[[ ${unrar_path} == '/usr/bin/unrar' ]] \
    && ok "the unpack plugin finds unrar" \
    || bad "the unpack plugin finds unrar (got: ${unrar_path:-nothing})"

for prog in ffmpeg sox; do
    have=$(docker exec "${rt}" sh -c "command -v ${prog}" 2>/dev/null || true)
    case ${variant} in
        full) [[ -n ${have} ]] \
            && ok "${prog} is in the full variant" \
            || bad "${prog} is in the full variant" ;;
        slim) [[ -z ${have} ]] \
            && ok "${prog} is not in the slim variant" \
            || bad "${prog} is not in the slim variant (found ${have})" ;;
        *) : ;;
    esac
done

# The UI's RPC door: PHP's httprpc plugin, not /RPC2.
httprpc=$(docker exec "${rt}" curl -fsS -X POST -H 'Content-Type: text/xml' \
    --data-binary '<?xml version="1.0"?><methodCall><methodName>system.client_version</methodName><params></params></methodCall>' \
    "http://${web}:8080/rutorrent/plugins/httprpc/action.php" 2>/dev/null || true)
if grep -q "${rtorrent_version}" <<<"${httprpc}"; then
    ok "the httprpc endpoint answers system.client_version"
else
    bad "the httprpc endpoint answers system.client_version (got: $(head -c 120 <<<"${httprpc}"))"
fi

# The GeoIP plugin's bundled reader reads the DB-IP file the image ships.
geo=$(docker exec "${php}" php -r '
require "phar:///rutorrent/plugins/geoip/geoip2.phar/vendor/autoload.php";
$reader = new GeoIp2\Database\Reader("/rutorrent/plugins/geoip/data/dbip-country-lite.mmdb");
echo $reader->country("8.8.8.8")->country->isoCode;
' 2>/dev/null || true)
[[ ${geo} == 'US' ]] \
    && ok "the bundled GeoIP2 reader reads the DB-IP country database" \
    || bad "the bundled GeoIP2 reader reads the DB-IP country database (got: ${geo:-nothing})"

# The plugin itself, patched to fall back from city() to country().
geo_action=$(docker exec "${rt}" curl -sS -X POST -d 'ip=8.8.8.8' \
    "http://${web}:8080/rutorrent/plugins/geoip/lookup.php" 2>/dev/null || true)
if grep -q '"country":"us"' <<<"${geo_action}"; then
    ok "the geoip plugin answers a country for a peer"
else
    bad "the geoip plugin answers a country for a peer (got: $(head -c 160 <<<"${geo_action}"))"
fi

# The create plugin, end to end: its action makes a task, rtorrent runs the
# mkbrr wrapper, and the result is a torrent parsed with ruTorrent's own reader.
create_resp=$(docker exec "${rt}" curl -sS -X POST \
    --data-urlencode 'cmd=create' \
    --data-urlencode 'path_edit=/data/downloads/create-src' \
    --data-urlencode 'piece_size=32' \
    --data-urlencode 'trackers=https://example.com/announce' \
    --data-urlencode 'comment=' \
    --data-urlencode 'source=' \
    --data-urlencode 'start_seeding=0' \
    --data-urlencode 'private=0' \
    --data-urlencode 'hybrid=0' \
    "http://${web}:8080/rutorrent/plugins/create/action.php" 2>/dev/null || true)
result=
for _ in $(seq 1 30); do
    result=$(docker exec "${php}" sh -c \
        'ls /config/rutorrent/share/users/*/settings/tasks/*/result.torrent /config/rutorrent/share/settings/tasks/*/result.torrent 2>/dev/null | head -n 1' \
        2>/dev/null || true)
    [[ -n ${result} ]] && break
    sleep 1
done
parsed=
if [[ -n ${result} ]]; then
    parsed=$(docker exec "${php}" php -r '
require "/rutorrent/php/Torrent.php";
$torrent = new Torrent($argv[1]);
echo $torrent->errors() ? "error" : $torrent->piece_length() . "|" . $torrent->name();
' "${result}" 2>/dev/null || true)
fi
if [[ ${parsed} == '32768|create-src' ]]; then
    ok "the create plugin makes a torrent with mkbrr (32 KiB pieces)"
else
    bad "the create plugin makes a torrent with mkbrr (32 KiB pieces) (got: ${parsed:-nothing} from $(head -c 160 <<<"${create_resp}"))"
fi

missing=$(docker exec "${rt}" sh -c '
    for t in Dracula ModernUI ModernUI-Light Material3 club-QuickBox; do
        test -d "/rutorrent/plugins/theme/themes/${t}" || printf "%s " "${t}"
    done' 2>/dev/null || true)
[[ -z ${missing} ]] \
    && ok "the extra themes are installed" \
    || bad "the extra themes are installed (missing: ${missing})"

denied=$(docker exec "${rt}" curl -sS -o /dev/null -w '%{http_code}' \
    "http://${web}:8080/rutorrent/conf/config.php" 2>/dev/null || true)
[[ ${denied} == '403' ]] \
    && ok "/rutorrent/conf/ is not served" \
    || bad "/rutorrent/conf/ is not served (got: ${denied:-nothing})"

# ruTorrent creates its profile, temp directory and settings under /config.
if [[ -d ${work}/config/rutorrent/share ]]; then
    ok "ruTorrent's profile is under /config"
else
    bad "ruTorrent's profile is under /config (missing ${work}/config/rutorrent/share)"
fi
temp=$(docker exec "${php}" php -r '
chdir("/rutorrent");
require "php/util.php";
echo FileUtil::getTempDirectory();
' 2>/dev/null || true)
[[ ${temp} == '/config/rutorrent/tmp/' ]] \
    && ok "ruTorrent's temp directory is /config/rutorrent/tmp" \
    || bad "ruTorrent's temp directory is /config/rutorrent/tmp (got: ${temp:-nothing})"

if [[ -z $(ls -A "${work}/data/downloads/rtorrent") ]]; then
    ok "ruTorrent wrote nothing under /data"
else
    bad "ruTorrent wrote nothing under /data"
fi

# --------------------------------------------------------------------------
# process
# --------------------------------------------------------------------------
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

owners=$(docker exec "${php}" sh -c '
    for p in /proc/[0-9]*; do
        [ -r "${p}/status" ] || continue
        grep -Eq "^Name:[[:space:]]*(php-fpm)$" "${p}/status" || continue
        awk "/^Uid:/{print \$2}" "${p}/status"
    done' | sort -u)
[[ ${owners} == "${uid}" ]] \
    && ok "PHP-FPM runs as uid ${uid}" \
    || bad "PHP-FPM runs as uid ${uid} (got: ${owners:-nothing})"

# --------------------------------------------------------------------------
# filesystem
# --------------------------------------------------------------------------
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

fpm_mode=$(docker exec "${php}" stat -c '%a' /run/php/fpm.sock 2>/dev/null || true)
[[ ${fpm_mode} == '660' ]] \
    && ok "the FPM socket is mode 0660" \
    || bad "the FPM socket is mode 0660 (got: ${fpm_mode:-nothing})"

# --------------------------------------------------------------------------
# still alive
# --------------------------------------------------------------------------
sleep 2
for name in "${rt}" "${php}" "${web}"; do
    if [[ $(docker inspect -f '{{.State.Running}}' "${name}") == 'true' ]]; then
        ok "${name} is still running"
    else
        bad "${name} is still running"
        docker logs "${name}" >&2 || true
    fi
done

printf '\n'
if ((failures > 0)); then
    printf '%d check(s) failed\n' "${failures}" >&2
    printf '\n--- container logs ---\n' >&2
    for name in "${rt}" "${php}" "${web}"; do
        printf '\n[%s]\n' "${name}" >&2
        docker logs "${name}" >&2 || true
    done
    exit 1
fi
printf 'PASS\n'
