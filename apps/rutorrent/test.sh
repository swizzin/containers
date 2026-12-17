#!/usr/bin/env bash
# Smoke test a built rutorrent image.
#
#   apps/rutorrent/test.sh <image>
#
# Runs the real pod shape: an init container copies the image's tree into a
# shared volume and lays user extras on top, an rtorrent image serves the
# daemon, the rutorrent image runs PHP-FPM, and nginx serves the copy at
# /rutorrent/. Then checks rTorrent over the web tier's /RPC2 route and over
# ruTorrent's own SCGI transport, the settings batch, the task runner (which
# must run in PHP-FPM's container), the plugins, and the image's process and
# filesystem rules. Prints PASS at the end.
#
# RTORRENT_IMAGE overrides the pinned image the pod's daemon runs (the generic
# workflow builds apps/rtorrent and passes its tag before the release exists).

set -euo pipefail

app_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
rutorrent_version=$(sed -n 's/^version: "\(.*\)"/\1/p' "${app_dir}/metadata.yaml" | head -n 1)
rtorrent_version=$(sed -n 's/^version: "\(.*\)"/\1/p' "${app_dir}/../rtorrent/metadata.yaml" | head -n 1)
# The daemon image, pinned by tag and digest; Renovate's own manager moves it.
rtorrent_image=${RTORRENT_IMAGE:-ghcr.io/swizzin/rtorrent:0.16.29}

# The web tier is the chart's container; this is the smoke test's fixture only.
nginx_image=docker.io/nginxinc/nginx-unprivileged:1.31.7-alpine3.24@sha256:b5047b9b76845eac124358373c6852377c52e4b05834a47647e955dd91cb8f1e

image="${1:-}"
if [[ -z ${image} ]]; then
    printf 'usage: %s <image>\n' "${0##*/}" >&2
    exit 2
fi
if [[ -z ${rutorrent_version} ]]; then
    printf 'no version: line in %s/metadata.yaml\n' "${app_dir}" >&2
    exit 2
fi

# The tag names the variant (the CI tag is <version>-<variant>-<arch>); a
# hand-built tag without one skips the variant checks.
variant=
case ${image} in
    *-full-* | *:*-full | *:full) variant=full ;;
    *-slim-* | *:*-slim | *:slim) variant=slim ;;
esac

uid=12345
gid=12345
work=$(mktemp -d)
net="rutorrent-smoke-$$"
rt="rutorrent-smoke-rt-$$"
php="rutorrent-smoke-php-$$"
web="rutorrent-smoke-web-$$"

mkdir -p "${work}/config" "${work}/data/downloads/rtorrent" \
    "${work}/data/downloads/create-src" \
    "${work}/run-rtorrent" "${work}/run-php" "${work}/srv" "${work}/check"
# A 64 KiB input hashed with 32 KiB pieces: two pieces, a 32768 piece length.
dd if=/dev/zero of="${work}/data/downloads/create-src/test.bin" bs=1024 count=64 status=none
# A user plugin and a user theme, which the tree script must lay on top.
mkdir -p "${work}/config/rutorrent/plugins-extra/smoketest" \
    "${work}/config/rutorrent/themes-extra/SmokeTheme"
printf 'plugin.name: smoketest\nplugin.version: 0.1\n' \
    > "${work}/config/rutorrent/plugins-extra/smoketest/plugin.info"
printf '/* smoke */\n' > "${work}/config/rutorrent/themes-extra/SmokeTheme/theme.css"
chmod 0777 "${work}/config" "${work}/config/rutorrent" \
    "${work}/config/rutorrent/plugins-extra" "${work}/config/rutorrent/themes-extra" \
    "${work}/data" "${work}/data/downloads" "${work}/data/downloads/rtorrent" \
    "${work}/data/downloads/create-src" "${work}/run-rtorrent" "${work}/run-php" \
    "${work}/srv" "${work}/check"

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
[[ ${entrypoint} == '["/usr/local/bin/with-umask","/usr/local/bin/php-fpm"]' ]] \
    && ok "entrypoint is with-umask -> php-fpm" \
    || bad "entrypoint is with-umask -> php-fpm (got: ${entrypoint})"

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
got=$(docker run --rm --entrypoint php -e TZ=Europe/Paris "${image}" -r 'echo date_default_timezone_get();' 2>&1)
[[ ${got} == Europe/Paris ]] \
    && ok "PHP takes its time zone from TZ" \
    || bad "PHP takes its time zone from TZ (got: ${got})"
got=$(docker run --rm --entrypoint php "${image}" -r 'echo date_default_timezone_get();' 2>&1)
[[ ${got} == UTC ]] \
    && ok "PHP defaults to UTC" \
    || bad "PHP defaults to UTC (got: ${got})"

printf 'image: %s\nrtorrent image: %s\n\n' "${image}" "${rtorrent_image}"

# --------------------------------------------------------------------------
# the init step: the tree and the user's extras in a shared volume
# --------------------------------------------------------------------------
if docker run --rm --user "${uid}:${gid}" --read-only \
    --tmpfs "/tmp:rw,size=32m,mode=1777" \
    -v "${work}/config:/config" \
    -v "${work}/srv:/srv/rutorrent" \
    --entrypoint /usr/local/bin/rutorrent-tree \
    "${image}" /srv/rutorrent; then
    ok "the tree script populated the shared volume"
else
    bad "the tree script populated the shared volume"
fi

if [[ -f ${work}/srv/conf/config.local.php && -f ${work}/srv/php/settings.php ]]; then
    ok "the shared volume holds ruTorrent's tree"
else
    bad "the shared volume holds ruTorrent's tree"
fi

if [[ -f ${work}/srv/plugins/smoketest/plugin.info ]]; then
    ok "the tree script laid the user's plugin on top"
else
    bad "the tree script laid the user's plugin on top"
fi

if [[ -f ${work}/srv/plugins/theme/themes/SmokeTheme/theme.css ]]; then
    ok "the tree script laid the user's theme on top"
else
    bad "the tree script laid the user's theme on top"
fi

# A user's plugins.ini replaces the image's (parse_ini_file). This one is the
# image's file with diskspace turned off, which is how a user edits it.
mkdir -p "${work}/config/rutorrent/users/tester"
chmod 0777 "${work}/config/rutorrent/users" "${work}/config/rutorrent/users/tester"
{ cat "${work}/srv/conf/plugins.ini"; printf '\n[diskspace]\nenabled = no\n'; } \
    > "${work}/config/rutorrent/users/tester/plugins.ini"

# The XML-RPC names ruTorrent 5.x sends to an rTorrent 0.16 daemon: the
# settings dialog's getter batch, a d.multicall listing and a ratio-group set.
cat > "${work}/check/rpc-check.php" <<'PHP'
<?php
chdir('/srv/rutorrent');
require '/srv/rutorrent/php/settings.php';

$settings = rTorrentSettings::get(true);
$problems = [];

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

# The task runner: start a task that outlives the check, so its process can be
# looked for in each container; then kill it and read its status.
cat > "${work}/check/task-start.php" <<'PHP'
<?php
$_SERVER['REMOTE_USER'] = 'tester';
chdir('/srv/rutorrent');
require '/srv/rutorrent/php/settings.php';
require '/srv/rutorrent/plugins/_task/task.php';
$task = new rTask(['requester' => 'smoke', 'name' => 'smoke']);
$ret = $task->start(['sleep 20'], 0);
printf("%s|%s|%d|%d\n", $ret['no'], rTask::formatPath($ret['no']), $ret['pid'], $ret['status']);
PHP
cat > "${work}/check/task-kill.php" <<'PHP'
<?php
$_SERVER['REMOTE_USER'] = 'tester';
chdir('/srv/rutorrent');
require '/srv/rutorrent/php/settings.php';
require '/srv/rutorrent/plugins/_task/task.php';
echo rTask::kill($argv[1]) ? "ok\n" : "failed\n";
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
        root /srv;
        index index.html;

        location /rutorrent/ {
            try_files $uri $uri/ =404;
        }

        location ~ ^/rutorrent/(conf|share|tests)/ {
            deny all;
        }

        location ~ ^/rutorrent/.*\.php$ {
            include /etc/nginx/fastcgi_params;
            fastcgi_param SCRIPT_FILENAME $document_root$fastcgi_script_name;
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
# the pod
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
    -v "${work}/srv:/srv/rutorrent:ro"
)

docker run -d --name "${rt}" -e MIMALLOC_VERBOSE=1 "${run_common[@]}" \
    "${rtorrent_image}" >/dev/null

docker run -d --name "${php}" "${run_common[@]}" \
    -v "${work}/check:/check:ro" \
    --entrypoint /usr/local/bin/php-fpm \
    "${image}" --nodaemonize >/dev/null

docker run -d --name "${web}" \
    --network "${net}" \
    --read-only \
    --user "101:${gid}" \
    --tmpfs "/tmp:rw,size=16m,mode=1777" \
    -v "${work}/nginx.conf:/etc/nginx/nginx.conf:ro" \
    -v "${work}/srv:/srv/rutorrent:ro" \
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
    docker exec "${php}" curl -fsS "http://${web}:8080$1"
}

if wait_for "rTorrent's SCGI socket" test -S "${work}/run-rtorrent/rpc.sock"; then
    ok "rTorrent created /run/rtorrent/rpc.sock"
else
    bad "rTorrent created /run/rtorrent/rpc.sock"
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
# rTorrent through the pod
# --------------------------------------------------------------------------
rpc='<?xml version="1.0"?><methodCall><methodName>system.client_version</methodName><params></params></methodCall>'
answer=$(docker exec "${php}" curl -fsS -X POST -H 'Content-Type: text/xml' \
    --data-binary "${rpc}" "http://${web}:8080/RPC2" 2>/dev/null || true)
if grep -q '<methodResponse>' <<<"${answer}" \
    && grep -q "<string>${rtorrent_version}</string>" <<<"${answer}"; then
    ok "/RPC2 answers system.client_version"
else
    bad "/RPC2 answers system.client_version (got: ${answer:-nothing})"
fi

php_probe=$(docker exec "${php}" php -r '
require "/srv/rutorrent/php/scgitransport.php";
require "/srv/rutorrent/conf/config.php";
$payload = "<?xml version=\"1.0\"?><methodCall><methodName>system.client_version</methodName><params></params></methodCall>";
$answer = rSCGITransport::sendConfigured($payload, true, [], $failure);
if ($answer === null) {
    fwrite(STDERR, "scgi failure: " . $failure . "\n");
    exit(1);
}
echo $answer;
' 2>/dev/null || true)
if grep -q '<methodResponse>' <<<"${php_probe}"; then
    ok "PHP-FPM answers system.client_version over the SCGI socket"
else
    bad "PHP-FPM answers system.client_version over the SCGI socket (got: ${php_probe:-nothing})"
fi

rpc_check=$(docker exec "${php}" php /check/rpc-check.php 2>&1 || true)
if [[ ${rpc_check} == 'ok' ]]; then
    ok "the settings batch, d.multicall and a ratio group answer without a fault"
else
    bad "the settings batch, d.multicall and a ratio group answer without a fault"
    printf '%s\n' "${rpc_check}" >&2
fi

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
# the task runner runs in PHP-FPM's container
# --------------------------------------------------------------------------
task_out=$(docker exec "${php}" php /check/task-start.php 2>&1 || true)
IFS='|' read -r task_id task_path task_pid task_status <<<"${task_out}"
if [[ -n ${task_id} && ${task_pid} =~ ^[0-9]+$ && ${task_pid} -gt 1 ]]; then
    ok "a task started (pid ${task_pid})"
else
    bad "a task started (got: ${task_out:-nothing})"
fi

if [[ ${task_status} == '-1' ]]; then
    ok "the task is still running"
else
    bad "the task is still running (status: ${task_status:-nothing})"
fi

if [[ -n ${task_pid} ]]; then
    php_proc=$(docker exec "${php}" sh -c "tr '\\000' ' ' < /proc/${task_pid}/cmdline" 2>/dev/null || true)
    rt_proc=$(docker exec "${rt}" sh -c "tr '\\000' ' ' < /proc/${task_pid}/cmdline" 2>/dev/null || true)
    if [[ ${php_proc} == *start.sh* ]]; then
        ok "the task's process runs in the PHP-FPM container"
    else
        bad "the task's process runs in the PHP-FPM container (got: ${php_proc:-nothing})"
    fi
    if [[ ${rt_proc} != *start.sh* ]]; then
        ok "the task's process does not run in the rtorrent container"
    else
        bad "the task's process does not run in the rtorrent container"
    fi
fi

if [[ -n ${task_id} ]]; then
    kill_out=$(docker exec "${php}" php /check/task-kill.php "${task_id}" 2>&1 || true)
    if [[ ${kill_out} == 'ok' && ! -e "${work}/config${task_path#/config}" ]]; then
        ok "killing a web task stops it and removes its directory"
    else
        bad "killing a web task stops it and removes its directory (got: ${kill_out:-nothing})"
    fi
fi

# The rtorrent container runs the tree's event-handler scripts, which live at
# /srv/rutorrent there too. A ratio script is the command rtorrent installs.
rt_php=$(docker exec "${rt}" php /srv/rutorrent/plugins/ratio/update.php tester 2>&1 || true)
if [[ -z ${rt_php} ]]; then
    ok "the rtorrent container runs a ruTorrent event-handler script from /srv"
else
    bad "the rtorrent container runs a ruTorrent event-handler script from /srv (got: ${rt_php})"
fi

autotools=$(docker exec "${rt}" php -r '
chdir("/srv/rutorrent/plugins/autotools");
require "autotools.php";
echo class_exists("rAutoTools") ? "ok" : "missing";
' 2>&1 || true)
if [[ ${autotools} == 'ok' ]]; then
    ok "the rtorrent container loads autotools from /srv"
else
    bad "the rtorrent container loads autotools from /srv (got: ${autotools:-nothing})"
fi

missing=$(docker exec "${rt}" sh -c 'command -v mkbrr' 2>/dev/null || true)
if [[ -z ${missing} ]]; then
    ok "the rtorrent container does not carry the plugin tools"
else
    bad "the rtorrent container does not carry the plugin tools (found ${missing})"
fi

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

missing=$(docker exec "${php}" sh -c '
    for p in mkbrr mktorrent unrar mediainfo 7z unzip curl pgrep; do
        command -v "${p}" >/dev/null 2>&1 || printf "%s " "${p}"
    done' 2>/dev/null || true)
[[ -z ${missing} ]] \
    && ok "the plugin tools are installed" \
    || bad "the plugin tools are installed (missing: ${missing})"

unrar_out=$(docker exec "${php}" unrar 2>&1 || true)
if grep -q 'UNRAR' <<<"${unrar_out}"; then
    ok "unrar runs"
else
    bad "unrar runs (got: $(head -c 120 <<<"${unrar_out}"))"
fi
unrar_path=$(docker exec "${php}" php -r '
chdir("/srv/rutorrent");
require "php/util.php";
require "php/which.php";
eval(FileUtil::getPluginConf("unpack"));
echo findEXE("unrar");
' 2>/dev/null || true)
[[ ${unrar_path} == '/usr/bin/unrar' ]] \
    && ok "the unpack plugin finds unrar" \
    || bad "the unpack plugin finds unrar (got: ${unrar_path:-nothing})"

for prog in ffmpeg sox; do
    have=$(docker exec "${php}" sh -c "command -v ${prog}" 2>/dev/null || true)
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

httprpc=$(docker exec "${php}" curl -fsS -X POST -H 'Content-Type: text/xml' \
    --data-binary '<?xml version="1.0"?><methodCall><methodName>system.client_version</methodName><params></params></methodCall>' \
    "http://${web}:8080/rutorrent/plugins/httprpc/action.php" 2>/dev/null || true)
if grep -q "<string>${rtorrent_version}</string>" <<<"${httprpc}"; then
    ok "the httprpc endpoint answers system.client_version"
else
    bad "the httprpc endpoint answers system.client_version (got: $(head -c 120 <<<"${httprpc}"))"
fi

geo=$(docker exec "${php}" php -r '
require "phar:///srv/rutorrent/plugins/geoip/geoip2.phar/vendor/autoload.php";
$reader = new GeoIp2\Database\Reader("/srv/rutorrent/plugins/geoip/data/dbip-country-lite.mmdb");
echo $reader->country("8.8.8.8")->country->isoCode;
' 2>/dev/null || true)
[[ ${geo} == 'US' ]] \
    && ok "the bundled GeoIP2 reader reads the DB-IP country database" \
    || bad "the bundled GeoIP2 reader reads the DB-IP country database (got: ${geo:-nothing})"

geo_action=$(docker exec "${php}" curl -sS -X POST -d 'ip=8.8.8.8' \
    "http://${web}:8080/rutorrent/plugins/geoip/lookup.php" 2>/dev/null || true)
if grep -q '"country":"us"' <<<"${geo_action}"; then
    ok "the geoip plugin answers a country for a peer"
else
    bad "the geoip plugin answers a country for a peer (got: $(head -c 160 <<<"${geo_action}"))"
fi

# The create plugin, end to end: its action makes a task, the patched runner
# runs mkbrr in this container, and the result parses with ruTorrent's reader.
create_resp=$(docker exec "${php}" curl -sS -X POST \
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
require "/srv/rutorrent/php/Torrent.php";
$torrent = new Torrent($argv[1]);
echo $torrent->errors() ? "error" : $torrent->piece_length() . "|" . $torrent->name();
' "${result}" 2>/dev/null || true)
fi
if [[ ${parsed} == '32768|create-src' ]]; then
    ok "the create plugin makes a torrent with mkbrr (32 KiB pieces)"
else
    bad "the create plugin makes a torrent with mkbrr (32 KiB pieces) (got: ${parsed:-nothing} from $(head -c 160 <<<"${create_resp}"))"
fi

missing=$(docker exec "${php}" sh -c '
    for t in Dracula ModernUI ModernUI-Light Material3 club-QuickBox SmokeTheme; do
        test -d "/srv/rutorrent/plugins/theme/themes/${t}" || printf "%s " "${t}"
    done' 2>/dev/null || true)
[[ -z ${missing} ]] \
    && ok "the extra themes are installed" \
    || bad "the extra themes are installed (missing: ${missing})"

denied=$(docker exec "${php}" curl -sS -o /dev/null -w '%{http_code}' \
    "http://${web}:8080/rutorrent/conf/config.php" 2>/dev/null || true)
[[ ${denied} == '403' ]] \
    && ok "/rutorrent/conf/ is not served" \
    || bad "/rutorrent/conf/ is not served (got: ${denied:-nothing})"

if [[ -d ${work}/config/rutorrent/share ]]; then
    ok "ruTorrent's profile is under /config"
else
    bad "ruTorrent's profile is under /config (missing ${work}/config/rutorrent/share)"
fi
temp=$(docker exec "${php}" php -r '
chdir("/srv/rutorrent");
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
# process and filesystem
# --------------------------------------------------------------------------
comm=$(docker exec "${rt}" cat /proc/1/comm)
[[ ${comm} == 'tini' ]] \
    && ok "rTorrent's pid 1 is tini" \
    || bad "rTorrent's pid 1 is tini (got: ${comm})"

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

ro=$(docker inspect -f '{{.HostConfig.ReadonlyRootfs}}' "${rt}")
[[ ${ro} == 'true' ]] \
    && ok "rTorrent's root filesystem is read-only" \
    || bad "rTorrent's root filesystem is read-only (got: ${ro})"

ro=$(docker inspect -f '{{.HostConfig.ReadonlyRootfs}}' "${php}")
[[ ${ro} == 'true' ]] \
    && ok "PHP-FPM's root filesystem is read-only" \
    || bad "PHP-FPM's root filesystem is read-only (got: ${ro})"

if docker exec "${php}" touch /app/rutorrent-smoke-probe >/dev/null 2>&1; then
    bad "writing to /app is refused"
else
    ok "writing to /app is refused"
fi

rpc_mode=$(docker exec "${php}" stat -c '%a' /run/rtorrent/rpc.sock 2>/dev/null || true)
[[ ${rpc_mode} == '660' ]] \
    && ok "the RPC socket is mode 0660" \
    || bad "the RPC socket is mode 0660 (got: ${rpc_mode:-nothing})"

fpm_mode=$(docker exec "${php}" stat -c '%a' /run/php/fpm.sock 2>/dev/null || true)
[[ ${fpm_mode} == '660' ]] \
    && ok "the FPM socket is mode 0660" \
    || bad "the FPM socket is mode 0660 (got: ${fpm_mode:-nothing})"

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
