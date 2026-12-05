// Yuroray lifecycle manager: generates Xray config, applies nftables TPROXY rules,
// and launches Xray-core with low-RAM Go GC tuning (GOGC=25 + adaptive GOMEMLIMIT).

let fs = require("fs");
let common = require("core.common");
let exec = require("core.exec");
let constants = require("core.constants");
let memory = require("core.memory");
let uci = require("core.uci");
let validator = require("config.validator");
let xray_generator = require("xray.generator");
let xray_constants = require("xray.constants");
let xray_features = require("xray.features");
let nft_apply = require("nft.apply");
let nft_ruleset_sync = require("nft.ruleset_sync");
let health = require("service.health");

const PID_FILE = "/var/run/yuroray/xray.pid";
const XRAY_LOG_FILE = "/var/run/yuroray/xray.log";

function log_msg(level, msg) {
    exec.ok([ "logger", "-t", "yuroray", "[" + level + "] " + msg ]);
}

// Compute adaptive GOMEMLIMIT so Xray stays within router RAM budget.
function compute_gomemlimit_mib() {
    return memory.compute_profile().gomemlimit;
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
    let mem_profile = memory.compute_profile();

    // Verify generated config with `xray run -test` before switching traffic
    if (!exec.ok_env(memory.helper_env(mem_profile.gomemlimit_mib), [ xray_features.paths.binary, "run", "-test", "-c", gen.config_path ])) {
        log_msg("error", "Xray config test failed for " + gen.config_path);
        return 1;
    }

    stop_xray();

    common.ensure_dir(xray_constants.RUNTIME_DIR);
    let env = memory.daemon_env(mem_profile);
    let env_prefix = memory.env_shell_prefix(env);
    log_msg("info", "Starting Xray-core (GOGC=" + env.GOGC + ", GOMEMLIMIT=" + env.GOMEMLIMIT +
        (env.GOMAXPROCS ? ", GOMAXPROCS=" + env.GOMAXPROCS : "") + ", avail=" + mem_profile.available_mib + "MiB)");

    // Launch Xray in background detached from SIGHUP and procd's fd 1000 lock
    let cmd = "trap '' HUP; " + env_prefix + " " + xray_features.paths.binary +
              " run -c '" + gen.config_path + "' </dev/null >'" + XRAY_LOG_FILE + "' 2>&1 1000>&- & echo $! > '" + PID_FILE + "'";
    if (!exec.ok([ "sh", "-c", cmd ])) {
        log_msg("error", "Failed to launch Xray-core process");
        warn("Failed to launch Xray-core process\n");
        return 1;
    }

    // Wait for Xray to initialize and bind sockets, then verify it stayed alive
    sleep(800);
    if (!health.xray_running()) {
        let log_tail = trim(fs.readfile(XRAY_LOG_FILE) ?? "");
        let reason = log_tail != "" ? substr(replace(log_tail, /\r?\n/g, " | "), 0, 300) : "process exited immediately";
        log_msg("error", "Xray-core exited unexpectedly after start: " + reason);
        warn("Xray-core failed to start: " + reason + "\n");
        fs.unlink(PID_FILE);
        return 1;
    }

    // Ensure br_netfilter does not break transparent proxying on br-lan
    try {
        if (type(nft_apply.ensure_bridge_netfilter_disabled) == "function")
            nft_apply.ensure_bridge_netfilter_disabled();
    }
    catch (e) {
    }

    // Ensure fw4 input rules include yuroray.nft (needed on first install before firewall reload)
    try {
        let fw4_input = exec.output([ "nft", "list", "chain", "inet", "fw4", "input" ]) ?? "";
        if (fw4_input != "" && index(fw4_input, "yuroray:") < 0)
            exec.ok([ "fw4", "reload" ]);
    }
    catch (e) {
    }

    // Apply TPROXY nftables rules
    try {
        if (type(nft_apply.build) == "function" && type(nft_apply.apply) == "function") {
            let built = nft_apply.build();
            nft_apply.apply(built);
            if (type(nft_ruleset_sync.sync_once) == "function")
                nft_ruleset_sync.sync_once();
        }
    }
    catch (e) {
        log_msg("error", "nftables apply failed: " + e);
        warn("nftables apply failed: " + e + "\n");
        try { nft_apply.clear(); } catch (ce) {}
        stop_xray();
        return 1;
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
