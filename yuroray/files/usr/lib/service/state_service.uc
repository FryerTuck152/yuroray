#!/usr/bin/env ucode
// Lightweight ubus daemon (`yuroray`) providing fast read access for LuCI without spawning heavy processes.

let ubus = require("ubus");
let uloop = require("uloop");
let exec = require("core.exec");
let constants = require("core.constants");
let checks = require("diagnostics.checks");
let health = require("service.health");
let xray_api = require("xray.api");
let monitoring = require("service.monitoring");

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

    let watchdog_timer = null;
    watchdog_timer = uloop.timer(15000, function() {
        try {
            if (health.service_enabled() && !health.xray_running()) {
                exec.ok([ "logger", "-t", "yuroray", "[warn] Xray-core is not running while enabled, restarting" ]);
                exec.ok([ "/etc/init.d/yuroray", "start" ]);
            }
        }
        catch (e) {
        }
        watchdog_timer.set(15000);
    });

    uloop.run();
    conn.disconnect();
    uloop.done();
    return 0;
}

if (ARGV[0] == "run")
    exit(run());

return { run };
