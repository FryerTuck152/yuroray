include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-yuroray

YURORAY_SOURCE_VERSION:=$(or $(YURORAY_PACKAGE_VERSION),$(YURORAY_VERSION))
YURORAY_HAS_RELEASE_VERSION:=$(if $(filter dev,$(YURORAY_SOURCE_VERSION)),,$(YURORAY_SOURCE_VERSION))
YURORAY_COMPILED_VERSION:=$(if $(YURORAY_HAS_RELEASE_VERSION),$(YURORAY_SOURCE_VERSION),$(or $(YURORAY_SOURCE_VERSION),dev))
YURORAY_RELEASE_VERSION_VALID:=$(if $(YURORAY_HAS_RELEASE_VERSION),$(shell printf '%s\n' '$(YURORAY_SOURCE_VERSION)' | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$$' && printf '1'),1)

ifeq ($(YURORAY_RELEASE_VERSION_VALID),)
$(error YURORAY_PACKAGE_VERSION and YURORAY_VERSION must use x.y.z format)
endif

PKG_VERSION:=$(or $(YURORAY_HAS_RELEASE_VERSION),1.0.0)
PKG_RELEASE:=1
PKG_PO_VERSION:=$(PKG_VERSION)

LUCI_TITLE:=LuCI Yuroray app
LUCI_DEPENDS:=+luci-base +yuroray
LUCI_PKGARCH:=all
LUCI_LANG.ru:=Русский (Russian)
LUCI_LANG.en:=English
LUCI_MAINTAINER:=yuroray
LUCI_DESCRIPTION:=Web interface for Yuroray (Xray-core)
LUCI_MINIFY_JS:=0

PKG_LICENSE:=GPL-2.0-or-later
LUCI_LANGUAGES:=en ru

define Build/Prepare/$(PKG_NAME)
	sed -i -e 's/__COMPILED_VERSION_VARIABLE__/$(YURORAY_COMPILED_VERSION)/g' $(PKG_BUILD_DIR)/htdocs/luci-static/resources/view/yuroray/main.js
endef

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
