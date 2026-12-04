// Yuroray lifecycle manager: generates Xray config, applies nftables TPROXY rules,
// and launches Xray-core with low-RAM Go GC tuning (GOGC=25 + adaptive GOMEMLIMIT).

let fs = require("fs");
let common = require("core.common");
let exec = require("core.exec");
let constants = require("core.constants");
let uci = require("core.uci");
let validator = require("config.validator");
let xray_generator = require("xray.generator");
let xray_constants = require("xray.constants");
let xray_features = require("xray.features");
let nft_apply = require("nft.apply");
let health = require("service.health");

const PID_FILE = "/var/run/yuroray/xray.pid";

function log_msg(level, msg) {
    exec.ok([ "logger", "-t", "yuroray", "[" + level + "] " + msg ]);
}

// Compute adaptive GOMEMLIMIT (~40% of total RAM, clamped to 24..128 MiB) so Xray never OOMs weak routers.
function compute_gomemlimit_mib() {
    let text = fs.readfile("/proc/meminfo") ?? "";
    let total_kb = int(match(text, /MemTotal:\s+([0-9]+)/)?.[1] ?? 131072);
    let mib = int((total_kb / 1024) * 0.40);
    if (mib < 24) mib = 24;
    if (mib > 128) mib = 128;
    return mib + "MiB";
}

function stop_xray() {
    let pid = health.xray_pid();
    if (pid > 0) {
        exec.ok([ "kill", "-TERM", "" + pid ]);
        for (let i = 0; i < 15; i++) {
            if (!health.pid_is_xray(pid))
                break;
            sleep(200);
        }
        if (health.pid_is_xray(pid))
            exec.ok([ "kill", "-KILL", "" + pid ]);
    }
    fs.unlink(PID_FILE);
}

function start_service() {
    if (!xray_features.installed()) {
        log_msg("error", "Xray-core binary /usr/bin/xray is not installed");
        return 1;
    }

    let check = validator.validate();
    if (!check.ok) {
        log_msg("error", "Config validation failed: " + join("; ", check.errors));
        return 1;
    }

    log_msg("info", "Generating Xray-core configuration");
    let gen = xray_generator.generate();

    // Verify generated config with `xray run -test` before switching traffic
    if (!exec.ok([ xray_features.paths.binary, "run", "-test", "-c", gen.config_path ])) {
        log_msg("error", "Xray config test failed for " + gen.config_path);
        return 1;
    }

    stop_xray();

    common.ensure_dir(xray_constants.RUNTIME_DIR);
    let memlimit = compute_gomemlimit_mib();
    log_msg("info", "Starting Xray-core (GOGC=25, GOMEMLIMIT=" + memlimit + ")");

    // Launch Xray in background with memory-optimized Go runtime environment
    let cmd = "GOGC=25 GOMEMLIMIT=" + memlimit + " " + xray_features.paths.binary +
              " run -c '" + gen.config_path + "' </dev/null >/dev/null 2>&1 & echo $! > '" + PID_FILE + "'";
    if (!exec.ok([ "sh", "-c", cmd ])) {
        log_msg("error", "Failed to launch Xray-core process");
        return 1;
    }

    // Wait briefly for Xray to bind sockets
    for (let i = 0; i < 10; i++) {
        if (health.xray_running())
            break;
        sleep(200);
    }

    if (!health.xray_running()) {
        log_msg("error", "Xray-core exited unexpectedly after start");
        return 1;
    }

    // Apply TPROXY nftables rules
    try {
        if (type(nft_apply.apply) == "function")
            nft_apply.apply();
    }
    catch (e) {
        log_msg("warn", "nftables apply warning: " + e);
    }

    log_msg("info", "Yuroray started successfully");
    return 0;
}

function stop_service() {
    log_msg("info", "Stopping Yuroray");
    try {
        if (type(nft_apply.clear) == "function")
            nft_apply.clear();
    }
    catch (e) {
    }
    stop_xray();
    log_msg("info", "Yuroray stopped");
    return 0;
}

function restart_service() {
    stop_service();
    return start_service();
}

return {
    compute_gomemlimit_mib,
    start_service,
    stop_service,
    restart_service
};
