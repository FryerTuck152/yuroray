#!/bin/sh
# Complete uninstaller for Forkop & sing-box-forkop (OpenWrt 24.x opkg & 25.x apk)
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

log "Stopping Forkop services..."
for svc in forkop forkop-state sing-box; do
    if [ -x "/etc/init.d/${svc}" ]; then
        "/etc/init.d/${svc}" stop >/dev/null 2>&1 || true
        "/etc/init.d/${svc}" disable >/dev/null 2>&1 || true
    fi
done

log "Removing Forkop packages (${PM})..."
PKGS="luci-i18n-forkop-ru luci-app-forkop forkop sing-box-forkop"
if [ "$PM" = "apk" ]; then
    for p in $PKGS; do
        apk info -e "$p" >/dev/null 2>&1 && apk del "$p" || true
    done
else
    for p in $PKGS; do
        opkg list-installed | grep -q "^${p} " && opkg remove --force-depends "$p" || true
    done
fi

log "Cleaning up nftables, routing tables, configs and cache..."
nft delete table inet ForkopTable >/dev/null 2>&1 || true
if [ -f /etc/iproute2/rt_tables ]; then
    sed -i '/[[:space:]]forkop$/d' /etc/iproute2/rt_tables || true
fi

rm -rf \
    /etc/config/forkop \
    /etc/config/forkop-opkg \
    /etc/config/forkop.apk-new \
    /etc/forkop \
    /etc/sing-box \
    /tmp/sing-box \
    /tmp/forkop* \
    /var/run/forkop* \
    /usr/share/forkop \
    /usr/share/sing-box-forkop \
    /usr/share/nftables.d/chain-pre/input/forkop.nft \
    /lib/upgrade/keep.d/forkop \
    /www/luci-static/resources/view/forkop

/etc/init.d/firewall restart >/dev/null 2>&1 || true
/etc/init.d/dnsmasq restart >/dev/null 2>&1 || true

log "Forkop has been completely removed."
