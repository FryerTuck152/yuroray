#!/bin/sh
# Yuroray installer for OpenWrt 25.x / Snapshot (apk + nftables/fw4 + Xray-core)
set -eu

REPO="${YURORAY_REPO:-FryerTuck152/yuroray}"
API_URL="https://api.github.com/repos/${REPO}/releases/latest"
TMP_DIR="/tmp/yuroray-install"

log() { printf '[yuroray] %s\n' "$*"; }
err() { printf '[yuroray] ERROR: %s\n' "$*" >&2; exit 1; }

command -v apk >/dev/null 2>&1 || err "OpenWrt apk package manager is required (OpenWrt 25.x / Snapshot)"

log "Updating apk package lists..."
apk update

log "Installing required OpenWrt dependencies..."
apk add ca-bundle ip kmod-nft-nat kmod-nft-tproxy nftables uclient-fetch \
    ucode ucode-mod-fs ucode-mod-resolv ucode-mod-socket ucode-mod-ubus \
    ucode-mod-uci ucode-mod-uloop luci-base

if [ ! -x /usr/bin/xray ]; then
    log "Installing Xray-core..."
    apk add xray-core || log "Warning: xray-core not in apk feed; you can install it via Status -> Update Xray-core"
fi

rm -rf "$TMP_DIR"
mkdir -p "$TMP_DIR"

log "Fetching latest Yuroray release from ${REPO}..."
uclient-fetch -q -T 20 -O "${TMP_DIR}/release.json" "$API_URL" || err "Cannot fetch release metadata"

URLS=$(grep -oE 'https://[^"]+\.apk' "${TMP_DIR}/release.json" || true)
[ -n "$URLS" ] || err "No .apk packages found in release"

PKGS=""
for url in $URLS; do
    name=$(basename "$url")
    log "Downloading ${name}..."
    uclient-fetch -q -T 45 -O "${TMP_DIR}/${name}" "$url" || err "Failed to download ${name}"
    PKGS="${PKGS} ${TMP_DIR}/${name}"
done

log "Installing Yuroray packages..."
# shellcheck disable=SC2086
apk add --allow-untrusted $PKGS
rm -rf "$TMP_DIR"

/etc/init.d/yuroray-state enable
/etc/init.d/yuroray-state restart
/etc/init.d/yuroray enable

log "Yuroray installed! Open LuCI -> Services -> Yuroray."
