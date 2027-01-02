import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import GObject from 'gi://GObject';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as PopupMenu from 'resource:///org/gnome/shell/ui/popupMenu.js';
import * as QuickSettings from 'resource:///org/gnome/shell/ui/quickSettings.js';
import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';
import {J716FControlCenter} from './controlCenter.js';

const DISPLAY_CONFIG_BUS = 'org.gnome.Mutter.DisplayConfig';
const DISPLAY_CONFIG_PATH = '/org/gnome/Mutter/DisplayConfig';
const LOGIN1_BUS = 'org.freedesktop.login1';
const LOGIN1_IFACE = 'org.freedesktop.login1.Manager';
const LOGIN1_PATH = '/org/freedesktop/login1';

const AutoRotateToggle = GObject.registerClass(
class AutoRotateToggle extends QuickSettings.QuickToggle {
    _init() {
        const isZh = GLib.get_language_names().some(l => l.startsWith('zh'));
        super._init({
            title: isZh ? '自动旋转' : 'Auto Rotate',
            iconName: 'rotation-allowed-symbolic',
            toggleMode: true,
        });

        this._settings = new Gio.Settings({
            schema_id: 'org.gnome.settings-daemon.peripherals.touchscreen',
        });

        this._syncFromSettings();
        this._settingsSig = this._settings.connect(
            'changed::orientation-lock',
            () => this._syncFromSettings()
        );
        this.connect('clicked', () => {
            this._settings.set_boolean('orientation-lock', !this.checked);
        });
    }

    _syncFromSettings() {
        const locked = this._settings.get_boolean('orientation-lock');
        this.checked = !locked;
        this.iconName = locked
            ? 'rotation-locked-symbolic'
            : 'rotation-allowed-symbolic';
    }

    destroy() {
        if (this._settingsSig) {
            this._settings.disconnect(this._settingsSig);
            this._settingsSig = 0;
        }
        super.destroy();
    }
});

const AutoRotateIndicator = GObject.registerClass(
class AutoRotateIndicator extends QuickSettings.SystemIndicator {
    _init() {
        super._init();
        this._toggle = new AutoRotateToggle();
        this.quickSettingsItems.push(this._toggle);
    }

    destroy() {
        this.quickSettingsItems.forEach(item => item.destroy());
        super.destroy();
    }
});

/**
 * Integrates an Auto-Brightness toggle directly into GNOME Quick Settings'
 * built-in Brightness slider:
 *  - Clicking the sun icon on the Brightness slider toggles Auto-Brightness
 *    (highlighted when ON, normal flat icon when OFF).
 *  - Clicking the '>' menu arrow on the right end of the Brightness slider
 *    opens an inline switch menu for Auto-Brightness.
 * Both stay bidirectionally synced with org.gnome.settings-daemon.plugins.power
 * ambient-enabled.
 */
class BrightnessAutoManager {
    constructor() {
        this._item = null;
        this._settings = null;
        this._settingsSig = 0;
        this._iconClickSig = 0;
        this._switchItem = null;
        this._switchSig = 0;
        this._retryId = 0;
        this._retriesLeft = 0;
        this._origIconReactive = false;
        this._origMenuEnabled = false;
        this._origIconName = 'display-brightness-symbolic';
    }

    enable() {
        this._retriesLeft = 40;
        if (!this._tryAttach()) {
            this._retryId = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 250, () => {
                if (this._tryAttach() || --this._retriesLeft <= 0) {
                    this._retryId = 0;
                    return GLib.SOURCE_REMOVE;
                }
                return GLib.SOURCE_CONTINUE;
            });
        }
    }

    _tryAttach() {
        const qs = Main.panel?.statusArea?.quickSettings;
        const item = qs?._brightness?.quickSettingsItems?.[0];
        if (!item)
            return false;

        this._item = item;
        this._origIconReactive = item.iconReactive;
        this._origMenuEnabled = item.menuEnabled;
        this._origIconName = item.iconName || 'display-brightness-symbolic';
        this._origIconLabel = item.iconLabel || '';

        const isZh = GLib.get_language_names().some(l => l.startsWith('zh'));
        this._settings = new Gio.Settings({
            schema_id: 'org.gnome.settings-daemon.plugins.power',
        });

        item.iconReactive = true;
        item.menuEnabled = true;

        item.menu.setHeader(
            'display-brightness-symbolic',
            isZh ? '屏幕亮度' : 'Screen Brightness'
        );

        this._switchItem = new PopupMenu.PopupSwitchMenuItem(
            isZh ? '自动亮度' : 'Auto Brightness',
            this._settings.get_boolean('ambient-enabled')
        );
        this._switchSig = this._switchItem.connect('toggled', (_actor, state) => {
            if (this._settings.get_boolean('ambient-enabled') !== state)
                this._settings.set_boolean('ambient-enabled', state);
        });
        item.menu.addMenuItem(this._switchItem);

        this._iconClickSig = item.connect('icon-clicked', () => {
            const cur = this._settings.get_boolean('ambient-enabled');
            this._settings.set_boolean('ambient-enabled', !cur);
        });

        this._settingsSig = this._settings.connect('changed::ambient-enabled', () => {
            this._sync();
        });

        this._sync();
        return true;
    }

    _sync() {
        if (!this._item || !this._settings)
            return;
        const enabled = this._settings.get_boolean('ambient-enabled');
        const isZh = GLib.get_language_names().some(l => l.startsWith('zh'));

        if (this._switchItem && this._switchItem.state !== enabled)
            this._switchItem.setToggleState(enabled);

        this._item.iconLabel = isZh
            ? (enabled ? '自动亮度：已开启（点击关闭）' : '自动亮度：已关闭（点击开启）')
            : (enabled ? 'Auto Brightness: On' : 'Auto Brightness: Off');

        if (this._item._iconButton) {
            this._item._iconButton.style = enabled
                ? 'background-color: rgba(233, 84, 32, 0.42); border-radius: 99px;'
                : null;
        }
    }

    disable() {
        if (this._retryId) {
            GLib.source_remove(this._retryId);
            this._retryId = 0;
        }
        if (this._settings && this._settingsSig) {
            this._settings.disconnect(this._settingsSig);
            this._settingsSig = 0;
        }
        if (this._item && this._iconClickSig) {
            this._item.disconnect(this._iconClickSig);
            this._iconClickSig = 0;
        }
        if (this._switchItem) {
            if (this._switchSig) {
                this._switchItem.disconnect(this._switchSig);
                this._switchSig = 0;
            }
            this._switchItem.destroy();
            this._switchItem = null;
        }
        if (this._item) {
            if (this._item._iconButton)
                this._item._iconButton.style = null;
            try {
                this._item.menu?.removeAll?.();
            } catch (_e) {
                // ignore
            }
            this._item.iconName = this._origIconName;
            this._item.iconLabel = this._origIconLabel || '';
            this._item.iconReactive = this._origIconReactive;
            this._item.menuEnabled = this._origMenuEnabled;
            this._item = null;
        }
        this._settings = null;
    }
}

/**
 * Fixes three tablet sleep/wake issues on Lenovo TB-J716F:
 * 1. ScreenShield.lock(true) on PrepareForSleep(true) runs a 1.4s lightbox fade
 *    that can be aborted by any key/power-button press, leaving gnome-shell's
 *    sleep delay inhibitor held until systemd-logind's 5-second timeout.
 *    Using instant lock(false) + guaranteed _completeLockScreenShown() drops
 *    the inhibitor in <50ms so s2idle starts immediately.
 * 2. On PrepareForSleep(false) wake (especially via pm8941_pwrkey), ensure the
 *    display unblanks (PowerSaveMode = 0) even if ScreenShield._isActive was
 *    out of sync.
 * 3. When awake with the screen blanked (PowerSaveMode != 0), a short press on
 *    pm8941_pwrkey turns the screen ON instead of forwarding to gsd-media-keys
 *    (which would suspend it); and a 1.5s post-wake guard absorbs any wake-up
 *    KEY_POWER bounce so waking with the power key never re-suspends.
 */
class PowerWakeManager {
    constructor() {
        this._powerSaveMode = 0;
        this._suppressPowerUntilUsec = 0;
        this._lastWakeUsec = 0;
        this._wakeRetryId = 0;
        this._origLock = null;
        this._origWakeUpScreen = null;
        this._origEmitAccel = null;
        this._propSubId = 0;
        this._sleepSubId = 0;
    }

    enable() {
        this._queryPowerSaveMode();

        this._propSubId = Gio.DBus.session.signal_subscribe(
            DISPLAY_CONFIG_BUS,
            'org.freedesktop.DBus.Properties',
            'PropertiesChanged',
            DISPLAY_CONFIG_PATH,
            DISPLAY_CONFIG_BUS,
            Gio.DBusSignalFlags.NONE,
            (_conn, _sender, _path, _iface, _signal, params) => {
                try {
                    const [, changed] = params.deepUnpack();
                    if (changed && 'PowerSaveMode' in changed)
                        this._powerSaveMode = changed['PowerSaveMode'].unpack();
                } catch (_e) {
                    // ignore malformed signal
                }
            }
        );

        this._sleepSubId = Gio.DBus.system.signal_subscribe(
            LOGIN1_BUS,
            LOGIN1_IFACE,
            'PrepareForSleep',
            LOGIN1_PATH,
            null,
            Gio.DBusSignalFlags.NONE,
            (_conn, _sender, _path, _iface, _signal, params) => {
                try {
                    const [aboutToSuspend] = params.deepUnpack();
                    if (aboutToSuspend) {
                        if (this._wakeRetryId) {
                            GLib.source_remove(this._wakeRetryId);
                            this._wakeRetryId = 0;
                        }
                    } else {
                        this._suppressPowerUntilUsec = GLib.get_monotonic_time() + 1500000;
                        this._forceWakeScreen();
                    }
                } catch (_e) {
                    // ignore
                }
            }
        );

        const shield = Main.screenShield;
        if (shield) {
            this._origLock = shield.lock;
            shield.lock = _animate => {
                // Never force _completeLockScreenShown while unlock transition (HIDING) is in progress
                const wasActive = Boolean(shield._isActive);
                this._origLock.call(shield, false);
                if (!wasActive && shield._isLocked && !shield._isActive &&
                    shield._lockScreenGroup?.visible &&
                    typeof shield._completeLockScreenShown === 'function') {
                    shield._completeLockScreenShown();
                }
                if (typeof shield._syncInhibitor === 'function')
                    shield._syncInhibitor();
            };

            this._origWakeUpScreen = shield._wakeUpScreen;
            shield._wakeUpScreen = () => {
                this._suppressPowerUntilUsec = GLib.get_monotonic_time() + 1500000;
                this._origWakeUpScreen.call(shield);
                this._forceWakeScreen();
            };
        }

        const dbusSvc = Main.shellDBusService;
        if (dbusSvc && typeof dbusSvc._emitAcceleratorActivated === 'function') {
            this._origEmitAccel = dbusSvc._emitAcceleratorActivated;
            dbusSvc._emitAcceleratorActivated = (action, device, timestamp) => {
                const devName = device?.get_device_name?.() ?? '';
                if (devName === 'pm8941_pwrkey') {
                    const now = GLib.get_monotonic_time();
                    if (this._powerSaveMode !== 0) {
                        this._suppressPowerUntilUsec = now + 1500000;
                        this._forceWakeScreen();
                        return;
                    }
                    if (now < this._suppressPowerUntilUsec) {
                        this._forceWakeScreen();
                        return;
                    }
                }
                this._origEmitAccel.call(dbusSvc, action, device, timestamp);
            };
        }
    }

    _queryPowerSaveMode() {
        Gio.DBus.session.call(
            DISPLAY_CONFIG_BUS,
            DISPLAY_CONFIG_PATH,
            'org.freedesktop.DBus.Properties',
            'Get',
            new GLib.Variant('(ss)', [DISPLAY_CONFIG_BUS, 'PowerSaveMode']),
            null,
            Gio.DBusCallFlags.NONE,
            1000,
            null,
            (conn, res) => {
                try {
                    const reply = conn.call_finish(res);
                    const [val] = reply.deepUnpack();
                    this._powerSaveMode = val.unpack();
                } catch (_e) {
                    // ignore
                }
            }
        );
    }

    _setPowerSaveOff() {
        this._powerSaveMode = 0;
        Gio.DBus.session.call(
            DISPLAY_CONFIG_BUS,
            DISPLAY_CONFIG_PATH,
            'org.freedesktop.DBus.Properties',
            'Set',
            new GLib.Variant('(ssv)', [
                DISPLAY_CONFIG_BUS,
                'PowerSaveMode',
                new GLib.Variant('i', 0),
            ]),
            null,
            Gio.DBusCallFlags.NONE,
            1000,
            null,
            (conn, res) => {
                try {
                    conn.call_finish(res);
                } catch (_e) {
                    // ignore
                }
            }
        );
    }

    _forceWakeScreen() {
        const now = GLib.get_monotonic_time();
        // Deduplicate paired PrepareForSleep(false) + ScreenShield._wakeUpScreen bursts
        if (now - this._lastWakeUsec < 300000)
            return;
        this._lastWakeUsec = now;

        const shield = Main.screenShield;
        if (shield && shield.active) {
            try {
                shield._longLightbox?.lightOff();
                shield._shortLightbox?.lightOff();
                if (shield._becameActiveId && shield._becameActiveId !== 0)
                    shield._onUserBecameActive();
                shield.emit('wake-up-screen');
            } catch (_e) {
                // ignore
            }
        }

        this._setPowerSaveOff();

        if (this._wakeRetryId) {
            GLib.source_remove(this._wakeRetryId);
            this._wakeRetryId = 0;
        }
        this._wakeRetryId = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 200, () => {
            this._wakeRetryId = 0;
            this._setPowerSaveOff();
            return GLib.SOURCE_REMOVE;
        });
    }

    disable() {
        if (this._wakeRetryId) {
            GLib.source_remove(this._wakeRetryId);
            this._wakeRetryId = 0;
        }
        if (this._propSubId) {
            Gio.DBus.session.signal_unsubscribe(this._propSubId);
            this._propSubId = 0;
        }
        if (this._sleepSubId) {
            Gio.DBus.system.signal_unsubscribe(this._sleepSubId);
            this._sleepSubId = 0;
        }
        if (Main.screenShield) {
            if (this._origLock) {
                Main.screenShield.lock = this._origLock;
                this._origLock = null;
            }
            if (this._origWakeUpScreen) {
                Main.screenShield._wakeUpScreen = this._origWakeUpScreen;
                this._origWakeUpScreen = null;
            }
        }
        if (Main.shellDBusService && this._origEmitAccel) {
            Main.shellDBusService._emitAcceleratorActivated = this._origEmitAccel;
            this._origEmitAccel = null;
        }
    }
}

/**
 * Hides the false-positive top-bar microphone indicator triggered by PipeWire's
 * passive internal WebRTC echo-cancellation capture stream (j716f_aec_capture /
 * org.pipewire.echo-cancel) while keeping real application recording indicators
 * (GNOME Snapshot, browsers, conferencing apps, pw-record) fully functional.
 */
class MicIndicatorFilter {
    constructor() {
        this._target = null;
        this._origMaybeShow = null;
        this._retryId = 0;
        this._retriesLeft = 0;
    }

    enable() {
        this._retriesLeft = 40;
        if (!this._tryAttach()) {
            this._retryId = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 250, () => {
                if (this._tryAttach() || --this._retriesLeft <= 0) {
                    this._retryId = 0;
                    return GLib.SOURCE_REMOVE;
                }
                return GLib.SOURCE_CONTINUE;
            });
        }
    }

    _tryAttach() {
        const qs = Main.panel?.statusArea?.quickSettings;
        const volInput = qs?._volumeInput;
        if (!volInput)
            return false;

        const target = typeof volInput._input?._maybeShowInput === 'function'
            ? volInput._input
            : (typeof volInput._maybeShowInput === 'function' ? volInput : null);
        if (!target)
            return false;

        this._target = target;
        this._origMaybeShow = target._maybeShowInput;

        const ignoredIds = new Set([
            'org.gnome.volumecontrol',
            'org.pulseaudio.pavucontrol',
            'org.pipewire.echo-cancel',
        ]);

        target._maybeShowInput = function () {
            let showInput = false;
            if (this._stream && this._control) {
                const outputs = this._control.get_source_outputs() || [];
                showInput = outputs.some(out => {
                    const appId = (out.get_application_id?.() || '').toLowerCase();
                    const name = (out.get_name?.() || '').toLowerCase();
                    const desc = (out.get_description?.() || '').toLowerCase();
                    if (ignoredIds.has(appId))
                        return false;
                    if (name.startsWith('j716f_aec') || desc.startsWith('j716f_aec') ||
                        name === 'echo-cancel-sink' || desc === 'echo-cancel sink' ||
                        desc === 'echo-cancel capture')
                        return false;
                    return true;
                });
            }
            this._showInput = showInput;
            if (typeof this._sync === 'function')
                this._sync();
        };

        try {
            target._maybeShowInput();
        } catch (_e) {
            // ignore during early shell init
        }
        return true;
    }

    disable() {
        if (this._retryId) {
            GLib.source_remove(this._retryId);
            this._retryId = 0;
        }
        if (this._target && this._origMaybeShow) {
            this._target._maybeShowInput = this._origMaybeShow;
            try {
                this._target._maybeShowInput();
            } catch (_e) {
                // ignore
            }
        }
        this._target = null;
        this._origMaybeShow = null;
    }
}

export default class J716FAutoRotateExtension extends Extension {
    enable() {
        this._indicator = new AutoRotateIndicator();
        Main.panel.statusArea.quickSettings.addExternalIndicator(this._indicator);

        this._brightnessAuto = new BrightnessAutoManager();
        this._brightnessAuto.enable();

        this._powerWake = new PowerWakeManager();
        this._powerWake.enable();

        this._micFilter = new MicIndicatorFilter();
        this._micFilter.enable();

        this._controlCenter = new J716FControlCenter();
        Main.panel.addToStatusArea('j716f-control-center', this._controlCenter, 0, 'right');
    }

    disable() {
        if (this._controlCenter) {
            this._controlCenter.destroy();
            this._controlCenter = null;
        }
        if (this._micFilter) {
            this._micFilter.disable();
            this._micFilter = null;
        }
        if (this._powerWake) {
            this._powerWake.disable();
            this._powerWake = null;
        }
        if (this._brightnessAuto) {
            this._brightnessAuto.disable();
            this._brightnessAuto = null;
        }
        if (this._indicator) {
            this._indicator.destroy();
            this._indicator = null;
        }
    }
}
