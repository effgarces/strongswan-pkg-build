#!/usr/bin/env bash
# build.sh — download the strongSwan source package (apt-get source), apply
# the FortiGate compatibility patches from patches/, and build
# strongswan-libcharon_*.deb + libcharon-extra-plugins_*.deb.
#
# Usage:
#   ./build.sh [output-dir]     (default: ./dist)
#
# Requires: deb-src enabled in your apt sources — NOT on by default on a
# clean Ubuntu 26.04 install; check/fix with:
#   sudo sed -i 's/^Types: deb$/Types: deb deb-src/' /etc/apt/sources.list.d/*.sources
#   sudo apt-get update
# Needs sudo, to install packaging tools (dpkg-dev, fakeroot) and strongSwan's
# build dependencies.
set -eu

HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="${1:-$HERE/dist}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# Same 6 patches, same order, as documented in FortiVPN/README.md.
PATCHES=(
  eap_payload-fortigate
  eap_authenticator-fortigate
  eap_gtc-otp-v3
  eap_authenticator-fortigate-pskauth
  ike_auth-fortigate-fct
  ike_vendor-forticlient-vid
)

log()  { printf '\033[1;32m==>\033[0m %s\n' "$1"; }
die()  { printf '\033[1;31mERROR:\033[0m %s\n' "$1" >&2; exit 1; }

command -v apt-get >/dev/null || die "apt-get not found — this script is for Debian/Ubuntu."

DEBSRC_FIX="sudo sed -i 's/^Types: deb\$/Types: deb deb-src/' /etc/apt/sources.list.d/*.sources && sudo apt-get update"

log "Refreshing package lists (needs sudo)…"
sudo apt-get update -qq

log "Checking that deb-src is enabled…"
apt-cache showsrc strongswan >/dev/null 2>&1 || \
  die "no source package index for strongswan — deb-src is probably not enabled. Fix: $DEBSRC_FIX"

if ! command -v dpkg-buildpackage >/dev/null || ! command -v fakeroot >/dev/null; then
  log "Installing packaging tools (dpkg-dev, fakeroot — needs sudo)…"
  sudo apt-get install -y dpkg-dev fakeroot
fi

log "Installing strongSwan build dependencies (needs sudo)…"
sudo apt-get build-dep -y strongswan || \
  die "apt-get build-dep failed — is deb-src enabled in your apt sources? Fix: $DEBSRC_FIX"

log "Downloading the strongSwan source package into $WORK…"
( cd "$WORK" && apt-get source strongswan ) || \
  die "apt-get source failed — deb-src is probably not enabled. Fix: $DEBSRC_FIX"

SRC_DIR="$(find "$WORK" -maxdepth 1 -type d -name 'strongswan-*' | head -1)"
[ -n "$SRC_DIR" ] || die "couldn't find the unpacked strongswan-* source directory in $WORK"
log "Source unpacked at: $SRC_DIR"

cd "$SRC_DIR"
for p in "${PATCHES[@]}"; do
  log "Applying patch: $p"
  patch -p1 < "$HERE/patches/$p.patch"
done

log "Building (fakeroot debian/rules binary-arch)…"
fakeroot debian/rules binary-arch

mkdir -p "$OUT"
FOUND=0
for want in strongswan-libcharon libcharon-extra-plugins; do
  deb="$(find "$WORK" -maxdepth 1 -name "${want}_*.deb" | head -1)"
  if [ -n "$deb" ]; then
    cp -v "$deb" "$OUT/"
    FOUND=$((FOUND + 1))
  else
    printf '\033[1;33m!!\033[0m expected package not found: %s_*.deb\n' "$want" >&2
  fi
done
[ "$FOUND" -eq 2 ] || die "expected 2 packages, only found $FOUND — check the build log above."

log "Done. Built packages in: $OUT"
ls -la "$OUT"
echo
echo "Next: dpkg -i $OUT/strongswan-libcharon_*.deb $OUT/libcharon-extra-plugins_*.deb && apt-mark hold strongswan-libcharon libcharon-extra-plugins"
