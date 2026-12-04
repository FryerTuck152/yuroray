// Xray API / Observatory / Stats adapter for Dashboard and node selection.
// Throttled and cached to avoid spawning xray subprocesses in tight loops on weak routers.

let fs = require("fs");
let common = require("core.common");
let exec = require("core.exec");
let xray_constants = require("xray.constants");
let xray_features = require("xray.features");

const API_SERVER = xray_constants.XRAY_API_ADDRESS + ":" + xray_constants.XRAY_API_PORT;
const STATS_CACHE_TTL_SEC = 3;

let last_stats_at = 0;
let last_stats_data = { up: 0, down: 0, outbounds: {} };

function query_stats() {
    let now = time();
    if (now - last_stats_at < STATS_CACHE_TTL_SEC)
        return last_stats_data;

    if (!xray_features.installed())
        return last_stats_data;

    let raw = exec.output([ xray_features.paths.binary, "api", "statsquery", "--server=" + API_SERVER ]);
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

// Queries Xray's built-in Observatory status (single lightweight call, no extra sockets).
function refresh_observatory_latencies() {
    if (!xray_features.installed())
        return read_latencies();

    let raw = exec.output([ xray_features.paths.binary, "api", "obs", "--server=" + API_SERVER ]);
    let parsed = common.parse_json(raw);
    let latencies = read_latencies();

    if (type(parsed) == "object" && type(parsed.status) == "array") {
        for (let st in parsed.status) {
            let tag = common.as_string(st.outbound_tag || st.outboundTag);
            if (tag == "")
                continue;
            let alive = st.alive === true;
            let delay = alive ? int(st.delay || 0) : -1;
            latencies[tag] = {
                alive,
                delay,
                checked_at: int(st.last_try_time || time())
            };
        }
        write_latencies(latencies);
    }

    return latencies;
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
    let meta = common.read_json_file(xray_constants.RUNTIME_META_PATH);
    let latencies = read_latencies();
    let stats = query_stats();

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
    select_node,
    get_dashboard_data
};
