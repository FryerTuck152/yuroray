// Status tab diagnostics for Yuroray (Xray-core), including WAN IP & ISP internet connectivity test.
let fs = require("fs");
let resolv = require("resolv");
let common = require("core.common");
let exec = require("core.exec");
let constants = require("core.constants");
let core_ip = require("core.ip");
let uci = require("core.uci");
let packages = require("core.packages");
let core_version = require("core.version");
let xray_constants = require("xray.constants");
let xray_features = require("xray.features");
let health = require("service.health");

const CONFIG_NAME = constants.YURORAY_CONFIG_NAME;
const CGNAT_RANGE = "100.64.0.0/10";

let paths = {
    proc: "/proc",
    meminfo: "/proc/meminfo",
    uptime: "/proc/uptime"
};

function settings() {
    return uci.get_all(CONFIG_NAME, "settings") ?? {};
}

function output(argv) {
    return exec.output(argv) ?? "";
}

function meminfo() {
    let text = fs.readfile(paths.meminfo) ?? "";
    let value = (key) => int(match(text, regexp("(^|\n)" + key + ":[ \t]*([0-9]+)"))?.[2] ?? 0);
    return { total_kb: value("MemTotal"), available_kb: value("MemAvailable") };
}

function uptime_seconds() {
    return int(split(trim(fs.readfile(paths.uptime) ?? "0"), " ")[0]);
}

function last_error(log) {
    let error = null;
    let warning = null;
    for (let line in split(log ?? "", "\n")) {
        let entry = match(line, /yuroray(\[[0-9]+\])?: \[([a-z]+)\] (.*)$/);
        if (entry == null)
            continue;
        if (entry[2] == "info") {
            error = null;
            warning = null;
        }
        else if (entry[2] == "error" && error == null)
            error = entry[3];
        else if (entry[2] == "warn")
            warning = entry[3];
    }
    return error ?? warning ?? "";
}

function core() {
    let installed = xray_features.installed();
    let ver = xray_features.version();
    return {
        installed,
        name: "Xray-core",
        version: ver,
        outdated: ver != "" && !core_version.version_at_least(ver, constants.XRAY_REQUIRED_VERSION),
        required: constants.XRAY_REQUIRED_VERSION,
        problem: xray_features.core_problem()
    };
}

function service() {
    let pid = health.xray_pid();
    let running = pid > 0;
    let rss_kb = 0;
    if (running) {
        let st = fs.readfile(paths.proc + "/" + pid + "/status") ?? "";
        rss_kb = int(match(st, /VmRSS:\s+([0-9]+)/)?.[1] ?? 0);
    }
    return {
        running,
        pid,
        rss_kb,
        uptime: uptime_seconds(),
        mem: meminfo()
    };
}

function dns_check() {
    let reply = resolv.query([ "example.com" ], { type: [ "A" ], timeout: 2500, retries: 1 });
    let addrs = [];
    if (type(reply) == "object") {
        for (let k, v in reply) {
            if (type(v) == "object" && type(v.A) == "array") {
                for (let ip in v.A)
                    push(addrs, ip);
            }
        }
    }
    return {
        ok: length(addrs) > 0,
        resolved: addrs
    };
}

function detect_wan_info() {
    let ips = [];
    let iface = "";
    let add = (addr) => {
        addr = trim(common.as_string(addr));
        if (addr != "" && index(ips, addr) < 0)
            push(ips, addr);
    };

    for (let name in [ "wan", "wan6", "wwan" ]) {
        let st = common.parse_json(exec.output([ "ubus", "-S", "call", "network.interface." + name, "status" ]));
        if (type(st) != "object")
            continue;
        if (iface == "" && st.l3_device)
            iface = common.as_string(st.l3_device);
        for (let key in [ "ipv4-address", "ipv6-address" ]) {
            for (let item in (st[key] ?? []))
                add(item?.address);
        }
    }

    // Fallback to default route device if WAN is not named wan/wwan
    let def_dev = match(output([ "ip", "-4", "route", "show", "default" ]), /[ \t]dev[ \t]+([^ \t\n]+)/);
    if (def_dev != null) {
        if (iface == "")
            iface = def_dev[1];
        let addr_out = output([ "ip", "-4", "addr", "show", "dev", def_dev[1] ]);
        for (let line in split(addr_out, "\n")) {
            let m = match(line, /inet[ \t]+([0-9.]+)\//);
            if (m)
                add(m[1]);
        }
    }

    let has_public = length(filter(ips, (ip) => core_ip.valid_public_ip(ip))) > 0;
    let behind_cgnat = !has_public && length(filter(ips, (ip) => core_ip.prefix_contains(CGNAT_RANGE, ip))) > 0;

    return {
        wan_interface: iface,
        wan_ips: ips,
        has_wan_ip: length(ips) > 0,
        wan_public: has_public,
        behind_cgnat
    };
}

// Tests whether WAN has a provider IP AND whether ISP internet itself works (bypassing VPN/Xray).
function wan_isp() {
    let info = detect_wan_info();
    let isp_ok = false;
    let latency_ms = -1;
    let probe_error = "";

    if (!info.has_wan_ip) {
        probe_error = "WAN interface has no IP address assigned by ISP";
    }
    else {
        let t0 = clock();
        let has_curl = exec.ok([ "sh", "-c", "command -v curl" ]);
        let ok = false;
        if (has_curl) {
            let argv = [ "curl", "-fsS", "-o", "/dev/null", "--max-time", "5" ];
            if (info.wan_interface != "")
                push(argv, "--interface", info.wan_interface);
            push(argv, "http://connectivitycheck.gstatic.com/generate_204");
            ok = exec.ok(argv);
            if (!ok) {
                // Secondary direct probe in case gstatic is blocked by ISP
                argv = [ "curl", "-fsS", "-o", "/dev/null", "--max-time", "5" ];
                if (info.wan_interface != "")
                    push(argv, "--interface", info.wan_interface);
                push(argv, "http://cp.cloudflare.com/generate_204");
                ok = exec.ok(argv);
            }
        }
        else {
            ok = exec.ok([ "uclient-fetch", "-q", "-T", "5", "-O", "/dev/null", "http://connectivitycheck.gstatic.com/generate_204" ]) ||
                 exec.ok([ "uclient-fetch", "-q", "-T", "5", "-O", "/dev/null", "http://cp.cloudflare.com/generate_204" ]);
        }
        let t1 = clock();
        if (ok) {
            isp_ok = true;
            latency_ms = int((t1[0] - t0[0]) * 1000 + (t1[1] - t0[1]) / 1000000);
        }
        else {
            probe_error = "ISP internet unreachable via WAN";
        }
    }

    return {
        ...info,
        isp_internet_ok: isp_ok,
        latency_ms,
        error: probe_error
    };
}

function traffic() {
    let ip = trim(output([ "uclient-fetch", "-q", "-T", "6", "-O", "-", "https://api.ipify.org" ]));
    return {
        exit_ip: ip,
        answered: ip != ""
    };
}

function run_all() {
    return {
        core: core(),
        service: service(),
        dns: dns_check(),
        wan_isp: wan_isp(),
        traffic: traffic()
    };
}

return {
    paths,
    last_error,
    core,
    service,
    dns: dns_check,
    wan_isp,
    traffic,
    run_all
};
