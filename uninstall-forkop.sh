#!/bin/sh
# Complete uninstaller for Forkop, LuCI app, sing-box-forkop, logs, caches and leftovers (OpenWrt 24/25)
set -eu

log() { printf '[uninstall-forkop] %s\n' "$*"; }

if command -v apk >/dev/null 2>&1; then
    PM="apk"
elif command -v opkg >/dev/null 2>&1; then
    PM="opkg"
else
    printf '[uninstall-forkop] ERROR: Neither apk nor opkg found\n' >&2
    exit 1
fi

log "Stopping and disabling Forkop & sing-box services..."
for svc in forkop forkop-state sing-box; do
    if [ -x "/etc/init.d/${svc}" ]; then
        "/etc/init.d/${svc}" stop >/dev/null 2>&1 || true
        "/etc/init.d/${svc}" disable >/dev/null 2>&1 || true
    fi
done
killall -q sing-box 2>/dev/null || true

log "Removing Forkop & sing-box packages (${PM})..."
PKGS="luci-i18n-forkop-ru luci-app-forkop forkop sing-box-forkop sing-box"
if [ "$PM" = "apk" ]; then
    for p in $PKGS; do
        apk info -e "$p" >/dev/null 2>&1 && apk del "$p" || true
    done
else
    for p in $PKGS; do
        opkg list-installed | grep -q "^${p} " && opkg remove --force-depends "$p" || true
    done
fi

log "Cleaning up nftables, routing tables and cron jobs..."
nft delete table inet ForkopTable >/dev/null 2>&1 || true
if [ -f /etc/iproute2/rt_tables ]; then
    sed -i '/[[:space:]]forkop$/d' /etc/iproute2/rt_tables || true
fi
if [ -f /etc/crontabs/root ]; then
    sed -i '/forkop/d' /etc/crontabs/root || true
    /etc/init.d/cron restart >/dev/null 2>&1 || true
fi

log "Removing all remaining configs, binaries, LuCI files, logs and caches..."
rm -rf \
    /etc/init.d/forkop \
    /etc/init.d/forkop-state \
    /etc/rc.d/*forkop* \
    /etc/config/forkop \
    /etc/config/forkop-opkg \
    /etc/config/forkop.apk-new \
    /etc/config/sing-box* \
    /etc/forkop \
    /etc/sing-box \
    /etc/uci-defaults/*forkop* \
    /usr/bin/forkop \
    /usr/bin/sing-box \
    /usr/lib/forkop \
    /usr/share/forkop \
    /usr/share/sing-box-forkop \
    /usr/share/sing-box \
    /usr/share/nftables.d/chain-pre/input/forkop.nft \
    /lib/upgrade/keep.d/forkop \
    /usr/share/luci/menu.d/luci-app-forkop.json \
    /usr/share/rpcd/acl.d/luci-app-forkop.json \
    /usr/lib/lua/luci/i18n/forkop*.lmo \
    /www/luci-static/resources/view/forkop \
    /var/run/forkop* \
    /var/run/sing-box* \
    /var/lock/forkop* \
    /tmp/forkop* \
    /tmp/sing-box \
    /tmp/luci-indexcache* \
    /tmp/luci-modulecache

/etc/init.d/rpcd restart >/dev/null 2>&1 || true
/etc/init.d/firewall restart >/dev/null 2>&1 || true
/etc/init.d/dnsmasq restart >/dev/null 2>&1 || true

log "Forkop, LuCI app and sing-box core have been completely removed."
