include $(TOPDIR)/rules.mk

PKG_NAME:=yuroray

YURORAY_SOURCE_VERSION:=$(or $(YURORAY_PACKAGE_VERSION),$(YURORAY_VERSION))
YURORAY_HAS_RELEASE_VERSION:=$(if $(filter dev,$(YURORAY_SOURCE_VERSION)),,$(YURORAY_SOURCE_VERSION))
YURORAY_COMPILED_VERSION:=$(if $(YURORAY_HAS_RELEASE_VERSION),$(YURORAY_SOURCE_VERSION),$(or $(YURORAY_SOURCE_VERSION),dev))
YURORAY_RELEASE_VERSION_VALID:=$(if $(YURORAY_HAS_RELEASE_VERSION),$(shell printf '%s\n' '$(YURORAY_SOURCE_VERSION)' | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$$' && printf '1'),1)

ifeq ($(YURORAY_RELEASE_VERSION_VALID),)
$(error YURORAY_PACKAGE_VERSION and YURORAY_VERSION must use x.y.z format)
endif

PKG_VERSION:=$(or $(YURORAY_HAS_RELEASE_VERSION),1.0.0)
PKG_RELEASE:=1

PKG_MAINTAINER:=yuroray
PKG_LICENSE:=GPL-2.0-or-later

include $(INCLUDE_DIR)/package.mk

define Package/yuroray
	SECTION:=net
	CATEGORY:=Network
	DEPENDS:=+ca-bundle +ucode +ucode-mod-fs +ucode-mod-resolv +ucode-mod-socket +ucode-mod-ubus +ucode-mod-uloop +ucode-mod-uci +uclient-fetch +kmod-nft-tproxy +nftables +kmod-nft-nat +ip-tiny
	TITLE:=Yuroray Xray-core routing service for OpenWrt
	URL:=https://github.com/FryerTuck152/yuroray
	PKGARCH:=all
endef

define Package/yuroray/description
	Rule-based traffic routing on OpenWrt powered by Xray-core and nftables TPROXY
endef

define Build/Configure
endef

define Build/Compile
endef

define Package/yuroray/prerm
#!/usr/bin/ucode

if (getenv("IPKG_INSTROOT") == null || getenv("IPKG_INSTROOT") == "")
	system("/usr/bin/yuroray package_prerm " + (ARGV[0] || "") + " >/dev/null 2>&1");

exit(0);
endef

define Package/yuroray/postinst
#!/bin/sh

[ -n "$${IPKG_INSTROOT}" ] && exit 0
YURORAY_LIB=/usr/lib/yuroray ucode -L /usr/lib/yuroray /usr/lib/yuroray/config/migration.uc migrate || exit $$?
YURORAY_BYTECODE_VALIDATION_TTL=0 /usr/bin/yuroray package_postinst
endef

define Package/yuroray/conffiles
/etc/config/yuroray
endef

define Package/yuroray/install
	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/etc/init.d/yuroray $(1)/etc/init.d/yuroray
	$(INSTALL_BIN) ./files/etc/init.d/yuroray-state $(1)/etc/init.d/yuroray-state

	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_CONF) ./files/etc/config/yuroray $(1)/etc/config/yuroray
	$(INSTALL_DIR) $(1)/usr/share/yuroray
	$(INSTALL_DATA) ./files/etc/config/yuroray $(1)/usr/share/yuroray/default-config

	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) ./files/usr/bin/yuroray $(1)/usr/bin/yuroray

	$(INSTALL_DIR) $(1)/usr/lib/yuroray
	$(CP) ./files/usr/lib/. $(1)/usr/lib/yuroray/

	$(INSTALL_DIR) $(1)/usr/share/nftables.d/chain-pre/input
	$(INSTALL_DATA) ./files/usr/share/nftables.d/chain-pre/input/yuroray.nft $(1)/usr/share/nftables.d/chain-pre/input/yuroray.nft

	$(INSTALL_DIR) $(1)/lib/upgrade/keep.d
	$(INSTALL_DATA) ./files/lib/upgrade/keep.d/yuroray $(1)/lib/upgrade/keep.d/yuroray

	sed -i -e 's/__COMPILED_VERSION_VARIABLE__/$(YURORAY_COMPILED_VERSION)/g' $(1)/usr/lib/yuroray/core/constants.uc
endef

$(eval $(call BuildPackage,yuroray))
