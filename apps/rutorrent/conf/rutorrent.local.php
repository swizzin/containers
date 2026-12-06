<?php

// Deployment values for the image. conf/config.php includes this file last, so
// every assignment here is the final one. They are read from whatever copy of
// the tree is served (the chart's /srv/rutorrent), and keep every write under
// /config and the RPC on the pod's Unix socket.

// Everything ruTorrent creates for a user: settings/, torrents/, users/ and
// the plugin caches. FileUtil::getProfilePath() creates it on first request.
$profilePath = '/config/rutorrent/share';
// Dirs and files it creates are group-readable/writable, not world-writable:
// the temp directory is shared by the pod's containers and ruTorrent reports a
// world-writable, non-sticky one as unsafe.
$profileMask = 0770;

// SCGI answers above 1 MiB and the unpack plugin's staging land here.
$tempDirectory = '/config/rutorrent/tmp';

// A stream, so ruTorrent's log lines join the php-fpm container's log. The
// directory behind a filesystem path would have to exist before the first
// request on an empty /config.
$log_file = 'php://stderr';

// rTorrent's SCGI socket, not a TCP port: it holds commands, not data.
// `$scgi_port = 0` is ruTorrent's documented Unix-socket form (conf/config.php).
$scgi_host = 'unix:///run/rtorrent/rpc.sock';
$scgi_port = 0;

// The filesystem root the add-torrent and directory pickers show. The chart
// mounts the shared data claim at /data; a category is one directory in there.
$topDirectory = '/data/downloads';

// The programs the bundled plugins run. Empty means "find it in PATH"; these
// are absolute so a worker's PATH cannot change the answer. The rtorrent
// container's PHP CLI is at the same path, because the event handlers name it.
$pathToExternals['php'] = '/usr/local/bin/php';
$pathToExternals['curl'] = '/usr/bin/curl';
$pathToExternals['gzip'] = '/usr/bin/gzip';
$pathToExternals['mediainfo'] = '/usr/bin/mediainfo';
$pathToExternals['ffmpeg'] = '/usr/bin/ffmpeg';
$pathToExternals['sox'] = '/usr/bin/sox';
$pathToExternals['unzip'] = '/usr/bin/unzip';
$pathToExternals['pgrep'] = '/usr/bin/pgrep';

// Feeds need the public URL when something in front rewrites the path. The
// chart can set it in the container's environment; getenv() is used rather
// than $_ENV because php-fpm's variables_order may omit E.
$publicURL = getenv('RU_PUBLIC_URL') ?: '';
