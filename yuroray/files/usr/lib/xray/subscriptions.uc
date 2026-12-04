// Remote subscription fetcher and per-subscription cache manager.
// Keeps every subscription strictly separated so Dashboard never mixes servers across subscriptions.

let fs = require("fs");
let common = require("core.common");
let exec = require("core.exec");
let xray_constants = require("xray.constants");
let sub_headers = require("xray.subscription_headers");
let link_parser = require("xray.link_parser");

let as_string = common.as_string;

function safe_id(value) {
    return replace(as_string(value), /[^A-Za-z0-9_.-]/g, "_");
}

function cache_file_path(sub_id) {
    return xray_constants.SUBSCRIPTIONS_CACHE_DIR + "/" + safe_id(sub_id) + ".json";
}

function ensure_cache_dir() {
    common.ensure_dir(xray_constants.SUBSCRIPTIONS_CACHE_DIR);
}

function parse_userinfo_header(header_line) {
    let info = {};
    if (!header_line)
        return info;
    for (let part in split(header_line, ";")) {
        let eq = index(part, "=");
        if (eq <= 0)
            continue;
        let k = lc(trim(substr(part, 0, eq)));
        let v = int(trim(substr(part, eq + 1)));
        if (k in [ "upload", "download", "total", "expire" ])
            info[k] = v;
    }
    return info;
}

// Fetches a single subscription URL using configured headers (empty by default).
function fetch_subscription(sub_id, url, settings, extra_headers) {
    ensure_cache_dir();
    let headers = sub_headers.resolve_headers(settings, extra_headers);

    let body_tmp = "/tmp/yuroray-sub-" + safe_id(sub_id) + ".body";
    let hdr_tmp = "/tmp/yuroray-sub-" + safe_id(sub_id) + ".hdr";

    // Build curl/uclient-fetch command. Prefer curl if present for header capture, fallback to uclient-fetch.
    let has_curl = exec.ok([ "sh", "-c", "command -v curl" ]);
    let argv;
    if (has_curl) {
        argv = [ "curl", "-fsSL", "--max-time", "20", "-D", hdr_tmp, "-o", body_tmp ];
        for (let k, v in headers)
            push(argv, "-H", k + ": " + v);
        push(argv, url);
    }
    else {
        argv = [ "uclient-fetch", "-q", "-T", "20", "-O", body_tmp ];
        if (headers["User-Agent"])
            push(argv, "-U", headers["User-Agent"]);
        for (let k, v in headers) {
            if (k != "User-Agent")
                push(argv, "--header", k + ": " + v);
        }
        push(argv, url);
    }

    let ok = exec.ok(argv);
    let raw_body = ok ? (fs.readfile(body_tmp) ?? "") : "";
    let raw_hdr = fs.readfile(hdr_tmp) ?? "";
    fs.unlink(body_tmp);
    fs.unlink(hdr_tmp);

    if (!ok || trim(raw_body) == "")
        return { ok: false, error: "Failed to fetch subscription from " + url };

    let userinfo = {};
    let profile_title = "";
    for (let line in split(raw_hdr, /\r?\n/)) {
        let m_ui = match(line, /^subscription-userinfo:\s*(.*)$/i);
        if (m_ui)
            userinfo = parse_userinfo_header(m_ui[1]);
        let m_title = match(line, /^profile-title:\s*(.*)$/i);
        if (m_title) {
            let t = trim(m_title[1]);
            if (substr(t, 0, 7) == "base64:")
                t = b64dec(substr(t, 7)) || t;
            profile_title = t;
        }
    }

    let lines = link_parser.decode_subscription_body(raw_body);
    let nodes = [];
    let skipped = 0;
    for (let i = 0; i < length(lines); i++) {
        let parsed = link_parser.parse_uri(lines[i], "tmp");
        if (parsed == null)
            continue;
        if (parsed.unsupported) {
            skipped++;
            continue;
        }
        push(nodes, {
            name: parsed.name,
            protocol: parsed.protocol,
            link: parsed.link,
            outbound: parsed.outbound
        });
    }

    let record = {
        id: sub_id,
        url,
        title: profile_title,
        updated_at: time(),
        userinfo,
        skipped_unsupported: skipped,
        nodes
    };

    common.write_file_atomic(cache_file_path(sub_id), sprintf("%J\n", record));
    return { ok: true, record };
}

function read_cached(sub_id) {
    let data = common.read_json_file(cache_file_path(sub_id));
    return type(data) == "object" ? data : null;
}

return {
    cache_file_path,
    fetch_subscription,
    read_cached
};
