<?php

// The create plugin's external backend: mkbrr is the image's default torrent
// builder, and mktorrent stays installed as the fallback (set $useExternal to
// "mktorrent" and $pathToCreatetorrent to /usr/local/bin/mktorrent). This file
// is the plugin's documented local override (FileUtil::getPluginConf loads
// <plugin>/conf.local.php after conf.php).
$useExternal = 'mkbrr';
$pathToCreatetorrent = '/usr/local/bin/mkbrr';
