<#
.SYNOPSIS
    Safe A/B isolated boot helper for TB-J716F via fastbootd (NEVER touches Android slot a / boot_a).
.DESCRIPTION
    Lenovo TB-J716F ZUI 15 ABL disables `boot`, `flash`, and `set_active` in bootloader fastboot
    (is-userspace: no), requiring userspace `fastbootd` (`fastboot reboot fastboot`, is-userspace: yes).
    This helper enforces single-device / -Serial safety, validates ANDROID! boot image magic & size,
    enters fastbootd automatically, flashes ONLY `boot_b`, preserves `slot-successful:b: yes`, and reboots.
#>
param(
    [string]$BootImg = "",
    [string]$Serial = "",
    [switch]$RebootToBootloader,
    [switch]$ReturnToAndroid
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
$Adb = Join-Path $RepoRoot "tools\platform-tools\adb.exe"
$Fastboot = Join-Path $RepoRoot "tools\platform-tools\fastboot.exe"

if (-not (Test-Path $Fastboot)) { throw "fastboot.exe not found at $Fastboot" }
if ($RebootToBootloader -and -not (Test-Path $Adb)) { throw "adb.exe not found at $Adb" }

function Get-FastbootDevices {
    $old = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $lines = & $Fastboot devices 2>$null
        $list = @()
        foreach ($l in $lines) {
            $t = "$l".Trim()
            if ($t -match "^(\S+)\s+fastboot") { $list += $Matches[1] }
        }
        return ,$list
    } finally {
        $ErrorActionPreference = $old
    }
}

function Wait-Fastboot([int]$Seconds = 30) {
    for ($i = 0; $i -lt $Seconds; $i++) {
        $devs = Get-FastbootDevices
        if ($devs.Count -gt 0) {
            if ([string]::IsNullOrWhiteSpace($Serial)) {
                if ($devs.Count -gt 1) {
                    throw "SAFETY ABORT: Multiple fastboot devices detected ($($devs -join ', ')). Pass -Serial <id>."
                }
                return $true
            }
            if ($devs -contains $Serial) { return $true }
        }
        Start-Sleep -Seconds 1
    }
    return $false
}

function Invoke-Fastboot([string[]]$FbArgs) {
    [string[]]$allArgs = if (-not [string]::IsNullOrWhiteSpace($Serial)) { @("-s", $Serial) + @($FbArgs) } else { @($FbArgs) }
    $old = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $out = & $Fastboot @allArgs 2>&1 | ForEach-Object { "$_" }
        return ,$out
    } finally {
        $ErrorActionPreference = $old
    }
}

function Ensure-Fastbootd {
    if (-not (Wait-Fastboot 30)) {
        throw "No matching fastboot device detected. Put tablet into fastboot (Power + VolDown or -RebootToBootloader)."
    }
    $us = (Invoke-Fastboot @("getvar", "is-userspace")) -join " "
    if ($us -notmatch "is-userspace:\s*yes") {
        Write-Host "In bootloader fastboot -> rebooting into userspace fastbootd..." -ForegroundColor Cyan
        Invoke-Fastboot @("reboot", "fastboot") | ForEach-Object { Write-Host $_ }
        if ($LASTEXITCODE -ne 0) { throw "fastboot reboot fastboot failed (exit $LASTEXITCODE)" }
        Start-Sleep -Seconds 2
        if (-not (Wait-Fastboot 30)) { throw "fastbootd did not come online" }
        $us2 = (Invoke-Fastboot @("getvar", "is-userspace")) -join " "
        if ($us2 -notmatch "is-userspace:\s*yes") { throw "Failed to enter fastbootd ($us2)" }
    }
    Write-Host "Confirmed userspace fastbootd (is-userspace: yes)" -ForegroundColor Green
}

if ($RebootToBootloader) {
    $adbLines = & $Adb devices 2>$null | Where-Object { "$_" -match "\sdevice$" }
    if ([string]::IsNullOrWhiteSpace($Serial) -and $adbLines.Count -gt 1) {
        throw "SAFETY ABORT: Multiple ADB devices connected. Pass -Serial <id>."
    }
    Write-Host "Rebooting device directly into userspace fastbootd via ADB..." -ForegroundColor Cyan
    $adbArgs = if (-not [string]::IsNullOrWhiteSpace($Serial)) { @("-s", $Serial, "reboot", "fastboot") } else { @("reboot", "fastboot") }
    & $Adb @adbArgs
    if ($LASTEXITCODE -ne 0) { throw "adb reboot fastboot failed (exit $LASTEXITCODE)" }
    Start-Sleep -Seconds 3
}

Ensure-Fastbootd

if ($ReturnToAndroid) {
    Write-Host "Switching active slot back to untouched Android slot 'a' and rebooting..." -ForegroundColor Cyan
    Invoke-Fastboot @("set_active", "a") | ForEach-Object { Write-Host $_ }
    if ($LASTEXITCODE -ne 0) { throw "fastboot set_active a failed" }
    Invoke-Fastboot @("reboot") | ForEach-Object { Write-Host $_ }
    if ($LASTEXITCODE -ne 0) { throw "fastboot reboot failed" }
    exit 0
}

if ([string]::IsNullOrWhiteSpace($BootImg)) {
    $BootImg = Join-Path $RepoRoot "out\boot-test.img"
}
if (-not (Test-Path $BootImg)) {
    throw "Boot image not found: $BootImg"
}

$imgLen = (Get-Item $BootImg).Length
if ($imgLen -le 4096) {
    throw "Boot image ($imgLen bytes) is empty or too small: $BootImg"
}
if ($imgLen -ge 41943040) {
    throw "Boot image ($imgLen bytes) exceeds 40 MiB safety cap (ZUI 15 AVB ceiling 40.33 MiB): $BootImg"
}

# Verify ANDROID! boot image magic before flashing
$hdr = New-Object byte[] 8
$fs = [IO.File]::OpenRead((Resolve-Path $BootImg).Path)
try { [void]$fs.Read($hdr, 0, 8) } finally { $fs.Dispose() }
$magic = [Text.Encoding]::ASCII.GetString($hdr)
if ($magic -ne "ANDROID!") {
    throw "SAFETY ABORT: $BootImg is not a valid Android boot image (magic='$magic', expected 'ANDROID!')."
}

Write-Host "Flashing ONLY isolated Linux test slot boot_b (boot_a untouched): $BootImg ($([math]::Round($imgLen/1MB,2)) MiB)" -ForegroundColor Yellow
Invoke-Fastboot @("flash", "boot_b", $BootImg) | ForEach-Object { Write-Host $_ }
if ($LASTEXITCODE -ne 0) { throw "fastboot flash boot_b failed" }

$curSlot = (Invoke-Fastboot @("getvar", "current-slot")) -join " "
$unbootB = (Invoke-Fastboot @("getvar", "slot-unbootable:b")) -join " "
$succB   = (Invoke-Fastboot @("getvar", "slot-successful:b")) -join " "
if ($curSlot -match "current-slot:\s*b" -and $unbootB -match "slot-unbootable:b:\s*no" -and $succB -match "slot-successful:b:\s*yes") {
    Write-Host "Slot b is already active, bootable, and marked successful -> skipping set_active b!" -ForegroundColor Green
} else {
    Write-Host "Activating slot b (resets retry counter cleanly)..." -ForegroundColor Cyan
    Invoke-Fastboot @("set_active", "b") | ForEach-Object { Write-Host $_ }
    if ($LASTEXITCODE -ne 0) { throw "fastboot set_active b failed" }
}

Write-Host "Rebooting into Mainline Linux..." -ForegroundColor Cyan
Invoke-Fastboot @("reboot") | ForEach-Object { Write-Host $_ }
if ($LASTEXITCODE -ne 0) { throw "fastboot reboot failed" }
Write-Host "Boot triggered on slot b. To return to Android anytime: enter fastboot -> .\scripts\boot-test.ps1 -ReturnToAndroid" -ForegroundColor Green
