#!/bin/sh
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
version=$(sed -n 's/^version=\([0-9][0-9.]*\)$/\1/p' "$script_dir/install-htmltest.sh")
case "$version" in
  "" | *[!0-9.]* | *..* | .* | *.)
    echo "Invalid htmltest version in install-htmltest.sh: $version" >&2
    exit 1
    ;;
esac

tmpfile=$(mktemp)
trap 'rm -f "$tmpfile"' EXIT HUP INT TERM

url="https://github.com/wjdp/htmltest/releases/download/v${version}/htmltest_${version}_checksums.txt"
curl --fail --location --silent --show-error "$url" -o "$tmpfile"

awk -v version="$version" '
  NF != 2 || length($1) != 64 || $1 !~ /^[[:xdigit:]]+$/ ||
  $2 !~ ("^htmltest_" version "_(linux|macos|openbsd|windows)_(amd64|arm64|armv6|armv7|i386)\\.(tar\\.gz|zip)$") {
    print "Invalid checksum entry at line " NR > "/dev/stderr"
    exit 1
  }
  ($2 ~ /_windows_/ && $2 !~ /\.zip$/) ||
  ($2 !~ /_windows_/ && $2 !~ /\.tar\.gz$/) {
    print "Unexpected archive type at line " NR > "/dev/stderr"
    exit 1
  }
  seen[$2]++ {
    print "Duplicate checksum entry: " $2 > "/dev/stderr"
    exit 1
  }
  END {
    if (NR == 0) {
      print "Checksum file is empty" > "/dev/stderr"
      exit 1
    }
  }
' "$tmpfile"

for archive in \
  linux_amd64 linux_arm64 linux_armv6 linux_armv7 linux_i386 \
  macos_amd64 macos_arm64 \
  openbsd_amd64 openbsd_arm64 openbsd_armv6 openbsd_armv7 openbsd_i386 \
  windows_amd64 windows_arm64 windows_armv6 windows_armv7 windows_i386
do
  suffix=tar.gz
  case "$archive" in
    windows_*) suffix=zip ;;
  esac
  if ! awk -v file="htmltest_${version}_${archive}.${suffix}" '$2 == file { found = 1 } END { exit !found }' "$tmpfile"; then
    echo "Missing checksum for htmltest_${version}_${archive}.${suffix}" >&2
    exit 1
  fi
done

mv "$tmpfile" "$script_dir/htmltest_checksums.txt"
echo "Updated htmltest checksums for v$version"
