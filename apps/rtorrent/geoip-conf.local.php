<?php

// The GeoIP database this image ships: DB-IP Lite Country, baked at
// /app/rutorrent/plugins/geoip/data/dbip-country-lite.mmdb (CC BY 4.0, see
// README.md). The core geoip plugin's bundled GeoIP2 reader reads it.
//
// No ISP database is shipped: the plugin asks whatever $geoip2IspDb names for
// ->isp(), and only a commercial GeoIP2-ISP database answers that call. An ASN
// file (MaxMind's or DB-IP's) is refused by the reader, so the column stays
// empty instead of showing something it is not.
// Relative to this file, so a copy of the tree elsewhere still finds it.
$geoip2CityDb = __DIR__ . '/data/dbip-country-lite.mmdb';
$geoip2IspDb = '';

// Peer hostnames resolve through the pod's own resolver, not 1.1.1.1.
$dnsResolver = null;
