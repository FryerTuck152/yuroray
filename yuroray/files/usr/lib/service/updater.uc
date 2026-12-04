// App (yuroray) and Xray-core updater — exposed inside the Status tab (Components tab removed).
let fs = require("fs");
let common = require("core.common");
let exec = require("core.exec");
let constants = require("core.constants");
let uci = require("core.uci");
let packages = require("core.packages");
let core_version = require("core.version");
let xray_features = require("xray.features");

const GITHUB_API = "https://api.github.com/repos/";

function detect_xray_arch() {
    let arch = trim(exec.output([ "uname", "-m" ]) ?? "");
    if (arch == "x86_64") return "64";
    if (arch == "aarch64") return "arm64-v8a";
    if (substr(arch, 0, 5) == "armv7") return "arm32-v7a";
    if (substr(arch, 0, 5) == "armv6") return "arm32-v6";
    if (arch == "mips") return "mips32";
    if (arch == "mipsel") return "mips32le";
    if (arch == "mips64") return "mips64";
    if (arch == "mips64el") return "mips64le";
    if (arch == "riscv64") return "riscv64";
    return "";
}

function fetch_github_latest(repo) {
    let raw = exec.output([ "uclient-fetch", "-q", "-T", "12", "-O", "-", GITHUB_API + repo + "/releases/latest" ]);
    let data = common.parse_json(raw);
    if (type(data) != "object" || !data.tag_name)
        return null;
    return {
        tag: common.as_string(data.tag_name),
        version: replace(common.as_string(data.tag_name), /^v/, ""),
        assets: type(data.assets) == "array" ? data.assets : []
    };
}

function app_repo() {
    let s = uci.get_all(constants.YURORAY_CONFIG_NAME, "settings") ?? {};
    let configured = trim(common.option(s, "app_repo", ""));
    return configured != "" ? configured : constants.YURORAY_RELEASE_REPO;
}

function check_updates() {
    let current_app = constants.YURORAY_VERSION;
    let current_xray = xray_features.version();

    let xray_rel = fetch_github_latest(constants.XRAY_RELEASE_REPO);
    let app_rel = fetch_github_latest(app_repo());

    let xray_latest = xray_rel ? xray_rel.version : "";
    let app_latest = app_rel ? app_rel.version : "";

    return {
        app: {
            repo: app_repo(),
            current: current_app,
            latest: app_latest,
            update_available: app_latest != "" && current_app != "dev" && !core_version.version_at_least(current_app, app_latest)
        },
        xray: {
            repo: constants.XRAY_RELEASE_REPO,
            arch: detect_xray_arch(),
            current: current_xray,
            latest: xray_latest,
            update_available: xray_latest != "" && (current_xray == "" || !core_version.version_at_least(current_xray, xray_latest))
        }
    };
}

// Updates Xray-core directly from official XTLS/Xray-core GitHub release (with apk/opkg fallback).
function update_xray() {
    let arch = detect_xray_arch();
    let rel = fetch_github_latest(constants.XRAY_RELEASE_REPO);

    if (rel && arch != "") {
        let expected_name = "Xray-linux-" + arch + ".zip";
        let download_url = "";
        for (let asset in rel.assets) {
            if (asset.name == expected_name && asset.browser_download_url) {
                download_url = asset.browser_download_url;
                break;
            }
        }

        if (download_url != "" && exec.ok([ "sh", "-c", "command -v unzip" ])) {
            let tmp_dir = "/tmp/yuroray-xray-upd";
            exec.ok([ "rm", "-rf", tmp_dir ]);
            common.ensure_dir(tmp_dir);
            let zip_path = tmp_dir + "/xray.zip";

            if (exec.ok([ "uclient-fetch", "-q", "-T", "60", "-O", zip_path, download_url ]) &&
                exec.ok([ "unzip", "-o", "-q", zip_path, "xray", "-d", tmp_dir ])) {
                let new_bin = tmp_dir + "/xray";
                exec.ok([ "chmod", "+x", new_bin ]);
                let new_ver = packages.parse_xray_version(exec.output([ new_bin, "version" ]));
                if (new_ver != "") {
                    exec.ok([ constants.YURORAY_SERVICE_INIT, "stop" ]);
                    let moved = exec.ok([ "mv", "-f", new_bin, xray_features.paths.binary ]);
                    exec.ok([ "rm", "-rf", tmp_dir ]);
                    exec.ok([ constants.YURORAY_SERVICE_INIT, "start" ]);
                    if (moved)
                        return { ok: true, method: "github", version: new_ver };
                }
            }
            exec.ok([ "rm", "-rf", tmp_dir ]);
        }
    }

    // Fallback to OpenWrt apk (25.x / Snapshot) or opkg
    if (packages.apk_present()) {
        if (exec.ok([ "apk", "update" ]) && exec.ok([ "apk", "add", "--upgrade", "xray-core" ])) {
            exec.ok([ constants.YURORAY_SERVICE_INIT, "restart" ]);
            return { ok: true, method: "apk", version: xray_features.version() };
        }
    }
    else if (exec.ok([ "sh", "-c", "command -v opkg" ])) {
        if (exec.ok([ "opkg", "update" ]) && exec.ok([ "opkg", "upgrade", "xray-core" ])) {
            exec.ok([ constants.YURORAY_SERVICE_INIT, "restart" ]);
            return { ok: true, method: "opkg", version: xray_features.version() };
        }
    }

    return { ok: false, error: "Failed to update Xray-core from GitHub or package manager" };
}

// Updates yuroray and luci-app-yuroray from configured GitHub repository via apk (or opkg fallback).
function update_app() {
    let repo = app_repo();
    let rel = fetch_github_latest(repo);
    if (!rel)
        return { ok: false, error: "Cannot fetch latest release from " + repo };

    let use_apk = packages.apk_present();
    let ext = use_apk ? ".apk" : ".ipk";
    let targets = [];

    for (let asset in rel.assets) {
        let name = common.as_string(asset.name);
        if ((substr(name, 0, 8) == "yuroray_" || substr(name, 0, 8) == "yuroray-" ||
             substr(name, 0, 17) == "luci-app-yuroray_" || substr(name, 0, 17) == "luci-app-yuroray-" ||
             substr(name, 0, 21) == "luci-i18n-yuroray-ru_" || substr(name, 0, 21) == "luci-i18n-yuroray-ru-") &&
            substr(name, length(name) - 4) == ext && asset.browser_download_url) {
            push(targets, { name, url: asset.browser_download_url });
        }
    }

    if (length(targets) == 0)
        return { ok: false, error: "No " + ext + " packages found in release " + rel.tag };

    let tmp_dir = "/tmp/yuroray-app-upd";
    exec.ok([ "rm", "-rf", tmp_dir ]);
    common.ensure_dir(tmp_dir);

    let files = [];
    for (let t in targets) {
        let dst = tmp_dir + "/" + t.name;
        if (!exec.ok([ "uclient-fetch", "-q", "-T", "45", "-O", dst, t.url ])) {
            exec.ok([ "rm", "-rf", tmp_dir ]);
            return { ok: false, error: "Failed to download " + t.name };
        }
        push(files, dst);
    }

    let ok = false;
    if (use_apk)
        ok = exec.ok([ "apk", "add", "--allow-untrusted", ...files ]);
    else
        ok = exec.ok([ "opkg", "install", "--force-reinstall", ...files ]);

    exec.ok([ "rm", "-rf", tmp_dir ]);
    if (!ok)
        return { ok: false, error: "Package manager failed to install updated packages" };

    return { ok: true, version: rel.version };
}

return {
    detect_xray_arch,
    check_updates,
    update_xray,
    update_app
};
