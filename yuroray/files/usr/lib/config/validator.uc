// Lightweight UCI config validator for Yuroray (Xray-core).
let core_common = require("core.common");
let core_url = require("core.url");
let core_ip = require("core.ip");
let uci_core = require("core.uci");
let constants = require("core.constants");
let connections = require("config.connections");
let xray_constants = require("xray.constants");
let runtime_dns = require("xray.dns");

let as_string = core_common.as_string;
let option = core_common.option;
let list_option = core_common.list_option;
let bool_option = core_common.bool_option;

const CONFIG_NAME = constants.YURORAY_CONFIG_NAME;
const VALID_LOG_LEVELS = { debug: true, info: true, warning: true, error: true, none: true };

function validate_settings(settings, errors) {
    let dns_servers = list_option(settings, "dns_server");
    if (length(dns_servers) == 0)
        push(errors, "At least one main DNS server is required");

    let bootstrap = list_option(settings, "bootstrap_dns_server");
    if (length(bootstrap) == 0)
        push(errors, "At least one bootstrap DNS server is required");

    let log_level = option(settings, "log_level", "warning");
    if (!VALID_LOG_LEVELS[log_level])
        push(errors, "Invalid Xray log level: " + log_level);

    if (bool_option(settings, "enable_socks_proxy", false)) {
        let port = int(option(settings, "socks_proxy_port", "8080"));
        if (port < 1 || port > 65535)
            push(errors, "Invalid SOCKS5 proxy port: " + port);
        let user = trim(option(settings, "socks_proxy_username", ""));
        let pass = trim(option(settings, "socks_proxy_password", ""));
        if ((user != "" && pass == "") || (user == "" && pass != ""))
            push(errors, "Both SOCKS5 username and password must be set together (or both left empty)");
    }

    let test_url = option(settings, "latency_test_url", "");
    if (test_url != "" && !core_url.valid_http_url(test_url))
        push(errors, "Invalid latency test URL: " + test_url);

    let threshold = trim(option(settings, "high_latency_threshold", ""));
    if (threshold != "" && (match(threshold, /^[0-9]+$/) == null || int(threshold) < 1))
        push(errors, "Invalid high latency threshold: " + threshold);

    let hosts_check = runtime_dns.static_hosts(settings);
    if (hosts_check && hosts_check.unsupported)
        push(errors, hosts_check.unsupported);
}

function validate_sections(sections, errors) {
    let seen_names = {};
    for (let sec in sections) {
        let name = sec[".name"];
        let display = connections.section_display_name(sec);
        if (seen_names[display])
            push(errors, "Duplicate section name: " + display);
        seen_names[display] = true;

        if (!bool_option(sec, "enabled", true))
            continue;

        let links = connections.connection_links(sec);
        for (let item in links) {
            let link = trim(option(item, "uri", "")) || trim(option(item, "link", ""));
            if (link == "")
                continue;
            let scheme = lc(split(link, "://")[0] || "");
            if (scheme != "" && !xray_constants.LINK_SCHEME_OUTBOUND_TYPES[scheme])
                push(errors, "Section '" + display + "': protocol '" + scheme + "' is not supported by Xray-core");
        }
    }
}

function validate() {
    let errors = [];
    let settings = uci_core.get_all(CONFIG_NAME, "settings") ?? {};
    let sections = uci_core.section_objects(CONFIG_NAME, "section");

    validate_settings(settings, errors);
    validate_sections(sections, errors);

    return {
        ok: length(errors) == 0,
        errors
    };
}

function assert_valid() {
    let res = validate();
    if (!res.ok)
        die(join("; ", res.errors));
    return true;
}

return {
    validate,
    assert_valid
};
