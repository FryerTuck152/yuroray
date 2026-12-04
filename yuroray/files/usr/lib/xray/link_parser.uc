// Parses proxy URIs (vless, vmess, trojan, ss, socks, http) into Xray-core outbound JSON.
let common = require("core.common");
let xray_constants = require("xray.constants");

let as_string = common.as_string;

function url_decode(str) {
    str = as_string(str);
    return replace(replace(str, /\+/g, " "), /%([0-9A-Fa-f]{2})/g, (m, hex_code) => chr(hex(hex_code)));
}

function parse_query(qs) {
    let params = {};
    if (qs == null || qs == "")
        return params;
    for (let pair in split(qs, "&")) {
        if (pair == "")
            continue;
        let eq = index(pair, "=");
        if (eq < 0)
            params[url_decode(pair)] = "";
        else
            params[url_decode(substr(pair, 0, eq))] = url_decode(substr(pair, eq + 1));
    }
    return params;
}

function split_host_port(authority) {
    authority = trim(as_string(authority));
    if (substr(authority, 0, 1) == "[") {
        let close = index(authority, "]");
        if (close < 0)
            return null;
        let host = substr(authority, 1, close - 1);
        let rest = substr(authority, close + 1);
        let port = substr(rest, 0, 1) == ":" ? int(substr(rest, 1)) : 443;
        return { host, port };
    }
    let colon = rindex(authority, ":");
    if (colon < 0)
        return { host: authority, port: 443 };
    return { host: substr(authority, 0, colon), port: int(substr(authority, colon + 1)) };
}

function build_stream_settings(params, default_network, sni_fallback) {
    let network = lc(params.type || params.net || default_network || "tcp");
    if (network == "splithttp")
        network = "xhttp";

    let security = lc(params.security || params.tls || "none");
    if (security == "xtls")
        security = "tls";

    let stream = {
        network,
        security,
        sockopt: {
            mark: xray_constants.OUTBOUND_MARK
        }
    };

    let sni = params.sni || params.peer || params.host || sni_fallback || "";
    let alpn = params.alpn ? filter(map(split(params.alpn, ","), (v) => trim(v)), (v) => v != "") : null;
    let fp = params.fp || "";
    let allow_insecure = params.allowInsecure == "1" || params.insecure == "1" || params.allowInsecure == "true";

    if (security == "tls") {
        stream.tlsSettings = {
            serverName: sni,
            allowInsecure: allow_insecure
        };
        if (fp != "")
            stream.tlsSettings.fingerprint = fp;
        if (alpn && length(alpn) > 0)
            stream.tlsSettings.alpn = alpn;
    }
    else if (security == "reality") {
        stream.realitySettings = {
            serverName: sni,
            fingerprint: fp != "" ? fp : "chrome",
            publicKey: params.pbk || "",
            shortId: params.sid || "",
            spiderX: params.spx || "/"
        };
    }

    if (network == "ws") {
        stream.wsSettings = {
            path: params.path || "/",
            host: params.host || sni || ""
        };
    }
    else if (network == "grpc") {
        stream.grpcSettings = {
            serviceName: params.serviceName || params.path || "",
            multiMode: params.mode == "multi"
        };
    }
    else if (network == "httpupgrade") {
        stream.httpupgradeSettings = {
            path: params.path || "/",
            host: params.host || sni || ""
        };
    }
    else if (network == "xhttp") {
        stream.xhttpSettings = {
            path: params.path || "/",
            host: params.host || sni || "",
            mode: params.mode || "auto"
        };
    }
    else if (network == "tcp" && params.headerType == "http") {
        stream.tcpSettings = {
            header: {
                type: "http",
                request: {
                    path: params.path ? split(params.path, ",") : [ "/" ],
                    headers: params.host ? { Host: split(params.host, ",") } : {}
                }
            }
        };
    }

    return stream;
}

function parse_vless(uri, tag) {
    let rest = substr(uri, 8);
    let hash_pos = index(rest, "#");
    let name = hash_pos >= 0 ? url_decode(substr(rest, hash_pos + 1)) : "";
    if (hash_pos >= 0)
        rest = substr(rest, 0, hash_pos);

    let q_pos = index(rest, "?");
    let params = q_pos >= 0 ? parse_query(substr(rest, q_pos + 1)) : {};
    if (q_pos >= 0)
        rest = substr(rest, 0, q_pos);

    let at = index(rest, "@");
    if (at < 0)
        return null;
    let uuid = url_decode(substr(rest, 0, at));
    let hp = split_host_port(substr(rest, at + 1));
    if (!hp || !hp.host || hp.port <= 0)
        return null;

    let user = {
        id: uuid,
        encryption: params.encryption || "none"
    };
    if (params.flow && params.flow != "")
        user.flow = params.flow;

    return {
        name: name != "" ? name : (hp.host + ":" + hp.port),
        protocol: "vless",
        link: uri,
        outbound: {
            tag,
            protocol: "vless",
            settings: {
                vnext: [
                    {
                        address: hp.host,
                        port: hp.port,
                        users: [ user ]
                    }
                ]
            },
            streamSettings: build_stream_settings(params, "tcp", hp.host)
        }
    };
}

function parse_trojan(uri, tag) {
    let rest = substr(uri, 9);
    let hash_pos = index(rest, "#");
    let name = hash_pos >= 0 ? url_decode(substr(rest, hash_pos + 1)) : "";
    if (hash_pos >= 0)
        rest = substr(rest, 0, hash_pos);

    let q_pos = index(rest, "?");
    let params = q_pos >= 0 ? parse_query(substr(rest, q_pos + 1)) : {};
    if (q_pos >= 0)
        rest = substr(rest, 0, q_pos);

    let at = index(rest, "@");
    if (at < 0)
        return null;
    let password = url_decode(substr(rest, 0, at));
    let hp = split_host_port(substr(rest, at + 1));
    if (!hp || !hp.host || hp.port <= 0)
        return null;

    if (!params.security)
        params.security = "tls";

    return {
        name: name != "" ? name : (hp.host + ":" + hp.port),
        protocol: "trojan",
        link: uri,
        outbound: {
            tag,
            protocol: "trojan",
            settings: {
                servers: [
                    {
                        address: hp.host,
                        port: hp.port,
                        password
                    }
                ]
            },
            streamSettings: build_stream_settings(params, "tcp", hp.host)
        }
    };
}

function parse_vmess(uri, tag) {
    let encoded = trim(substr(uri, 8));
    let decoded = b64dec(encoded);
    if (!decoded)
        return null;
    let obj = common.parse_json(decoded);
    if (type(obj) != "object" || !obj.add || !obj.id)
        return null;

    let port = int(obj.port || 443);
    let params = {
        type: obj.net || "tcp",
        security: obj.tls || "none",
        sni: obj.sni || obj.host || obj.add,
        host: obj.host || "",
        path: obj.path || "/",
        fp: obj.fp || "",
        alpn: obj.alpn || "",
        headerType: obj.type || ""
    };

    return {
        name: trim(as_string(obj.ps)) != "" ? trim(as_string(obj.ps)) : (obj.add + ":" + port),
        protocol: "vmess",
        link: uri,
        outbound: {
            tag,
            protocol: "vmess",
            settings: {
                vnext: [
                    {
                        address: as_string(obj.add),
                        port,
                        users: [
                            {
                                id: as_string(obj.id),
                                security: as_string(obj.scy || "auto")
                            }
                        ]
                    }
                ]
            },
            streamSettings: build_stream_settings(params, "tcp", as_string(obj.add))
        }
    };
}

function parse_shadowsocks(uri, tag) {
    let rest = substr(uri, 5);
    let hash_pos = index(rest, "#");
    let name = hash_pos >= 0 ? url_decode(substr(rest, hash_pos + 1)) : "";
    if (hash_pos >= 0)
        rest = substr(rest, 0, hash_pos);

    let q_pos = index(rest, "?");
    if (q_pos >= 0)
        rest = substr(rest, 0, q_pos);

    let at = index(rest, "@");
    let method = "";
    let password = "";
    let hp = null;

    if (at >= 0) {
        let userinfo = substr(rest, 0, at);
        let decoded = index(userinfo, ":") >= 0 ? url_decode(userinfo) : (b64dec(userinfo) || url_decode(userinfo));
        let sep = index(decoded, ":");
        if (sep < 0)
            return null;
        method = substr(decoded, 0, sep);
        password = substr(decoded, sep + 1);
        hp = split_host_port(substr(rest, at + 1));
    }
    else {
        let decoded = b64dec(rest);
        if (!decoded)
            return null;
        let at2 = rindex(decoded, "@");
        if (at2 < 0)
            return null;
        let cred = substr(decoded, 0, at2);
        let sep = index(cred, ":");
        if (sep < 0)
            return null;
        method = substr(cred, 0, sep);
        password = substr(cred, sep + 1);
        hp = split_host_port(substr(decoded, at2 + 1));
    }

    if (!hp || !hp.host || hp.port <= 0 || method == "")
        return null;

    return {
        name: name != "" ? name : (hp.host + ":" + hp.port),
        protocol: "shadowsocks",
        link: uri,
        outbound: {
            tag,
            protocol: "shadowsocks",
            settings: {
                servers: [
                    {
                        address: hp.host,
                        port: hp.port,
                        method,
                        password
                    }
                ]
            },
            streamSettings: {
                sockopt: { mark: xray_constants.OUTBOUND_MARK }
            }
        }
    };
}

function parse_socks_or_http(uri, tag, protocol) {
    let scheme_end = index(uri, "://");
    let rest = substr(uri, scheme_end + 3);
    let hash_pos = index(rest, "#");
    let name = hash_pos >= 0 ? url_decode(substr(rest, hash_pos + 1)) : "";
    if (hash_pos >= 0)
        rest = substr(rest, 0, hash_pos);

    let user = "";
    let pass = "";
    let at = rindex(rest, "@");
    if (at >= 0) {
        let cred = url_decode(substr(rest, 0, at));
        let sep = index(cred, ":");
        if (sep >= 0) {
            user = substr(cred, 0, sep);
            pass = substr(cred, sep + 1);
        }
        rest = substr(rest, at + 1);
    }

    let hp = split_host_port(rest);
    if (!hp || !hp.host || hp.port <= 0)
        return null;

    let server = { address: hp.host, port: hp.port };
    if (user != "")
        server.users = [ { user, pass } ];

    return {
        name: name != "" ? name : (hp.host + ":" + hp.port),
        protocol,
        link: uri,
        outbound: {
            tag,
            protocol,
            settings: { servers: [ server ] },
            streamSettings: {
                sockopt: { mark: xray_constants.OUTBOUND_MARK }
            }
        }
    };
}

function parse_uri(uri, tag) {
    uri = trim(as_string(uri));
    if (uri == "" || substr(uri, 0, 1) == "#")
        return null;

    let scheme_pos = index(uri, "://");
    if (scheme_pos <= 0)
        return null;
    let scheme = lc(substr(uri, 0, scheme_pos));

    if (scheme == "vless")
        return parse_vless(uri, tag);
    if (scheme == "trojan")
        return parse_trojan(uri, tag);
    if (scheme == "vmess")
        return parse_vmess(uri, tag);
    if (scheme == "ss")
        return parse_shadowsocks(uri, tag);
    if (scheme == "socks" || scheme == "socks5" || scheme == "socks5h")
        return parse_socks_or_http(uri, tag, "socks");
    if (scheme == "http" || scheme == "https")
        return parse_socks_or_http(uri, tag, "http");

    return { unsupported: true, scheme, link: uri };
}

function decode_subscription_body(raw) {
    raw = trim(as_string(raw));
    if (raw == "")
        return [];

    // Plain URI list?
    if (index(raw, "://") >= 0)
        return filter(map(split(raw, /\r?\n/), (l) => trim(l)), (l) => l != "");

    // Base64 encoded subscription
    let normalized = replace(raw, /\s+/g, "");
    let decoded = b64dec(normalized);
    if (!decoded)
        return [];

    return filter(map(split(decoded, /\r?\n/), (l) => trim(l)), (l) => l != "");
}

return {
    parse_uri,
    decode_subscription_body
};
