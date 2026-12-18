# Third-party and licences

## Third-party and licences

The exact pins are in the Dockerfile.

| component | licence | where it comes from |
|---|---|---|
| jfa-go | MIT | the upstream release tarball |
| Go standard library | BSD-3-Clause | the Go base image |
| esbuild, Tailwind and the other frontend packages | MIT (each package's own) | `package-lock.json`, build time only |
| distroless static base | Apache-2.0 plus Debian package licences | the pinned distroless static base |

jfa-go is MIT, so this image is too
(`org.opencontainers.image.licenses=MIT`). Its corresponding source is the
jfa-go release named in the image's version label, plus the pins in this
directory's Dockerfile (the Go base, the distroless runtime, the tarball's
sha256) recorded there by tag and digest.
