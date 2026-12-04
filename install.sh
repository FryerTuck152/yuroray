#!/bin/sh
# Yuroray installer for OpenWrt 25.x / Snapshot (apk + nftables/fw4 + Xray-core)
set -eu

REPO="${YURORAY_REPO:-FryerTuck152/yuroray}"
API_URL="https://api.github.com/repos/${REPO}/releases/latest"
MODE="${YURORAY_MODE:-}"
CUSTOM_WORK_DIR="${YURORAY_WORK_DIR:-}"

# Parse optional CLI flags (--mode ram|disk, --dir /path)
while [ $# -gt 0 ]; do
    case "$1" in
        --mode=*)
            MODE="${1#*=}"
            ;;
        --mode)
            shift
            [ $# -gt 0 ] || { printf '[yuroray] ERROR: --mode requires ram or disk\n' >&2; exit 1; }
            MODE="$1"
            ;;
        --dir=*)
            CUSTOM_WORK_DIR="${1#*=}"
            ;;
        --dir)
            shift
            [ $# -gt 0 ] || { printf '[yuroray] ERROR: --dir requires a path\n' >&2; exit 1; }
            CUSTOM_WORK_DIR="$1"
            ;;
        *)
            ;;
    esac
    shift
done

log() { printf '[yuroray] %s\n' "$*"; }
err() { printf '[yuroray] ERROR: %s\n' "$*" >&2; exit 1; }

command -v apk >/dev/null 2>&1 || err "OpenWrt apk package manager is required (OpenWrt 25.x / Snapshot)"

# Interactive mode selection if not specified via env or flag
if [ -z "$MODE" ]; then
    printf '\n'
    printf 'Выберите вариант установки Yuroray:\n'
    printf '  1) В оперативную память (RAM /tmp) — рекомендуется, меньше износ флешки\n'
    printf '  2) На постоянную память (Disk /root/.yuroray-tmp) — если мало RAM\n'
    printf 'Введите 1 или 2 [1]: '
    read -r CHOICE </dev/tty 2>/dev/null || CHOICE="1"
    case "$CHOICE" in
        2|disk|DISK)
            MODE="disk"
            ;;
        ""|1|ram|RAM)
            MODE="ram"
            ;;
        *)
            err "Неверный выбор: '${CHOICE}'. Введите 1 или 2."
            ;;
    esac
fi

case "$MODE" in
    ram)
        WORK_DIR="${CUSTOM_WORK_DIR:-/tmp/yuroray-install}"
        log "Install mode: RAM (tmpfs) -> ${WORK_DIR}"
        ;;
    disk)
        WORK_DIR="${CUSTOM_WORK_DIR:-/root/.yuroray-tmp}"
        log "Install mode: Disk (persistent storage) -> ${WORK_DIR}"
        ;;
    *)
        err "Unknown install mode '${MODE}'. Use ram or disk."
        ;;
esac

cleanup() {
    if [ -n "${WORK_DIR:-}" ] && [ -d "$WORK_DIR" ]; then
        rm -rf "$WORK_DIR"
    fi
}
trap cleanup EXIT INT TERM

rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR"

AVAIL_KB=$(df -k "$WORK_DIR" 2>/dev/null | awk 'NR==2 {print $4}' || echo 0)
if [ -n "$AVAIL_KB" ] && [ "$AVAIL_KB" -gt 0 ] 2>/dev/null; then
    log "Available space in ${WORK_DIR}: $((AVAIL_KB / 1024)) MB"
    if [ "$AVAIL_KB" -lt 4096 ]; then
        log "Warning: less than 4 MB free in ${WORK_DIR}."
    fi
fi

APK_CACHE_DIR="${WORK_DIR}/apk-cache"
mkdir -p "$APK_CACHE_DIR"

log "Updating apk package lists..."
apk update --cache-dir "$APK_CACHE_DIR"

log "Installing required OpenWrt dependencies..."
apk add --cache-dir "$APK_CACHE_DIR" \
    ca-bundle ip kmod-nft-nat kmod-nft-tproxy nftables uclient-fetch \
    ucode ucode-mod-fs ucode-mod-resolv ucode-mod-socket ucode-mod-ubus \
    ucode-mod-uci ucode-mod-uloop luci-base

if [ ! -x /usr/bin/xray ]; then
    log "Installing Xray-core..."
    apk add --cache-dir "$APK_CACHE_DIR" xray-core || \
        log "Warning: xray-core not found in apk feed; install it via LuCI -> Services -> Yuroray -> Status -> Update Xray-core"
fi

log "Fetching latest Yuroray release from ${REPO}..."
uclient-fetch -q -T 20 -O "${WORK_DIR}/release.json" "$API_URL" || \
    err "Cannot fetch release metadata from ${API_URL}. Make sure a release with .apk packages exists."

URLS=$(grep -oE 'https://[^"]+\.apk' "${WORK_DIR}/release.json" || true)
[ -n "$URLS" ] || err "No .apk packages found in latest release of ${REPO}"

PKGS=""
for url in $URLS; do
    name=$(basename "$url")
    log "Downloading ${name} into ${WORK_DIR}..."
    uclient-fetch -q -T 45 -O "${WORK_DIR}/${name}" "$url" || err "Failed to download ${name}"
    PKGS="${PKGS} ${WORK_DIR}/${name}"
done

log "Installing Yuroray packages..."
# shellcheck disable=SC2086
apk add --cache-dir "$APK_CACHE_DIR" --allow-untrusted $PKGS

log "Enabling and starting Yuroray services..."
/etc/init.d/yuroray-state enable
/etc/init.d/yuroray-state restart
/etc/init.d/yuroray enable

log "Cleaning up temporary files (${WORK_DIR})..."
cleanup

log "Yuroray installed successfully! Open LuCI -> Services -> Yuroray."
