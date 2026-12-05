// Xray API / Observatory / Stats adapter for Dashboard and node selection.
// Throttled and cached to avoid spawning xray subprocesses in tight loops on weak routers.

let fs = require("fs");
let socket = require("socket");
let common = require("core.common");
let exec = require("core.exec");
let memory = require("core.memory");
let uci = require("core.uci");
let constants = require("core.constants");
let health = require("service.health");
let xray_constants = require("xray.constants");
let xray_features = require("xray.features");
let xray_generator = require("xray.generator");

const API_SERVER = xray_constants.XRAY_API_ADDRESS + ":" + xray_constants.XRAY_API_PORT;
const STATS_CACHE_TTL_SEC = 3;

let last_stats_at = 0;
let last_stats_data = { up: 0, down: 0, outbounds: {} };

function query_stats() {
    let now = time();
    if (now - last_stats_at < STATS_CACHE_TTL_SEC)
        return last_stats_data;

    if (!xray_features.installed() || !health.xray_running())
        return last_stats_data;

    let raw = exec.output_env(memory.helper_env(16), [ xray_features.paths.binary, "api", "statsquery", "--server=" + API_SERVER ]);
    let parsed = common.parse_json(raw);
    if (type(parsed) != "object" || type(parsed.stat) != "array")
        return last_stats_data;

    let total_up = 0;
    let total_down = 0;
    let outbounds = {};

    for (let item in parsed.stat) {
        let name = common.as_string(item.name);
        let val = int(item.value || 0);
        let m = match(name, /^outbound>>>(.+)>>>traffic>>>(uplink|downlink)$/);
        if (!m)
            continue;
        let tag = m[1];
        let dir = m[2];
        if (!outbounds[tag])
            outbounds[tag] = { up: 0, down: 0 };
        if (dir == "uplink") {
            outbounds[tag].up = val;
            if (tag != xray_constants.DIRECT_OUTBOUND_TAG && tag != xray_constants.DNS_OUTBOUND_TAG)
                total_up += val;
        }
        else {
            outbounds[tag].down = val;
            if (tag != xray_constants.DIRECT_OUTBOUND_TAG && tag != xray_constants.DNS_OUTBOUND_TAG)
                total_down += val;
        }
    }

    last_stats_at = now;
    last_stats_data = { up: total_up, down: total_down, outbounds };
    return last_stats_data;
}

function read_latencies() {
    let data = common.read_json_file(xray_constants.LATENCIES_CACHE_PATH);
    return type(data) == "object" ? data : {};
}

function write_latencies(map) {
    common.ensure_dir(xray_constants.RUNTIME_DIR);
    common.write_file_atomic(xray_constants.LATENCIES_CACHE_PATH, sprintf("%J\n", map));
}

function acquire_latency_lock() {
    common.ensure_dir(xray_constants.RUNTIME_DIR);
    let lock_dir = xray_constants.LATENCIES_CACHE_PATH + ".lock";
    for (let i = 0; i < 100; i++) {
        if (fs.mkdir(lock_dir, 0755))
            return lock_dir;
        let st = fs.stat(lock_dir);
        if (st && time() - int(st.mtime || 0) > 10)
            fs.rmdir(lock_dir);
        sleep(20);
    }
    return null;
}

function release_latency_lock(lock_dir) {
    if (lock_dir)
        fs.rmdir(lock_dir);
}

function outbound_endpoint(outbound) {
    if (type(outbound) != "object" || type(outbound.settings) != "object")
        return null;
    let s = outbound.settings;
    if (type(s.vnext) == "array" && length(s.vnext) > 0) {
        let v = s.vnext[0];
        if (v?.address && int(v?.port || 0) > 0)
            return { host: common.as_string(v.address), port: int(v.port) };
    }
    if (type(s.servers) == "array" && length(s.servers) > 0) {
        let srv = s.servers[0];
        if (srv?.address && int(srv?.port || 0) > 0)
            return { host: common.as_string(srv.address), port: int(srv.port) };
    }
    if (s.address && int(s.port || 0) > 0)
        return { host: common.as_string(s.address), port: int(s.port) };
    if (type(s.peers) == "array" && length(s.peers) > 0 && s.peers[0]?.endpoint) {
        let ep = common.as_string(s.peers[0].endpoint);
        let colon = rindex(ep, ":");
        if (colon > 0)
            return { host: substr(ep, 0, colon), port: int(substr(ep, colon + 1)) };
    }
    return null;
}

function tcp_ping_ms(host, port, timeout_ms) {
    let t0 = clock();
    let sk = socket.connect(host, port, null, timeout_ms);
    let t1 = clock();
    if (!sk)
        return -1;
    try { sk.close(); } catch (e) {}
    let ms = int((t1[0] - t0[0]) * 1000 + (t1[1] - t0[1]) / 1000000);
    return ms < 1 ? 1 : ms;
}

// Measures TCP connect RTT to each proxy outbound in generated config.json (or a single target_tag).
function refresh_observatory_latencies(target_tag) {
    let settings = uci.get_all(constants.YURORAY_CONFIG_NAME, "settings") ?? {};
    let config_path = common.option(settings, "config_path", xray_constants.DEFAULT_CONFIG_PATH);
    let cfg = common.read_json_file(config_path);
    let outbounds = (type(cfg) == "object" && type(cfg.outbounds) == "array")
        ? cfg.outbounds
        : xray_generator.build_preview_outbounds();

    let now = time();
    let updates = {};
    for (let ob in outbounds) {
        let tag = common.as_string(ob?.tag);
        if (tag == "" || tag == xray_constants.DIRECT_OUTBOUND_TAG ||
            tag == xray_constants.BLOCK_OUTBOUND_TAG || tag == xray_constants.DNS_OUTBOUND_TAG || tag == "api")
            continue;
        if (target_tag && target_tag != "" && tag != target_tag)
            continue;

        let ep = outbound_endpoint(ob);
        if (!ep)
            continue;

        let delay = tcp_ping_ms(ep.host, ep.port, 1500);
        updates[tag] = {
            alive: delay > 0,
            delay,
            checked_at: now
        };
    }

    let lock_dir = acquire_latency_lock();
    let latencies = read_latencies();
    for (let tag, entry in updates)
        latencies[tag] = entry;
    write_latencies(latencies);
    release_latency_lock(lock_dir);
    return latencies;
}

function read_node_overrides() {
    let data = common.read_json_file(xray_constants.NODE_OVERRIDES_PATH);
    return type(data) == "object" ? data : {};
}

function write_node_overrides(map) {
    common.ensure_dir(common.parent_dir(xray_constants.NODE_OVERRIDES_PATH));
    return common.write_file_atomic(xray_constants.NODE_OVERRIDES_PATH, sprintf("%J\n", map));
}

function find_outbound_by_tag(target_tag) {
    let settings = uci.get_all(constants.YURORAY_CONFIG_NAME, "settings") ?? {};
    let config_path = common.option(settings, "config_path", xray_constants.DEFAULT_CONFIG_PATH);
    let cfg = common.read_json_file(config_path);
    let outbounds = (type(cfg) == "object" && type(cfg.outbounds) == "array")
        ? cfg.outbounds
        : xray_generator.build_preview_outbounds();

    for (let ob in outbounds) {
        if (common.as_string(ob?.tag) == target_tag)
            return ob;
    }
    return null;
}

function get_node_json(target_tag) {
    target_tag = common.as_string(target_tag);
    if (target_tag == "")
        return { ok: false, error: "node tag is required" };
    let ob = find_outbound_by_tag(target_tag);
    if (!ob)
        return { ok: false, error: "server outbound not found: " + target_tag };
    let overrides = read_node_overrides();
    return {
        ok: true,
        tag: target_tag,
        config: ob,
        has_override: overrides[target_tag] != null
    };
}

function set_node_json(target_tag, raw_json) {
    target_tag = common.as_string(target_tag);
    if (target_tag == "")
        return { ok: false, error: "node tag is required" };

    let parsed = common.parse_json(raw_json);
    if (type(parsed) != "object")
        return { ok: false, error: "Invalid JSON object" };
    if (type(parsed.protocol) != "string" || trim(parsed.protocol) == "")
        return { ok: false, error: "Outbound JSON must have a non-empty \"protocol\" field" };

    parsed.tag = target_tag;
    if (type(parsed.streamSettings) != "object")
        parsed.streamSettings = {};
    if (type(parsed.streamSettings.sockopt) != "object")
        parsed.streamSettings.sockopt = {};
    if (parsed.streamSettings.sockopt.mark == null)
        parsed.streamSettings.sockopt.mark = xray_constants.OUTBOUND_MARK;

    let overrides = read_node_overrides();
    overrides[target_tag] = parsed;
    if (!write_node_overrides(overrides))
        return { ok: false, error: "Failed to save node override" };

    return { ok: true, tag: target_tag, config: parsed };
}

function reset_node_json(target_tag) {
    target_tag = common.as_string(target_tag);
    if (target_tag == "")
        return { ok: false, error: "node tag is required" };
    let overrides = read_node_overrides();
    delete overrides[target_tag];
    if (!write_node_overrides(overrides))
        return { ok: false, error: "Failed to save node overrides" };
    return { ok: true, tag: target_tag };
}

function select_node(section_id, node_tag) {
    common.ensure_dir(common.parent_dir(xray_constants.SELECTED_NODES_PATH));
    let selected = common.read_json_file(xray_constants.SELECTED_NODES_PATH);
    if (type(selected) != "object")
        selected = {};
    selected[section_id] = node_tag;
    common.write_file_atomic(xray_constants.SELECTED_NODES_PATH, sprintf("%J\n", selected));
    return true;
}

function get_dashboard_data() {
    uci.reset();
    let meta = common.read_json_file(xray_constants.RUNTIME_META_PATH);
    if (type(meta) != "object" || type(meta.sections) != "array" || length(meta.sections) == 0) {
        try {
            meta = xray_generator.build_preview_meta();
        }
        catch (e) {
            meta = { sections: [] };
        }
    }
    let latencies = read_latencies();
    let stats = query_stats();
    let settings = uci.get_all(constants.YURORAY_CONFIG_NAME, "settings") ?? {};
    let high_latency_threshold = int(common.option(settings, "high_latency_threshold", "100"));
    if (high_latency_threshold <= 0)
        high_latency_threshold = 100;

    let sections = [];
    for (let sec in (meta?.sections ?? [])) {
        let groups = [];
        for (let grp in (sec.groups ?? [])) {
            let nodes = [];
            for (let n in (grp.nodes ?? [])) {
                let lat = latencies[n.tag];
                push(nodes, {
                    tag: n.tag,
                    name: n.name,
                    protocol: n.protocol,
                    link: n.link,
                    is_balancer: !!n.is_balancer,
                    selected: n.tag == sec.selected_tag,
                    delay: lat ? lat.delay : null,
                    alive: lat ? lat.alive : null
                });
            }
            push(groups, {
                id: grp.id,
                kind: grp.kind,
                name: grp.name,
                url: grp.url,
                updated_at: grp.updated_at,
                userinfo: grp.userinfo,
                nodes
            });
        }
        push(sections, {
            id: sec.id,
            name: sec.name,
            tag: sec.tag,
            action: sec.action,
            selected_tag: sec.selected_tag,
            groups
        });
    }

    return {
        sections,
        high_latency_threshold,
        traffic: {
            up: stats.up,
            down: stats.down
        }
    };
}

return {
    query_stats,
    read_latencies,
    refresh_observatory_latencies,
    get_node_json,
    set_node_json,
    reset_node_json,
    select_node,
    get_dashboard_data
};
