// Xray-core binary detection and feature capability reporting.
let fs = require("fs");
let exec = require("core.exec");
let memory = require("core.memory");
let packages = require("core.packages");

let paths = {
    binary: "/usr/bin/xray"
};

function version() {
    if (fs.stat(paths.binary) == null)
        return "";
    return packages.parse_xray_version(exec.output_env(memory.helper_env(16), [ paths.binary, "version" ]));
}

function installed() {
    return fs.stat(paths.binary) != null;
}

function core_problem() {
    if (!installed())
        return "Xray-core binary (/usr/bin/xray) is not installed";
    let ver = version();
    if (ver == "")
        return "Unable to execute /usr/bin/xray version";
    return "";
}

function capabilities() {
    let ok = installed();
    return {
        core: "xray",
        installed: ok,
        version: ok ? version() : "",
        protocols: {
            vless: ok,
            vmess: ok,
            trojan: ok,
            shadowsocks: ok,
            wireguard: ok,
            socks: ok,
            http: ok,
            reality: ok,
            xhttp: ok
        },
        tproxy: ok,
        observatory: ok,
        stats: ok
    };
}

return {
    paths,
    installed,
    version,
    core_problem,
    capabilities
};
