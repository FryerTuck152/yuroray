// Xray-core runtime constants for Yuroray.
const core_constants = require("core.constants");

const TPROXY_INBOUND_TAG = "tproxy-in";
const TPROXY_INBOUND_ADDRESS = "0.0.0.0";
const TPROXY_INBOUND6_TAG = "tproxy6-in";
const TPROXY_INBOUND6_ADDRESS = "::1";
const TPROXY_INBOUND_PORT = 1602;

const DNS_INBOUND_TAG = "dns-in";
const DNS_INBOUND_ADDRESS = "127.0.0.42";
const DNS_INBOUND_PORT = 53;
const SOURCE_DNS_INBOUND_TAG = "source-dns-in";
const SOURCE_DNS_INBOUND_ADDRESS = "::";
const SOURCE_DNS_INBOUND_PORT = 1603;

const SYSTEM_TPROXY_INBOUND_TAG = "system-in";
const SYSTEM_TPROXY_INBOUND6_TAG = "system6-in";
const SYSTEM_TPROXY_INBOUND_PORT = 1604;
const SYSTEM_DNS_INBOUND_TAG = "system-dns-in";
const SYSTEM_DNS_INBOUND_ADDRESS = "::";
const SYSTEM_DNS_INBOUND_PORT = 1605;

const XRAY_API_TAG = "api";
const XRAY_API_INBOUND_TAG = "api-in";
const XRAY_API_ADDRESS = "127.0.0.1";
const XRAY_API_PORT = 10085;

// SOCKS5 proxy on port 8080 (HTTP/HTTPS proxy intentionally omitted per user requirement).
const SOCKS_PROXY_INBOUND_TAG = "socks-proxy-in";
const SOCKS_PROXY_ADDRESS = "0.0.0.0";
const SOCKS_PROXY_DEFAULT_PORT = 8080;

const DIRECT_OUTBOUND_TAG = "direct-out";
const BLOCK_OUTBOUND_TAG = "block-out";
const DNS_OUTBOUND_TAG = "dns-out";

// Mark Xray puts on its own outbound sockets so nftables bypasses TPROXY for them.
const OUTBOUND_MARK = hex(core_constants.NFT_OUTBOUND_MARK);

const FAKEIP_INET4_RANGE = "198.18.0.0/16";
const FAKEIP_INET6_RANGE = "2001:2::/112";

const CHECK_PROXY_IP_DOMAIN = "api.ipify.org";
const FAKEIP_TEST_DOMAIN = "fakeip.yuroray.local";
const DEFAULT_CONFIG_PATH = "/etc/xray/config.json";
const RUNTIME_DIR = "/var/run/yuroray";
const SUBSCRIPTIONS_CACHE_DIR = "/var/run/yuroray/subscriptions";
const RULESETS_CACHE_DIR = "/var/run/yuroray/rulesets";
const RUNTIME_META_PATH = "/var/run/yuroray/runtime_meta.json";
const SELECTED_NODES_PATH = "/etc/yuroray/selected_nodes.json";
const NODE_OVERRIDES_PATH = "/etc/yuroray/node_overrides.json";
const LATENCIES_CACHE_PATH = "/var/run/yuroray/latencies.json";

const SUPPORTED_PROTOCOLS = [
    "vless", "vmess", "trojan", "shadowsocks", "wireguard", "socks", "http", "freedom", "blackhole"
];

const LINK_SCHEME_OUTBOUND_TYPES = {
    "vless": "vless",
    "vmess": "vmess",
    "trojan": "trojan",
    "ss": "shadowsocks",
    "socks": "socks",
    "socks5": "socks",
    "socks5h": "socks",
    "http": "http",
    "https": "http"
};

function as_string(value) {
    return value == null ? "" : "" + value;
}

function config_path(settings) {
    let p = trim(as_string(settings?.config_path));
    return p != "" ? p : DEFAULT_CONFIG_PATH;
}

function outbound_tag(display_name) {
    return "sec-" + replace(as_string(display_name), /[^A-Za-z0-9_.-]/g, "_");
}

function child_tag(section_display_name, child_display_name) {
    return outbound_tag(section_display_name) + "::" + replace(as_string(child_display_name), /[^A-Za-z0-9_.-]/g, "_");
}

return {
    TPROXY_INBOUND_TAG,
    TPROXY_INBOUND_ADDRESS,
    TPROXY_INBOUND6_TAG,
    TPROXY_INBOUND6_ADDRESS,
    TPROXY_INBOUND_PORT,
    DNS_INBOUND_TAG,
    DNS_INBOUND_ADDRESS,
    DNS_INBOUND_PORT,
    SOURCE_DNS_INBOUND_TAG,
    SOURCE_DNS_INBOUND_ADDRESS,
    SOURCE_DNS_INBOUND_PORT,
    SYSTEM_TPROXY_INBOUND_TAG,
    SYSTEM_TPROXY_INBOUND6_TAG,
    SYSTEM_TPROXY_INBOUND_PORT,
    SYSTEM_DNS_INBOUND_TAG,
    SYSTEM_DNS_INBOUND_ADDRESS,
    SYSTEM_DNS_INBOUND_PORT,
    XRAY_API_TAG,
    XRAY_API_INBOUND_TAG,
    XRAY_API_ADDRESS,
    XRAY_API_PORT,
    SOCKS_PROXY_INBOUND_TAG,
    SOCKS_PROXY_ADDRESS,
    SOCKS_PROXY_DEFAULT_PORT,
    DIRECT_OUTBOUND_TAG,
    BLOCK_OUTBOUND_TAG,
    DNS_OUTBOUND_TAG,
    OUTBOUND_MARK,
    FAKEIP_INET4_RANGE,
    FAKEIP_INET6_RANGE,
    CHECK_PROXY_IP_DOMAIN,
    FAKEIP_TEST_DOMAIN,
    DEFAULT_CONFIG_PATH,
    RUNTIME_DIR,
    SUBSCRIPTIONS_CACHE_DIR,
    RULESETS_CACHE_DIR,
    RUNTIME_META_PATH,
    SELECTED_NODES_PATH,
    NODE_OVERRIDES_PATH,
    LATENCIES_CACHE_PATH,
    SUPPORTED_PROTOCOLS,
    LINK_SCHEME_OUTBOUND_TYPES,
    config_path,
    outbound_tag,
    child_tag
};
