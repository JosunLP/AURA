#!/bin/sh
# Collects the source code whose licence demands that it is offered along with the app: native_sources.sh <archive.tar>
set -eu
folder="$(mktemp -d)"
trap 'rm -rf "$folder"' EXIT
cd "$(dirname "$0")/.."
jq -r '.[] | select(.source) | "\(.name)-\(.version) \(.source) \(.sha256)"' assets/licenses/libraries.json |
  while read -r name url sum; do
    file="$folder/$name.tar.${url##*.tar.}"
    curl --fail --silent --show-error --location --retry 3 --output "$file" "$url"
    echo "$sum  $file" | sha256sum --check --quiet
  done
cp assets/licenses/libraries.json "$folder/"
tar --create --file "$1" --directory "$folder" .
