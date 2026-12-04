let fs = require("fs");
let exec = require("core.exec");

let paths = {
    opkg_status: "/usr/lib/opkg/status",
    xray_binary: "/usr/bin/xray"
};

function apk_present() {
    return exec.ok([ "sh", "-c", "command -v apk" ]);
}

function apk_installed(name) {
    return apk_present() && exec.ok([ "apk", "info", "-e", name ]);
}

function opkg_status_installed(status) {
    let words = split(trim(status), /[ \t]+/);
    return words[length(words) - 1] == "installed";
}

function opkg_status_version(text, name) {
    let stanza = {};
    for (let line in [ ...split(text ?? "", "\n"), "" ]) {
        line = trim(line);
        if (line == "") {
            if (stanza.Package == name && opkg_status_installed(stanza.Status ?? ""))
                return stanza.Version ?? "";
            stanza = {};
            continue;
        }
        let parts = match(line, /^(Package|Version|Status): (.*)$/);
        if (parts)
            stanza[parts[1]] = trim(parts[2]);
    }
    return "";
}

function opkg_version(name) {
    let text = fs.readfile(paths.opkg_status);
    if (text != null)
        return opkg_status_version(text, name);

    let prefix = name + " - ";
    for (let line in split(exec.output([ "opkg", "list-installed" ]) ?? "", "\n"))
        if (substr(line, 0, length(prefix)) == prefix)
            return trim(substr(line, length(prefix)));
    return "";
}

function opkg_installed(name) {
    return opkg_version(name) != "";
}

function installed(name) {
    return apk_installed(name) || opkg_installed(name);
}

function apk_list_version(name, output) {
    let prefix = name + "-";
    for (let field in split(output ?? "", /[ \t\r\n]+/))
        if (length(field) > length(prefix) && substr(field, 0, length(prefix)) == prefix)
            return substr(field, length(prefix));
    return "";
}

function apk_manifest_version(name, output) {
    let found = false;
    for (let line in split(output ?? "", "\n")) {
        line = trim(line);
        if (substr(line, 0, 2) == "P:")
            found = substr(line, 2) == name;
        else if (found && substr(line, 0, 2) == "V:")
            return substr(line, 2);
    }
    return "";
}

function apk_version(name) {
    if (!apk_installed(name))
        return "";
    return apk_list_version(name, exec.output([ "apk", "list", "--installed", name ])) ||
        apk_manifest_version(name, exec.output([ "apk", "list", "--installed", "--manifest", name ])) ||
        apk_manifest_version(name, exec.output([ "apk", "list", "--installed", "--manifest" ])) ||
        apk_list_version(name, exec.output([ "apk", "info", "-v", name ]));
}

// Parse Xray version string from `xray version` output, e.g. "Xray 25.3.6 (Xray, Penetrates Everything.)"
function parse_xray_version(output) {
    let m = match(output ?? "", /Xray\s+v?([0-9]+\.[0-9]+\.[0-9]+)/);
    return m ? m[1] : "";
}

function xray_version() {
    if (fs.stat(paths.xray_binary) == null)
        return "";
    return parse_xray_version(exec.output([ paths.xray_binary, "version" ]));
}

function version(name) {
    if (name == "xray-core" || name == "xray")
        return xray_version() || apk_version("xray-core") || opkg_version("xray-core");
    return apk_version(name) || opkg_version(name);
}

return {
    paths,
    apk_present,
    installed,
    opkg_installed,
    opkg_version,
    opkg_status_version,
    apk_version,
    version,
    parse_xray_version,
    xray_version
};
