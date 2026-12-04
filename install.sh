#!/bin/sh
# Yuroray unified installer for OpenWrt 24.10 (opkg/.ipk) and OpenWrt 25.x/Snapshot (apk/.apk)
set -eu

REPO="${YURORAY_REPO:-FryerTuck152/yuroray}"
API_URL="https://api.github.com/repos/${REPO}/releases/latest"
MODE="${YURORAY_MODE:-}"
CUSTOM_WORK_DIR="${YURORAY_WORK_DIR:-}"

TOTAL_STEPS=6
STEP_NUM=0
CURRENT_STEP="initialization"
CURRENT_CMD=""
WORK_DIR=""
PKG_MGR=""
PKG_EXT=""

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
            printf '[yuroray] WARNING: Ignoring unknown argument: %s\n' "$1" >&2
            ;;
    esac
    shift
done

log() { printf '[yuroray] %s\n' "$*"; }
warn() { printf '[yuroray] WARNING: %s\n' "$*" >&2; }

progress_bar() {
    cur="$1"
    tot="$2"
    label="$3"
    pct=$((cur * 100 / tot))
    filled=$((cur * 20 / tot))
    empty=$((20 - filled))
    bar=""
    i=0
    while [ "$i" -lt "$filled" ]; do bar="${bar}#"; i=$((i + 1)); done
    i=0
    while [ "$i" -lt "$empty" ]; do bar="${bar}-"; i=$((i + 1)); done
    printf '\n[yuroray] [%s] %3d%% (%d/%d) %s...\n' "$bar" "$pct" "$cur" "$tot" "$label"
}

step() {
    STEP_NUM=$((STEP_NUM + 1))
    CURRENT_STEP="$*"
    CURRENT_CMD=""
    progress_bar "$STEP_NUM" "$TOTAL_STEPS" "$*"
}

err() {
    printf '[yuroray] ERROR: %s\n' "$*" >&2
    exit 1
}

print_diagnostics() {
    rc="$1"
    printf '\n[yuroray] ==================== INSTALL FAILED ====================\n' >&2
    printf '[yuroray] Step      : %s (%d/%d)\n' "$CURRENT_STEP" "$STEP_NUM" "$TOTAL_STEPS" >&2
    if [ -n "$CURRENT_CMD" ]; then
        printf '[yuroray] Command   : %s\n' "$CURRENT_CMD" >&2
    fi
    printf '[yuroray] Exit code : %d\n' "$rc" >&2
    printf '[yuroray] Repo      : %s\n' "$REPO" >&2
    printf '[yuroray] Pkg mgr   : %s (.%s)\n' "${PKG_MGR:-unknown}" "${PKG_EXT:-unknown}" >&2
    printf '[yuroray] Mode      : %s\n' "${MODE:-unset}" >&2
    if [ -f /etc/openwrt_release ]; then
        rel=$(grep -E '^DISTRIB_(DESCRIPTION|RELEASE|TARGET)=' /etc/openwrt_release 2>/dev/null | tr '\n' ' ' || true)
        [ -n "$rel" ] && printf '[yuroray] OpenWrt   : %s\n' "$rel" >&2
    fi
    printf '[yuroray] Arch      : %s\n' "$(uname -m 2>/dev/null || echo unknown)" >&2
    if [ -n "$WORK_DIR" ] && [ -d "$WORK_DIR" ]; then
        df_work=$(df -h "$WORK_DIR" 2>/dev/null | awk 'NR==2 {print $4 " free / " $2 " total (" $5 " used)"}' || true)
        [ -n "$df_work" ] && printf '[yuroray] Work dir  : %s (%s)\n' "$WORK_DIR" "$df_work" >&2
    fi
    df_root=$(df -h / 2>/dev/null | awk 'NR==2 {print $4 " free / " $2 " total (" $5 " used)"}' || true)
    [ -n "$df_root" ] && printf '[yuroray] Root FS   : %s\n' "$df_root" >&2
    if [ -n "$WORK_DIR" ] && [ -s "${WORK_DIR}/last_error.log" ]; then
        printf '[yuroray] Details   :\n' >&2
        sed 's/^/[yuroray]   /' "${WORK_DIR}/last_error.log" >&2
    fi
    printf '[yuroray] ======================================================\n' >&2
}

cleanup() {
    if [ -n "${WORK_DIR:-}" ] && [ -d "$WORK_DIR" ]; then
        rm -rf "$WORK_DIR"
    fi
}

on_exit() {
    rc=$?
    if [ "$rc" -ne 0 ]; then
        print_diagnostics "$rc"
    fi
    cleanup
}
trap on_exit EXIT INT TERM

run_cmd() {
    CURRENT_CMD="$*"
    "$@"
    CURRENT_CMD=""
}

step "Detecting package manager and preparing workspace"

if command -v apk >/dev/null 2>&1; then
    PKG_MGR="apk"
    PKG_EXT="apk"
    log "Detected OpenWrt 25.x / Snapshot (apk)"
elif command -v opkg >/dev/null 2>&1; then
    PKG_MGR="opkg"
    PKG_EXT="ipk"
    log "Detected OpenWrt 24.x (opkg)"
else
    err "Neither apk nor opkg package manager found"
fi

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

rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR"

AVAIL_KB=$(df -k "$WORK_DIR" 2>/dev/null | awk 'NR==2 {print $4}' || echo 0)
if [ -n "$AVAIL_KB" ] && [ "$AVAIL_KB" -gt 0 ] 2>/dev/null; then
    log "Available space in ${WORK_DIR}: $((AVAIL_KB / 1024)) MB"
    if [ "$AVAIL_KB" -lt 4096 ]; then
        warn "Less than 4 MB free in ${WORK_DIR}."
    fi
fi

step "Updating package lists (${PKG_MGR})"

if [ "$PKG_MGR" = "apk" ]; then
    CACHE_DIR="${WORK_DIR}/apk-cache"
    mkdir -p "$CACHE_DIR"
    run_cmd apk update --cache-dir "$CACHE_DIR"
else
    CACHE_DIR="${WORK_DIR}/opkg-cache"
    mkdir -p "$CACHE_DIR"
    run_cmd opkg update
fi

step "Installing required OpenWrt dependencies and Xray-core"

if [ "$PKG_MGR" = "apk" ]; then
    run_cmd apk add --cache-dir "$CACHE_DIR" \
        ca-bundle ip kmod-nft-nat kmod-nft-tproxy nftables uclient-fetch \
        ucode ucode-mod-fs ucode-mod-resolv ucode-mod-socket ucode-mod-ubus \
        ucode-mod-uci ucode-mod-uloop luci-base

    if [ ! -x /usr/bin/xray ]; then
        log "Installing Xray-core..."
        if ! apk add --cache-dir "$CACHE_DIR" xray-core; then
            warn "xray-core not found in apk feed; install it via LuCI -> Services -> Yuroray -> Status -> Update Xray-core"
        fi
    else
        log "Xray-core is already installed (/usr/bin/xray)"
    fi
else
    run_cmd opkg --cache "$CACHE_DIR" install \
        ca-bundle ip-tiny kmod-nft-nat kmod-nft-tproxy nftables uclient-fetch \
        ucode ucode-mod-fs ucode-mod-resolv ucode-mod-socket ucode-mod-ubus \
        ucode-mod-uci ucode-mod-uloop luci-base

    if [ ! -x /usr/bin/xray ]; then
        log "Installing Xray-core..."
        if ! opkg --cache "$CACHE_DIR" install xray-core; then
            warn "xray-core not found in opkg feed; install it via LuCI -> Services -> Yuroray -> Status -> Update Xray-core"
        fi
    else
        log "Xray-core is already installed (/usr/bin/xray)"
    fi
fi

step "Fetching latest Yuroray release metadata from ${REPO}"

RELEASE_JSON="${WORK_DIR}/release.json"
FETCH_LOG="${WORK_DIR}/last_error.log"
CURRENT_CMD="uclient-fetch -T 20 -O ${RELEASE_JSON} ${API_URL}"
if ! uclient-fetch -T 20 -O "$RELEASE_JSON" "$API_URL" 2>"$FETCH_LOG"; then
    if [ -s "$RELEASE_JSON" ]; then
        cat "$RELEASE_JSON" >>"$FETCH_LOG" 2>/dev/null || true
    fi
    err "Cannot fetch release metadata from ${API_URL}. Check network/DNS/SSL or GitHub API rate limit."
fi
rm -f "$FETCH_LOG"
CURRENT_CMD=""

TAG_NAME=$(grep -oE '"tag_name"[[:space:]]*:[[:space:]]*"[^"]+"' "$RELEASE_JSON" | head -n 1 | sed 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/' || true)
[ -n "$TAG_NAME" ] && log "Latest release found: ${TAG_NAME}"

URLS=$(grep -oE "https://[^\"]+\.${PKG_EXT}" "$RELEASE_JSON" || true)
if [ -z "$URLS" ]; then
    ASSETS_LIST=$(grep -oE '"name"[[:space:]]*:[[:space:]]*"[^"]+"' "$RELEASE_JSON" | sed 's/.*"name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/' | tr '\n' ' ' || true)
    printf 'Release tag: %s\nAvailable assets: %s\n' "${TAG_NAME:-unknown}" "${ASSETS_LIST:-none}" >"$FETCH_LOG"
    err "No .${PKG_EXT} packages found in latest release of ${REPO}"
fi

PKG_COUNT=$(printf '%s\n' "$URLS" | wc -l | tr -d ' ')

step "Downloading ${PKG_COUNT} Yuroray .${PKG_EXT} package(s)"

PKGS=""
IDX=0
for url in $URLS; do
    IDX=$((IDX + 1))
    name=$(basename "$url")
    log "Downloading (${IDX}/${PKG_COUNT}): ${name}"
    CURRENT_CMD="uclient-fetch -T 45 -O ${WORK_DIR}/${name} ${url}"
    if ! uclient-fetch -T 45 -O "${WORK_DIR}/${name}" "$url"; then
        err "Failed to download ${name} from ${url}"
    fi
    CURRENT_CMD=""
    SIZE_KB=$(( $(wc -c < "${WORK_DIR}/${name}") / 1024 ))
    log "Downloaded ${name} (${SIZE_KB} KB)"
    PKGS="${PKGS} ${WORK_DIR}/${name}"
done

step "Installing Yuroray packages and enabling services"

if [ "$PKG_MGR" = "apk" ]; then
    # shellcheck disable=SC2086
    run_cmd apk add --cache-dir "$CACHE_DIR" --allow-untrusted $PKGS
else
    # shellcheck disable=SC2086
    run_cmd opkg --cache "$CACHE_DIR" install --force-reinstall $PKGS
fi

log "Enabling and starting Yuroray services..."
run_cmd /etc/init.d/yuroray-state enable
run_cmd /etc/init.d/yuroray-state restart
run_cmd /etc/init.d/yuroray enable

log "Cleaning up temporary files (${WORK_DIR})..."
cleanup

log "Yuroray ${TAG_NAME:-} installed successfully! Open LuCI -> Services -> Yuroray."
