#!/bin/sh
set -eu

version=0.17.0
bindir=${1:-./bin}
script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
checksums="$script_dir/htmltest_${version}_checksums.txt"

os=$(uname -s | tr '[:upper:]' '[:lower:]')
arch=$(uname -m)

case "$os" in
  cygwin_nt* | mingw* | msys_nt*) os=windows ;;
esac

case "$arch" in
  x86_64) arch=amd64 ;;
  i386 | i686 | x86) arch=i386 ;;
  aarch64) arch=arm64 ;;
  armv6*) arch=armv6 ;;
  armv7*) arch=armv7 ;;
esac

case "$os/$arch" in
  linux/amd64 | linux/arm64 | linux/armv6 | linux/armv7 | linux/i386 | \
    openbsd/amd64 | openbsd/arm64 | openbsd/armv6 | openbsd/armv7 | openbsd/i386)
    archive="htmltest_${version}_${os}_${arch}.tar.gz"
    ;;
  darwin/amd64 | darwin/arm64)
    archive="htmltest_${version}_macos_${arch}.tar.gz"
    ;;
  windows/amd64 | windows/arm64 | windows/armv6 | windows/armv7 | windows/i386)
    archive="htmltest_${version}_windows_${arch}.zip"
    ;;
  *)
    echo "Unsupported htmltest platform: $os/$arch" >&2
    exit 1
    ;;
esac

expected=$(awk -v archive="$archive" '$2 == archive { print $1 }' "$checksums")
if [ -z "$expected" ]; then
  echo "No checksum found for $archive in $checksums" >&2
  exit 1
fi

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT HUP INT TERM

url="https://github.com/wjdp/htmltest/releases/download/v${version}/${archive}"
curl --fail --location --silent --show-error "$url" -o "$tmpdir/$archive"

if command -v sha256sum >/dev/null 2>&1; then
  actual=$(sha256sum "$tmpdir/$archive" | awk '{ print $1 }')
elif command -v shasum >/dev/null 2>&1; then
  actual=$(shasum -a 256 "$tmpdir/$archive" | awk '{ print $1 }')
elif command -v sha256 >/dev/null 2>&1; then
  actual=$(sha256 -q "$tmpdir/$archive")
else
  echo "A SHA-256 utility (sha256sum, shasum, or sha256) is required" >&2
  exit 1
fi

if [ "$actual" != "$expected" ]; then
  echo "Checksum verification failed for $archive" >&2
  exit 1
fi

binary=htmltest
case "$archive" in
  *.zip)
    command -v unzip >/dev/null 2>&1 || {
      echo "unzip is required to install $archive" >&2
      exit 1
    }
    unzip -q "$tmpdir/$archive" -d "$tmpdir"
    binary=htmltest.exe
    ;;
  *)
    tar -xzf "$tmpdir/$archive" -C "$tmpdir"
    ;;
esac

mkdir -p "$bindir"
install "$tmpdir/$binary" "$bindir/$binary"
echo "Installed htmltest v$version to $bindir/$binary"
