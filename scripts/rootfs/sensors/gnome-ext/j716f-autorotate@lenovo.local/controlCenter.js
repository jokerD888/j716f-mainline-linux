import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import GObject from 'gi://GObject';
import St from 'gi://St';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as PanelMenu from 'resource:///org/gnome/shell/ui/panelMenu.js';

import {
    TelemetryCollector,
    formatBytes,
    formatCount,
    formatPanelRate,
    formatRate,
} from './telemetry.js';

const DISPLAY_CONFIG_BUS = 'org.gnome.Mutter.DisplayConfig';
const DISPLAY_CONFIG_PATH = '/org/gnome/Mutter/DisplayConfig';
const SESSION_MGR_BUS = 'org.gnome.SessionManager';
const SESSION_MGR_PATH = '/org/gnome/SessionManager';
const POWER_PROFILES_BUS = 'net.hadess.PowerProfiles';
const POWER_PROFILES_PATH = '/net/hadess/PowerProfiles';
const FLASHLIGHT_PATH = '/sys/class/leds/white:flash-0/brightness';
const SWITCH_SLOT_BIN = '/usr/local/sbin/j716f-switch-slot';
const CC_DBUS_IFACE = `
<node>
  <interface name="org.j716f.ControlCenter">
    <method name="Toggle"/>
    <method name="Open"/>
    <method name="Close"/>
  </interface>
</node>`;

const PROFILE_LABELS = {
    'power-saver': {label: '省电', icon: 'power-profile-power-saver-symbolic'},
    'balanced': {label: '平衡', icon: 'power-profile-balanced-symbolic'},
};
const PROFILE_ORDER = ['power-saver', 'balanced'];

function makeDetailRow(keyText, valText = '--') {
    const row = new St.BoxLayout({style_class: 'j716f-cc-row', x_expand: true});
    const k = new St.Label({
        text: keyText,
        style_class: 'j716f-cc-key',
        x_align: Clutter.ActorAlign.START,
    });
    const v = new St.Label({
        text: valText,
        style_class: 'j716f-cc-val',
        x_expand: true,
        x_align: Clutter.ActorAlign.END,
    });
    row.add_child(k);
    row.add_child(v);
    return {row, keyLabel: k, valLabel: v};
}

function makeSparkline(width, height, getSeriesFn) {
    const area = new St.DrawingArea({
        style_class: 'j716f-cc-sparkline',
        width,
        height,
    });
    area.connect('repaint', da => {
        const cr = da.get_context();
        try {
            const [w, h] = da.get_surface_size();
            const seriesList = getSeriesFn();
            const padX = 4;
            const padY = 5;
            const innerW = Math.max(1, w - padX * 2);
            const innerH = Math.max(1, h - padY * 2);

            // Subtle mid guide line
            cr.setSourceRGBA(1, 1, 1, 0.08);
            cr.setLineWidth(1);
            cr.moveTo(padX, Math.round(h / 2) + 0.5);
            cr.lineTo(w - padX, Math.round(h / 2) + 0.5);
            cr.stroke();

            for (const s of seriesList) {
                const pts = s.data || [];
                if (pts.length < 2)
                    continue;
                const maxVal = Math.max(s.minScale || 1, ...pts);
                const stepX = innerW / (pts.length - 1);

                const coords = pts.map((v, i) => ({
                    x: padX + i * stepX,
                    y: padY + innerH * (1 - Math.max(0, Math.min(1, v / maxVal))),
                }));

                // Soft area fill under curve
                if (s.fillAlpha > 0) {
                    cr.moveTo(coords[0].x, h - padY);
                    for (const p of coords)
                        cr.lineTo(p.x, p.y);
                    cr.lineTo(coords[coords.length - 1].x, h - padY);
                    cr.closePath();
                    cr.setSourceRGBA(s.r, s.g, s.b, s.fillAlpha);
                    cr.fill();
                }

                // Crisp curve line
                cr.moveTo(coords[0].x, coords[0].y);
                for (let i = 1; i < coords.length; i++) {
                    const prev = coords[i - 1];
                    const cur = coords[i];
                    const midX = (prev.x + cur.x) / 2;
                    cr.curveTo(midX, prev.y, midX, cur.y, cur.x, cur.y);
                }
                cr.setSourceRGBA(s.r, s.g, s.b, 0.96);
                cr.setLineWidth(1.8);
                cr.stroke();
            }
        } finally {
            cr.$dispose();
        }
    });
    return area;
}

function makeProgressBar() {
    const track = new St.BoxLayout({
        style_class: 'j716f-cc-bar-track',
        x_expand: true,
        x_align: Clutter.ActorAlign.FILL,
    });
    const fill = new St.Widget({
        style_class: 'j716f-cc-bar-fill j716f-cc-fill-green',
        x_align: Clutter.ActorAlign.START,
    });
    track.add_child(fill);
    let lastFrac = 0.05;
    let lastLevel = 'ok';
    let lastWidth = -1;
    const applyWidth = () => {
        const trackW = track.get_width();
        if (trackW > 4) {
            const targetW = Math.max(6, Math.round(trackW * lastFrac));
            if (targetW !== lastWidth) {
                lastWidth = targetW;
                fill.set_width(targetW);
            }
        }
    };
    track.connect('notify::allocation', applyWidth);
    return {
        track,
        fill,
        setFraction(frac, level = 'ok') {
            lastFrac = Math.max(0.03, Math.min(1, frac));
            lastLevel = level;
            applyWidth();

            fill.remove_style_class_name('j716f-cc-fill-green');
            fill.remove_style_class_name('j716f-cc-fill-amber');
            fill.remove_style_class_name('j716f-cc-fill-red');
            if (lastLevel === 'crit')
                fill.add_style_class_name('j716f-cc-fill-red');
            else if (lastLevel === 'warn')
                fill.add_style_class_name('j716f-cc-fill-amber');
            else
                fill.add_style_class_name('j716f-cc-fill-green');
        },
    };
}

function makeQuickCircleToggle(iconName, labelText, onClick) {
    const col = new St.BoxLayout({
        style_class: 'j716f-cc-toggle-col',
        vertical: true,
        x_expand: true,
        x_align: Clutter.ActorAlign.CENTER,
    });
    const btn = new St.Button({
        style_class: 'j716f-cc-circle-btn',
        can_focus: true,
        x_align: Clutter.ActorAlign.CENTER,
    });
    const icon = new St.Icon({
        icon_name: iconName,
        icon_size: 18,
        style_class: 'j716f-cc-circle-icon',
    });
    btn.set_child(icon);
    btn.connect('clicked', onClick);

    const lbl = new St.Label({
        text: labelText,
        style_class: 'j716f-cc-toggle-lbl',
        x_align: Clutter.ActorAlign.CENTER,
    });

    col.add_child(btn);
    col.add_child(lbl);
    return {
        actor: col,
        btn,
        icon,
        lbl,
        setActive(active, customIcon = null, customLabel = null) {
            if (active)
                btn.add_style_class_name('j716f-cc-circle-active');
            else
                btn.remove_style_class_name('j716f-cc-circle-active');
            if (customIcon)
                icon.icon_name = customIcon;
            if (customLabel)
                lbl.text = customLabel;
        },
    };
}

export const J716FControlCenter = GObject.registerClass(
class J716FControlCenter extends PanelMenu.Button {
    _init() {
        super._init(0.5, 'TB-J716F Control Center', false);

        this._collector = new TelemetryCollector();
        this._cancellable = new Gio.Cancellable();
        this._destroyed = false;
        this._pollId = 0;
        this._panelNetId = 0;
        this._idleLayoutId = 0;
        this._powerSaveMode = 0;
        this._powerSaveSubId = 0;
        this._profileSubId = 0;
        this._detailsExpanded = true;
        this._inhibitCookie = 0;
        this._inhibitPending = false;
        this._refreshInFlight = false;
        this._flashOn = false;
        this._currentRefreshHz = 90;
        this._currentResText = '2560×1600';
        this._activeProfile = 'balanced';
        this._pendingAction = null;
        this._lastCpuHist = new Array(32).fill(0);
        this._lastRxHist = new Array(32).fill(0);
        this._lastTxHist = new Array(32).fill(0);
        this._lastMemFrac = 0.25;
        this._lastMemLevel = 'ok';
        this._lastBatFrac = 0.8;
        this._lastBatLevel = 'ok';

        this._touchSettings = new Gio.Settings({
            schema_id: 'org.gnome.settings-daemon.peripherals.touchscreen',
        });
        this._touchpadSettings = new Gio.Settings({
            schema_id: 'org.gnome.desktop.peripherals.touchpad',
        });

        // Top-bar live network speed pill (clicking opens the Control Center)
        const topBox = new St.BoxLayout({
            style_class: 'panel-status-menu-box j716f-cc-net-panel',
            y_align: Clutter.ActorAlign.CENTER,
        });
        this._awakeDot = new St.Label({
            text: '●',
            style_class: 'j716f-cc-awake-dot',
            y_align: Clutter.ActorAlign.CENTER,
            visible: false,
        });
        const rxArrow = new St.Label({
            text: '↓',
            style_class: 'j716f-cc-panel-arrow-rx',
            y_align: Clutter.ActorAlign.CENTER,
        });
        this._panelRxLbl = new St.Label({
            text: '0 KB/s',
            style_class: 'j716f-cc-panel-rate',
            y_align: Clutter.ActorAlign.CENTER,
        });
        const txArrow = new St.Label({
            text: '↑',
            style_class: 'j716f-cc-panel-arrow-tx',
            y_align: Clutter.ActorAlign.CENTER,
        });
        this._panelTxLbl = new St.Label({
            text: '0 KB/s',
            style_class: 'j716f-cc-panel-rate',
            y_align: Clutter.ActorAlign.CENTER,
        });
        topBox.add_child(this._awakeDot);
        topBox.add_child(rxArrow);
        topBox.add_child(this._panelRxLbl);
        topBox.add_child(txArrow);
        topBox.add_child(this._panelTxLbl);
        this.add_child(topBox);

        this._buildMenu();

        this._touchSig = this._touchSettings.connect(
            'changed::orientation-lock',
            () => this._syncToggleStates()
        );
        this._touchpadSig = this._touchpadSettings.connect(
            'changed::natural-scroll',
            () => this._syncToggleStates()
        );

        // Pause top-bar net polling when display enters power-save blanking
        this._powerSaveSubId = Gio.DBus.session.signal_subscribe(
            DISPLAY_CONFIG_BUS,
            'org.freedesktop.DBus.Properties',
            'PropertiesChanged',
            DISPLAY_CONFIG_PATH,
            DISPLAY_CONFIG_BUS,
            Gio.DBusSignalFlags.NONE,
            (_conn, _sender, _path, _iface, _signal, params) => {
                try {
                    const [, changed] = params.deepUnpack();
                    if (changed && 'PowerSaveMode' in changed) {
                        this._powerSaveMode = changed['PowerSaveMode'].unpack();
                        this._syncPanelNetPolling();
                    }
                } catch (_e) {
                    // ignore
                }
            }
        );

        // Live sync if power profile changes from GNOME Quick Settings or low-battery trigger
        this._profileSubId = Gio.DBus.system.signal_subscribe(
            POWER_PROFILES_BUS,
            'org.freedesktop.DBus.Properties',
            'PropertiesChanged',
            POWER_PROFILES_PATH,
            POWER_PROFILES_BUS,
            Gio.DBusSignalFlags.NONE,
            (_conn, _sender, _path, _iface, _signal, params) => {
                try {
                    const [, changed] = params.deepUnpack();
                    if (changed && 'ActiveProfile' in changed) {
                        this._activeProfile = changed['ActiveProfile'].unpack();
                        this._updateProfileBadge();
                    }
                } catch (_e) {
                    // ignore
                }
            }
        );

        this.menu.connect('open-state-changed', (_menu, isOpen) => {
            if (isOpen) {
                this._stopPanelNetPolling();
                this._hideConfirm();
                this._refreshAll();
                this._startPolling();
            } else {
                this._stopPolling();
                this._hideConfirm();
                this._syncPanelNetPolling();
            }
        });

        // Hide automatically on lock screen for security
        this._sessionSig = Main.sessionMode.connect('updated', () => this._syncSessionVisibility());
        this._queryInitialPowerSaveMode();
        this._syncSessionVisibility();
        this._syncPanelNetPolling();

        this._dbusImpl = Gio.DBusExportedObject.wrapJSObject(CC_DBUS_IFACE, {
            Toggle: () => {
                if (!Main.sessionMode.isLocked)
                    this.menu.toggle();
            },
            Open: () => {
                if (!Main.sessionMode.isLocked)
                    this.menu.open(true);
            },
            Close: () => {
                this.menu.close(true);
            },
        });
        try {
            this._dbusImpl.export(Gio.DBus.session, '/org/j716f/ControlCenter');
        } catch (_e) {
            this._dbusImpl = null;
        }
    }

    _syncSessionVisibility() {
        const locked = Main.sessionMode.isLocked;
        this.visible = !locked;
        if (locked && this.menu.isOpen)
            this.menu.close();
        this._syncPanelNetPolling();
    }

    _updatePanelNetLabels(net) {
        if (!net || !net.linkUp) {
            this._panelRxLbl.text = '--';
            this._panelTxLbl.text = '--';
            return;
        }
        this._panelRxLbl.text = formatPanelRate(net.rxRate);
        this._panelTxLbl.text = formatPanelRate(net.txRate);
    }

    _syncPanelNetPolling() {
        const shouldRun = !Main.sessionMode.isLocked &&
            this._powerSaveMode === 0 &&
            (!this.menu || !this.menu.isOpen);
        if (!shouldRun) {
            this._stopPanelNetPolling();
            return;
        }
        if (this._panelNetId)
            return;
        this._updatePanelNetLabels(this._collector.sampleNetOnly());
        this._panelNetId = GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT_IDLE, 2, () => {
            if (Main.sessionMode.isLocked || this._powerSaveMode !== 0 || this.menu?.isOpen) {
                this._panelNetId = 0;
                return GLib.SOURCE_REMOVE;
            }
            this._updatePanelNetLabels(this._collector.sampleNetOnly());
            return GLib.SOURCE_CONTINUE;
        });
    }

    _stopPanelNetPolling() {
        if (this._panelNetId) {
            GLib.source_remove(this._panelNetId);
            this._panelNetId = 0;
        }
    }

    _buildMenu() {
        this.menu.actor.add_style_class_name('j716f-cc-popup');
        this.menu.box.add_style_class_name('j716f-cc-menu-box');

        const scroll = new St.ScrollView({
            style_class: 'j716f-cc-scroll',
            hscrollbar_policy: St.PolicyType.NEVER,
            vscrollbar_policy: St.PolicyType.AUTOMATIC,
            overlay_scrollbars: true,
        });
        const root = new St.BoxLayout({
            style_class: 'j716f-cc-root',
            vertical: true,
        });
        scroll.set_child(root);
        this.menu.box.add_child(scroll);

        // === 1. Header ===
        const header = new St.BoxLayout({
            style_class: 'j716f-cc-header',
            x_expand: true,
            y_align: Clutter.ActorAlign.CENTER,
        });
        const heroBadge = new St.Bin({
            style_class: 'j716f-cc-hero-badge',
            y_align: Clutter.ActorAlign.CENTER,
        });
        heroBadge.set_child(new St.Icon({
            icon_name: 'tablet-symbolic',
            icon_size: 20,
            style_class: 'j716f-cc-accent-blue',
        }));
        header.add_child(heroBadge);

        const titleCol = new St.BoxLayout({
            vertical: true,
            x_expand: true,
            style_class: 'j716f-cc-title-col',
        });
        const titleLine = new St.BoxLayout({y_align: Clutter.ActorAlign.CENTER});
        titleLine.add_child(new St.Label({
            text: 'Xiaoxin Pad Pro 2021',
            style_class: 'j716f-cc-title',
        }));
        titleLine.add_child(new St.Label({
            text: 'TB-J716F',
            style_class: 'j716f-cc-chip',
        }));
        titleCol.add_child(titleLine);

        const subLine = new St.BoxLayout({y_align: Clutter.ActorAlign.CENTER});
        this._osSubtitle = new St.Label({
            text: 'Ubuntu Linux · ',
            style_class: 'j716f-cc-subtitle',
        });
        subLine.add_child(this._osSubtitle);
        this._kernelChip = new St.Label({
            text: 'Linux 6.18.71',
            style_class: 'j716f-cc-chip-blue',
        });
        subLine.add_child(this._kernelChip);
        titleCol.add_child(subLine);
        header.add_child(titleCol);

        // Header right: clickable power profile pill
        this._profileBtn = new St.Button({
            style_class: 'j716f-cc-profile-pill',
            can_focus: true,
            y_align: Clutter.ActorAlign.CENTER,
        });
        const profBox = new St.BoxLayout({y_align: Clutter.ActorAlign.CENTER});
        this._profileIcon = new St.Icon({
            icon_name: 'power-profile-balanced-symbolic',
            icon_size: 14,
            style_class: 'j716f-cc-profile-icon',
        });
        this._profileLabel = new St.Label({
            text: '平衡',
            style_class: 'j716f-cc-profile-lbl',
        });
        profBox.add_child(this._profileIcon);
        profBox.add_child(this._profileLabel);
        this._profileBtn.set_child(profBox);
        this._profileBtn.connect('clicked', () => this._cyclePowerProfile());
        header.add_child(this._profileBtn);

        root.add_child(header);

        // === 2. Bento Row: CPU + Memory ===
        const bento = new St.BoxLayout({
            style_class: 'j716f-cc-bento',
            x_expand: true,
        });

        // Left: CPU Card
        const cpuCard = new St.BoxLayout({
            style_class: 'j716f-cc-card j716f-cc-half-card',
            vertical: true,
            x_expand: true,
        });
        const cpuHead = new St.BoxLayout({style_class: 'j716f-cc-card-head', x_expand: true});
        cpuHead.add_child(new St.Icon({
            icon_name: 'utilities-system-monitor-symbolic',
            icon_size: 15,
            style_class: 'j716f-cc-accent-blue',
        }));
        cpuHead.add_child(new St.Label({
            text: '处理器',
            style_class: 'j716f-cc-card-title',
            x_expand: true,
        }));
        this._cpuPctLbl = new St.Label({
            text: '0%',
            style_class: 'j716f-cc-big-metric',
        });
        cpuHead.add_child(this._cpuPctLbl);
        cpuCard.add_child(cpuHead);

        this._cpuSpark = makeSparkline(174, 30, () => [{
            data: this._lastCpuHist,
            minScale: 25,
            r: 0.22,
            g: 0.63,
            b: 1.0,
            fillAlpha: 0.22,
        }]);
        cpuCard.add_child(this._cpuSpark);

        this._cpuSummaryLbl = new St.Label({
            text: '-- · -- GHz · --°C',
            style_class: 'j716f-cc-summary-line',
        });
        cpuCard.add_child(this._cpuSummaryLbl);

        this._cpuDetailsBox = new St.BoxLayout({vertical: true, style_class: 'j716f-cc-details'});
        this._cpuLoadRow = makeDetailRow('负载');
        this._cpuSplitRow = makeDetailRow('占比');
        this._cpuPrimeRow = makeDetailRow('1× 超大');
        this._cpuPerfRow = makeDetailRow('3× 性能');
        this._cpuEffRow = makeDetailRow('4× 能效');
        for (const r of [this._cpuLoadRow, this._cpuSplitRow, this._cpuPrimeRow, this._cpuPerfRow, this._cpuEffRow])
            this._cpuDetailsBox.add_child(r.row);
        cpuCard.add_child(this._cpuDetailsBox);
        bento.add_child(cpuCard);

        // Spacer between half cards
        bento.add_child(new St.Widget({width: 10}));

        // Right: Memory Card
        const memCard = new St.BoxLayout({
            style_class: 'j716f-cc-card j716f-cc-half-card',
            vertical: true,
            x_expand: true,
        });
        const memHead = new St.BoxLayout({style_class: 'j716f-cc-card-head', x_expand: true});
        memHead.add_child(new St.Icon({
            icon_name: 'media-flash-symbolic',
            icon_size: 15,
            style_class: 'j716f-cc-accent-green',
        }));
        memHead.add_child(new St.Label({
            text: '内存',
            style_class: 'j716f-cc-card-title',
            x_expand: true,
        }));
        this._memPctLbl = new St.Label({
            text: '0%',
            style_class: 'j716f-cc-big-metric',
        });
        memHead.add_child(this._memPctLbl);
        memCard.add_child(memHead);

        this._memBarWrap = new St.Bin({
            style_class: 'j716f-cc-mem-bar-wrap',
            x_expand: true,
            y_align: Clutter.ActorAlign.CENTER,
        });
        this._memBar = makeProgressBar();
        this._memBarWrap.set_child(this._memBar.track);
        memCard.add_child(this._memBarWrap);

        const memSumRow = new St.BoxLayout({style_class: 'j716f-cc-summary-row', x_expand: true});
        this._memSummaryLbl = new St.Label({
            text: '-- / -- GB',
            style_class: 'j716f-cc-summary-line',
            x_expand: true,
        });
        this._memStatusLbl = new St.Label({
            text: '● 正常',
            style_class: 'j716f-cc-status-ok',
        });
        memSumRow.add_child(this._memSummaryLbl);
        memSumRow.add_child(this._memStatusLbl);
        memCard.add_child(memSumRow);

        this._memDetailsBox = new St.BoxLayout({vertical: true, style_class: 'j716f-cc-details'});
        this._memAppRow = makeDetailRow('应用内存');
        this._memCacheRow = makeDetailRow('缓存内存');
        this._memZramRow = makeDetailRow('压缩内存');
        this._memAvailRow = makeDetailRow('可用内存');
        this._memSwapRow = makeDetailRow('交换占用');
        for (const r of [this._memAppRow, this._memCacheRow, this._memZramRow, this._memAvailRow, this._memSwapRow])
            this._memDetailsBox.add_child(r.row);
        memCard.add_child(this._memDetailsBox);
        bento.add_child(memCard);

        root.add_child(bento);

        // === 3. Network Card ===
        const netCard = new St.BoxLayout({
            style_class: 'j716f-cc-card',
            vertical: true,
            x_expand: true,
        });
        const netHead = new St.BoxLayout({style_class: 'j716f-cc-card-head', x_expand: true});
        netHead.add_child(new St.Icon({
            icon_name: 'network-wireless-symbolic',
            icon_size: 15,
            style_class: 'j716f-cc-accent-blue',
        }));
        this._netTitleLbl = new St.Label({
            text: 'Wi-Fi 6',
            style_class: 'j716f-cc-card-title',
            x_expand: true,
        });
        netHead.add_child(this._netTitleLbl);
        this._netTotalLbl = new St.Label({
            text: '累计 ↓ 0 KB · ↑ 0 KB',
            style_class: 'j716f-cc-muted-right',
        });
        netHead.add_child(this._netTotalLbl);
        netCard.add_child(netHead);

        const netMid = new St.BoxLayout({
            style_class: 'j716f-cc-net-mid',
            x_expand: true,
            y_align: Clutter.ActorAlign.CENTER,
        });
        const rateBox = new St.BoxLayout({x_expand: true, y_align: Clutter.ActorAlign.CENTER});
        this._rxRateLbl = new St.Label({
            text: '↓ 0 KB/s',
            style_class: 'j716f-cc-rate-rx',
        });
        this._txRateLbl = new St.Label({
            text: '↑ 0 KB/s',
            style_class: 'j716f-cc-rate-tx',
        });
        rateBox.add_child(this._rxRateLbl);
        rateBox.add_child(this._txRateLbl);
        netMid.add_child(rateBox);

        this._netSpark = makeSparkline(136, 30, () => {
            const peak = Math.max(10240, ...this._lastRxHist, ...this._lastTxHist);
            return [
                {data: this._lastRxHist, minScale: peak, r: 0.22, g: 0.63, b: 1.0, fillAlpha: 0.20},
                {data: this._lastTxHist, minScale: peak, r: 0.19, g: 0.82, b: 0.35, fillAlpha: 0.12},
            ];
        });
        netMid.add_child(this._netSpark);
        netCard.add_child(netMid);

        this._netDetailsBox = new St.BoxLayout({vertical: true, style_class: 'j716f-cc-details'});
        this._netIfaceRow = makeDetailRow('接口');
        this._netPktRow = makeDetailRow('报文');
        this._netDetailsBox.add_child(this._netIfaceRow.row);
        this._netDetailsBox.add_child(this._netPktRow.row);
        netCard.add_child(this._netDetailsBox);
        root.add_child(netCard);

        // === 4. Battery & Power Card ===
        const batCard = new St.BoxLayout({
            style_class: 'j716f-cc-card',
            vertical: true,
            x_expand: true,
        });
        const batHead = new St.BoxLayout({
            style_class: 'j716f-cc-card-head',
            x_expand: true,
            y_align: Clutter.ActorAlign.CENTER,
        });
        this._batIcon = new St.Icon({
            icon_name: 'battery-good-symbolic',
            icon_size: 15,
            style_class: 'j716f-cc-accent-green',
        });
        batHead.add_child(this._batIcon);
        this._batTitleLbl = new St.Label({
            text: '电池供电 · --%',
            style_class: 'j716f-cc-card-title',
            x_expand: true,
        });
        batHead.add_child(this._batTitleLbl);
        this._batWattChip = new St.Label({
            text: '⚡ -- W',
            style_class: 'j716f-cc-chip-watt',
        });
        batHead.add_child(this._batWattChip);
        batCard.add_child(batHead);

        this._batBar = makeProgressBar();
        batCard.add_child(this._batBar.track);

        const batSumRow = new St.BoxLayout({style_class: 'j716f-cc-summary-row', x_expand: true});
        this._batEtaLbl = new St.Label({
            text: '电池供电中',
            style_class: 'j716f-cc-summary-line',
            x_expand: true,
        });
        this._batThermalLbl = new St.Label({
            text: '● 温控正常',
            style_class: 'j716f-cc-status-ok',
        });
        batSumRow.add_child(this._batEtaLbl);
        batSumRow.add_child(this._batThermalLbl);
        batCard.add_child(batSumRow);

        this._batDetailsBox = new St.BoxLayout({vertical: true, style_class: 'j716f-cc-details'});
        this._batCellRow = makeDetailRow('电芯');
        this._batPowerRow = makeDetailRow('功率');
        this._batHealthRow = makeDetailRow('电池');
        this._batTempRow = makeDetailRow('温控');
        for (const r of [this._batCellRow, this._batPowerRow, this._batHealthRow, this._batTempRow])
            this._batDetailsBox.add_child(r.row);
        batCard.add_child(this._batDetailsBox);
        root.add_child(batCard);

        // === 5. Hardware & System Card ===
        const hwCard = new St.BoxLayout({
            style_class: 'j716f-cc-card',
            vertical: true,
            x_expand: true,
        });
        const hwHead = new St.BoxLayout({style_class: 'j716f-cc-card-head', x_expand: true});
        hwHead.add_child(new St.Icon({
            icon_name: 'computer-symbolic',
            icon_size: 15,
            style_class: 'j716f-cc-accent-blue',
        }));
        hwHead.add_child(new St.Label({
            text: '硬件与系统',
            style_class: 'j716f-cc-card-title',
            x_expand: true,
        }));
        hwCard.add_child(hwHead);

        this._hwGpuRow = makeDetailRow('GPU');
        this._hwDispRow = makeDetailRow('屏幕');
        hwCard.add_child(this._hwGpuRow.row);
        hwCard.add_child(this._hwDispRow.row);

        this._hwDetailsBox = new St.BoxLayout({vertical: true});
        this._hwDiskRow = makeDetailRow('存储');
        this._hwUptimeRow = makeDetailRow('运行');
        this._hwSysRow = makeDetailRow('系统');
        this._hwDetailsBox.add_child(this._hwDiskRow.row);
        this._hwDetailsBox.add_child(this._hwUptimeRow.row);
        this._hwDetailsBox.add_child(this._hwSysRow.row);
        hwCard.add_child(this._hwDetailsBox);
        root.add_child(hwCard);

        // === 6. Collapse / Expand Button ===
        this._collapseBtn = new St.Button({
            style_class: 'j716f-cc-collapse-btn',
            x_expand: true,
            can_focus: true,
        });
        const colBox = new St.BoxLayout({
            x_align: Clutter.ActorAlign.CENTER,
            y_align: Clutter.ActorAlign.CENTER,
        });
        this._collapseIcon = new St.Icon({
            icon_name: 'pan-up-symbolic',
            icon_size: 14,
            style_class: 'j716f-cc-collapse-icon',
        });
        this._collapseLbl = new St.Label({
            text: '收起详细参数',
            style_class: 'j716f-cc-collapse-lbl',
        });
        colBox.add_child(this._collapseIcon);
        colBox.add_child(this._collapseLbl);
        this._collapseBtn.set_child(colBox);
        this._collapseBtn.connect('clicked', () => this._toggleDetails());
        root.add_child(this._collapseBtn);

        // === 7. Circular Quick Toggles Card ===
        const toggleCard = new St.BoxLayout({
            style_class: 'j716f-cc-card j716f-cc-toggle-card',
            x_expand: true,
        });
        this._tgRotate = makeQuickCircleToggle('rotation-allowed-symbolic', '自动旋转', () => {
            const locked = this._touchSettings.get_boolean('orientation-lock');
            this._touchSettings.set_boolean('orientation-lock', !locked);
        });
        this._tgAwake = makeQuickCircleToggle('weather-clear-night-symbolic', '保持唤醒', () => {
            this._toggleKeepAwake();
        });
        this._tgRefresh = makeQuickCircleToggle('video-display-symbolic', '90Hz 刷新', () => {
            this._toggleRefreshRate();
        });
        this._tgFlash = makeQuickCircleToggle('weather-clear-symbolic', '手电筒', () => {
            this._toggleFlashlight();
        });
        this._tgTouchpad = makeQuickCircleToggle('input-touchpad-symbolic', '触控板反向', () => {
            const cur = this._touchpadSettings.get_boolean('natural-scroll');
            this._touchpadSettings.set_boolean('natural-scroll', !cur);
        });
        for (const t of [this._tgRotate, this._tgAwake, this._tgRefresh, this._tgFlash, this._tgTouchpad])
            toggleCard.add_child(t.actor);
        root.add_child(toggleCard);

        // === 8. Bottom OS Switcher & Fastboot Card ===
        const actionCard = new St.BoxLayout({
            style_class: 'j716f-cc-card j716f-cc-action-card',
            vertical: true,
            x_expand: true,
        });
        const actionRow = new St.BoxLayout({x_expand: true});

        this._androidBtn = this._makeActionButton(
            'system-reboot-symbolic',
            '重启到 Android',
            () => this._askConfirm('android', '切换至原厂 Android (slot a) 并重启？')
        );
        this._fastbootBtn = this._makeActionButton(
            'applications-system-symbolic',
            '重启到 Fastboot',
            () => this._askConfirm('fastboot', '同步磁盘并重启进入 FastBoot 模式？')
        );
        actionRow.add_child(this._androidBtn);
        actionRow.add_child(new St.Widget({width: 8}));
        actionRow.add_child(this._fastbootBtn);
        actionCard.add_child(actionRow);

        // Inline confirmation strip (hidden until clicked)
        this._confirmBox = new St.BoxLayout({
            style_class: 'j716f-cc-confirm-box',
            vertical: true,
            visible: false,
            x_expand: true,
        });
        this._confirmLbl = new St.Label({
            text: '',
            style_class: 'j716f-cc-confirm-lbl',
        });
        this._confirmBox.add_child(this._confirmLbl);

        const confirmBtns = new St.BoxLayout({
            style_class: 'j716f-cc-confirm-btns',
            x_expand: true,
            x_align: Clutter.ActorAlign.END,
        });
        const cancelBtn = new St.Button({
            label: '取消',
            style_class: 'j716f-cc-confirm-cancel',
            can_focus: true,
        });
        cancelBtn.connect('clicked', () => this._hideConfirm());

        const okBtn = new St.Button({
            label: '确认重启',
            style_class: 'j716f-cc-confirm-ok',
            can_focus: true,
        });
        okBtn.connect('clicked', () => this._executePendingAction());

        confirmBtns.add_child(cancelBtn);
        confirmBtns.add_child(okBtn);
        this._confirmBox.add_child(confirmBtns);
        actionCard.add_child(this._confirmBox);

        root.add_child(actionCard);
    }

    _makeActionButton(iconName, labelText, onClick) {
        const btn = new St.Button({
            style_class: 'j716f-cc-action-btn',
            x_expand: true,
            can_focus: true,
        });
        const box = new St.BoxLayout({
            x_align: Clutter.ActorAlign.CENTER,
            y_align: Clutter.ActorAlign.CENTER,
        });
        box.add_child(new St.Icon({
            icon_name: iconName,
            icon_size: 14,
            style_class: 'j716f-cc-action-icon',
        }));
        box.add_child(new St.Label({
            text: labelText,
            style_class: 'j716f-cc-action-lbl',
        }));
        btn.set_child(box);
        btn.connect('clicked', onClick);
        return btn;
    }

    _toggleDetails() {
        this._detailsExpanded = !this._detailsExpanded;
        for (const box of [
            this._cpuDetailsBox,
            this._memDetailsBox,
            this._netDetailsBox,
            this._batDetailsBox,
            this._hwDetailsBox,
        ]) {
            box.visible = this._detailsExpanded;
        }
        this._collapseIcon.icon_name = this._detailsExpanded
            ? 'pan-up-symbolic'
            : 'pan-down-symbolic';
        this._collapseLbl.text = this._detailsExpanded ? '收起详细参数' : '展开详细参数';
    }

    _askConfirm(action, promptText) {
        this._pendingAction = action;
        this._confirmLbl.text = promptText;
        this._confirmBox.visible = true;
    }

    _hideConfirm() {
        this._pendingAction = null;
        if (this._confirmBox)
            this._confirmBox.visible = false;
    }

    _queryInitialPowerSaveMode() {
        Gio.DBus.session.call(
            DISPLAY_CONFIG_BUS,
            DISPLAY_CONFIG_PATH,
            'org.freedesktop.DBus.Properties',
            'Get',
            new GLib.Variant('(ss)', [DISPLAY_CONFIG_BUS, 'PowerSaveMode']),
            null,
            Gio.DBusCallFlags.NONE,
            1000,
            this._cancellable,
            (conn, res) => {
                if (this._destroyed)
                    return;
                try {
                    const reply = conn.call_finish(res);
                    const [val] = reply.deepUnpack();
                    this._powerSaveMode = val.unpack();
                    this._syncPanelNetPolling();
                } catch (_e) {
                    // ignore
                }
            }
        );
    }

    _executePendingAction() {
        const action = this._pendingAction;
        this._hideConfirm();
        if (!action)
            return;
        this.menu.close();
        try {
            const proc = Gio.Subprocess.new(
                ['sudo', '-n', SWITCH_SLOT_BIN, action],
                Gio.SubprocessFlags.STDERR_PIPE
            );
            proc.communicate_utf8_async(null, this._cancellable, (p, res) => {
                try {
                    const [, , stderr] = p.communicate_utf8_finish(res);
                    if (!p.get_successful()) {
                        const msg = (stderr || '').trim() || `退出码 ${p.get_exit_status()}`;
                        Main.notifyError('系统切换失败', msg);
                    }
                } catch (_e) {
                    // ignore if cancelled during shutdown
                }
            });
        } catch (e) {
            logError(e, `Failed to execute ${SWITCH_SLOT_BIN} ${action}`);
            Main.notifyError('系统切换失败', `${e.message || e}`);
        }
    }

    _toggleKeepAwake() {
        if (this._inhibitPending)
            return;
        if (this._inhibitCookie !== 0) {
            const cookie = this._inhibitCookie;
            this._inhibitCookie = 0;
            this._syncToggleStates();
            Gio.DBus.session.call(
                SESSION_MGR_BUS,
                SESSION_MGR_PATH,
                SESSION_MGR_BUS,
                'Uninhibit',
                new GLib.Variant('(u)', [cookie]),
                null,
                Gio.DBusCallFlags.NONE,
                1500,
                this._cancellable,
                (conn, res) => {
                    try {
                        conn.call_finish(res);
                    } catch (_e) {
                        // ignore
                    }
                }
            );
            return;
        }

        // Flags: 4 (suspend) | 8 (idle) = 12
        this._inhibitPending = true;
        Gio.DBus.session.call(
            SESSION_MGR_BUS,
            SESSION_MGR_PATH,
            SESSION_MGR_BUS,
            'Inhibit',
            new GLib.Variant('(susu)', [
                'TB-J716F Control Center',
                0,
                'Keep Awake toggled by user',
                12,
            ]),
            null,
            Gio.DBusCallFlags.NONE,
            1500,
            this._cancellable,
            (conn, res) => {
                this._inhibitPending = false;
                try {
                    const reply = conn.call_finish(res);
                    const [cookie] = reply.deepUnpack();
                    if (this._destroyed) {
                        // Immediately release if extension was disabled while call was in flight
                        Gio.DBus.session.call(
                            SESSION_MGR_BUS, SESSION_MGR_PATH, SESSION_MGR_BUS,
                            'Uninhibit', new GLib.Variant('(u)', [cookie]),
                            null, Gio.DBusCallFlags.NONE, 500, null, () => {}
                        );
                        return;
                    }
                    this._inhibitCookie = cookie;
                    this._syncToggleStates();
                } catch (e) {
                    logError(e, 'SessionManager.Inhibit failed');
                }
            }
        );
    }

    _toggleFlashlight() {
        const nextOn = !this._flashOn;
        const payload = nextOn ? '100\n' : '0\n';
        const file = Gio.File.new_for_path(FLASHLIGHT_PATH);

        // Direct non-atomic write (GLib.file_set_contents fails on sysfs due to tmp+rename)
        file.open_readwrite_async(GLib.PRIORITY_DEFAULT, this._cancellable, (f, res) => {
            if (this._destroyed)
                return;
            try {
                const ioStream = f.open_readwrite_finish(res);
                const out = ioStream.get_output_stream();
                out.write_all_async(
                    new TextEncoder().encode(payload),
                    GLib.PRIORITY_DEFAULT,
                    this._cancellable,
                    (o, wres) => {
                        try {
                            o.write_all_finish(wres);
                            ioStream.close_async(GLib.PRIORITY_DEFAULT, null, null);
                            if (!this._destroyed) {
                                this._flashOn = nextOn;
                                this._collector.setFlashlightHint(nextOn);
                                this._syncToggleStates();
                            }
                        } catch (_we) {
                            this._toggleFlashlightFallback();
                        }
                    }
                );
            } catch (_e) {
                this._toggleFlashlightFallback();
            }
        });
    }

    _toggleFlashlightFallback() {
        try {
            const proc = Gio.Subprocess.new(
                ['/usr/local/bin/j716f-flashlight', 'toggle'],
                Gio.SubprocessFlags.NONE
            );
            proc.wait_async(this._cancellable, (p, res) => {
                try {
                    p.wait_finish(res);
                } catch (_e) {
                    // ignore
                }
                if (!this._destroyed) {
                    this._collector.refreshSlowAsync(this._cancellable).then(ok => {
                        if (ok && !this._destroyed) {
                            this._flashOn = this._collector.collect().hw.flashlightOn;
                            this._syncToggleStates();
                        }
                    });
                }
            });
        } catch (_e2) {
            // ignore
        }
    }

    _queryDisplayState() {
        Gio.DBus.session.call(
            DISPLAY_CONFIG_BUS,
            DISPLAY_CONFIG_PATH,
            DISPLAY_CONFIG_BUS,
            'GetCurrentState',
            null,
            null,
            Gio.DBusCallFlags.NONE,
            1500,
            this._cancellable,
            (conn, res) => {
                if (this._destroyed)
                    return;
                try {
                    const reply = conn.call_finish(res);
                    const [, monitors] = reply.deepUnpack();
                    for (const mon of monitors) {
                        const [spec, modes] = mon;
                        if (!spec[0].startsWith('DSI'))
                            continue;
                        for (const mode of modes) {
                            const [, w, h, hz, , , props] = mode;
                            if (props && props['is-current']?.unpack()) {
                                this._currentResText = `${w}×${h}`;
                                this._currentRefreshHz = Math.round(hz);
                                this._syncToggleStates();
                                break;
                            }
                        }
                    }
                } catch (_e) {
                    // ignore
                }
            }
        );
    }

    _toggleRefreshRate() {
        if (this._refreshInFlight)
            return;
        this._refreshInFlight = true;
        const wantHigh = this._currentRefreshHz < 75;
        Gio.DBus.session.call(
            DISPLAY_CONFIG_BUS,
            DISPLAY_CONFIG_PATH,
            DISPLAY_CONFIG_BUS,
            'GetCurrentState',
            null,
            null,
            Gio.DBusCallFlags.NONE,
            1500,
            this._cancellable,
            (conn, res) => {
                if (this._destroyed) {
                    this._refreshInFlight = false;
                    return;
                }
                try {
                    const reply = conn.call_finish(res);
                    const [serial, monitors, logicalMonitors] = reply.deepUnpack();
                    let dsiConnector = 'DSI-1';
                    let targetModeId = null;
                    let targetHz = wantHigh ? 90 : 60;
                    let matchedHz = targetHz;

                    for (const mon of monitors) {
                        const [spec, modes] = mon;
                        if (!spec[0].startsWith('DSI'))
                            continue;
                        dsiConnector = spec[0];
                        let curW = 0;
                        let curH = 0;
                        for (const mode of modes) {
                            if (mode[6]?.['is-current']?.unpack()) {
                                curW = mode[1];
                                curH = mode[2];
                                break;
                            }
                        }
                        let bestDiff = 9999;
                        for (const mode of modes) {
                            const [modeId, w, h, hz] = mode;
                            if (curW > 0 && (w !== curW || h !== curH))
                                continue;
                            const diff = Math.abs(hz - targetHz);
                            if (diff < bestDiff) {
                                bestDiff = diff;
                                targetModeId = modeId;
                                matchedHz = Math.round(hz);
                            }
                        }
                        break;
                    }
                    if (!targetModeId || logicalMonitors.length === 0) {
                        this._refreshInFlight = false;
                        return;
                    }

                    // Use method=1 (temporary) if rotated so portrait orientation is never
                    // persisted into monitors.xml; persist (method=2) only in normal landscape.
                    let anyRotated = false;
                    const newLogical = logicalMonitors.map(lm => {
                        const [x, y, scale, transform, primary, lmMons] = lm;
                        if (transform !== 0)
                            anyRotated = true;
                        const monEntries = lmMons.map(mSpec => {
                            const connName = mSpec[0];
                            if (connName === dsiConnector)
                                return [connName, targetModeId, {}];
                            let curId = '';
                            for (const mon of monitors) {
                                if (mon[0][0] === connName) {
                                    for (const md of mon[1]) {
                                        if (md[6]?.['is-current']?.unpack()) {
                                            curId = md[0];
                                            break;
                                        }
                                    }
                                    if (!curId && mon[1].length > 0)
                                        curId = mon[1][0][0];
                                }
                            }
                            return curId ? [connName, curId, {}] : null;
                        }).filter(Boolean);
                        return [x, y, scale, transform, primary, monEntries];
                    });

                    Gio.DBus.session.call(
                        DISPLAY_CONFIG_BUS,
                        DISPLAY_CONFIG_PATH,
                        DISPLAY_CONFIG_BUS,
                        'ApplyMonitorsConfig',
                        new GLib.Variant('(uua(iiduba(ssa{sv}))a{sv})', [
                            serial,
                            anyRotated ? 1 : 2,
                            newLogical,
                            {},
                        ]),
                        null,
                        Gio.DBusCallFlags.NONE,
                        2500,
                        this._cancellable,
                        (c2, r2) => {
                            this._refreshInFlight = false;
                            if (this._destroyed)
                                return;
                            try {
                                c2.call_finish(r2);
                                this._currentRefreshHz = matchedHz;
                                this._syncToggleStates();
                                this._refreshTelemetry();
                            } catch (e2) {
                                logError(e2, 'ApplyMonitorsConfig refresh toggle failed');
                            }
                        }
                    );
                } catch (e) {
                    this._refreshInFlight = false;
                    logError(e, 'GetCurrentState failed');
                }
            }
        );
    }

    _queryPowerProfile() {
        Gio.DBus.system.call(
            POWER_PROFILES_BUS,
            POWER_PROFILES_PATH,
            'org.freedesktop.DBus.Properties',
            'Get',
            new GLib.Variant('(ss)', [POWER_PROFILES_BUS, 'ActiveProfile']),
            null,
            Gio.DBusCallFlags.NONE,
            1000,
            this._cancellable,
            (conn, res) => {
                if (this._destroyed)
                    return;
                try {
                    const reply = conn.call_finish(res);
                    const [val] = reply.deepUnpack();
                    this._activeProfile = val.unpack();
                    this._updateProfileBadge();
                } catch (_e) {
                    // ignore
                }
            }
        );
    }

    _cyclePowerProfile() {
        const prev = this._activeProfile;
        const idx = PROFILE_ORDER.indexOf(prev);
        const next = PROFILE_ORDER[(idx + 1) % PROFILE_ORDER.length];
        this._activeProfile = next;
        this._updateProfileBadge();
        Gio.DBus.system.call(
            POWER_PROFILES_BUS,
            POWER_PROFILES_PATH,
            'org.freedesktop.DBus.Properties',
            'Set',
            new GLib.Variant('(ssv)', [
                POWER_PROFILES_BUS,
                'ActiveProfile',
                new GLib.Variant('s', next),
            ]),
            null,
            Gio.DBusCallFlags.NONE,
            1000,
            this._cancellable,
            (conn, res) => {
                try {
                    conn.call_finish(res);
                } catch (e) {
                    logError(e, 'Failed to set ActiveProfile');
                    if (!this._destroyed) {
                        this._activeProfile = prev;
                        this._updateProfileBadge();
                    }
                }
            }
        );
    }

    _updateProfileBadge() {
        const meta = PROFILE_LABELS[this._activeProfile] || PROFILE_LABELS.balanced;
        this._profileIcon.icon_name = meta.icon;
        this._profileLabel.text = meta.label;
        if (this._activeProfile === 'power-saver') {
            this._profileIcon.remove_style_class_name('j716f-cc-accent-blue');
            this._profileIcon.add_style_class_name('j716f-cc-accent-green');
        } else {
            this._profileIcon.remove_style_class_name('j716f-cc-accent-green');
            this._profileIcon.add_style_class_name('j716f-cc-accent-blue');
        }
    }

    _syncToggleStates() {
        const rotOn = !this._touchSettings.get_boolean('orientation-lock');
        this._tgRotate.setActive(
            rotOn,
            rotOn ? 'rotation-allowed-symbolic' : 'rotation-locked-symbolic'
        );

        this._tgAwake.setActive(this._inhibitCookie !== 0);
        if (this._awakeDot)
            this._awakeDot.visible = this._inhibitCookie !== 0;

        const highHz = this._currentRefreshHz >= 75;
        this._tgRefresh.setActive(highHz, 'video-display-symbolic', highHz ? '90Hz 高刷' : '60Hz 省电');

        this._tgFlash.setActive(this._flashOn);

        const natScroll = this._touchpadSettings.get_boolean('natural-scroll');
        this._tgTouchpad.setActive(natScroll);
    }

    _setStatusLabelStyle(lbl, level) {
        lbl.remove_style_class_name('j716f-cc-status-ok');
        lbl.remove_style_class_name('j716f-cc-status-warn');
        lbl.remove_style_class_name('j716f-cc-status-crit');
        if (level === 'crit')
            lbl.add_style_class_name('j716f-cc-status-crit');
        else if (level === 'warn')
            lbl.add_style_class_name('j716f-cc-status-warn');
        else
            lbl.add_style_class_name('j716f-cc-status-ok');
    }

    _refreshTelemetry(kickAsync = true) {
        if (this._destroyed)
            return;
        const d = this._collector.collect();
        this._flashOn = d.hw.flashlightOn;
        this._renderTelemetry(d);

        if (kickAsync) {
            this._collector.refreshSlowAsync(this._cancellable).then(updated => {
                if (updated && !this._destroyed && this.menu?.isOpen) {
                    const fresh = this._collector.collect();
                    this._flashOn = fresh.hw.flashlightOn;
                    this._renderTelemetry(fresh);
                    this._syncToggleStates();
                }
            }).catch(() => {});
        }
    }

    _renderTelemetry(d) {
        // Header kernel & OS badge
        if (this._osSubtitle && d.hw.osPretty)
            this._osSubtitle.text = `${d.hw.osPretty} · `;
        this._kernelChip.text = `Linux ${d.hw.kernelShort}`;

        // CPU
        this._cpuPctLbl.text = `${d.cpu.pct}%`;
        this._lastCpuHist = d.cpu.history;
        this._cpuSpark.queue_repaint();
        this._cpuSummaryLbl.text =
            `${d.cpu.prime.cur.toFixed(2)} · ${d.cpu.eff.cur.toFixed(2)} GHz · ${d.cpu.tempC}°C`;
        this._cpuLoadRow.valLabel.text = d.cpu.loadStr;
        this._cpuSplitRow.valLabel.text = `用户 ${d.cpu.userPct}% · 系统 ${d.cpu.sysPct}%`;
        this._cpuPrimeRow.valLabel.text = `${d.cpu.prime.cur.toFixed(2)} / ${d.cpu.prime.max.toFixed(2)} GHz`;
        this._cpuPerfRow.valLabel.text = `${d.cpu.perf.cur.toFixed(2)} / ${d.cpu.perf.max.toFixed(2)} GHz`;
        this._cpuEffRow.valLabel.text = `${d.cpu.eff.cur.toFixed(2)} / ${d.cpu.eff.max.toFixed(2)} GHz`;

        // Memory (consistent GiB = 1024^3 so used + avail == total)
        const GiB = 1024 * 1024 * 1024;
        this._memPctLbl.text = `${d.mem.pct}%`;
        this._lastMemFrac = d.mem.pct / 100.0;
        this._lastMemLevel = d.mem.stateLevel;
        this._memBar.setFraction(this._lastMemFrac, this._lastMemLevel);
        this._memSummaryLbl.text =
            `${(d.mem.used / GiB).toFixed(1)} / ${(d.mem.total / GiB).toFixed(1)} GB`;
        this._memStatusLbl.text = `● ${d.mem.stateText}`;
        this._setStatusLabelStyle(this._memStatusLbl, d.mem.stateLevel);
        this._memAppRow.valLabel.text = formatBytes(d.mem.appBytes);
        this._memCacheRow.valLabel.text = formatBytes(d.mem.cacheBytes);
        this._memZramRow.valLabel.text = formatBytes(d.mem.zramCompr);
        this._memAvailRow.valLabel.text = formatBytes(d.mem.avail);
        this._memSwapRow.valLabel.text =
            `${formatBytes(d.mem.swapUsed)} / ${(d.mem.swapTotal / GiB).toFixed(1)} GB`;

        // Network (also keeps top-bar live speed pill 100% synced)
        this._updatePanelNetLabels(d.net);
        this._netTitleLbl.text = d.net.title;
        this._netTotalLbl.text =
            `累计 ↓ ${formatBytes(d.net.rxBytes)} · ↑ ${formatBytes(d.net.txBytes)}`;
        this._rxRateLbl.text = `↓ ${formatRate(d.net.rxRate)}`;
        this._txRateLbl.text = `↑ ${formatRate(d.net.txRate)}`;
        this._lastRxHist = d.net.rxHistory;
        this._lastTxHist = d.net.txHistory;
        this._netSpark.queue_repaint();
        this._netIfaceRow.valLabel.text = `${d.net.iface} · ${d.net.driverLabel} · ${d.net.bbr.toUpperCase()}`;
        this._netPktRow.valLabel.text =
            `收 ${formatCount(d.net.rxPkts)} · 发 ${formatCount(d.net.txPkts)} · 错 ${d.net.errs}`;

        // Battery & Power
        const p = d.power;
        this._batIcon.icon_name = p.charging ? 'ac-adapter-symbolic' : 'battery-good-symbolic';
        const titlePrefix = p.charging ? '外部供电' : '电池供电';
        this._batTitleLbl.text = `${titlePrefix} · ${p.capacity}%`;
        if (p.charging && p.usbW > 0.5)
            this._batWattChip.text = `⚡ USB · ${p.usbW.toFixed(1)} W`;
        else
            this._batWattChip.text = `⚡ ${p.cellW >= 0 ? '充电' : '放电'} ${Math.abs(p.cellW).toFixed(1)} W`;

        this._lastBatFrac = p.capacity / 100.0;
        this._lastBatLevel = p.capacity <= 12 ? 'crit' : (p.capacity <= 22 ? 'warn' : 'ok');
        this._batBar.setFraction(this._lastBatFrac, this._lastBatLevel);
        this._batEtaLbl.text = p.etaText;
        this._batThermalLbl.text = `● ${p.thermalText}`;
        this._setStatusLabelStyle(this._batThermalLbl, p.thermalLevel);

        this._batCellRow.valLabel.text = `${p.voltageV.toFixed(2)} V · ${p.currentA >= 0 ? '+' : ''}${p.currentA.toFixed(2)} A`;
        if (p.usbOnline && p.usbW > 0.5) {
            this._batPowerRow.valLabel.text =
                `USB ${p.usbW.toFixed(1)} W · 电芯 ${p.cellW >= 0 ? '+' : ''}${p.cellW.toFixed(1)} W`;
        } else {
            this._batPowerRow.valLabel.text =
                `电芯 ${p.cellW.toFixed(1)} W · 均耗 ${Math.abs(p.powerAvgW).toFixed(1)} W`;
        }
        this._batHealthRow.valLabel.text =
            `健康 ${p.healthPct}% · 循环 ${p.cycleCount} 次 · ${p.batTempC}°C`;
        this._batTempRow.valLabel.text =
            `${p.thermalText.replace('温控', '')} · PMIC ${p.pmicTempC}°C · 机身 ${p.skinTempC}°C`;

        // Hardware & System
        this._hwGpuRow.valLabel.text =
            `Adreno 650 · ${d.hw.gpuMHz} MHz · ${d.hw.gpuTempC}°C · Freedreno`;
        this._hwDispRow.valLabel.text =
            `${this._currentResText} · ${this._currentRefreshHz} Hz · 亮度 ${d.hw.brightnessPct}%`;
        this._hwDiskRow.valLabel.text =
            `${d.hw.diskUsedGB.toFixed(1)} / ${d.hw.diskTotalGB.toFixed(1)} GB`;
        this._hwUptimeRow.valLabel.text = d.hw.uptimeStr;
        this._hwSysRow.valLabel.text = `Linux ${d.hw.kernelShort} · Wayland`;
    }

    _refreshAll() {
        this._queryDisplayState();
        this._queryPowerProfile();
        this._syncToggleStates();
        this._refreshTelemetry(true);
        // Re-apply progress bar widths after first layout allocation
        if (this._idleLayoutId) {
            GLib.source_remove(this._idleLayoutId);
            this._idleLayoutId = 0;
        }
        this._idleLayoutId = GLib.idle_add(GLib.PRIORITY_DEFAULT_IDLE, () => {
            this._idleLayoutId = 0;
            if (!this._destroyed && this.menu?.isOpen) {
                this._memBar.setFraction(this._lastMemFrac, this._lastMemLevel);
                this._batBar.setFraction(this._lastBatFrac, this._lastBatLevel);
            }
            return GLib.SOURCE_REMOVE;
        });
    }

    _startPolling() {
        this._stopPolling();
        this._pollId = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 1500, () => {
            if (this._destroyed || !this.menu || !this.menu.isOpen) {
                this._pollId = 0;
                return GLib.SOURCE_REMOVE;
            }
            this._refreshTelemetry(true);
            this._syncToggleStates();
            return GLib.SOURCE_CONTINUE;
        });
    }

    _stopPolling() {
        if (this._pollId) {
            GLib.source_remove(this._pollId);
            this._pollId = 0;
        }
    }

    destroy() {
        this._destroyed = true;
        this._cancellable?.cancel();
        this._stopPolling();
        this._stopPanelNetPolling();
        if (this._idleLayoutId) {
            GLib.source_remove(this._idleLayoutId);
            this._idleLayoutId = 0;
        }
        if (this._powerSaveSubId) {
            Gio.DBus.session.signal_unsubscribe(this._powerSaveSubId);
            this._powerSaveSubId = 0;
        }
        if (this._profileSubId) {
            Gio.DBus.system.signal_unsubscribe(this._profileSubId);
            this._profileSubId = 0;
        }
        if (this._dbusImpl) {
            try {
                this._dbusImpl.unexport();
            } catch (_e) {
                // ignore
            }
            this._dbusImpl = null;
        }
        if (this._inhibitCookie !== 0) {
            const cookie = this._inhibitCookie;
            this._inhibitCookie = 0;
            try {
                Gio.DBus.session.call(
                    SESSION_MGR_BUS,
                    SESSION_MGR_PATH,
                    SESSION_MGR_BUS,
                    'Uninhibit',
                    new GLib.Variant('(u)', [cookie]),
                    null,
                    Gio.DBusCallFlags.NONE,
                    500,
                    null,
                    () => {}
                );
            } catch (_e) {
                // ignore
            }
        }
        if (this._touchSig) {
            this._touchSettings.disconnect(this._touchSig);
            this._touchSig = 0;
        }
        if (this._touchpadSig) {
            this._touchpadSettings.disconnect(this._touchpadSig);
            this._touchpadSig = 0;
        }
        if (this._sessionSig) {
            Main.sessionMode.disconnect(this._sessionSig);
            this._sessionSig = 0;
        }
        super.destroy();
    }
});
