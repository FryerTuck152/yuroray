#!/usr/bin/env ucode
// Config schema initialization and migration for Yuroray.

let common = require("core.common");
let uci_core = require("core.uci");
let constants = require("core.constants");

const CONFIG_NAME = constants.YURORAY_CONFIG_NAME;
const CURRENT_VERSION = "1.0.0";
const MIN_CONFIG_VERSION = "1.0.0";

const KNOWN_TYPES = [
    "settings",
    "section",
    "subscription_url",
    "section_interface",
    "connection_link",
    "urltest",
    "fallback_group",
    "fallback_level",
    "tunnel",
    "tunnel_peer"
];

function ensure_settings() {
    let settings = uci_core.get_all(CONFIG_NAME, "settings");
    let changed = false;
    if (settings == null) {
        uci_core.set_section(CONFIG_NAME + ".settings", "settings");
        settings = {};
        changed = true;
    }

    let defaults = {
        config_version: CURRENT_VERSION,
        dns_rewrite_ttl: "60",
        dns_strategy: "prefer_ipv4",
        dns_detour_enabled: "0",
        dns_timeout: "10s",
        enable_output_network_interface: "0",
        enable_badwan_interface_monitoring: "0",
        disable_quic: "0",
        bittorrent_direct: "0",
        enable_socks_proxy: "0",
        socks_proxy_port: "8080",
        list_update_enabled: "1",
        update_interval: "1d",
        latency_test_url: "https://www.gstatic.com/generate_204",
        download_lists_via_proxy: "0",
        unmatched_dns_mode: "yuroray",
        config_path: "/etc/xray/config.json",
        log_level: "warning",
        app_repo: constants.YURORAY_RELEASE_REPO
    };

    for (let key, val in defaults) {
        if (settings[key] == null || settings[key] == "") {
            uci_core.set(CONFIG_NAME + ".settings." + key, val);
            changed = true;
        }
    }

    // Remove legacy sing-box / YACD options if present.
    for (let legacy in [ "enable_yacd", "enable_yacd_wan_access", "yacd_secret_key", "cache_path", "unified_delay" ]) {
        if (settings[legacy] != null) {
            uci_core.delete(CONFIG_NAME + ".settings." + legacy);
            changed = true;
        }
    }

    if (changed)
        uci_core.commit(CONFIG_NAME);

    return changed;
}

function migrate() {
    ensure_settings();
    return 0;
}

if (ARGV[0] == "migrate")
    exit(migrate());

return {
    CURRENT_VERSION,
    MIN_CONFIG_VERSION,
    KNOWN_TYPES,
    ensure_settings,
    migrate
};
