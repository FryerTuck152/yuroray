// Ruleset loader & parser for Xray-core routing and nftables IP sets.
let fs = require("fs");
let common = require("core.common");
let exec = require("core.exec");
let core_ip = require("core.ip");
let xray_constants = require("xray.constants");

let as_string = common.as_string;
let list_option = common.list_option;

function safe_id(val) {
    return replace(as_string(val), /[^A-Za-z0-9_.-]/g, "_");
}

function ruleset_cache_path(url) {
    let hash = replace(url, /[^A-Za-z0-9]/g, "_");
    if (length(hash) > 64)
        hash = substr(hash, length(hash) - 64);
    return xray_constants.RULESETS_CACHE_DIR + "/" + hash + ".txt";
}

function fetch_ruleset_text(url) {
    common.ensure_dir(xray_constants.RULESETS_CACHE_DIR);
    let path = ruleset_cache_path(url);
    let tmp = path + ".tmp";
    if (exec.ok([ "uclient-fetch", "-q", "-T", "20", "-O", tmp, url ])) {
        fs.rename(tmp, path);
        return fs.readfile(path) ?? "";
    }
    fs.unlink(tmp);
    return fs.readfile(path) ?? "";
}

function parse_list_text(text) {
    let domains = [];
    let ips = [];
    for (let raw in split(as_string(text), /\r?\n/)) {
        let line = trim(replace(raw, /#.*$/, ""));
        if (line == "")
            continue;
        if (core_ip.ip_family(line) > 0)
            push(ips, line);
        else if (substr(line, 0, 7) == "domain:" || substr(line, 0, 5) == "full:" ||
                 substr(line, 0, 8) == "geosite:" || substr(line, 0, 7) == "regexp:" ||
                 substr(line, 0, 8) == "keyword:")
            push(domains, line);
        else if (match(line, /^[A-Za-z0-9._-]+\.[A-Za-z]{2,}$/))
            push(domains, "domain:" + lc(line));
    }
    return { domains, ips };
}

function collect_section_rules(section) {
    let domains = [];
    let ips = [];

    for (let d in list_option(section, "user_domain_list")) {
        d = trim(as_string(d));
        if (d != "")
            push(domains, index(d, ":") >= 0 ? d : "domain:" + lc(d));
    }

    for (let ip in list_option(section, "user_subnet_list")) {
        ip = trim(as_string(ip));
        if (ip != "" && core_ip.ip_family(ip) > 0)
            push(ips, ip);
    }

    // Built-in community / geosite categories
    for (let cat in list_option(section, "community_lists")) {
        cat = lc(trim(as_string(cat)));
        if (cat != "")
            push(domains, "geosite:" + cat);
    }

    // Remote custom text lists
    for (let url in list_option(section, "remote_domain_lists")) {
        url = trim(as_string(url));
        if (url == "")
            continue;
        let cached = fs.readfile(ruleset_cache_path(url));
        if (cached != null) {
            let parsed = parse_list_text(cached);
            for (let d in parsed.domains) push(domains, d);
            for (let ip in parsed.ips) push(ips, ip);
        }
    }

    for (let url in list_option(section, "remote_subnet_lists")) {
        url = trim(as_string(url));
        if (url == "")
            continue;
        let cached = fs.readfile(ruleset_cache_path(url));
        if (cached != null) {
            let parsed = parse_list_text(cached);
            for (let ip in parsed.ips) push(ips, ip);
        }
    }

    return { domains, ips };
}

function collect_section_ips(section) {
    return collect_section_rules(section).ips;
}

function update_all_rulesets(sections) {
    let updated = 0;
    for (let sec in sections) {
        for (let key in [ "remote_domain_lists", "remote_subnet_lists" ]) {
            for (let url in list_option(sec, key)) {
                url = trim(as_string(url));
                if (url != "" && fetch_ruleset_text(url) != "")
                    updated++;
            }
        }
    }
    return updated;
}

return {
    ruleset_cache_path,
    fetch_ruleset_text,
    parse_list_text,
    collect_section_rules,
    collect_section_ips,
    update_all_rulesets
};
