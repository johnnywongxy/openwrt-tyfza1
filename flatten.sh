#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Turn one PonWRT-TYFZA1 commit into a ready-to-build OpenWrt tree.
#
# Usage: flatten.sh <port-checkout> <argon-checkout> <output-directory>
#
# <port-checkout>    LeoooChen/PonWRT-TYFZA1 at the commit to ship
# <argon-checkout>   jerrykuku/luci-theme-argon at the commit the port pins
# <output-directory> new directory; becomes a git repository on branch master
#
# The result is what the port's build.sh and prepare_luci_feeds.sh assemble at
# build time, committed once, so that plain "make" needs nothing outside the
# tree. Vendor firmware and the FIT signing key are fetched at build time
# instead of being committed; see README.md. The caller sets the git author
# and committer through GIT_AUTHOR_* and GIT_COMMITTER_*.
set -eu
export PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
umask 022
PORT=$(realpath "${1:?Usage: flatten.sh port-checkout argon-checkout output-directory}")
ARGON=$(realpath "${2:?Usage: flatten.sh port-checkout argon-checkout output-directory}")
OUT=$(realpath -m "${3:?Usage: flatten.sh port-checkout argon-checkout output-directory}")
GEN=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
[ ! -e "$OUT" ] || { echo "Output already exists: $OUT" >&2; exit 1; }
[ -n "${GIT_AUTHOR_NAME:-}" ] && [ -n "${GIT_COMMITTER_NAME:-}" ] || {
    echo "Set GIT_AUTHOR_NAME and GIT_COMMITTER_NAME" >&2
    exit 1
}

field() {
    python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))[sys.argv[2]][sys.argv[3]])' \
        "$PORT/port/sources.lock.json" "$1" "$2"
}
BASE=$(field openwrt commit)
PORT_COMMIT=$(git -C "$PORT" rev-parse HEAD)
VERSION=$(cat "$PORT/VERSION")
[ "$(git -C "$ARGON" rev-parse HEAD)" = "$(field luci_theme_argon commit)" ] || {
    echo "The Argon checkout is not at the commit pinned by the port" >&2
    exit 1
}
echo "OpenWrt $BASE + PonWRT-TYFZA1 $PORT_COMMIT ($VERSION)"

mkdir -p "$OUT"
git init -q -b master "$OUT"
git -C "$OUT" remote add origin https://github.com/openwrt/openwrt.git
git -C "$OUT" fetch -q --depth=1 origin "$BASE"
git -C "$OUT" checkout -q -b master FETCH_HEAD

# The base tree brings OpenWrt's own workflows, templates and funding links.
# They belong to openwrt/openwrt, so they leave before tree/ adds ours.
git -C "$OUT" rm -rq .github

# What port/scripts/apply-openwrt-patches.sh and sync-overlay.sh do.
for change in "$PORT"/port/openwrt-patches/*.patch; do
    git -C "$OUT" apply --check "$change"
    git -C "$OUT" apply "$change"
done
mkdir -p "$OUT/target/linux/rtl9617c" "$OUT/package"
rsync -a "$PORT/port/overlay/target/linux/rtl9617c/" "$OUT/target/linux/rtl9617c/"
for package in luci-app-tyfza1-pon tyfza1-pon-control tyfza1-storage; do
    mkdir -p "$OUT/package/$package"
    rsync -a "$PORT/port/packages/$package/" "$OUT/package/$package/"
done
# Argon is a single-package repository whose directory name is the package name.
mkdir -p "$OUT/package/luci-theme-argon"
rsync -a --exclude .git "$ARGON/" "$OUT/package/luci-theme-argon/"
# Patches for core packages live in the packages' own patches/ directories.
mkdir -p "$OUT/package/network/config/firewall4/patches" "$OUT/package/network/config/netifd/patches" \
    "$OUT/package/network/utils/iwinfo/patches" "$OUT/package/system/rpcd/patches" \
    "$OUT/package/system/apk/patches" "$OUT/package/libs/uclient/patches"
cp "$PORT/port/host-patches/211-dnsmasq-ubus-lifetime.patch" \
    "$OUT/package/network/services/dnsmasq/patches/211-dnsmasq-ubus-lifetime.patch"
cp "$PORT/port/host-patches/471-hostapd-acs-no-survey.patch" \
    "$OUT/package/network/services/hostapd/patches/471-hostapd-acs-no-survey.patch"
cp "$PORT/port/host-patches/120-firewall4-netifd-lower-devices.patch" \
    "$OUT/package/network/config/firewall4/patches/120-firewall4-netifd-lower-devices.patch"
cp "$PORT/port/host-patches/121-firewall4-interface-topology.patch" \
    "$OUT/package/network/config/firewall4/patches/121-firewall4-interface-topology.patch"
cp "$PORT/port/host-patches/120-netifd-interface-topology.patch" \
    "$OUT/package/network/config/netifd/patches/120-netifd-interface-topology.patch"
cp "$PORT/port/host-patches/130-iwinfo-txpower-unknown.patch" \
    "$OUT/package/network/utils/iwinfo/patches/130-iwinfo-txpower-unknown.patch"
cp "$PORT/port/host-patches/131-iwinfo-ap-scan.patch" \
    "$OUT/package/network/utils/iwinfo/patches/131-iwinfo-ap-scan.patch"
cp "$PORT/port/host-patches/132-iwinfo-scan-timeout.patch" \
    "$OUT/package/network/utils/iwinfo/patches/132-iwinfo-scan-timeout.patch"
rm -f "$OUT/package/system/rpcd/patches/132-rpcd-scan-pause.patch"
cp "$PORT/port/host-patches/133-rpcd-async-scan.patch" \
    "$OUT/package/system/rpcd/patches/133-rpcd-async-scan.patch"
cp "$PORT/port/host-patches/192-apk-openwrt-mirror.patch" "$OUT/package/system/apk/patches/"
cp "$PORT/port/host-patches/193-uclient-connect-message.patch" "$OUT/package/libs/uclient/patches/"
# build.sh applies this one to the tree root at build time.
patch -d "$OUT" -p1 --fuzz=0 --batch < "$PORT/port/host-patches/110-wireless-regdb-signed.patch"

# Helper scripts, in the layout their relative paths expect.
HELPERS="$OUT/target/linux/rtl9617c/tyfza1-port"
mkdir -p "$HELPERS/scripts" "$HELPERS/port/tools" "$HELPERS/port/configs" \
    "$HELPERS/port/host-patches" "$HELPERS/port/luci-patches" "$HELPERS/port/scripts"
cp "$PORT/VERSION" "$HELPERS/VERSION"
cp "$PORT/scripts/make_ubi_fit.py" "$PORT/scripts/embed_kmods.sh" "$HELPERS/scripts/"
cp "$PORT"/port/tools/*.py "$HELPERS/port/tools/"
rm -f "$HELPERS"/port/tools/test_*.py
cp "$PORT/port/sources.lock.json" "$HELPERS/port/"
cp "$PORT/configs/feeds.conf" "$HELPERS/port/feeds.conf"
cp "$PORT/port/configs/tyfza1-fit-compression.json" "$PORT/port/configs/tyfza1-compat.config" \
    "$PORT/port/configs/tyfza1-boot.config" "$HELPERS/port/configs/"
cp "$PORT/port/scripts/apply-luci-patches.sh" "$HELPERS/port/scripts/"
# Feed patches: scripts/feeds reapplies them after every feeds update.
for change in 190-ttyd-foreign-uv-loop 191-ttyd-package-defaults 194-samba4-share-defaults \
    195-openvswitch-crc32c 196-batman-native-cfg80211; do
    cp "$PORT/port/host-patches/$change.patch" "$HELPERS/port/host-patches/"
done
cp "$PORT/tools/iperf-pon/iperf3-gro-blocking.patch" "$HELPERS/port/host-patches/900-gro-blocking.patch"
cp "$PORT"/port/luci-patches/*.patch "$HELPERS/port/luci-patches/"

# Files maintained by this generator, then the edits to upstream files.
rsync -a "$GEN/tree/" "$OUT/"
# Every file of tree/ is data in the generator repository. A generator copied
# from a mounted Windows drive reports them all executable, and the tree would
# differ from the one the workflow generates.
(cd "$GEN" && find tree -type f) | while IFS= read -r file; do chmod 644 "$OUT/${file#tree/}"; done
cp "$GEN/README.md" "$HELPERS/README.md"
chmod 755 "$HELPERS/scripts/apply-feed-patches.sh" "$HELPERS/scripts/prepare-signing-keys.sh" \
    "$HELPERS/port/scripts/apply-luci-patches.sh"
python3 "$GEN/edits.py" "$OUT" "$BASE" "$PORT_COMMIT" "$VERSION" "$PORT"
PORT_SHORT=$(printf '%s' "$PORT_COMMIT" | cut -c1-10)

# OpenWrt's .gitignore also matches files it tracks itself; nothing on disk
# may stay outside the commit.
git -C "$OUT" add -A --force
git -C "$OUT" commit -q -F - <<MSG
OpenWrt $BASE with PonWRT-TYFZA1 $PORT_SHORT applied as a buildable tree

OpenWrt main at the commit pinned by the port, plus everything the port's
build.sh and prepare_luci_feeds.sh assemble at build time: the OpenWrt
patches, the rtl9617c target overlay, the three tyfza1 packages, core
package patches, luci-theme-argon and the pinned feeds. PonWRT-TYFZA1
$VERSION.
MSG
leftover=$(git -C "$OUT" status --porcelain --ignored | grep -v '^!! \.git/' || true)
[ -z "$leftover" ] || { printf '%s\n' "$leftover" >&2; exit 1; }
perl -c "$OUT/scripts/feeds" >/dev/null
for script in "$HELPERS"/scripts/*.sh "$HELPERS"/port/scripts/*.sh; do sh -n "$script"; done
# Parsing every Makefile through the top level; missing feeds stop it later,
# a syntax error in an edited Makefile shows up here.
parse_errors=$(cd "$OUT" && make -n 2>&1 | grep -E "recipe commences|missing separator|extraneous text" || true)
[ -z "$parse_errors" ] || { printf '%s\n' "$parse_errors" >&2; exit 1; }
echo "Created $OUT"
git -C "$OUT" show --stat --format='%h %s' HEAD | tail -n 3
