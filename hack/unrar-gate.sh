#!/usr/bin/env bash
# Refuse an unrar pin that RARLAB still lists as a beta.
#
#   hack/unrar-gate.sh <before> <after>
#
# Reads the UNRAR_IMAGE tags the diff between the two commits adds to
# apps/*/Dockerfile and checks each against https://www.rarlab.com/download.htm.
# Exits 0 when the pin is unchanged or every new tag is a stable release, and 1
# otherwise. It fails closed: a page that cannot be fetched, that no longer
# names a beta, or a tag that does not map to a RAR 7.M0 release is a refusal.
#
# linuxserver builds whatever RARLAB last published and marks even a beta
# release stable, so its tag says nothing about what the image carries. A
# refusal is a wait, not a broken pin: the stable release's next -ls tag passes.
#
# pull-request.yml runs it as the unrar gate. apps-pull-request.yml and
# qbittorrent-pull-request.yml run it before building and build nothing on a
# refusal: the gate holds the pull request red either way, so a build of a pin
# that cannot merge proves nothing, and a rebase of a waiting bump costs seconds.
set -euo pipefail

if [[ $# -ne 2 ]]; then
  printf 'usage: %s <before> <after>\n' "$0" >&2
  exit 2
fi

tags=$(git diff -U0 "$1" "$2" -- 'apps/*/Dockerfile' \
  | sed -n 's/^+ARG UNRAR_IMAGE=[^:]*:\([^@[:space:]]*\).*$/\1/p' | sort -u)
if [[ -z ${tags} ]]; then
  printf 'the unrar pin is unchanged\n'
  exit 0
fi

page=$(mktemp)
trap 'rm -f "${page}"' EXIT
# RARLAB serves the page to a browser, not to a bare curl.
if ! curl -fsSL --retry 3 --retry-delay 2 --retry-connrefused \
  -A 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/141.0 Safari/537.36' \
  -o "${page}" https://www.rarlab.com/download.htm; then
  printf 'unrar gate: https://www.rarlab.com/download.htm could not be fetched\n' >&2
  exit 1
fi
if ! grep -qE 'RAR for Linux x64 [0-9]+\.[0-9]+ beta' "${page}"; then
  printf 'unrar gate: the RARLAB page no longer lists a RAR for Linux x64 beta\n' >&2
  exit 1
fi

# RARLAB's source version maps onto its RAR release: unrarsrc 7.M.p is
# RAR 7.M0, so 7.3.2 is "RAR 7.30".
for tag in ${tags}; do
  version="${tag%%-ls*}"
  major="${version%%.*}"
  minor="${version#*.}"
  minor="${minor%%.*}"
  if [[ ! ${major} =~ ^[0-9]+$ || ! ${minor} =~ ^[0-9]$ ]]; then
    printf 'unrar gate: %s does not map to a RAR 7.M0 release\n' "${tag}" >&2
    exit 1
  fi
  beta="RAR for Linux x64 ${major}.${minor}0 beta"
  if grep -qF "${beta}" "${page}"; then
    printf 'unrar gate: %s is %s, which RARLAB still lists as a beta\n' \
      "${tag}" "${beta}" >&2
    exit 1
  fi
  printf 'ok   %s is not a beta RARLAB lists\n' "${tag}"
done
