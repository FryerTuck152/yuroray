// Syncs cached remote IP/CIDR rulesets into Yuroray's nftables sets without polling Clash API.
let common = require("core.common");
let exec = require("core.exec");
let constants = require("core.constants");
let core_ip = require("core.ip");
let uci = require("core.uci");
let rulesets = require("xray.rulesets");

const TABLE = constants.NFT_TABLE_NAME;
const ELEMENTS_PER_COMMAND = 5000;

function add_elements_lines(lines, set_name, elements) {
    if (length(elements) == 0)
        return;
    for (let i = 0; i < length(elements); i += ELEMENTS_PER_COMMAND) {
        let chunk = slice(elements, i, i + ELEMENTS_PER_COMMAND);
        push(lines, "add element inet " + TABLE + " " + set_name + " { " + join(",", chunk) + " }");
    }
}

function sync_section_ip_sets(section_name, ips) {
    let v4 = [];
    let v6 = [];
    for (let item in ips) {
        let fam = core_ip.ip_family(item);
        if (fam == 4)
            push(v4, item);
        else if (fam == 6)
            push(v6, item);
    }

    let prefix = "YURORAY_rule_" + common.as_string(section_name);
    let lines = [];
    if (length(v4) > 0) {
        push(lines, "flush set inet " + TABLE + " " + prefix + "_subnets");
        add_elements_lines(lines, prefix + "_subnets", v4);
    }
    if (length(v6) > 0) {
        push(lines, "flush set inet " + TABLE + " " + prefix + "_subnets6");
        add_elements_lines(lines, prefix + "_subnets6", v6);
    }
    if (length(lines) == 0)
        return true;

    let res = exec.feed([ "nft", "-f", "-" ], join("\n", lines) + "\n");
    return res.status == 0;
}

function sync_once() {
    let sections = uci.section_objects(constants.YURORAY_CONFIG_NAME, "section");
    let ok = true;
    for (let sec in sections) {
        if (!common.bool_option(sec, "enabled", true))
            continue;
        let ips = rulesets.collect_section_ips(sec);
        if (length(ips) > 0 && !sync_section_ip_sets(sec[".name"], ips))
            ok = false;
    }
    return ok;
}

return {
    sync_once,
    sync_section_ip_sets
};
