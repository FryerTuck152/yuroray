// Process & health checks for Xray-core and Yuroray.
let fs = require("fs");
let exec = require("core.exec");

function pid_is_xray(pid) {
    let cmd = fs.readfile("/proc/" + pid + "/cmdline");
    if (!cmd)
        return false;
    let argv = split(cmd, "\u0000");
    return length(argv) > 0 && (argv[0] == "/usr/bin/xray" || fs.basename(argv[0]) == "xray");
}

function xray_pid() {
    let pidfile = trim(fs.readfile("/var/run/yuroray/xray.pid") ?? "");
    if (pidfile != "" && match(pidfile, /^[0-9]+$/)) {
        let p = int(pidfile);
        if (p > 0 && pid_is_xray(p))
            return p;
    }

    for (let dir in fs.glob("/proc/[0-9]*")) {
        let pid = int(fs.basename(dir));
        if (pid > 0 && pid_is_xray(pid)) {
            let cmd = fs.readfile(dir + "/cmdline") ?? "";
            if (index(split(cmd, "\u0000"), "run") >= 0)
                return pid;
        }
    }
    return 0;
}

function xray_running() {
    return xray_pid() > 0;
}

function service_enabled() {
    let links = fs.glob("/etc/rc.d/S*yuroray");
    return type(links) == "array" && length(links) > 0;
}

return {
    pid_is_xray,
    xray_pid,
    xray_running,
    service_enabled
};
