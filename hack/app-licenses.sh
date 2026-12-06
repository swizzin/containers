#!/usr/bin/env bash
# Print an app's OCI licence expression.
#
#   hack/app-licenses.sh <app>
#
# The expression is the Dockerfile's org.opencontainers.image.licenses label,
# which is what the image claims and what the package index annotation repeats.

set -euo pipefail

if [[ $# -ne 1 ]]; then
    printf 'usage: %s <app>\n' "${0##*/}" >&2
    exit 2
fi

file="apps/${1}/Dockerfile"
if [[ ! -f ${file} ]]; then
    printf 'app-licenses: no such file: %s\n' "${file}" >&2
    exit 2
fi

licenses=$(sed -n \
    's/.*org\.opencontainers\.image\.licenses="\([^"]*\)".*/\1/p' "${file}" \
    | head -n 1)
if [[ -z ${licenses} ]]; then
    printf 'app-licenses: %s has no licenses label\n' "${file}" >&2
    exit 1
fi
printf '%s\n' "${licenses}"
