// Generates Xray-core config.json and runtime_meta.json (preserving strict per-subscription grouping).
let fs = require("fs");
let common = require("core.common");
let uci_core = require("core.uci");
let constants = require("core.constants");
let connections = require("config.connections");
let xray_constants = require("xray.constants");
let xray_dns = require("xray.dns");
let link_parser = require("xray.link_parser");
let subscriptions = require("xray.subscriptions");
let rulesets = require("xray.rulesets");

let as_string = common.as_string;
let option = common.option;
let list_option = common.list_option;
let bool_option = common.bool_option;

const CONFIG_NAME = constants.YURORAY_CONFIG_NAME;

function read_selected_nodes() {
    let data = common.read_json_file(xray_constants.SELECTED_NODES_PATH);
    return type(data) == "object" ? data : {};
}

function make_inbounds(settings) {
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
            sniffing: {
                enabled: true,
                destOverride: [ "http", "tls", "quic" ],
                routeOnly: true
            },
            streamSettings: {
                sockopt: { tproxy: "tproxy" }
            }
        },
        {
            tag: xray_constants.TPROXY_INBOUND6_TAG,
            listen: xray_constants.TPROXY_INBOUND6_ADDRESS,
            port: xray_constants.TPROXY_INBOUND_PORT,
            protocol: "dokodemo-door",
            settings: {
                network: "tcp,udp",
                followRedirect: true
            },
            sniffing: {
                enabled: true,
                destOverride: [ "http", "tls", "quic" ],
                routeOnly: true
            },
            streamSettings: {
                sockopt: { tproxy: "tproxy" }
            }
        },
        {
            tag: xray_constants.DNS_INBOUND_TAG,
            listen: xray_constants.DNS_INBOUND_ADDRESS,
            port: xray_constants.DNS_INBOUND_PORT,
            protocol: "dokodemo-door",
            settings: {
                address: "77.88.8.8",
                port: 53,
                network: "tcp,udp"
            }
        },
        {
            tag: xray_constants.SOURCE_DNS_INBOUND_TAG,
            listen: xray_constants.SOURCE_DNS_INBOUND_ADDRESS,
            port: xray_constants.SOURCE_DNS_INBOUND_PORT,
            protocol: "dokodemo-door",
            settings: {
                address: "77.88.8.8",
                port: 53,
                network: "tcp,udp"
            }
        }
    ];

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

function build_section_outbounds(sec, settings, outbounds, observatory_tags, selected_map) {
    let sec_id = sec[".name"];
    let sec_name = connections.section_display_name(sec);
    let sec_tag = xray_constants.outbound_tag(sec_name);
    let groups = [];
    let all_section_tags = [];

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
                let ob = { ...item.outbound, tag: node_tag };
                push(outbounds, ob);
                push(all_section_tags, node_tag);
                push(observatory_tags, node_tag);
                push(group_nodes, {
                    tag: node_tag,
                    name: item.name,
                    protocol: item.protocol,
                    link: item.link
                });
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
        let uri = trim(option(item, "link", ""));
        if (uri == "")
            continue;
        let node_tag = sec_tag + "::manual::l" + l_idx;
        let parsed = link_parser.parse_uri(uri, node_tag);
        if (parsed == null || parsed.unsupported)
            continue;
        let custom_name = trim(option(item, "name", ""));
        push(outbounds, parsed.outbound);
        push(all_section_tags, node_tag);
        push(observatory_tags, node_tag);
        push(manual_nodes, {
            tag: node_tag,
            name: custom_name != "" ? custom_name : parsed.name,
            protocol: parsed.protocol,
            link: parsed.link
        });
    }

    // Custom JSON outbounds
    let json_items = list_option(sec, "outbound_json");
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

        push(outbounds, obj);
        push(all_section_tags, node_tag);
        push(observatory_tags, node_tag);
        push(manual_nodes, {
            tag: node_tag,
            name: display,
            protocol: obj.protocol,
            link: ""
        });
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

    let selected = selected_map[sec_id] || "";
    if (selected != "" && index(all_section_tags, selected) < 0)
        selected = "";
    if (selected == "" && length(all_section_tags) > 0)
        selected = all_section_tags[0];

    return {
        id: sec_id,
        name: sec_name,
        tag: sec_tag,
        action: option(sec, "action", "proxy"),
        selected_tag: selected,
        all_tags: all_section_tags,
        groups
    };
}

function generate() {
    let settings = uci_core.get_all(CONFIG_NAME, "settings") ?? {};
    let sections = uci_core.section_objects(CONFIG_NAME, "section");
    let selected_map = read_selected_nodes();

    let inbounds = make_inbounds(settings);
    let outbounds = [];
    let observatory_tags = [];
    let routing_rules = [
        {
            type: "field",
            inboundTag: [ xray_constants.XRAY_API_INBOUND_TAG ],
            outboundTag: xray_constants.XRAY_API_TAG
        },
        {
            type: "field",
            inboundTag: [ xray_constants.DNS_INBOUND_TAG, xray_constants.SOURCE_DNS_INBOUND_TAG ],
            outboundTag: xray_constants.DNS_OUTBOUND_TAG
        }
    ];
    let balancers = [];
    let meta_sections = [];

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

        let info = build_section_outbounds(sec, settings, outbounds, observatory_tags, selected_map);
        push(meta_sections, info);

        let target_tag = xray_constants.DIRECT_OUTBOUND_TAG;
        if (info.action == "block")
            target_tag = xray_constants.BLOCK_OUTBOUND_TAG;
        else if (info.action == "direct")
            target_tag = xray_constants.DIRECT_OUTBOUND_TAG;
        else if (info.selected_tag != "")
            target_tag = info.selected_tag;

        if (length(info.all_tags) > 1) {
            push(balancers, {
                tag: info.tag + "-balancer",
                selector: info.all_tags,
                strategy: { type: "leastPing" }
            });
        }

        let collected = rulesets.collect_section_rules(sec);
        let src_ips = list_option(sec, "source_ip_list");
        let dst_ports = trim(option(sec, "destination_ports", ""));

        if (length(collected.domains) > 0) {
            let rule = { type: "field", domain: collected.domains, outboundTag: target_tag };
            if (length(src_ips) > 0) rule.source = src_ips;
            if (dst_ports != "") rule.port = dst_ports;
            push(routing_rules, rule);
        }

        if (length(collected.ips) > 0) {
            let rule = { type: "field", ip: collected.ips, outboundTag: target_tag };
            if (length(src_ips) > 0) rule.source = src_ips;
            if (dst_ports != "") rule.port = dst_ports;
            push(routing_rules, rule);
        }

        // Catch-all section (no domain/IP filter): routes matching source/ports or all traffic
        if (length(collected.domains) == 0 && length(collected.ips) == 0 && info.selected_tag != "") {
            let rule = { type: "field", network: "tcp,udp", outboundTag: target_tag };
            if (length(src_ips) > 0) rule.source = src_ips;
            if (dst_ports != "") rule.port = dst_ports;
            push(routing_rules, rule);
        }
    }

    // Core system outbounds (direct MUST carry OUTBOUND_MARK to avoid TPROXY loop)
    push(outbounds, {
        tag: xray_constants.DIRECT_OUTBOUND_TAG,
        protocol: "freedom",
        settings: { domainStrategy: "UseIP" },
        streamSettings: {
            sockopt: { mark: xray_constants.OUTBOUND_MARK }
        }
    });
    push(outbounds, {
        tag: xray_constants.BLOCK_OUTBOUND_TAG,
        protocol: "blackhole",
        settings: { response: { type: "none" } }
    });
    push(outbounds, {
        tag: xray_constants.DNS_OUTBOUND_TAG,
        protocol: "dns",
        streamSettings: {
            sockopt: { mark: xray_constants.OUTBOUND_MARK }
        }
    });

    let log_level = option(settings, "log_level", "warning");
    let config = {
        log: {
            loglevel: log_level,
            access: "none"
        },
        api: {
            tag: xray_constants.XRAY_API_TAG,
            services: [ "HandlerService", "StatsService", "RoutingService", "ObservatoryService" ]
        },
        stats: {},
        policy: {
            system: {
                statsInboundUplink: true,
                statsInboundDownlink: true,
                statsOutboundUplink: true,
                statsOutboundDownlink: true
            }
        },
        dns: xray_dns.build_dns_config(settings),
        inbounds,
        outbounds,
        routing: {
            domainStrategy: "IPIfNonMatch",
            rules: routing_rules,
            balancers
        }
    };

    if (length(observatory_tags) > 0) {
        config.observatory = {
            subjectSelector: observatory_tags,
            probeUrl: option(settings, "latency_test_url", "https://www.gstatic.com/generate_204"),
            probeInterval: "5m",
            enableConcurrency: true
        };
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

return {
    generate,
    read_selected_nodes
};
