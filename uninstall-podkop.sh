#!/bin/sh
# Complete uninstaller for Podkop & sing-box (OpenWrt 24.x opkg & 25.x apk)
set -eu

log() { printf '[uninstall-podkop] %s\n' "$*"; }

if command -v apk >/dev/null 2>&1; then
    PM="apk"
elif command -v opkg >/dev/null 2>&1; then
    PM="opkg"
else
    printf '[uninstall-podkop] ERROR: Neither apk nor opkg found\n' >&2
    exit 1
fi

log "Stopping Podkop services..."
for svc in podkop sing-box; do
    if [ -x "/etc/init.d/${svc}" ]; then
        "/etc/init.d/${svc}" stop >/dev/null 2>&1 || true
        "/etc/init.d/${svc}" disable >/dev/null 2>&1 || true
    fi
done

log "Removing Podkop packages (${PM})..."
PKGS="luci-i18n-podkop-ru luci-app-podkop luci-app-podkop-exp podkop podkop-exp sing-box"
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
nft delete table inet PodkopTable >/dev/null 2>&1 || true
if [ -f /etc/iproute2/rt_tables ]; then
    sed -i '/105 podkop/d' /etc/iproute2/rt_tables || true
    sed -i '/[[:space:]]podkop$/d' /etc/iproute2/rt_tables || true
fi

rm -rf \
    /etc/config/podkop \
    /etc/config/podkop-070 \
    /etc/config/podkop-opkg \
    /etc/config/podkop.apk-new \
    /etc/podkop \
    /etc/sing-box \
    /tmp/podkop \
    /tmp/sing-box \
    /var/run/podkop* \
    /usr/lib/podkop \
    /www/luci-static/resources/view/podkop

/etc/init.d/firewall restart >/dev/null 2>&1 || true
/etc/init.d/dnsmasq restart >/dev/null 2>&1 || true

log "Podkop has been completely removed."
