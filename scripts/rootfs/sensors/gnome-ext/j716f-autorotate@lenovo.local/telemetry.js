import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

const decoder = new TextDecoder('utf-8');

function readTextSync(path) {
    try {
        const [ok, bytes] = GLib.file_get_contents(path);
        if (!ok || !bytes)
            return null;
        return decoder.decode(bytes).trim();
    } catch (_e) {
        return null;
    }
}

function readIntSync(path, fallback = 0) {
    const txt = readTextSync(path);
    if (txt === null)
        return fallback;
    const n = parseInt(txt, 10);
    return Number.isNaN(n) ? fallback : n;
}

function readTextAsync(path, cancellable) {
    return new Promise(resolve => {
        try {
            const file = Gio.File.new_for_path(path);
            file.load_contents_async(cancellable, (f, res) => {
                try {
                    const [ok, bytes] = f.load_contents_finish(res);
                    resolve(ok && bytes ? decoder.decode(bytes).trim() : null);
                } catch (_e) {
                    resolve(null);
                }
            });
        } catch (_e) {
            resolve(null);
        }
    });
}

function parseIntOr(txt, fallback = 0) {
    if (txt === null || txt === undefined)
        return fallback;
    const n = parseInt(txt, 10);
    return Number.isNaN(n) ? fallback : n;
}

export function formatBytes(bytes) {
    if (!Number.isFinite(bytes) || bytes < 0)
        return '0 B';
    if (bytes < 1024)
        return `${Math.round(bytes)} B`;
    if (bytes < 1024 * 1024)
        return `${(bytes / 1024).toFixed(0)} KB`;
    if (bytes < 1024 * 1024 * 1024)
        return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
    return `${(bytes / (1024 * 1024 * 1024)).toFixed(2)} GB`;
}

export function formatRate(bytesPerSec) {
    if (!Number.isFinite(bytesPerSec) || bytesPerSec <= 0)
        return '0 KB/s';
    if (bytesPerSec < 1024 * 1024)
        return `${(bytesPerSec / 1024).toFixed(bytesPerSec < 10240 ? 1 : 0)} KB/s`;
    return `${(bytesPerSec / (1024 * 1024)).toFixed(2)} MB/s`;
}

export function formatPanelRate(bytesPerSec) {
    if (!Number.isFinite(bytesPerSec) || bytesPerSec < 512)
        return '0 KB/s';
    if (bytesPerSec < 1024 * 1024)
        return `${Math.round(bytesPerSec / 1024)} KB/s`;
    const mb = bytesPerSec / (1024 * 1024);
    return `${mb < 10 ? mb.toFixed(1) : Math.round(mb)} MB/s`;
}

export function formatCount(n) {
    if (!Number.isFinite(n))
        return '0';
    return Math.round(n).toString().replace(/\B(?=(\d{3})+(?!\d))/g, ',');
}

export function formatUptime(sec) {
    const s = Math.max(0, Math.floor(sec));
    const days = Math.floor(s / 86400);
    const hours = Math.floor((s % 86400) / 3600);
    const mins = Math.floor((s % 3600) / 60);
    if (days > 0)
        return hours > 0 ? `${days} 天 ${hours} 小时` : `${days} 天`;
    if (hours > 0)
        return mins > 0 ? `${hours} 小时 ${mins} 分钟` : `${hours} 小时`;
    return `${Math.max(1, mins)} 分钟`;
}

/**
 * High-performance asynchronous telemetry collector for 90Hz GNOME Shell:
 *  - Fast RAM-backed procfs/cpufreq reads stay <0.5ms on main thread.
 *  - Slow blocking hardware buses (bq27541 I2C ~21.7ms, PMIC SPMI ADC ~3.5ms,
 *    and filesystem statvfs) run strictly asynchronously off the main thread
 *    via Gio.File.load_contents_async, with static hardware fields cached and
 *    slow health/disk stats refreshed every 30s.
 */
export class TelemetryCollector {
    constructor() {
        this._prevCpu = null;
        this._prevNet = null;
        this._prevNetTimeUsec = 0;
        this._thermalPaths = null;
        this._usbPsyDir = null;
        this._kernelRelease = null;
        this._osPrettyName = null;
        this._bbrAlgo = null;
        this._blMax = 0;
        this._cpuMaxGHz = null;
        this._ifaceDriverCache = {};

        this._cpuHistory = new Array(32).fill(0);
        this._rxHistory = new Array(32).fill(0);
        this._txHistory = new Array(32).fill(0);

        this._slowInFlight = false;
        this._lastHealthUsec = 0;
        this._lastDiskUsec = 0;

        // Cached slow/async telemetry snapshots (never block compositor main thread)
        this._thermalVals = {};
        this._powerCache = {
            capacity: 0,
            status: 'Unknown',
            charging: false,
            voltageV: 0,
            currentA: 0,
            cellW: 0,
            powerAvgW: 0,
            cycleCount: 0,
            healthPct: 100,
            batTempC: 25,
            usbOnline: false,
            usbV: 0,
            usbA: 0,
            usbW: 0,
            pmicTempC: 25,
            skinTempC: 25,
            thermalText: '温控正常',
            thermalLevel: 'ok',
            etaText: '读取中…',
        };
        this._diskCache = {usedGiB: 0, totalGiB: 0};
        this._flashOnCache = false;
    }

    _discoverThermalZones() {
        if (this._thermalPaths !== null)
            return this._thermalPaths;
        this._thermalPaths = {};
        let enumerator = null;
        try {
            const dir = Gio.File.new_for_path('/sys/class/thermal');
            enumerator = dir.enumerate_children(
                'standard::name',
                Gio.FileQueryInfoFlags.NONE,
                null
            );
            let info;
            while ((info = enumerator.next_file(null)) !== null) {
                const name = info.get_name();
                if (!name.startsWith('thermal_zone'))
                    continue;
                const base = `/sys/class/thermal/${name}`;
                const type = readTextSync(`${base}/type`);
                if (type)
                    this._thermalPaths[type] = `${base}/temp`;
            }
        } catch (_e) {
            // ignore
        } finally {
            try {
                enumerator?.close(null);
            } catch (_e2) {
                // ignore
            }
        }
        return this._thermalPaths;
    }

    _discoverUsbPsy() {
        if (this._usbPsyDir !== null)
            return this._usbPsyDir;
        this._usbPsyDir = '';
        let enumerator = null;
        try {
            const dir = Gio.File.new_for_path('/sys/class/power_supply');
            enumerator = dir.enumerate_children(
                'standard::name',
                Gio.FileQueryInfoFlags.NONE,
                null
            );
            let fallback = '';
            let info;
            while ((info = enumerator.next_file(null)) !== null) {
                const name = info.get_name();
                if (name === 'pm8150b-usb') {
                    this._usbPsyDir = `/sys/class/power_supply/${name}`;
                    break;
                }
                if (!fallback && (name.startsWith('tcpm-source-psy') || name.includes('usb'))) {
                    fallback = `/sys/class/power_supply/${name}`;
                }
            }
            if (!this._usbPsyDir && fallback)
                this._usbPsyDir = fallback;
        } catch (_e) {
            // ignore
        } finally {
            try {
                enumerator?.close(null);
            } catch (_e2) {
                // ignore
            }
        }
        return this._usbPsyDir;
    }

    _getStaticCpuMax() {
        if (this._cpuMaxGHz)
            return this._cpuMaxGHz;
        this._cpuMaxGHz = {
            policy7: readIntSync('/sys/devices/system/cpu/cpufreq/policy7/cpuinfo_max_freq', 3187200) / 1e6,
            policy4: readIntSync('/sys/devices/system/cpu/cpufreq/policy4/cpuinfo_max_freq', 2419200) / 1e6,
            policy0: readIntSync('/sys/devices/system/cpu/cpufreq/policy0/cpuinfo_max_freq', 1804800) / 1e6,
        };
        return this._cpuMaxGHz;
    }

    _getOsPrettyName() {
        if (this._osPrettyName)
            return this._osPrettyName;
        const txt = readTextSync('/etc/os-release') || '';
        const m = txt.match(/^PRETTY_NAME="?([^"\n]+)"?/m);
        this._osPrettyName = m ? m[1].replace(/\s+LTS$/, '') : 'Ubuntu Linux';
        return this._osPrettyName;
    }

    _getIfaceLabel(iface) {
        if (this._ifaceDriverCache[iface])
            return this._ifaceDriverCache[iface];
        let label = iface === 'usb0' ? 'USB NCM' : 'NET';
        if (iface.startsWith('wl')) {
            label = 'QCA6390';
        } else {
            try {
                const drv = GLib.file_read_link(`/sys/class/net/${iface}/device/driver`);
                if (drv)
                    label = GLib.path_get_basename(drv);
            } catch (_e) {
                // ignore
            }
        }
        this._ifaceDriverCache[iface] = label;
        return label;
    }

    _cachedMaxThermalC(names) {
        let maxTemp = null;
        for (const n of names) {
            const v = this._thermalVals[n];
            if (v !== undefined && v !== null) {
                if (maxTemp === null || v > maxTemp)
                    maxTemp = v;
            }
        }
        return maxTemp;
    }

    _sampleCpuFast() {
        let totalPct = 0;
        let userPct = 0;
        let sysPct = 0;
        const statTxt = readTextSync('/proc/stat');
        if (statTxt) {
            const firstLine = statTxt.split('\n')[0] || '';
            const parts = firstLine.trim().split(/\s+/);
            if (parts[0] === 'cpu' && parts.length >= 8) {
                const vals = parts.slice(1, 9).map(v => parseInt(v, 10) || 0);
                const user = vals[0] + vals[1];
                const sys = vals[2] + vals[5] + vals[6];
                const idle = vals[3] + vals[4];
                const total = vals.reduce((a, b) => a + b, 0);
                if (this._prevCpu) {
                    const dt = total - this._prevCpu.total;
                    if (dt > 0) {
                        const dIdle = idle - this._prevCpu.idle;
                        const dUser = user - this._prevCpu.user;
                        const dSys = sys - this._prevCpu.sys;
                        totalPct = Math.max(0, Math.min(100, ((dt - dIdle) * 100) / dt));
                        userPct = Math.max(0, Math.min(100, (dUser * 100) / dt));
                        sysPct = Math.max(0, Math.min(100, (dSys * 100) / dt));
                    }
                }
                this._prevCpu = {user, sys, idle, total};
            }
        }

        this._cpuHistory.push(totalPct);
        if (this._cpuHistory.length > 32)
            this._cpuHistory.shift();

        const loadTxt = readTextSync('/proc/loadavg') || '0.00 0.00 0.00';
        const loadParts = loadTxt.split(/\s+/);
        const loadStr = `${loadParts[0] || '0.00'} / ${loadParts[1] || '0.00'} / ${loadParts[2] || '0.00'}`;

        const maxes = this._getStaticCpuMax();
        const readCluster = policy => ({
            cur: readIntSync(`/sys/devices/system/cpu/cpufreq/${policy}/scaling_cur_freq`, 0) / 1e6,
            max: maxes[policy],
        });

        const prime = readCluster('policy7');
        const perf = readCluster('policy4');
        const eff = readCluster('policy0');
        const tempC = this._cachedMaxThermalC([
            'cluster0-thermal',
            'cluster1-thermal',
            'cpu7-top-thermal',
            'cpu4-top-thermal',
            'cpu0-thermal',
        ]);

        return {
            pct: Math.round(totalPct),
            userPct: Math.round(userPct),
            sysPct: Math.round(sysPct),
            loadStr,
            prime,
            perf,
            eff,
            tempC: tempC !== null ? Math.round(tempC) : 0,
            history: this._cpuHistory.slice(),
        };
    }

    _sampleMemFast() {
        const txt = readTextSync('/proc/meminfo') || '';
        const map = {};
        for (const line of txt.split('\n')) {
            const m = line.match(/^([^:]+):\s+(\d+)/);
            if (m)
                map[m[1]] = parseInt(m[2], 10) * 1024;
        }
        const total = map.MemTotal || 1;
        const avail = map.MemAvailable || 0;
        const used = Math.max(0, total - avail);
        const pct = Math.max(0, Math.min(100, Math.round((used * 100) / total)));

        const appBytes = map.AnonPages || 0;
        const cacheBytes = (map.Buffers || 0) + (map.Cached || 0) + (map.SReclaimable || 0);
        const swapTotal = map.SwapTotal || 0;
        const swapUsed = Math.max(0, swapTotal - (map.SwapFree || 0));

        let zramCompr = 0;
        const zramTxt = readTextSync('/sys/block/zram0/mm_stat');
        if (zramTxt) {
            const cols = zramTxt.trim().split(/\s+/);
            if (cols.length >= 2)
                zramCompr = parseInt(cols[1], 10) || 0;
        }

        let stateText = '正常';
        let stateLevel = 'ok';
        if (pct >= 85) {
            stateText = '紧张';
            stateLevel = 'crit';
        } else if (pct >= 70) {
            stateText = '偏高';
            stateLevel = 'warn';
        }

        return {
            pct,
            used,
            total,
            avail,
            appBytes,
            cacheBytes,
            zramCompr,
            swapUsed,
            swapTotal,
            stateText,
            stateLevel,
        };
    }

    _sampleNetFast() {
        const txt = readTextSync('/proc/net/dev') || '';
        const ifaces = {};
        for (const line of txt.split('\n').slice(2)) {
            const idx = line.indexOf(':');
            if (idx === -1)
                continue;
            const name = line.slice(0, idx).trim();
            const cols = line.slice(idx + 1).trim().split(/\s+/).map(v => parseInt(v, 10) || 0);
            if (cols.length >= 16) {
                ifaces[name] = {
                    rxBytes: cols[0],
                    rxPkts: cols[1],
                    rxErrs: cols[2],
                    txBytes: cols[8],
                    txPkts: cols[9],
                    txErrs: cols[10],
                };
            }
        }

        const isLinkActive = (name, st) => {
            if (st === 'up')
                return true;
            // usb0 / tun0 report operstate 'unknown' when UP and passing traffic
            if (st === 'unknown' && (name === 'usb0' || name.startsWith('tun') || name.startsWith('wg'))) {
                const flags = readIntSync(`/sys/class/net/${name}/flags`, 0);
                return (flags & 1) !== 0;
            }
            return false;
        };

        let iface = 'wlp1s0';
        let ifaceState = readTextSync('/sys/class/net/wlp1s0/operstate') || 'down';
        let linkUp = isLinkActive(iface, ifaceState);

        if (!linkUp) {
            for (const candidate of Object.keys(ifaces)) {
                if (candidate === 'lo' || candidate === 'wlp1s0')
                    continue;
                const st = readTextSync(`/sys/class/net/${candidate}/operstate`) || 'down';
                if (isLinkActive(candidate, st)) {
                    iface = candidate;
                    linkUp = true;
                    break;
                }
            }
        }

        const cur = ifaces[iface] || {
            rxBytes: 0, rxPkts: 0, rxErrs: 0,
            txBytes: 0, txPkts: 0, txErrs: 0,
        };
        const nowUsec = GLib.get_monotonic_time();
        let rxRate = 0;
        let txRate = 0;

        if (this._prevNet && this._prevNet.iface === iface && nowUsec > this._prevNetTimeUsec) {
            const dtSec = (nowUsec - this._prevNetTimeUsec) / 1e6;
            if (dtSec > 0.1) {
                rxRate = Math.max(0, (cur.rxBytes - this._prevNet.rxBytes) / dtSec);
                txRate = Math.max(0, (cur.txBytes - this._prevNet.txBytes) / dtSec);
            }
        }

        this._prevNet = {iface, ...cur};
        this._prevNetTimeUsec = nowUsec;

        this._rxHistory.push(rxRate);
        this._txHistory.push(txRate);
        if (this._rxHistory.length > 32)
            this._rxHistory.shift();
        if (this._txHistory.length > 32)
            this._txHistory.shift();

        if (!this._bbrAlgo)
            this._bbrAlgo = readTextSync('/proc/sys/net/ipv4/tcp_congestion_control') || 'cubic';

        const isWifi = iface.startsWith('wl');

        return {
            iface,
            driverLabel: this._getIfaceLabel(iface),
            title: isWifi ? 'Wi-Fi 6' : (iface === 'usb0' ? 'USB 网卡' : '网络'),
            linkUp,
            bbr: this._bbrAlgo,
            rxRate,
            txRate,
            rxBytes: cur.rxBytes,
            txBytes: cur.txBytes,
            rxPkts: cur.rxPkts,
            txPkts: cur.txPkts,
            errs: cur.rxErrs + cur.txErrs,
            rxHistory: this._rxHistory.slice(),
            txHistory: this._txHistory.slice(),
        };
    }

    _sampleHardwareFast() {
        const gpuMHz = Math.round(
            readIntSync('/sys/class/devfreq/3d00000.gpu/cur_freq', 0) / 1e6
        );
        const gpuTempC = Math.round(
            this._cachedMaxThermalC(['gpu-top-thermal', 'gpu-bottom-thermal']) ?? 0
        );

        if (!this._blMax)
            this._blMax = readIntSync('/sys/class/backlight/ae94000.dsi.0/max_brightness', 2047);
        const blCur = readIntSync('/sys/class/backlight/ae94000.dsi.0/brightness', 0);
        const brightnessPct = this._blMax > 0 ? Math.round((blCur * 100) / this._blMax) : 0;

        const upTxt = readTextSync('/proc/uptime') || '0';
        const uptimeSec = parseFloat(upTxt.split(/\s+/)[0]) || 0;

        if (!this._kernelRelease) {
            const ver = readTextSync('/proc/sys/kernel/osrelease') || '6.18.71';
            this._kernelRelease = ver.split('-')[0];
        }

        return {
            gpuMHz,
            gpuTempC,
            brightnessPct,
            diskUsedGB: this._diskCache.usedGiB,
            diskTotalGB: this._diskCache.totalGiB,
            uptimeStr: formatUptime(uptimeSec),
            kernelShort: this._kernelRelease,
            osPretty: this._getOsPrettyName(),
            flashlightOn: this._flashOnCache,
        };
    }

    /**
     * Asynchronously refreshes all slow/blocking sysfs I2C (bq27541), SPMI PMIC thermal,
     * LED brightness, and root filesystem stats off the GNOME Shell main thread.
     */
    async refreshSlowAsync(cancellable = null) {
        if (this._slowInFlight)
            return false;
        this._slowInFlight = true;
        try {
            const nowUsec = GLib.get_monotonic_time();
            const needHealth = (nowUsec - this._lastHealthUsec) > 30e6 || this._lastHealthUsec === 0;
            const needDisk = (nowUsec - this._lastDiskUsec) > 30e6 || this._lastDiskUsec === 0;

            const bat = '/sys/class/power_supply/bq27541-0';
            const usbDir = this._discoverUsbPsy();
            const tMap = this._discoverThermalZones();

            // Deduplicated thermal list (every PMIC/SoC zone read at most once per tick)
            const thermalNames = [
                'cluster0-thermal', 'cluster1-thermal',
                'cpu7-top-thermal', 'cpu4-top-thermal', 'cpu0-thermal',
                'gpu-top-thermal', 'gpu-bottom-thermal',
                'pm8150l-thermal', 'pm8150-thermal', 'pm8150b-thermal',
                'aoss0-thermal', 'aoss1-thermal',
            ].filter(n => Boolean(tMap[n]));

            const paths = [
                `${bat}/capacity`,
                `${bat}/status`,
                `${bat}/voltage_now`,
                `${bat}/current_now`,
                `${bat}/power_avg`,
                `${bat}/temp`,
                `${bat}/time_to_empty_now`,
                '/sys/class/leds/white:flash-0/brightness',
            ];
            const healthIdx = paths.length;
            if (needHealth) {
                paths.push(`${bat}/cycle_count`, `${bat}/charge_full`, `${bat}/charge_full_design`);
            }
            const usbIdx = paths.length;
            if (usbDir) {
                paths.push(`${usbDir}/online`, `${usbDir}/voltage_now`, `${usbDir}/current_now`);
            }
            const thermIdx = paths.length;
            for (const n of thermalNames)
                paths.push(tMap[n]);

            const diskPromise = needDisk
                ? new Promise(resolve => {
                    try {
                        Gio.File.new_for_path('/').query_filesystem_info_async(
                            'filesystem::size,filesystem::free',
                            GLib.PRIORITY_DEFAULT_IDLE,
                            cancellable,
                            (f, res) => {
                                try {
                                    const info = f.query_filesystem_info_finish(res);
                                    const sz = info.get_attribute_uint64('filesystem::size');
                                    const free = info.get_attribute_uint64('filesystem::free');
                                    const GiB = 1024 * 1024 * 1024;
                                    resolve({
                                        totalGiB: sz / GiB,
                                        usedGiB: Math.max(0, (sz - free) / GiB),
                                    });
                                } catch (_e) {
                                    resolve(null);
                                }
                            }
                        );
                    } catch (_e) {
                        resolve(null);
                    }
                })
                : Promise.resolve(null);

            const [results, diskRes] = await Promise.all([
                Promise.all(paths.map(p => readTextAsync(p, cancellable))),
                diskPromise,
            ]);

            if (cancellable?.is_cancelled())
                return false;

            // Update thermal cache
            for (let i = 0; i < thermalNames.length; i++) {
                const raw = parseIntOr(results[thermIdx + i], -999999);
                if (raw > -100000 && raw < 200000)
                    this._thermalVals[thermalNames[i]] = raw / 1000.0;
            }

            if (diskRes) {
                this._diskCache = diskRes;
                this._lastDiskUsec = nowUsec;
            }

            this._flashOnCache = parseIntOr(results[7], 0) > 0;

            const capacity = parseIntOr(results[0], this._powerCache.capacity);
            const status = results[1] || this._powerCache.status;
            const voltageV = parseIntOr(results[2], 0) / 1e6;
            const currentA = parseIntOr(results[3], 0) / 1e6;
            const powerAvgW = parseIntOr(results[4], 0) / 1e6;
            const batTempC = Math.round(parseIntOr(results[5], 250) / 10);
            const timeToEmptySec = parseIntOr(results[6], 0);
            const cellW = voltageV * currentA;

            let cycleCount = this._powerCache.cycleCount;
            let healthPct = this._powerCache.healthPct;
            if (needHealth) {
                cycleCount = parseIntOr(results[healthIdx], cycleCount);
                const chargeFull = parseIntOr(results[healthIdx + 1], 0);
                const chargeDesign = parseIntOr(results[healthIdx + 2], 8400000);
                if (chargeDesign > 0 && chargeFull > 0)
                    healthPct = Math.min(100, Math.round((chargeFull * 100) / chargeDesign));
                this._lastHealthUsec = nowUsec;
            }

            const usbOnline = usbDir ? parseIntOr(results[usbIdx], 0) === 1 : false;
            const usbV = usbDir ? parseIntOr(results[usbIdx + 1], 0) / 1e6 : 0;
            const usbA = usbDir ? parseIntOr(results[usbIdx + 2], 0) / 1e6 : 0;
            const usbW = usbV * usbA;

            const pmicTempC = Math.round(
                this._cachedMaxThermalC(['pm8150l-thermal', 'pm8150-thermal', 'pm8150b-thermal']) ?? batTempC
            );
            const skinTempC = Math.round(
                this._cachedMaxThermalC(['aoss0-thermal', 'aoss1-thermal', 'pm8150b-thermal']) ?? batTempC
            );

            let thermalText = '温控正常';
            let thermalLevel = 'ok';
            if (pmicTempC >= 55 || batTempC >= 45) {
                thermalText = '温度偏高';
                thermalLevel = 'crit';
            } else if (pmicTempC >= 45 || batTempC >= 40) {
                thermalText = '温热';
                thermalLevel = 'warn';
            }

            const charging = status === 'Charging' || status === 'Full' || usbOnline;
            let etaText = '电池供电中';
            if (status === 'Full') {
                etaText = '外部电源供电 · 已充满';
            } else if (charging) {
                etaText = usbW > 0.5 ? `外部电源快充中 (${usbV.toFixed(1)} V)` : '外部电源供电';
            } else if (timeToEmptySec > 60 && timeToEmptySec < 86400 * 5) {
                const hrs = (timeToEmptySec / 3600).toFixed(1);
                etaText = `电池供电 · 预计剩余 ${hrs} 小时`;
            }

            this._powerCache = {
                capacity,
                status,
                charging,
                voltageV,
                currentA,
                cellW,
                powerAvgW,
                cycleCount,
                healthPct,
                batTempC,
                usbOnline,
                usbV,
                usbA,
                usbW,
                pmicTempC,
                skinTempC,
                thermalText,
                thermalLevel,
                etaText,
            };
            return true;
        } finally {
            this._slowInFlight = false;
        }
    }

    setFlashlightHint(on) {
        this._flashOnCache = Boolean(on);
    }

    sampleNetOnly() {
        return this._sampleNetFast();
    }

    collect() {
        return {
            cpu: this._sampleCpuFast(),
            mem: this._sampleMemFast(),
            net: this._sampleNetFast(),
            power: this._powerCache,
            hw: this._sampleHardwareFast(),
        };
    }
}
