// CLI entrypoint for /usr/bin/yuroray
let common = require("core.common");
let exec = require("core.exec");
let constants = require("core.constants");
let uci = require("core.uci");
let connections = require("config.connections");
let migration = require("config.migration");
let validator = require("config.validator");
let xray_api = require("xray.api");
let xray_features = require("xray.features");
let xray_generator = require("xray.generator");
let xray_subscriptions = require("xray.subscriptions");
let xray_rulesets = require("xray.rulesets");
let sub_headers = require("xray.subscription_headers");
let checks = require("diagnostics.checks");
let lifecycle = require("service.lifecycle");
let updater = require("service.updater");
let monitoring = require("service.monitoring");
let health = require("service.health");

function print_json(obj) {
    print(sprintf("%J\n", obj));
    return 0;
}

function update_all_subscriptions() {
    let settings = uci.get_all(constants.YURORAY_CONFIG_NAME, "settings") ?? {};
    let sections = uci.section_objects(constants.YURORAY_CONFIG_NAME, "section");
    let updated = 0;
    let failed = 0;
    for (let sec in sections) {
        let subs = connections.subscription_urls(sec);
        for (let i = 0; i < length(subs); i++) {
            let sub = subs[i];
            let sub_id = sub[".name"] || (sec[".name"] + "_sub_" + i);
            let url = trim(common.option(sub, "url", ""));
            if (url == "")
                continue;
            let res = xray_subscriptions.fetch_subscription(sub_id, url, settings, common.list_option(sub, "header"));
            if (res.ok) updated++;
            else failed++;
        }
    }
    return { ok: failed == 0, updated, failed };
}

function main(argv, _library) {
    let cmd = argv[0] || "status";

    if (cmd == "initd_start" || cmd == "start")
        return lifecycle.start_service();
    if (cmd == "initd_stop" || cmd == "stop")
        return lifecycle.stop_service();
    if (cmd == "initd_restart" || cmd == "restart" || cmd == "initd_reload" || cmd == "reload")
        return lifecycle.restart_service();
    if (cmd == "initd_status" || cmd == "status")
        return health.xray_running() ? 0 : 3;
    if (cmd == "initd_triggers")
        return 0;

    if (cmd == "package_postinst") {
        migration.migrate();
        exec.ok([ "/etc/init.d/yuroray-state", "enable" ]);
        exec.ok([ "/etc/init.d/yuroray-state", "restart" ]);
        return 0;
    }
    if (cmd == "package_prerm") {
        lifecycle.stop_service();
        return 0;
    }
    if (cmd == "luci_postinst") {
        exec.ok([ "/etc/init.d/yuroray-state", "restart" ]);
        return 0;
    }

    if (cmd == "enable") {
        let ok = exec.ok([ "/etc/init.d/yuroray", "enable" ]);
        return print_json({ ok, enabled: health.service_enabled() });
    }
    if (cmd == "disable") {
        let ok = exec.ok([ "/etc/init.d/yuroray", "disable" ]);
        return print_json({ ok, enabled: health.service_enabled() });
    }
    if (cmd == "core_features")
        return print_json(xray_features.capabilities());
    if (cmd == "validate")
        return print_json(validator.validate());
    if (cmd == "diagnostics")
        return print_json(checks.run_all());
    if (cmd == "check_service")
        return print_json(checks.service());
    if (cmd == "check_dns")
        return print_json(checks.dns());
    if (cmd == "check_traffic")
        return print_json(checks.traffic());
    if (cmd == "wan_isp_check")
        return print_json(checks.wan_isp());
    if (cmd == "dashboard")
        return print_json(xray_api.get_dashboard_data());
    if (cmd == "connections")
        return print_json(monitoring.get_connections());
    if (cmd == "test_latency")
        return print_json({ ok: true, latencies: xray_api.refresh_observatory_latencies(argv[1] || "") });
    if (cmd == "get_node_json")
        return print_json(xray_api.get_node_json(argv[1] || ""));
    if (cmd == "set_node_json") {
        let tag = argv[1] || "";
        let raw_json = argv[2] || "";
        let prev = xray_api.get_node_json(tag);
        let res = xray_api.set_node_json(tag, raw_json);
        if (!res.ok)
            return print_json(res);
        if (health.xray_running()) {
            let rc = lifecycle.restart_service();
            if (rc != 0) {
                if (prev.ok && prev.has_override)
                    xray_api.set_node_json(tag, sprintf("%J", prev.config));
                else
                    xray_api.reset_node_json(tag);
                lifecycle.restart_service();
                return print_json({ ok: false, error: "Xray rejected the edited server config" });
            }
        }
        else {
            xray_generator.generate();
        }
        return print_json(res);
    }
    if (cmd == "reset_node_json") {
        let res = xray_api.reset_node_json(argv[1] || "");
        if (res.ok) {
            if (health.xray_running())
                lifecycle.restart_service();
            else
                xray_generator.generate();
        }
        return print_json(res);
    }
    if (cmd == "select_node") {
        let sec_id = argv[1] || "";
        let tag = argv[2] || "";
        if (sec_id == "" || tag == "")
            return print_json({ ok: false, error: "section_id and node_tag required" });
        xray_api.select_node(sec_id, tag);
        lifecycle.restart_service();
        return print_json({ ok: true, section_id: sec_id, selected_tag: tag });
    }
    if (cmd == "auto_subscription_headers")
        return print_json(sub_headers.generate_auto_profile());
    if (cmd == "update_subscriptions") {
        let res = update_all_subscriptions();
        if (res.updated > 0 && health.xray_running())
            lifecycle.restart_service();
        return print_json(res);
    }
    if (cmd == "update_rulesets") {
        let sections = uci.section_objects(constants.YURORAY_CONFIG_NAME, "section");
        let count = xray_rulesets.update_all_rulesets(sections);
        if (count > 0 && health.xray_running())
            lifecycle.restart_service();
        return print_json({ ok: true, updated: count });
    }
    if (cmd == "check_updates")
        return print_json(updater.check_updates());
    if (cmd == "update_xray")
        return print_json(updater.update_xray());
    if (cmd == "update_app")
        return print_json(updater.update_app());
    if (cmd == "logs") {
        let out = exec.output([ "logread", "-e", "yuroray\\|xray" ]) ?? "";
        print(out);
        return 0;
    }

    warn("Unknown command: " + cmd + "\n");
    return 2;
}

return { main };
