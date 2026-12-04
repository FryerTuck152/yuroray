// Yuroray's own names, paths and marks; Xray-core configuration constants are in xray/constants.uc.

return {
    YURORAY_VERSION: "__COMPILED_VERSION_VARIABLE__",
    YURORAY_CONFIG_NAME: "yuroray",
    YURORAY_BIN: "/usr/bin/yuroray",
    YURORAY_SERVICE_INIT: "/etc/init.d/yuroray",
    YURORAY_START_PRIORITY: "99",
    YURORAY_RELEASE_REPO: "FryerTuck152/yuroray",
    YURORAY_LUCI_VIEW_DIR: "/www/luci-static/resources/view/yuroray",
    YURORAY_LUCI_I18N_DOMAIN: "yuroray",
    YURORAY_LOG_PATTERN: "^\\(yuroray\\|xray\\)\\|^procd: .*\\(yuroray\\|xray\\)",

    RT_TABLE_NAME: "yuroray",

    NFT_TABLE_NAME: "YurorayTable",
    NFT_LOCALV4_SET_NAME: "localv4",
    NFT_LOCALV6_SET_NAME: "localv6",
    NFT_INTERFACE_SET_NAME: "yuroray_interfaces",
    NFT_PAUSE_CHAIN_NAME: "capture_pause",
    NFT_FAKEIP_MARK: "0x04000000",
    NFT_OUTBOUND_MARK: "0x08000000",
    NFT_ROUTER_MARK: "0x10000000",
    NFT_DNS_REDIRECT_PRIORITY: -101,
    NFT_SYSTEM_DNS_REDIRECT_PRIORITY: -100,

    XRAY_REQUIRED_VERSION: "1.8.24",
    XRAY_RELEASE_REPO: "XTLS/Xray-core"
};
