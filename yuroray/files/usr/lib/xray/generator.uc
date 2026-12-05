// Generates Xray-core config.json and runtime_meta.json (preserving strict per-subscription grouping).
let fs = require("fs");
let common = require("core.common");
let core_ip = require("core.ip");
let memory = require("core.memory");
let uci_core = require("core.uci");
let constants = require("core.constants");
let connections = require("config.connections");
let xray_constants = require("xray.constants");
let xray_dns = require("xray.dns");
let link_parser = require("xray.link_parser");
let subscriptions = require("xray.subscriptions");
let rulesets = require("xray.rulesets");
let nft_state = require("nft.state");

let as_string = common.as_string;
let option = common.option;
let list_option = common.list_option;
let bool_option = common.bool_option;

const CONFIG_NAME = constants.YURORAY_CONFIG_NAME;

function read_selected_nodes() {
    let data = common.read_json_file(xray_constants.SELECTED_NODES_PATH);
    return type(data) == "object" ? data : {};
}

function read_node_overrides() {
    let data = common.read_json_file(xray_constants.NODE_OVERRIDES_PATH);
    return type(data) == "object" ? data : {};
}

function apply_node_override(ob, overrides) {
    let ov = overrides?.[ob.tag];
    if (type(ov) != "object" || type(ov.protocol) != "string" || ov.protocol == "")
        return ob;
    let merged = { ...ov, tag: ob.tag };
    if (type(merged.streamSettings) != "object")
        merged.streamSettings = {};
    if (type(merged.streamSettings.sockopt) != "object")
        merged.streamSettings.sockopt = {};
    if (merged.streamSettings.sockopt.mark == null)
        merged.streamSettings.sockopt.mark = xray_constants.OUTBOUND_MARK;
    return merged;
}

function has_ipv6_loopback() {
    let ifaces = nft_state.ipv6_interfaces() ?? [];
    return index(ifaces, "lo") >= 0;
}

function outbound_host(ob) {
    if (type(ob) != "object" || type(ob.settings) != "object")
        return "";
    let s = ob.settings;
    if (type(s.vnext) == "array" && length(s.vnext) > 0 && s.vnext[0]?.address)
        return as_string(s.vnext[0].address);
    if (type(s.servers) == "array" && length(s.servers) > 0 && s.servers[0]?.address)
        return as_string(s.servers[0].address);
    if (s.address)
        return as_string(s.address);
    return "";
}

function make_inbounds(settings, use_fakedns, dns_fallback_ip) {
    let ipv6_lo = has_ipv6_loopback();
    let dest_override = use_fakedns
        ? [ "http", "tls", "quic", "fakedns" ]
        : [ "http", "tls", "quic" ];
    let sniffing = {
        enabled: true,
        destOverride: dest_override,
        routeOnly: !use_fakedns
    };

    let inbounds = [
        {
            tag: xray_constants.XRAY_API_INBOUND_TAG,
            listen: xray_constants.XRAY_API_ADDRESS,
            port: xray_constants.XRAY_API_PORT,
            protocol: "dokodemo-door",
            settings: { address: xray_constants.XRAY_API_ADDRESS }
        },
        {
            tag: xray_constants.TPROXY_INBOUND_TAG,
            listen: xray_constants.TPROXY_INBOUND_ADDRESS,
            port: xray_constants.TPROXY_INBOUND_PORT,
            protocol: "dokodemo-door",
            settings: {
                network: "tcp,udp",
                followRedirect: true
            },
            sniffing,
            streamSettings: {
                sockopt: { tproxy: "tproxy" }
            }
        },
        {
            // Must bind 0.0.0.0 (not 127.0.0.1) so nft `tproxy ip to :1604` matches the socket.
            tag: xray_constants.SYSTEM_TPROXY_INBOUND_TAG,
            listen: "0.0.0.0",
            port: xray_constants.SYSTEM_TPROXY_INBOUND_PORT,
            protocol: "dokodemo-door",
            settings: {
                network: "tcp,udp",
                followRedirect: true
            },
            sniffing,
            streamSettings: {
                sockopt: { tproxy: "tproxy" }
            }
        },
        {
            tag: xray_constants.SOURCE_DNS_INBOUND_TAG,
            listen: ipv6_lo ? xray_constants.SOURCE_DNS_INBOUND_ADDRESS : "0.0.0.0",
            port: xray_constants.SOURCE_DNS_INBOUND_PORT,
            protocol: "dokodemo-door",
            settings: {
                address: dns_fallback_ip,
                port: 53,
                network: "tcp,udp"
            }
        },
        {
            tag: xray_constants.SYSTEM_DNS_INBOUND_TAG,
            listen: ipv6_lo ? xray_constants.SYSTEM_DNS_INBOUND_ADDRESS : "0.0.0.0",
            port: xray_constants.SYSTEM_DNS_INBOUND_PORT,
            protocol: "dokodemo-door",
            settings: {
                address: dns_fallback_ip,
                port: 53,
                network: "tcp,udp"
            }
        }
    ];

    if (ipv6_lo) {
        push(inbounds, {
            tag: xray_constants.TPROXY_INBOUND6_TAG,
            listen: xray_constants.TPROXY_INBOUND6_ADDRESS,
            port: xray_constants.TPROXY_INBOUND_PORT,
            protocol: "dokodemo-door",
            settings: {
                network: "tcp,udp",
                followRedirect: true
            },
            sniffing,
            streamSettings: {
                sockopt: { tproxy: "tproxy" }
            }
        });
        push(inbounds, {
            tag: xray_constants.SYSTEM_TPROXY_INBOUND6_TAG,
            listen: xray_constants.TPROXY_INBOUND6_ADDRESS,
            port: xray_constants.SYSTEM_TPROXY_INBOUND_PORT,
            protocol: "dokodemo-door",
            settings: {
                network: "tcp,udp",
                followRedirect: true
            },
            sniffing,
            streamSettings: {
                sockopt: { tproxy: "tproxy" }
            }
        });
    }

    // Optional SOCKS5 proxy on port 8080 (no HTTP/HTTPS proxy per user spec).
    if (bool_option(settings, "enable_socks_proxy", false)) {
        let port = int(option(settings, "socks_proxy_port", "" + xray_constants.SOCKS_PROXY_DEFAULT_PORT));
        if (port <= 0 || port > 65535)
            port = xray_constants.SOCKS_PROXY_DEFAULT_PORT;

        let user = trim(option(settings, "socks_proxy_username", ""));
        let pass = trim(option(settings, "socks_proxy_password", ""));
        let socks_settings = {
            auth: (user != "" && pass != "") ? "password" : "noauth",
            udp: true
        };
        if (user != "" && pass != "")
            socks_settings.accounts = [ { user, pass } ];

        push(inbounds, {
            tag: xray_constants.SOCKS_PROXY_INBOUND_TAG,
            listen: xray_constants.SOCKS_PROXY_ADDRESS,
            port,
            protocol: "socks",
            settings: socks_settings
        });
    }

    return inbounds;
}

function match_regex_safe(text, pattern) {
    if (!pattern || pattern == "")
        return false;
    try {
        return match(text, regexp(pattern)) != null;
    }
    catch (e) {
        return false;
    }
}

function match_fallback_level_tags(fg_id, lvl_id, section_nodes, used_tags) {
    let mode = connections.fallback_level_mode(fg_id, lvl_id);
    if (mode == "direct")
        return [ xray_constants.DIRECT_OUTBOUND_TAG ];

    let inc_names = connections.fallback_level_include_outbounds(fg_id, lvl_id);
    let inc_re = connections.fallback_level_include_regex(fg_id, lvl_id);
    let exc_names = connections.fallback_level_exclude_outbounds(fg_id, lvl_id);
    let exc_re = connections.fallback_level_exclude_regex(fg_id, lvl_id);
    let exc_types = map(connections.fallback_level_exclude_types(fg_id, lvl_id), (t) => lc(as_string(t)));

    let inc_set = {};
    for (let n in inc_names) inc_set[n] = true;
    let exc_set = {};
    for (let n in exc_names) exc_set[n] = true;

    let result = [];
    for (let node in section_nodes) {
        if (exc_set[node.name] || index(exc_types, lc(node.protocol)) >= 0 || match_regex_safe(node.name, exc_re))
            continue;
        if (mode == "include") {
            if (!inc_set[node.name] && !match_regex_safe(node.name, inc_re))
                continue;
        }
        else if (mode == "all") {
            if (used_tags[node.tag])
                continue;
        }
        push(result, node.tag);
        used_tags[node.tag] = true;
    }
    return result;
}

function build_section_outbounds(sec, settings, outbounds, selected_map, bootstrap_hosts, overrides, balancers, observatory_subjects) {
    let sec_id = sec[".name"];
    let sec_name = connections.section_display_name(sec);
    let sec_tag = xray_constants.outbound_tag(sec_name);
    let groups = [];
    let all_section_tags = [];
    let section_nodes = [];
    let balancer_tags = {};

    // 1. Per-subscription groups (strictly separated, never mixed!)
    let subs = connections.subscription_urls(sec);
    for (let s_idx = 0; s_idx < length(subs); s_idx++) {
        let sub = subs[s_idx];
        let sub_id = sub[".name"] || (sec_id + "_sub_" + s_idx);
        let sub_url = trim(option(sub, "url", ""));
        let sub_label = trim(option(sub, "tag", "")) || trim(option(sub, "name", "")) || ("Subscription " + (s_idx + 1));

        let cached = subscriptions.read_cached(sub_id);
        if (cached == null && sub_url != "") {
            let fetched = subscriptions.fetch_subscription(sub_id, sub_url, settings, list_option(sub, "header"));
            if (fetched.ok)
                cached = fetched.record;
        }

        let group_nodes = [];
        if (cached && type(cached.nodes) == "array") {
            if (cached.title && cached.title != "" && trim(option(sub, "tag", "")) == "")
                sub_label = cached.title;

            for (let n_idx = 0; n_idx < length(cached.nodes); n_idx++) {
                let item = cached.nodes[n_idx];
                let node_tag = sec_tag + "::sub" + s_idx + "::n" + n_idx;
                let ob = apply_node_override({ ...item.outbound, tag: node_tag }, overrides);
                push(outbounds, ob);
                push(all_section_tags, node_tag);
                if (bootstrap_hosts) {
                    let h = outbound_host(ob);
                    if (h != "" && !core_ip.valid_ip(h))
                        push(bootstrap_hosts, h);
                }
                let meta_node = {
                    tag: node_tag,
                    name: item.name,
                    protocol: ob.protocol || item.protocol,
                    link: item.link
                };
                push(group_nodes, meta_node);
                push(section_nodes, meta_node);
            }
        }

        push(groups, {
            id: sub_id,
            kind: "subscription",
            name: sub_label,
            url: sub_url,
            updated_at: cached?.updated_at ?? 0,
            userinfo: cached?.userinfo ?? {},
            nodes: group_nodes
        });
    }

    // 2. Manual links & JSON outbounds (separate group from subscriptions)
    let manual_nodes = [];
    let links = connections.connection_links(sec);
    for (let l_idx = 0; l_idx < length(links); l_idx++) {
        let item = links[l_idx];
        let uri = trim(option(item, "uri", "")) || trim(option(item, "link", ""));
        if (uri == "")
            continue;
        let node_tag = sec_tag + "::manual::l" + l_idx;
        let parsed = link_parser.parse_uri(uri, node_tag);
        if (parsed == null || parsed.unsupported)
            continue;
        let custom_name = trim(option(item, "name", ""));
        let ob = apply_node_override(parsed.outbound, overrides);
        push(outbounds, ob);
        push(all_section_tags, node_tag);
        if (bootstrap_hosts) {
            let h = outbound_host(ob);
            if (h != "" && !core_ip.valid_ip(h))
                push(bootstrap_hosts, h);
        }
        let meta_node = {
            tag: node_tag,
            name: custom_name != "" ? custom_name : parsed.name,
            protocol: ob.protocol || parsed.protocol,
            link: parsed.link
        };
        push(manual_nodes, meta_node);
        push(section_nodes, meta_node);
    }

    // Custom JSON outbounds
    let json_items = connections.outbound_jsons(sec);
    if (length(json_items) == 0)
        json_items = list_option(sec, "outbound_json");
    for (let j_idx = 0; j_idx < length(json_items); j_idx++) {
        let obj = common.parse_json(json_items[j_idx]);
        if (type(obj) != "object" || !obj.protocol)
            continue;
        let node_tag = sec_tag + "::json::j" + j_idx;
        let display = trim(as_string(obj.tag)) != "" ? trim(as_string(obj.tag)) : ("JSON #" + (j_idx + 1));
        obj.tag = node_tag;
        if (type(obj.streamSettings) != "object")
            obj.streamSettings = {};
        if (type(obj.streamSettings.sockopt) != "object")
            obj.streamSettings.sockopt = {};
        obj.streamSettings.sockopt.mark = xray_constants.OUTBOUND_MARK;
        obj = apply_node_override(obj, overrides);

        push(outbounds, obj);
        push(all_section_tags, node_tag);
        if (bootstrap_hosts) {
            let h = outbound_host(obj);
            if (h != "" && !core_ip.valid_ip(h))
                push(bootstrap_hosts, h);
        }
        let meta_node = {
            tag: node_tag,
            name: display,
            protocol: obj.protocol,
            link: ""
        };
        push(manual_nodes, meta_node);
        push(section_nodes, meta_node);
    }

    if (length(manual_nodes) > 0) {
        push(groups, {
            id: sec_id + "_manual",
            kind: "manual",
            name: "Manual",
            updated_at: 0,
            userinfo: {},
            nodes: manual_nodes
        });
    }

    // 3. Fallback groups (Xray balancers)
    let fallback_nodes = [];
    for (let fg_id in connections.fallback_groups(sec)) {
        let fg_name = connections.fallback_group_display_name(sec, fg_id);
        let fg_tag = sec_tag + "::fallback::" + fg_id;
        let levels = connections.fallback_levels(fg_id);
        let used_tags = {};
        let level_tag_lists = [];
        for (let lvl_id in levels) {
            let tags = match_fallback_level_tags(fg_id, lvl_id, section_nodes, used_tags);
            if (length(tags) > 0)
                push(level_tag_lists, tags);
        }
        if (length(level_tag_lists) == 0)
            continue;

        let all_fb_tags = [];
        for (let t_list in level_tag_lists)
            for (let t in t_list)
                if (index(all_fb_tags, t) < 0)
                    push(all_fb_tags, t);

        let fb_strategy = option(settings, "fallback_strategy", "least_ping");
        let fb_limit_enabled = bool_option(settings, "fallback_ping_limit_enabled", false);
        let fb_limit = int(option(settings, "fallback_ping_limit", "100"));

        let primary_tags = level_tag_lists[0];
        let fallback_tag = length(level_tag_lists) > 1 ? level_tag_lists[1][0] : "";

        if (fb_strategy == "failover") {
            primary_tags = [ all_fb_tags[0] ];
            fallback_tag = length(all_fb_tags) > 1 ? all_fb_tags[1] : "";
        }
        else if (fb_limit_enabled && fb_limit > 0) {
            let latencies = common.read_json_file(xray_constants.LATENCIES_CACHE_PATH);
            if (type(latencies) == "object") {
                let within_limit = [];
                let over_limit = [];
                for (let t in primary_tags) {
                    let d = latencies[t]?.delay;
                    if (d != null && d > 0 && d <= fb_limit)
                        push(within_limit, t);
                    else
                        push(over_limit, t);
                }
                if (length(within_limit) > 0) {
                    primary_tags = within_limit;
                    if (fallback_tag == "" && length(over_limit) > 0)
                        fallback_tag = over_limit[0];
                }
            }
        }

        let balancer = {
            tag: fg_tag,
            selector: primary_tags,
            strategy: { type: "leastPing" }
        };
        if (fallback_tag != "")
            balancer.fallbackTag = fallback_tag;
        if (balancers)
            push(balancers, balancer);
        if (observatory_subjects) {
            for (let t_list in level_tag_lists)
                for (let t in t_list)
                    if (t != xray_constants.DIRECT_OUTBOUND_TAG && index(observatory_subjects, t) < 0)
                        push(observatory_subjects, t);
        }
        balancer_tags[fg_tag] = true;
        push(all_section_tags, fg_tag);
        push(fallback_nodes, {
            tag: fg_tag,
            name: fg_name,
            protocol: "fallback",
            link: "",
            is_balancer: true
        });
    }

    if (length(fallback_nodes) > 0) {
        push(groups, {
            id: sec_id + "_fallback",
            kind: "manual",
            name: "Fallback",
            updated_at: 0,
            userinfo: {},
            nodes: fallback_nodes
        });
    }

    let selected = selected_map[sec_id] || "";
    if (selected != "" && index(all_section_tags, selected) < 0)
        selected = "";
    if (selected == "" && length(all_section_tags) > 0)
        selected = all_section_tags[0];

    return {
        id: sec_id,
        name: sec_name,
        tag: sec_tag,
        action: option(sec, "action", "connection"),
        selected_tag: selected,
        all_tags: all_section_tags,
        balancer_tags,
        groups
    };
}

function add_scoped_rule(routing_rules, base_rule, sources, dst_ports) {
    // LAN clients matched by source_ip_cidr (or all clients if unselected)
    if (!sources.selected || length(sources.ips) > 0) {
        let r = { ...base_rule };
        if (length(sources.ips) > 0)
            r.source = sources.ips;
        if (dst_ports != "")
            r.port = dst_ports;
        push(routing_rules, r);
    }
    // Router's own traffic when @system is explicitly selected alongside specific LAN IPs
    if (sources.selected && sources.system && length(sources.ips) > 0) {
        let r = {
            ...base_rule,
            inboundTag: [ xray_constants.SYSTEM_TPROXY_INBOUND_TAG, xray_constants.SYSTEM_TPROXY_INBOUND6_TAG ]
        };
        if (dst_ports != "")
            r.port = dst_ports;
        push(routing_rules, r);
    }
    else if (sources.selected && sources.system && length(sources.ips) == 0) {
        let r = {
            ...base_rule,
            inboundTag: [ xray_constants.SYSTEM_TPROXY_INBOUND_TAG, xray_constants.SYSTEM_TPROXY_INBOUND6_TAG ]
        };
        if (dst_ports != "")
            r.port = dst_ports;
        push(routing_rules, r);
    }
}

function generate() {
    connections.load();
    let settings = uci_core.get_all(CONFIG_NAME, "settings") ?? {};
    let sections = uci_core.section_objects(CONFIG_NAME, "section");
    let selected_map = read_selected_nodes();
    let overrides = read_node_overrides();
    let balancers = [];
    let observatory_subjects = [];

    // Core system outbounds FIRST so default outbound is ALWAYS direct (with OUTBOUND_MARK to avoid TPROXY loop)
    let outbounds = [
        {
            tag: xray_constants.DIRECT_OUTBOUND_TAG,
            protocol: "freedom",
            settings: { domainStrategy: "UseIP" },
            streamSettings: {
                sockopt: { mark: xray_constants.OUTBOUND_MARK }
            }
        },
        {
            tag: xray_constants.BLOCK_OUTBOUND_TAG,
            protocol: "blackhole",
            settings: { response: { type: "none" } }
        },
        {
            tag: xray_constants.DNS_OUTBOUND_TAG,
            protocol: "dns",
            streamSettings: {
                sockopt: { mark: xray_constants.OUTBOUND_MARK }
            }
        }
    ];

    let routing_rules = [
        {
            type: "field",
            inboundTag: [ xray_constants.XRAY_API_INBOUND_TAG ],
            outboundTag: xray_constants.XRAY_API_TAG
        },
        {
            type: "field",
            inboundTag: [ "dns-internal" ],
            outboundTag: xray_constants.DIRECT_OUTBOUND_TAG
        },
        {
            type: "field",
            inboundTag: [ xray_constants.SOURCE_DNS_INBOUND_TAG, xray_constants.SYSTEM_DNS_INBOUND_TAG ],
            outboundTag: xray_constants.DNS_OUTBOUND_TAG
        }
    ];

    let meta_sections = [];
    let fakedns_domains = [];
    let seen_fake_domain = {};
    let bootstrap_hosts = [];
    let socks_target_rule_field = null;

    // Global traffic rules
    if (bool_option(settings, "disable_quic", false)) {
        push(routing_rules, {
            type: "field",
            network: "udp",
            port: "443",
            outboundTag: xray_constants.BLOCK_OUTBOUND_TAG
        });
    }

    if (bool_option(settings, "bittorrent_direct", false)) {
        push(routing_rules, {
            type: "field",
            protocol: [ "bittorrent" ],
            outboundTag: xray_constants.DIRECT_OUTBOUND_TAG
        });
    }

    // Build sections top-to-bottom
    for (let sec in sections) {
        if (!bool_option(sec, "enabled", true))
            continue;

        let info = build_section_outbounds(sec, settings, outbounds, selected_map, bootstrap_hosts, overrides, balancers, observatory_subjects);
        push(meta_sections, info);

        let target_tag = xray_constants.DIRECT_OUTBOUND_TAG;
        let is_capture = true;
        let is_balancer = false;
        if (info.action == "block") {
            target_tag = xray_constants.BLOCK_OUTBOUND_TAG;
        }
        else if (info.action == "direct" || info.action == "bypass") {
            target_tag = xray_constants.DIRECT_OUTBOUND_TAG;
            is_capture = false;
        }
        else if (info.selected_tag != "") {
            target_tag = info.selected_tag;
            is_balancer = !!info.balancer_tags?.[target_tag];
        }
        else {
            // Section has no valid proxy node configured — never blackhole traffic, leave direct
            target_tag = xray_constants.DIRECT_OUTBOUND_TAG;
            is_capture = false;
        }
        let target_rule_field = is_balancer
            ? { balancerTag: target_tag }
            : { outboundTag: target_tag };
        if (socks_target_rule_field == null && is_capture && info.action != "block" && info.selected_tag != "")
            socks_target_rule_field = target_rule_field;

        let collected = rulesets.collect_section_rules(sec);
        let sources = connections.device_matchers(sec, "source_ip_cidr");
        let legacy_src = list_option(sec, "source_ip_list");
        if (!sources.selected && length(legacy_src) > 0) {
            sources.selected = true;
            sources.ips = legacy_src;
        }
        let fully = connections.device_matchers(sec, "fully_routed_ips");
        let dst_ports = connections.rule_ports_csv(sec);
        if (dst_ports == "")
            dst_ports = trim(option(sec, "destination_ports", ""));

        // Collect FakeDNS domains for captured sections so nftables 198.18.0.0/16 routes them to TPROXY
        if (is_capture) {
            for (let d in collected.domains) {
                if (!seen_fake_domain[d]) {
                    seen_fake_domain[d] = true;
                    push(fakedns_domains, d);
                }
            }
        }

        // 1. Fully-routed devices (explicitly configured to route all traffic via this section)
        if (fully.selected) {
            if (length(fully.ips) > 0) {
                push(routing_rules, {
                    type: "field",
                    network: "tcp,udp",
                    source: fully.ips,
                    ...target_rule_field
                });
            }
            if (fully.system) {
                push(routing_rules, {
                    type: "field",
                    network: "tcp,udp",
                    inboundTag: [ xray_constants.SYSTEM_TPROXY_INBOUND_TAG, xray_constants.SYSTEM_TPROXY_INBOUND6_TAG ],
                    ...target_rule_field
                });
            }
        }

        // 2. Domain rules
        if (length(collected.domains) > 0) {
            add_scoped_rule(routing_rules, {
                type: "field",
                domain: collected.domains,
                ...target_rule_field
            }, sources, dst_ports);
        }

        // 3. IP / CIDR rules
        if (length(collected.ips) > 0) {
            add_scoped_rule(routing_rules, {
                type: "field",
                ip: collected.ips,
                ...target_rule_field
            }, sources, dst_ports);
        }

        // 4. Port-only or explicit source-only rule (only when no domain/IP filters are set)
        let has_dest_filters = length(collected.domains) > 0 || length(collected.ips) > 0 ||
            length(connections.community_lists(sec)) > 0 ||
            length(connections.rule_sets(sec)) > 0 ||
            length(connections.rule_sets_with_subnets(sec)) > 0;
        if (!has_dest_filters && !fully.selected && (dst_ports != "" || sources.selected)) {
            add_scoped_rule(routing_rules, {
                type: "field",
                network: "tcp,udp",
                ...target_rule_field
            }, sources, dst_ports);
        }
    }

    let use_fakedns = length(fakedns_domains) > 0;
    if (bool_option(settings, "enable_socks_proxy", false) && socks_target_rule_field != null) {
        unshift(routing_rules, {
            type: "field",
            inboundTag: [ xray_constants.SOCKS_PROXY_INBOUND_TAG ],
            ...socks_target_rule_field
        });
    }
    if (use_fakedns) {
        // Drop stale/unmapped FakeIPs instead of leaking them to WAN
        push(routing_rules, {
            type: "field",
            ip: [ xray_constants.FAKEIP_INET4_RANGE, xray_constants.FAKEIP_INET6_RANGE ],
            outboundTag: xray_constants.BLOCK_OUTBOUND_TAG
        });
    }

    let dns_fallback_ip = xray_dns.first_plain_ipv4(list_option(settings, "bootstrap_dns_server")) ||
                          xray_dns.first_plain_ipv4(list_option(settings, "dns_server")) ||
                          "77.88.8.8";
    let inbounds = make_inbounds(settings, use_fakedns, dns_fallback_ip);

    let log_level = option(settings, "log_level", "warning");
    let mem_profile = memory.compute_profile();
    let config = {
        log: {
            loglevel: log_level,
            access: "none"
        },
        api: {
            tag: xray_constants.XRAY_API_TAG,
            services: [ "StatsService" ]
        },
        stats: {},
        policy: {
            levels: {
                "0": {
                    handshake: 4,
                    connIdle: mem_profile.conn_idle_sec,
                    uplinkOnly: 1,
                    downlinkOnly: 1,
                    bufferSize: mem_profile.buffer_size_kb
                }
            },
            system: {
                statsInboundUplink: false,
                statsInboundDownlink: false,
                statsOutboundUplink: true,
                statsOutboundDownlink: true
            }
        },
        dns: xray_dns.build_dns_config(settings, fakedns_domains, bootstrap_hosts),
        inbounds,
        outbounds,
        routing: {
            domainStrategy: "IPIfNonMatch",
            ...(mem_profile.very_low_ram ? { domainMatcher: "linear" } : {}),
            ...(length(balancers) > 0 ? { balancers } : {}),
            rules: routing_rules
        }
    };

    if (length(observatory_subjects) > 0) {
        config.observatory = {
            subjectSelector: observatory_subjects,
            probeURL: option(settings, "latency_test_url", "https://www.gstatic.com/generate_204"),
            probeInterval: mem_profile.low_ram ? "5m" : "3m",
            enableConcurrency: !mem_profile.low_ram
        };
    }

    if (use_fakedns) {
        config.fakedns = [
            { ipPool: xray_constants.FAKEIP_INET4_RANGE, poolSize: mem_profile.fakedns_pool_v4 },
            { ipPool: xray_constants.FAKEIP_INET6_RANGE, poolSize: mem_profile.fakedns_pool_v6 }
        ];
    }

    let cfg_path = xray_constants.config_path(settings);
    common.ensure_dir(common.parent_dir(cfg_path));
    common.write_file_atomic(cfg_path, sprintf("%J\n", config));

    common.ensure_dir(xray_constants.RUNTIME_DIR);
    common.write_file_atomic(xray_constants.RUNTIME_META_PATH, sprintf("%J\n", {
        generated_at: time(),
        sections: meta_sections
    }));

    return {
        config_path: cfg_path,
        config,
        meta: { sections: meta_sections }
    };
}

function build_preview_meta() {
    connections.load();
    let settings = uci_core.get_all(CONFIG_NAME, "settings") ?? {};
    let sections = uci_core.section_objects(CONFIG_NAME, "section");
    let selected_map = read_selected_nodes();
    let overrides = read_node_overrides();
    let meta_sections = [];
    for (let sec in sections) {
        if (!bool_option(sec, "enabled", true))
            continue;
        let dummy_out = [];
        push(meta_sections, build_section_outbounds(sec, settings, dummy_out, selected_map, null, overrides, null, null));
    }
    return { generated_at: time(), sections: meta_sections };
}

function build_preview_outbounds() {
    connections.load();
    let settings = uci_core.get_all(CONFIG_NAME, "settings") ?? {};
    let sections = uci_core.section_objects(CONFIG_NAME, "section");
    let selected_map = read_selected_nodes();
    let overrides = read_node_overrides();
    let outbounds = [];
    for (let sec in sections) {
        if (!bool_option(sec, "enabled", true))
            continue;
        build_section_outbounds(sec, settings, outbounds, selected_map, null, overrides, null, null);
    }
    return outbounds;
}

return {
    generate,
    read_selected_nodes,
    build_preview_meta,
    build_preview_outbounds
};
