# Pins, building and testing

## Pins and updating

| pin | where | who bumps it |
|---|---|---|
| jfa-go | the tarball URL and `JFA_SHA256` | Renovate moves `metadata.yaml`; the checksum is replaced by hand |
| Go base | `GO_IMAGE` by digest | Renovate |
| distroless runtime | `RUNTIME_IMAGE` by digest | Renovate |
| npm packages | `package-lock.json` in the release | the release itself; resolved at build time |

The version the generic workflows build is `metadata.yaml`'s; the image has no
default, so a hand build passes it:

```sh
docker build --build-arg APP_VERSION=<version> -t jfa-go:<version> apps/jfa-go
apps/jfa-go/test.sh jfa-go:<version>
```

`test.sh` starts the image as uid 12345 with a read-only root, tmpfs `/tmp` and
an empty `/config`, then checks the first-run setup page, the embedded
stylesheet, the version in the log, PID 1, the uid and that `/config` got only
`config.ini`.
