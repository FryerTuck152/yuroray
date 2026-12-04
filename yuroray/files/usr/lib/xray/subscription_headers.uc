// Subscription HTTP headers management.
// IMPORTANT: By default ALL header fields are empty ("")!
// Auto-generation is ONLY invoked when the user explicitly clicks the "Auto" button.

let fs = require("fs");
let common = require("core.common");
let packages = require("core.packages");
let uci = require("core.uci");

let as_string = common.as_string;

let paths = {
    openwrt_release: "/etc/openwrt_release",
    sysinfo_model: "/tmp/sysinfo/model"
};

function clean_header_value(value) {
    return trim(replace(as_string(value), /[\r\n]+/g, " "));
}

function shell_quote(value) {
    return "'" + replace(as_string(value), /'/g, "'\\''") + "'";
}

function command_output(command) {
    let pipe = fs.popen(command, "r");
    if (!pipe)
        return "";
    let output = pipe.read("all");
    let status = pipe.close();
    return status == 0 && output != null ? as_string(output) : "";
}

function detect_os_version() {
    let data = fs.readfile(paths.openwrt_release);
    if (data != null) {
        let prefix = "DISTRIB_RELEASE='";
        for (let line in split(as_string(data), "\n")) {
            if (substr(line, 0, length(prefix)) != prefix)
                continue;
            let rest = substr(line, length(prefix));
            let quote = rindex(rest, "'");
            let value = clean_header_value(quote >= 0 ? substr(rest, 0, quote) : rest);
            if (value != "")
                return value;
        }
    }
    return "";
}

function detect_device_model() {
    let model = clean_header_value(fs.readfile(paths.sysinfo_model));
    return model != "" ? model : "OpenWrt Router";
}

function generate_hwid() {
    let mac = clean_header_value(fs.readfile("/sys/class/net/eth0/address"));
    if (mac == "")
        mac = clean_header_value(fs.readfile("/sys/class/net/br-lan/address"));

    let input = mac + "-" + detect_device_model();
    let output = split(trim(command_output("printf %s " + shell_quote(input) + " | md5sum")), /[ \t]+/)[0] || "";
    let hash = substr(output, 0, 16);
    if (length(hash) < 16)
        return "";
    return substr(hash, 0, 4) + "-" + substr(hash, 4, 4) + "-" + substr(hash, 8, 4) + "-" + substr(hash, 12, 4);
}

function detect_user_agent() {
    let ver = packages.xray_version();
    return ver != "" ? "xray/" + ver : "xray";
}

function detect_device_locale() {
    let lang = lc(clean_header_value(uci.get("luci", "main", "lang")));
    if (lang == "" || lang == "auto")
        return "en-US";
    if (lang == "ru")
        return "ru-RU";
    if (lang == "en")
        return "en-US";
    if (index(lang, "_") >= 0)
        lang = replace(lang, /_/g, "-");
    return lang;
}

// Called ONLY when the user clicks "Auto" in Settings UI.
function generate_auto_profile() {
    return {
        sub_user_agent: detect_user_agent(),
        sub_hwid: generate_hwid(),
        sub_device_os: "OpenWrt Linux",
        sub_ver_os: detect_os_version(),
        sub_device_model: detect_device_model(),
        sub_device_locale: detect_device_locale()
    };
}

// Builds the actual HTTP headers map from UCI settings + optional per-subscription overrides.
// Empty fields are NOT sent at all.
function resolve_headers(settings, extra_lines) {
    let headers = {};

    let mapping = [
        [ "sub_user_agent", "User-Agent" ],
        [ "sub_hwid", "X-HWID" ],
        [ "sub_device_os", "X-Device-OS" ],
        [ "sub_ver_os", "X-Ver-OS" ],
        [ "sub_device_model", "X-Device-Model" ],
        [ "sub_device_locale", "X-Device-Locale" ]
    ];

    for (let pair in mapping) {
        let val = clean_header_value(settings?.[pair[0]]);
        if (val != "")
            headers[pair[1]] = val;
    }

    // Parse optional custom header lines from settings or per-subscription config
    let all_extra = [];
    for (let src in [ settings?.sub_extra_headers, extra_lines ]) {
        if (type(src) == "array") {
            for (let line in src)
                push(all_extra, line);
        }
        else if (type(src) == "string" && trim(src) != "") {
            for (let line in split(src, "\n"))
                push(all_extra, line);
        }
    }

    for (let line in all_extra) {
        let parsed = parse_header_line(line);
        if (parsed.valid)
            headers[parsed.name] = parsed.value;
    }

    return headers;
}

function parse_header_line(value) {
    value = as_string(value);
    let separator = index(value, ":");
    if (separator <= 0)
        return { valid: false, message: "expected 'Name: Value'" };

    let name = trim(substr(value, 0, separator));
    let header_value = trim(substr(value, separator + 1));
    if (match(name, /^[!#$%&'*+\-.^_`|~0-9A-Za-z]+$/) == null)
        return { valid: false, message: "header name contains invalid characters" };
    if (match(header_value, /[\r\n]/) != null)
        return { valid: false, message: "header value contains a line break" };

    return { valid: true, name, value: header_value };
}

return {
    paths,
    detect_os_version,
    detect_device_model,
    generate_hwid,
    detect_user_agent,
    generate_auto_profile,
    resolve_headers,
    parse_header_line
};
