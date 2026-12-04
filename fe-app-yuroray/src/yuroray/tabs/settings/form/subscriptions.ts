// Subscription fetch headers (HWID, Device OS, OS Version, Device Model, User-Agent).
// IMPORTANT: All fields are EMPTY by default! Clicking "Auto" populates them from the router.
import { YURORAY_UCI_PACKAGE } from '../../../../constants';
import { E } from '../../../../helpers/element';
import { showToast } from '../../../../helpers/showToast';

const HEADER_FIELDS = [
  {
    key: 'sub_hwid',
    title: _('Subscription HWID (X-HWID)'),
    desc: _('Hardware ID sent when fetching subscriptions. Empty by default'),
  },
  {
    key: 'sub_device_os',
    title: _('Subscription Device OS (X-Device-OS)'),
    desc: _('Operating system name sent in subscription requests. Empty by default'),
  },
  {
    key: 'sub_ver_os',
    title: _('Subscription OS Version (X-Ver-OS)'),
    desc: _('OS version sent in subscription requests. Empty by default'),
  },
  {
    key: 'sub_device_model',
    title: _('Subscription Device Model (X-Device-Model)'),
    desc: _('Router/device model sent in subscription requests. Empty by default'),
  },
  {
    key: 'sub_device_locale',
    title: _('Subscription Device Locale (X-Device-Locale)'),
    desc: _('Device locale sent in subscription requests (e.g. ru-RU, en-US). Empty by default'),
  },
  {
    key: 'sub_user_agent',
    title: _('Subscription User-Agent'),
    desc: _('User-Agent header sent when fetching subscriptions. Empty by default'),
  },
] as const;

function setWidgetValue(sectionId: string, key: string, value: string) {
  const input = document.querySelector<HTMLInputElement>(
    `#widget\\.cbid\\.${YURORAY_UCI_PACKAGE}\\.${sectionId}\\.${key}`,
  );
  if (input) {
    input.value = value;
    input.dispatchEvent(new Event('input', { bubbles: true }));
    input.dispatchEvent(new Event('change', { bubbles: true }));
  }
}

export function addSubscriptionHeaderOptions(section: CBISection) {
  const autoBtn = section.option(
    form.DummyValue,
    '_sub_headers_actions',
    _('Subscription Headers'),
    _(
      'All subscription headers are empty by default. Click Auto to generate router HWID, OS, model and User-Agent, or fill in your own values',
    ),
  );
  autoBtn.rawhtml = true;
  autoBtn.cfgvalue = () => '';
  autoBtn.renderWidget = function (sectionId: string) {
    const autoButton = E(
      'button',
      {
        type: 'button',
        class: 'btn cbi-button cbi-button-action',
        style: 'margin-right: 8px;',
      },
      _('Auto'),
    );

    const clearButton = E(
      'button',
      {
        type: 'button',
        class: 'btn cbi-button cbi-button-neutral',
      },
      _('Clear'),
    );

    autoButton.addEventListener('click', async () => {
      autoButton.setAttribute('disabled', 'disabled');
      try {
        const res = await fs.exec('/usr/bin/yuroray', ['auto_subscription_headers']);
        if (res.code !== 0 || !res.stdout) {
          throw new Error(res.stderr || _('Failed to generate headers'));
        }
        const profile = JSON.parse(res.stdout) as Record<string, string>;
        for (const field of HEADER_FIELDS) {
          setWidgetValue(sectionId, field.key, profile[field.key] ?? '');
        }
        showToast(_('Router subscription headers generated. Click Save & Apply to persist.'), 'success');
      } catch (err) {
        showToast(
          err instanceof Error ? err.message : _('Failed to generate headers'),
          'error',
        );
      } finally {
        autoButton.removeAttribute('disabled');
      }
    });

    clearButton.addEventListener('click', () => {
      for (const field of HEADER_FIELDS) {
        setWidgetValue(sectionId, field.key, '');
      }
    });

    return E('div', { style: 'display:flex;align-items:center;gap:6px;' }, [
      autoButton,
      clearButton,
    ]);
  };

  for (const field of HEADER_FIELDS) {
    const o = section.option(form.Value, field.key, field.title, field.desc);
    o.default = '';
    o.rmempty = true;
    o.placeholder = '';
  }

  const extra = section.option(
    form.TextValue,
    'sub_extra_headers',
    _('Additional Subscription Headers'),
    _('Optional extra headers, one per line in "Header-Name: Value" format. Empty by default'),
  );
  extra.rows = 3;
  extra.rmempty = true;
  extra.placeholder = '';
}
