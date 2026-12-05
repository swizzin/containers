#!/usr/bin/env bash
# Print an app's upstream version.
#
#   hack/app-version.sh <app>
#
# The version is the quoted `version:` line of apps/<app>/metadata.yaml, which
# is the one place Renovate bumps it and the value the generic workflows pass
# to the image as APP_VERSION.

set -euo pipefail

if [[ $# -ne 1 ]]; then
    printf 'usage: %s <app>\n' "${0##*/}" >&2
    exit 2
fi

file="apps/${1}/metadata.yaml"
if [[ ! -f ${file} ]]; then
    printf 'app-version: no such file: %s\n' "${file}" >&2
    exit 2
fi

version=$(awk -F'"' '/^version:[[:space:]]*"/ { print $2; exit }' "${file}")
if [[ -z ${version} ]]; then
    printf 'app-version: %s has no quoted version line\n' "${file}" >&2
    exit 1
fi
printf '%s\n' "${version}"
