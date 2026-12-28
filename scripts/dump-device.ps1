<#
.SYNOPSIS
    Read-only hardware & crash-log dumper for Lenovo TB-J716F (ADB + Magisk root).
.DESCRIPTION
    Safely dumps system properties, cmdline, partitions, live FDT, dmesg, I2C devices,
    and /sys/fs/pstore crash logs without writing anything to the tablet.
#>
param(
    [string]$OutDir = "",
    [switch]$LogsOnly
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
$Adb = Join-Path $RepoRoot "tools\platform-tools\adb.exe"

if (-not (Test-Path $Adb)) {
    throw "adb.exe not found at $Adb"
}

if ([string]::IsNullOrWhiteSpace($OutDir)) {
    if ($LogsOnly) {
        $ts = Get-Date -Format "yyyyMMdd-HHmmss"
        $OutDir = Join-Path $RepoRoot "logs\android-$ts"
    } else {
        $OutDir = Join-Path $RepoRoot "device-dump"
    }
}
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

Write-Host "Checking ADB connection..." -ForegroundColor Cyan
& $Adb devices -l

Write-Host "Dumping pstore (if any) and dmesg -> $OutDir" -ForegroundColor Cyan
& $Adb shell 'su -c "ls -la /sys/fs/pstore 2>&1; head -n 5000 /sys/fs/pstore/* 2>&1"' | Out-File -Encoding utf8 (Join-Path $OutDir "pstore.txt")
& $Adb shell 'su -c "dmesg"' | Out-File -Encoding utf8 (Join-Path $OutDir "dmesg.txt")

if (-not $LogsOnly) {
    & $Adb shell 'uname -a' | Out-File -Encoding utf8 (Join-Path $OutDir "uname.txt")
    & $Adb shell 'getprop' | Out-File -Encoding utf8 (Join-Path $OutDir "getprop.txt")
    & $Adb shell 'su -c "cat /proc/cmdline"' | Out-File -Encoding utf8 (Join-Path $OutDir "cmdline.txt")
    & $Adb shell 'cat /proc/cpuinfo' | Out-File -Encoding utf8 (Join-Path $OutDir "cpuinfo.txt")
    & $Adb shell 'cat /proc/meminfo' | Out-File -Encoding utf8 (Join-Path $OutDir "meminfo.txt")
    & $Adb shell 'cat /proc/partitions' | Out-File -Encoding utf8 (Join-Path $OutDir "partitions.txt")
    & $Adb shell 'cat /proc/mounts' | Out-File -Encoding utf8 (Join-Path $OutDir "mounts.txt")
    & $Adb shell 'su -c "ls -la /dev/block/bootdevice/by-name"' | Out-File -Encoding utf8 (Join-Path $OutDir "by-name.txt")
    & $Adb shell 'su -c "blkid"' | Out-File -Encoding utf8 (Join-Path $OutDir "blkid.txt")
    & $Adb shell 'su -c "cat /proc/bus/input/devices"' | Out-File -Encoding utf8 (Join-Path $OutDir "input_devices.txt")
    & $Adb shell 'su -c "grep -H . /sys/bus/i2c/devices/*/name 2>/dev/null"' | Out-File -Encoding utf8 (Join-Path $OutDir "i2c_devices.txt")

    $fdtPath = Join-Path $OutDir "live_fdt.dtb"
    Start-Process -FilePath $Adb -ArgumentList 'exec-out', 'su -c "cat /sys/firmware/fdt"' -RedirectStandardOutput $fdtPath -NoNewWindow -Wait | Out-Null
    Write-Host "Saved live FDT: $fdtPath ($((Get-Item $fdtPath).Length) bytes)" -ForegroundColor Green
}

Write-Host "Dump complete: $OutDir" -ForegroundColor Green
