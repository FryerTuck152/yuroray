// Lightweight connection monitoring using /proc/net/nf_conntrack directly (zero subprocess spawning).
// Maintains a bounded ring buffer for closed connections to guarantee zero memory leaks.

let fs = require("fs");
let common = require("core.common");
let constants = require("core.constants");

const CONNTRACK_PATH = "/proc/net/nf_conntrack";
const DHCP_LEASES_PATH = "/tmp/dhcp.leases";
const MAX_ACTIVE_RETURNED = 500;
const MAX_CLOSED_HISTORY = 250;
const FAKEIP_MARK_INT = hex(constants.NFT_FAKEIP_MARK);

let prev_active = {};
let closed_history = [];

function load_device_names() {
    let map = {};
    let text = fs.readfile(DHCP_LEASES_PATH);
    if (!text)
        return map;
    for (let line in split(text, "\n")) {
        let parts = split(trim(line), /\s+/);
        if (length(parts) >= 4 && parts[2] && parts[3] && parts[3] != "*")
            map[parts[2]] = parts[3];
    }
    return map;
}

function parse_conntrack() {
    let text = fs.readfile(CONNTRACK_PATH);
    if (!text)
        return [];

    let devices = load_device_names();
    let now = time();
    let active_list = [];
    let current_map = {};

    for (let line in split(text, "\n")) {
        if (length(active_list) >= MAX_ACTIVE_RETURNED)
            break;
        if (line == "")
            continue;

        let proto_m = match(line, /^\S+\s+\d+\s+(tcp|udp)\s+/);
        if (!proto_m)
            continue;
        let proto = proto_m[1];

        let src_m = match(line, /\bsrc=([^\s]+)/);
        let dst_m = match(line, /\bdst=([^\s]+)/);
        let sport_m = match(line, /\bsport=(\d+)/);
        let dport_m = match(line, /\bdport=(\d+)/);
        if (!src_m || !dst_m || !sport_m || !dport_m)
            continue;

        let src = src_m[1];
        let dst = dst_m[1];
        let sport = int(sport_m[1]);
        let dport = int(dport_m[1]);

        // Skip loopback traffic
        if (substr(src, 0, 4) == "127." || src == "::1" || substr(dst, 0, 4) == "127." || dst == "::1")
            continue;

        // First bytes= is uplink (orig), second bytes= is downlink (reply)
        let bytes_matches = match(line, /\bbytes=(\d+)/g) ?? [];
        let up = length(bytes_matches) >= 1 ? int(bytes_matches[0][1]) : 0;
        let down = length(bytes_matches) >= 2 ? int(bytes_matches[1][1]) : 0;

        let mark_m = match(line, /\bmark=(\d+)/);
        let mark_val = mark_m ? int(mark_m[1]) : 0;
        let proxied = (mark_val & FAKEIP_MARK_INT) != 0;

        let id = proto + ":" + src + ":" + sport + "->" + dst + ":" + dport;
        let prev = prev_active[id];
        let item = {
            id,
            protocol: proto,
            source_ip: src,
            source_port: sport,
            device: devices[src] || src,
            destination_ip: dst,
            destination_port: dport,
            upload: up,
            download: down,
            route: proxied ? "proxy" : "direct",
            started_at: prev ? prev.started_at : now,
            last_seen_at: now
        };

        current_map[id] = item;
        push(active_list, item);
    }

    // Move disappeared connections into bounded closed_history
    for (let id, old_item in prev_active) {
        if (!current_map[id]) {
            old_item.closed_at = now;
            unshift(closed_history, old_item);
        }
    }
    if (length(closed_history) > MAX_CLOSED_HISTORY)
        closed_history = slice(closed_history, 0, MAX_CLOSED_HISTORY);

    prev_active = current_map;

    return {
        active: active_list,
        closed: closed_history
    };
}

return {
    get_connections: parse_conntrack
};
