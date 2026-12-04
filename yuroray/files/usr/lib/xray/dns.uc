// Xray-core DNS configuration builder.
let common = require("core.common");
let core_ip = require("core.ip");
let domain_config = require("config.domain");

let as_string = common.as_string;
let list_option = common.list_option;
let option = common.option;

function map_query_strategy(strategy) {
    if (strategy == "ipv4_only")
        return "UseIPv4";
    if (strategy == "ipv6_only")
        return "UseIPv6";
    if (strategy == "prefer_ipv6")
        return "UseIP";
    return "UseIPv4";
}

function normalize_dns_address(raw) {
    let val = trim(as_string(raw));
    if (val == "")
        return "";
    // Xray supports plain IP, https://, https+local://, tcp://, quic+local://
    if (substr(val, 0, 6) == "udp://")
        return substr(val, 6);
    if (substr(val, 0, 6) == "tls://")
        return "tcp://" + substr(val, 6);
    return val;
}

function static_hosts(settings) {
    let hosts = {};
    let text = as_string(option(settings, "static_hosts_text", ""));
    for (let raw_line in split(text, "\n")) {
        let line = replace(as_string(raw_line), /\r/g, "");
        line = replace(line, /[[:space:]]*\/\/.*$/, "");
        line = trim(replace(line, /[[:space:]]*#.*$/, ""));
        if (line == "")
            continue;

        let fields = filter(split(line, /[[:space:]]+/), (f) => f != "");
        if (length(fields) < 2)
            return { unsupported: "static DNS record '" + line + "' must contain an address followed by at least one domain" };

        let address = fields[0];
        if (!core_ip.valid_ip(address))
            return { unsupported: "invalid address '" + address + "' in static DNS records" };

        for (let i = 1; i < length(fields); i++) {
            let domain = lc(trim(fields[i]));
            let ascii = domain_config.suffix_to_ascii(domain);
            if (ascii == null)
                return { unsupported: "invalid domain '" + fields[i] + "' in static DNS records" };
            if (hosts[ascii] == null)
                hosts[ascii] = [];
            if (index(hosts[ascii], address) < 0)
                push(hosts[ascii], address);
        }
    }
    return { hosts };
}

function build_dns_config(settings) {
    let servers = [];
    for (let srv in list_option(settings, "dns_server")) {
        let addr = normalize_dns_address(srv);
        if (addr != "")
            push(servers, addr);
    }
    if (length(servers) == 0)
        push(servers, "77.88.8.8");

    for (let srv in list_option(settings, "bootstrap_dns_server")) {
        let addr = normalize_dns_address(srv);
        if (addr != "" && index(servers, addr) < 0)
            push(servers, addr);
    }

    let parsed_hosts = static_hosts(settings);
    let dns = {
        servers,
        queryStrategy: map_query_strategy(option(settings, "dns_strategy", "prefer_ipv4")),
        disableCache: false,
        disableFallback: false
    };

    if (parsed_hosts.hosts && length(keys(parsed_hosts.hosts)) > 0)
        dns.hosts = parsed_hosts.hosts;

    return dns;
}

return {
    map_query_strategy,
    normalize_dns_address,
    static_hosts,
    build_dns_config
};
