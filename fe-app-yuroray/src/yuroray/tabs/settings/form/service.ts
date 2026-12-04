import { validateSingBoxPath } from '../validators';

export function addServiceOptions(section: CBISection) {
  let o = section.option(form.Value, 'config_path', _('Xray Config File Path'));
  o.value('/etc/xray/config.json', 'Flash (/etc/xray/config.json)');
  o.value('/tmp/xray/config.json', 'RAM (/tmp/xray/config.json)');
  o.default = '/etc/xray/config.json';
  o.validate = function (_section_id: string, value: string) {
    return validateSingBoxPath(value, 'config.json');
  };

  o = section.option(
    form.ListValue,
    'log_level',
    _('Log Level'),
    _('Xray-core log verbosity'),
  );
  o.value('debug', 'Debug');
  o.value('info', 'Info');
  o.value('warning', 'Warning');
  o.value('error', 'Error');
  o.value('none', 'None');
  o.default = 'warning';
  o.rmempty = false;

  o = section.option(
    form.Value,
    'app_repo',
    _('Update Repository (GitHub)'),
    _('GitHub owner/repo used to check and install Yuroray updates in the Status tab'),
  );
  o.default = 'FryerTuck152/yuroray';
  o.placeholder = 'FryerTuck152/yuroray';
  o.rmempty = false;
}
