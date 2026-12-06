#!/usr/bin/env ucode
// Lightweight ubus daemon (`yuroray`) providing fast read access for LuCI without spawning heavy processes.

let fs = require("fs");
let ubus = require("ubus");
let uloop = require("uloop");
let exec = require("core.exec");
let constants = require("core.constants");
let memory = require("core.memory");
let checks = require("diagnostics.checks");
let health = require("service.health");
let xray_api = require("xray.api");
let monitoring = require("service.monitoring");

const XRAY_LOG_FILE = "/var/run/yuroray/xray.log";
const XRAY_LOG_MAX_BYTES = 262144;
const WATCHDOG_INTERVAL_MS = 15000;
const DROP_CACHES_COOLDOWN_SEC = 60;
const MEM_RESTART_COOLDOWN_SEC = 180;

function run() {
    uloop.init();
    let conn = ubus.connect();
    if (!conn) {
        warn("yuroray-state: failed to connect to ubus\n");
        return 1;
    }

    conn.publish("yuroray", {
        state: {
            args: {},
            call: function() {
                return {
                    version: constants.YURORAY_VERSION,
                    enabled: health.service_enabled(),
                    core: checks.core(),
                    service: checks.service()
                };
            }
        },
        dashboard: {
            args: {},
            call: function() {
                return xray_api.get_dashboard_data();
            }
        },
        connections: {
            args: {},
            call: function() {
                return monitoring.get_connections();
            }
        },
        logs: {
            args: { lines: 0 },
            call: function(req) {
                let text = exec.output([ "logread", "-e", "yuroray\\|xray" ]) ?? "";
                let arr = split(text, "\n");
                let limit = req.args.lines > 0 ? req.args.lines : 300;
                if (length(arr) > limit)
                    arr = slice(arr, length(arr) - limit);
                return { lines: arr };
            }
        },
        log_text: {
            args: {},
            call: function() {
                return { text: exec.output([ "logread", "-e", "yuroray\\|xray" ]) ?? "" };
            }
        },
        usage: {
            args: {},
            call: function() {
                let stats = xray_api.query_stats();
                return {
                    up: stats.up,
                    down: stats.down,
                    service: checks.service()
                };
            }
        }
    });

    let last_drop_caches_at = 0;
    let last_mem_restart_at = 0;
    let watchdog_timer = null;
    watchdog_timer = uloop.timer(WATCHDOG_INTERVAL_MS, function() {
        try {
            let log_stat = fs.stat(XRAY_LOG_FILE);
            if (log_stat && log_stat.size > XRAY_LOG_MAX_BYTES)
                fs.writefile(XRAY_LOG_FILE, "");

            if (health.service_enabled()) {
                let pid = health.xray_pid();
                if (pid <= 0) {
                    exec.ok([ "logger", "-t", "yuroray", "[warn] Xray-core is not running while enabled, restarting" ]);
                    exec.ok([ "/etc/init.d/yuroray", "start" ]);
                }
                else {
                    let now = time();
                    let profile = memory.compute_profile();
                    let avail_kb = profile.available_kb;

                    if (avail_kb > 0 && avail_kb <= profile.low_avail_kb &&
                        now - last_drop_caches_at >= DROP_CACHES_COOLDOWN_SEC) {
                        last_drop_caches_at = now;
                        try { fs.writefile("/proc/sys/vm/drop_caches", "1\n"); } catch (de) {}
                        avail_kb = memory.meminfo().available_kb;
                    }

                    let anon_kb = memory.xray_anon_rss_kb(pid);
                    let over_hard = anon_kb >= profile.rss_hard_kb && (avail_kb <= 0 || avail_kb <= profile.low_avail_kb);
                    let runaway = anon_kb >= profile.rss_hard_kb * 2;
                    let under_pressure = avail_kb > 0 && avail_kb <= profile.critical_avail_kb && anon_kb >= profile.rss_soft_kb;

                    if (anon_kb > 0 && (over_hard || runaway || under_pressure) &&
                        now - last_mem_restart_at >= MEM_RESTART_COOLDOWN_SEC) {
                        last_mem_restart_at = now;
                        exec.ok([ "logger", "-t", "yuroray",
                            "[warn] Xray-core anon RSS " + int(anon_kb / 1024) + "MiB (avail " + int(avail_kb / 1024) +
                            "MiB), restarting to reclaim memory" ]);
                        exec.ok([ "/etc/init.d/yuroray", "restart" ]);
                    }
                }
            }
        }
        catch (e) {
        }
        watchdog_timer.set(WATCHDOG_INTERVAL_MS);
    });

    uloop.run();
    conn.disconnect();
    uloop.done();
    return 0;
}

if (ARGV[0] == "run")
    exit(run());

return { run };
