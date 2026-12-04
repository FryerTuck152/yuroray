let dir = getenv("YURORAY_LIB") || "/usr/lib/yuroray";

function set_dir(path) {
    dir = path;
}

function get_dir() {
    return dir;
}

return { set_dir, dir: get_dir };
