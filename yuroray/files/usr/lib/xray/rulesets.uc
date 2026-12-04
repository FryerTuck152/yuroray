// Ruleset loader & parser for Xray-core routing and nftables IP sets.
let fs = require("fs");
let common = require("core.common");
let exec = require("core.exec");
let core_ip = require("core.ip");
let connections = require("config.connections");
let xray_constants = require("xray.constants");

let as_string = common.as_string;
let list_option = common.list_option;

const TACHYON_LIST_BASE_URL = "https://raw.githubusercontent.com/Dushnilin/tachyon-lists/main/release/json";

const TACHYON_SUBNET_LISTS = {
    ru_blocked: true,
    ru_blocked_all: true,
    antifilter: true,
    refilter: true,
    ru_whitelist: true,
    ru_domains: true,
    netflix: true,
    discord: true,
    telegram: true,
    meta: true,
    twitter: true,
    zoom_teams: true,
    discord_voice: true,
    games_all: true,
    callofduty: true,
    origin: true,
    playstation: true,
    pubg: true,
    roblox: true,
    cs2_dota2: true,
    cloudflare: true,
    cloudfront: true,
    fastly: true,
    hetzner: true,
    ovh: true,
    digitalocean: true,
    doh_dot_dns: true,
    vps_clouds: true,
    tor: true,
    et_spamhaus_block: true,
    hagezi_tif_ip_block: true,
    botnet_attackers_ip_block: true,
    google_meet: true,
    geoip_ru: true,
    geoip_us: true,
    geoip_cn: true
};

// Fallback geosite.dat tags when offline and geosite.dat is installed.
const GEOSITE_TAG_MAP = {
    ai: "category-ai-!cn",
    chatgpt: "openai",
    claude: "anthropic",
    cloudflare: "cloudflare",
    digitalocean: "digitalocean",
    discord: "discord",
    facebook: "facebook",
    gemini: "google-gemini",
    github: "github",
    google_play: "google-play",
    hetzner: "hetzner",
    instagram: "instagram",
    ovh: "ovh",
    roblox: "roblox",
    spotify: "spotify",
    supercell: "supercell",
    telegram: "telegram",
    tiktok: "tiktok",
    twitch: "twitch",
    whatsapp: "whatsapp",
    x: "twitter",
    youtube: "youtube",
    ads: "category-ads-all"
};

function safe_id(val) {
    return replace(as_string(val), /[^A-Za-z0-9_.-]/g, "_");
}

function geosite_dat_present() {
    return fs.stat("/usr/share/xray/geosite.dat") != null ||
           fs.stat("/usr/bin/geosite.dat") != null;
}

function tachyon_list_url(id) {
    return TACHYON_LIST_BASE_URL + "/" + safe_id(lc(trim(as_string(id)))) + ".json";
}

function ruleset_cache_path(url) {
    let hash = replace(url, /[^A-Za-z0-9]/g, "_");
    if (length(hash) > 64)
        hash = substr(hash, length(hash) - 64);
    return xray_constants.RULESETS_CACHE_DIR + "/" + hash + ".txt";
}

function fetch_ruleset_text(url) {
    url = trim(as_string(url));
    if (url == "")
        return "";
    if (substr(url, 0, 1) == "/")
        return fs.readfile(url) ?? "";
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

function read_ruleset_text(ref) {
    ref = trim(as_string(ref));
    if (ref == "")
        return null;
    if (substr(ref, 0, 1) == "/")
        return fs.readfile(ref);
    return fs.readfile(ruleset_cache_path(ref));
}

function parse_singbox_json(obj) {
    let domains = [];
    let ips = [];
    if (type(obj) != "object" || type(obj.rules) != "array")
        return { domains, ips };

    for (let rule in obj.rules) {
        if (type(rule) != "object")
            continue;
        for (let d in (type(rule.domain) == "array" ? rule.domain : []))
            push(domains, "full:" + lc(as_string(d)));
        for (let d in (type(rule.domain_suffix) == "array" ? rule.domain_suffix : []))
            push(domains, "domain:" + lc(as_string(d)));
        for (let d in (type(rule.domain_keyword) == "array" ? rule.domain_keyword : []))
            push(domains, "keyword:" + as_string(d));
        for (let d in (type(rule.domain_regex) == "array" ? rule.domain_regex : []))
            push(domains, "regexp:" + as_string(d));
        for (let ip in (type(rule.ip_cidr) == "array" ? rule.ip_cidr : [])) {
            let s = trim(as_string(ip));
            if (s != "" && core_ip.ip_family(s) > 0)
                push(ips, s);
        }
    }
    return { domains, ips };
}

function parse_list_text(text) {
    let trimmed = trim(as_string(text));
    if (substr(trimmed, 0, 1) == "{") {
        let obj = common.parse_json(trimmed);
        if (type(obj) == "object" && type(obj.rules) == "array")
            return parse_singbox_json(obj);
    }

    let domains = [];
    let ips = [];
    for (let raw in split(as_string(text), /\r?\n/)) {
        let line = trim(replace(replace(raw, /[[:space:]]*\/\/.*$/, ""), /#.*$/, ""));
        if (line == "")
            continue;
        if (core_ip.ip_family(line) > 0)
            push(ips, line);
        else if (substr(line, 0, 7) == "domain:" || substr(line, 0, 5) == "full:" ||
                 substr(line, 0, 8) == "geosite:" || substr(line, 0, 7) == "regexp:" ||
                 substr(line, 0, 8) == "keyword:")
            push(domains, line);
        else if (substr(line, 0, 6) == "regex:")
            push(domains, "regexp:" + substr(line, 6));
        else if (match(line, /^[A-Za-z0-9._-]+\.[A-Za-z]{2,}$/))
            push(domains, "domain:" + lc(line));
    }
    return { domains, ips };
}

function add_unique(list, seen, item) {
    if (item != "" && !seen[item]) {
        seen[item] = true;
        push(list, item);
    }
}

function collect_section_rules(section) {
    let domains = [];
    let ips = [];
    let seen_d = {};
    let seen_i = {};

    // 1. Primary LuCI destinations field (domains + IP/CIDRs)
    let dest = connections.destinations(section);
    for (let d in (dest.domain ?? []))
        add_unique(domains, seen_d, "full:" + d);
    for (let d in (dest.domain_suffix ?? []))
        add_unique(domains, seen_d, "domain:" + d);
    for (let d in (dest.domain_keyword ?? []))
        add_unique(domains, seen_d, "keyword:" + d);
    for (let d in (dest.domain_regex ?? []))
        add_unique(domains, seen_d, "regexp:" + d);
    for (let ip in (dest.ip_cidr ?? []))
        add_unique(ips, seen_i, ip);

    // 2. Legacy explicit domain/subnet lists
    for (let d in list_option(section, "user_domain_list")) {
        d = trim(as_string(d));
        if (d != "")
            add_unique(domains, seen_d, index(d, ":") >= 0 ? d : "domain:" + lc(d));
    }

    for (let ip in list_option(section, "user_subnet_list")) {
        ip = trim(as_string(ip));
        if (ip != "" && core_ip.ip_family(ip) > 0)
            add_unique(ips, seen_i, ip);
    }

    // 3. Built-in tachyon-lists categories (with geosite.dat fallback if offline)
    for (let cat in connections.community_lists(section)) {
        cat = lc(trim(as_string(cat)));
        if (cat == "")
            continue;
        let url = tachyon_list_url(cat);
        let cached = read_ruleset_text(url);
        if (cached == null)
            cached = fetch_ruleset_text(url);
        if (cached != null && cached != "") {
            let parsed = parse_list_text(cached);
            for (let d in parsed.domains) add_unique(domains, seen_d, d);
            for (let ip in parsed.ips) add_unique(ips, seen_i, ip);
        }
        else if (geosite_dat_present()) {
            let tag = GEOSITE_TAG_MAP[cat];
            if (tag)
                add_unique(domains, seen_d, "geosite:" + tag);
        }
    }

    // 4. Custom rule_set / rule_set_with_subnets and legacy remote_*_lists
    let rule_refs = [
        ...connections.rule_sets(section),
        ...connections.rule_sets_with_subnets(section),
        ...list_option(section, "remote_domain_lists"),
        ...list_option(section, "remote_subnet_lists")
    ];
    for (let ref in rule_refs) {
        let cached = read_ruleset_text(ref);
        if (cached != null) {
            let parsed = parse_list_text(cached);
            for (let d in parsed.domains) add_unique(domains, seen_d, d);
            for (let ip in parsed.ips) add_unique(ips, seen_i, ip);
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
        for (let cat in connections.community_lists(sec)) {
            cat = lc(trim(as_string(cat)));
            if (cat != "" && fetch_ruleset_text(tachyon_list_url(cat)) != "")
                updated++;
        }
        let refs = [
            ...connections.rule_sets(sec),
            ...connections.rule_sets_with_subnets(sec),
            ...list_option(sec, "remote_domain_lists"),
            ...list_option(sec, "remote_subnet_lists")
        ];
        for (let url in refs) {
            url = trim(as_string(url));
            if (url != "" && (substr(url, 0, 7) == "http://" || substr(url, 0, 8) == "https://")) {
                if (fetch_ruleset_text(url) != "")
                    updated++;
            }
        }
    }
    return updated;
}

function community_tag(section_name, community) {
    return "community_" + safe_id(section_name) + "_" + safe_id(community);
}

function community_has_subnets(community) {
    return !!TACHYON_SUBNET_LISTS[lc(trim(as_string(community)))];
}

function custom_reference_tag(reference) {
    return "custom_" + safe_id(reference);
}

return {
    geosite_dat_present,
    ruleset_cache_path,
    fetch_ruleset_text,
    parse_list_text,
    collect_section_rules,
    collect_section_ips,
    update_all_rulesets,
    community_tag,
    community_has_subnets,
    custom_reference_tag
};
