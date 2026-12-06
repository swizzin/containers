<?php

// The unpack plugin's rar extractor. The image carries unrar from
// ghcr.io/linuxserver/unrar (the same digest qBittorrent uses). The plugin is
// off by default, and this is the path it uses when a user turns it on.
$pathToExternals['unrar'] = '/usr/bin/unrar';
