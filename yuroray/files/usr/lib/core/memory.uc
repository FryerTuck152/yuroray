// Router RAM inspection and adaptive low-memory tuning profile for Xray-core.

let fs = require("fs");

function meminfo() {
    let text = fs.readfile("/proc/meminfo") ?? "";
    let read_kb = (key) => int(match(text, regexp("(^|\n)" + key + ":[ \t]*([0-9]+)"))?.[2] ?? 0);
    let total_kb = read_kb("MemTotal");
    if (total_kb <= 0)
        total_kb = 131072;

    let avail_kb = read_kb("MemAvailable");
    if (avail_kb <= 0)
        avail_kb = read_kb("MemFree") + read_kb("Buffers") + read_kb("Cached");

    return {
        total_kb,
        available_kb: avail_kb,
        total_mib: int(total_kb / 1024),
        available_mib: int(avail_kb / 1024)
    };
}

function xray_rss_kb(pid) {
    if (!pid || pid <= 0)
        return 0;
    let st = fs.readfile("/proc/" + pid + "/status") ?? "";
    return int(match(st, /VmRSS:\s+([0-9]+)/)?.[1] ?? 0);
}

// Measure anonymous (heap/stack) RSS, excluding file-backed binary pages (RssFile) that Linux
// can evict on demand and that GOMEMLIMIT does not control. Falls back to VmRSS if unavailable.
function xray_anon_rss_kb(pid) {
    if (!pid || pid <= 0)
        return 0;
    let st = fs.readfile("/proc/" + pid + "/status") ?? "";
    let anon = match(st, /RssAnon:\s+([0-9]+)/);
    if (anon)
        return int(anon[1]);
    return int(match(st, /VmRSS:\s+([0-9]+)/)?.[1] ?? 0);
}

function cpu_count() {
    let text = fs.readfile("/proc/cpuinfo") ?? "";
    let count = 0;
    for (let line in split(text, "\n")) {
        if (match(line, /^processor\s*:/))
            count++;
    }
    return count > 0 ? count : 1;
}

// Compute adaptive Go runtime and Xray-core memory settings based on both MemTotal and MemAvailable.
function compute_profile() {
    let mem = meminfo();
    let total_mib = mem.total_mib;
    let avail_mib = mem.available_mib;
    let cpus = cpu_count();

    let low_ram = total_mib <= 300;
    let very_low_ram = total_mib <= 160;

    let gogc = very_low_ram ? 10 : (low_ram ? 10 : (total_mib <= 550 ? 15 : 20));

    // Cap GOMEMLIMIT well below the Linux OOM threshold: Go's GOMEMLIMIT is a soft limit that
    // only bounds the Go heap/runtime and can overshoot briefly during allocation bursts.
    let total_cap_mib;
    let max_cap_mib;
    let min_cap_mib;
    if (very_low_ram) {
        total_cap_mib = int(total_mib * 0.14);
        min_cap_mib = 14;
        max_cap_mib = 20;
    }
    else if (low_ram) {
        total_cap_mib = int(total_mib * 0.12);
        min_cap_mib = 18;
        max_cap_mib = 32;
    }
    else if (total_mib <= 550) {
        total_cap_mib = int(total_mib * 0.15);
        min_cap_mib = 24;
        max_cap_mib = 56;
    }
    else {
        total_cap_mib = int(total_mib * 0.15);
        min_cap_mib = 32;
        max_cap_mib = 64;
    }

    let limit_mib = total_cap_mib;
    if (avail_mib > 0) {
        let avail_cap_mib = int(avail_mib * 0.38);
        if (avail_cap_mib < limit_mib)
            limit_mib = avail_cap_mib;
    }
    if (limit_mib < min_cap_mib)
        limit_mib = min_cap_mib;
    if (limit_mib > max_cap_mib)
        limit_mib = max_cap_mib;

    // Limit Go P count on low-RAM routers to reduce per-P mcache allocator overhead.
    let gomaxprocs = 0;
    if (very_low_ram)
        gomaxprocs = 1;
    else if (low_ram)
        gomaxprocs = cpus > 2 ? 2 : cpus;
    else if (total_mib <= 550)
        gomaxprocs = cpus > 4 ? 4 : cpus;

    // Per-connection pipe buffer size in KiB (Xray defaults to 512 KiB on 64-bit arm64!).
    let buffer_size_kb = low_ram ? 4 : (total_mib <= 550 ? 16 : 32);

    // Idle connection teardown timeout in seconds (Xray defaults to 300s).
    let conn_idle_sec = very_low_ram ? 45 : (low_ram ? 60 : (total_mib <= 550 ? 90 : 120));

    // Bounded FakeDNS LRU pool sizes (previous default was 65535 x 2 = 131070 permanent entries).
    let fakedns_pool_v4 = very_low_ram ? 2048 : (low_ram ? 4096 : (total_mib <= 550 ? 8192 : 16384));
    let fakedns_pool_v6 = very_low_ram ? 1024 : (low_ram ? 2048 : (total_mib <= 550 ? 4096 : 8192));

    // Watchdog thresholds for proactive cache drop and graceful Xray recycle before OOM killer fires.
    let low_avail_kb = int(mem.total_kb * 0.12);
    if (low_avail_kb < 20480) low_avail_kb = 20480;
    if (low_avail_kb > 65536) low_avail_kb = 65536;

    let critical_avail_kb = int(mem.total_kb * 0.08);
    if (critical_avail_kb < 14336) critical_avail_kb = 14336;
    if (critical_avail_kb > 40960) critical_avail_kb = 40960;

    let rss_soft_kb = limit_mib * 1024;
    let rss_hard_kb = (limit_mib + (low_ram ? 20 : 32)) * 1024;

    return {
        total_kb: mem.total_kb,
        available_kb: mem.available_kb,
        total_mib,
        available_mib: avail_mib,
        low_ram,
        very_low_ram,
        gogc,
        gomemlimit_mib: limit_mib,
        gomemlimit: limit_mib + "MiB",
        gomaxprocs,
        buffer_size_kb,
        conn_idle_sec,
        fakedns_pool_v4,
        fakedns_pool_v6,
        low_avail_kb,
        critical_avail_kb,
        rss_soft_kb,
        rss_hard_kb
    };
}

function daemon_env(profile) {
    let p = profile ?? compute_profile();
    let env = {
        GOGC: "" + p.gogc,
        GOMEMLIMIT: p.gomemlimit,
        GODEBUG: "madvdontneed=1",
        XRAY_CONF_GEOLOADER: "memconservative"
    };
    if (p.gomaxprocs > 0)
        env.GOMAXPROCS = "" + p.gomaxprocs;
    return env;
}

// Strict low-RAM environment for short-lived xray helper commands (`version`, `api statsquery`, `run -test`).
function helper_env(limit_mib) {
    let mib = limit_mib && limit_mib > 0 ? limit_mib : 16;
    return {
        GOGC: "10",
        GOMEMLIMIT: mib + "MiB",
        GOMAXPROCS: "1",
        GODEBUG: "madvdontneed=1",
        XRAY_CONF_GEOLOADER: "memconservative"
    };
}

function env_shell_prefix(env) {
    let parts = [];
    for (let k, v in (env ?? {}))
        push(parts, k + "=" + v);
    return join(" ", parts);
}

return {
    meminfo,
    xray_rss_kb,
    xray_anon_rss_kb,
    cpu_count,
    compute_profile,
    daemon_env,
    helper_env,
    env_shell_prefix
};
