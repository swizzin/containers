# Pins, building and testing

## Pins and updating

| pin | where | who bumps it |
|---|---|---|
| Calibre-Web | the PyPI URL and `CALIBREWEB_SHA256` | Renovate moves `metadata.yaml`; the checksum is replaced by hand |
| Python base | `PYTHON_IMAGE` by digest | Renovate |
| Calibre's empty-library schema | `CALIBRE_TAG` and `CALIBRE_SHA256` | Renovate moves the tag; the checksum is replaced by hand |
| Debian packages, PyPI dependencies | resolved at build time | nobody: the image digest records the set |

The version the generic workflows build is `metadata.yaml`'s; the image has no
default, so a hand build passes it:

```sh
docker build --build-arg APP_VERSION=<version> -t calibre-web:<version> apps/calibre-web
apps/calibre-web/test.sh calibre-web:<version>
```

`test.sh` starts the image as uid 12345 with a read-only root, tmpfs `/tmp` and
an empty `/config`, then checks the login page, the first-run redirect, the
shipped library, PID 1, the uid and that `/config` got only the app's own files.
