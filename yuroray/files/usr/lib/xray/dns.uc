// Xray-core DNS configuration builder with FakeDNS support and deadlock-free bootstrap resolution.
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

function extract_url_host(addr) {
    let m = match(as_string(addr), /^[a-z0-9+.-]+:\/\/\[?([^\]:\/]+)\]?/i);
    if (!m)
        return "";
    let host = trim(m[1]);
    return core_ip.valid_ip(host) ? "" : lc(host);
}

function first_plain_ipv4(list) {
    for (let raw in list) {
        let addr = normalize_dns_address(raw);
        if (core_ip.ip_family(addr) == 4 && index(addr, "/") < 0)
            return addr;
    }
    return "";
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

// Builds Xray `dns` object.
// - `fakedns_domains`: domains matched by proxied/blocked sections that should resolve to FakeIP.
// - `bootstrap_domains`: proxy server hostnames that MUST resolve directly via bootstrap DNS (never FakeIP, never deadlock).
function build_dns_config(settings, fakedns_domains, bootstrap_domains) {
    let main_list = list_option(settings, "dns_server");
    let boot_list = list_option(settings, "bootstrap_dns_server");

    let boot_ip = first_plain_ipv4(boot_list) || first_plain_ipv4(main_list) || "77.88.8.8";
    let servers = [];

    // 1. Local router LAN domains go to local dnsmasq on 127.0.0.1 (marked with OUTBOUND_MARK via direct-out, so no redirect loop).
    push(servers, {
        address: "127.0.0.1",
        port: 53,
        domains: [ "domain:lan", "domain:local", "domain:home.arpa" ],
        skipFallback: true
    });

    // 2. Proxy server hostnames + DoH server hostnames MUST resolve directly via plain-IP bootstrap DNS.
    let direct_resolve_domains = [];
    let seen_direct = {};
    for (let host in (bootstrap_domains ?? [])) {
        host = lc(trim(as_string(host)));
        if (host != "" && !core_ip.valid_ip(host) && !seen_direct[host]) {
            seen_direct[host] = true;
            push(direct_resolve_domains, "full:" + host);
        }
    }
    for (let srv in main_list) {
        let host = extract_url_host(srv);
        if (host != "" && !seen_direct[host]) {
            seen_direct[host] = true;
            push(direct_resolve_domains, "full:" + host);
        }
    }
    if (length(direct_resolve_domains) > 0) {
        push(servers, {
            address: boot_ip,
            port: 53,
            domains: direct_resolve_domains,
            skipFallback: false
        });
    }

    // 3. FakeDNS ONLY for domains matched by proxied/blocked sections so nftables captures them via 198.18.0.0/16.
    if (type(fakedns_domains) == "array" && length(fakedns_domains) > 0) {
        push(servers, {
            address: "fakedns",
            domains: fakedns_domains
        });
    }

    // 4. Configured main DNS servers
    let seen_srv = {};
    for (let srv in main_list) {
        let addr = normalize_dns_address(srv);
        if (addr != "" && !seen_srv[addr]) {
            seen_srv[addr] = true;
            push(servers, addr);
        }
    }

    // 5. Bootstrap DNS servers as fallback (guarantees DNS survives even if DoH servers are blocked by ISP)
    for (let srv in boot_list) {
        let addr = normalize_dns_address(srv);
        if (addr != "" && !seen_srv[addr]) {
            seen_srv[addr] = true;
            push(servers, addr);
        }
    }
    if (!seen_srv[boot_ip])
        push(servers, boot_ip);

    let parsed_hosts = static_hosts(settings);
    let dns = {
        tag: "dns-internal",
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
    first_plain_ipv4,
    static_hosts,
    build_dns_config
};
