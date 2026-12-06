<?php

// The create plugin's external backend: mktorrent is in the image, so torrent
// creation hashes with it rather than the plugin's PHP fallback. This file is
// the plugin's documented local override (FileUtil::getPluginConf loads
// <plugin>/conf.local.php after conf.php).
$useExternal = 'mktorrent';
$pathToCreatetorrent = '/usr/local/bin/mktorrent';
