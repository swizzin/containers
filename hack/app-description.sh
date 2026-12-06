#!/usr/bin/env bash
# Print an app's package description.
#
#   hack/app-description.sh <app>
#
# The description is the quoted `description:` line of apps/<app>/metadata.yaml.
# It is the GHCR package page's description, so it says what the image is, its
# tag scheme and its variants, in under 512 characters.

set -euo pipefail

if [[ $# -ne 1 ]]; then
    printf 'usage: %s <app>\n' "${0##*/}" >&2
    exit 2
fi

file="apps/${1}/metadata.yaml"
if [[ ! -f ${file} ]]; then
    printf 'app-description: no such file: %s\n' "${file}" >&2
    exit 2
fi

description=$(awk '
    /^description:[[:space:]]*/ {
        sub(/^description:[[:space:]]*/, "")
        if ($0 ~ /^".*"$/) $0 = substr($0, 2, length($0) - 2)
        print
        exit
    }' "${file}")
if [[ -z ${description} ]]; then
    printf 'app-description: %s has no quoted description line\n' "${file}" >&2
    exit 1
fi
printf '%s\n' "${description}"
