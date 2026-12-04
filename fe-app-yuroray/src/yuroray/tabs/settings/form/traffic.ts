// Traffic & local SOCKS5 proxy (port 8080, no HTTP/HTTPS proxy, no YACD).
import { YURORAY_UCI_PACKAGE } from '../../../../constants';

export function addTrafficOptions(section: CBISection) {
  let o = section.option(
    form.Flag,
    'enable_socks_proxy',
    _('Enable SOCKS5 Proxy (port 8080)'),
    _(
      'Expose a local SOCKS5 proxy (TCP+UDP) on port 8080 through Xray-core. Disabled by default',
    ),
  );
  o.default = '0';
  o.rmempty = false;

  o = section.option(
    form.Value,
    'socks_proxy_port',
    _('SOCKS5 Proxy Port'),
    _('Listening port for the SOCKS5 proxy inbound'),
  );
  o.depends('enable_socks_proxy', '1');
  o.datatype = 'port';
  o.default = '8080';
  o.placeholder = '8080';

  o = section.option(
    form.Value,
    'socks_proxy_username',
    _('SOCKS5 Username'),
    _('Optional username for SOCKS5 authentication (leave empty for no auth)'),
  );
  o.depends('enable_socks_proxy', '1');
  o.rmempty = true;
  o.placeholder = '';

  o = section.option(
    form.Value,
    'socks_proxy_password',
    _('SOCKS5 Password'),
    _('Optional password for SOCKS5 authentication'),
  );
  o.depends('enable_socks_proxy', '1');
  o.rmempty = true;
  o.placeholder = '';
  o.validate = function (sectionId: string, value: string) {
    const user = `${uci.get(YURORAY_UCI_PACKAGE, sectionId, 'socks_proxy_username') || ''}`.trim();
    const pass = `${value || ''}`.trim();
    if ((user && !pass) || (!user && pass)) {
      return _('Username and password must both be set or both left empty');
    }
    return true;
  };

  o = section.option(
    form.Flag,
    'disable_quic',
    _('Disable QUIC'),
    _('Blocks UDP/443 QUIC traffic for better compatibility and video streaming'),
  );
  o.default = '0';
  o.rmempty = false;

  o = section.option(
    form.Flag,
    'bittorrent_direct',
    _('Torrents directly'),
    _('Send BitTorrent traffic past the proxy'),
  );
  o.default = '0';
  o.rmempty = false;
}
