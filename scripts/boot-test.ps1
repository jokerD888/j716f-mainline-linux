<#
.SYNOPSIS
    Safe A/B isolated boot helper for TB-J716F via fastbootd (NEVER touches Android slot a / boot_a).
.DESCRIPTION
    Lenovo TB-J716F ZUI 15 ABL disables `boot`, `flash`, and `set_active` in bootloader fastboot
    (is-userspace: no), requiring userspace `fastbootd` (`fastboot reboot fastboot`, is-userspace: yes).
    This helper enters fastbootd automatically, flashes ONLY `boot_b`, sets active slot to `b`,
    and reboots. Use `-ReturnToAndroid` to switch back to untouched `slot a` anytime.
#>
param(
    [string]$BootImg = "",
    [switch]$RebootToBootloader,
    [switch]$ReturnToAndroid
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
$Adb = Join-Path $RepoRoot "tools\platform-tools\adb.exe"
$Fastboot = Join-Path $RepoRoot "tools\platform-tools\fastboot.exe"

function Wait-Fastboot([int]$Seconds = 30) {
    for ($i = 0; $i -lt $Seconds; $i++) {
        $devs = (& $Fastboot devices) -join ""
        if (-not [string]::IsNullOrWhiteSpace($devs)) { return $true }
        Start-Sleep -Seconds 1
    }
    return $false
}

function Invoke-Fastboot([string[]]$FbArgs) {
    $old = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $out = & $Fastboot @FbArgs 2>&1 | ForEach-Object { "$_" }
        return ,$out
    } finally {
        $ErrorActionPreference = $old
    }
}

function Ensure-Fastbootd {
    if (-not (Wait-Fastboot 30)) {
        throw "No fastboot device detected. Put tablet into fastboot (Power + VolDown or -RebootToBootloader)."
    }
    $us = (Invoke-Fastboot @("getvar", "is-userspace")) -join " "
    if ($us -notmatch "is-userspace:\s*yes") {
        Write-Host "In bootloader fastboot -> rebooting into userspace fastbootd..." -ForegroundColor Cyan
        Invoke-Fastboot @("reboot", "fastboot") | ForEach-Object { Write-Host $_ }
        Start-Sleep -Seconds 2
        if (-not (Wait-Fastboot 30)) { throw "fastbootd did not come online" }
        $us2 = (Invoke-Fastboot @("getvar", "is-userspace")) -join " "
        if ($us2 -notmatch "is-userspace:\s*yes") { throw "Failed to enter fastbootd ($us2)" }
    }
    Write-Host "Confirmed userspace fastbootd (is-userspace: yes)" -ForegroundColor Green
}

if ($RebootToBootloader) {
    Write-Host "Rebooting device directly into userspace fastbootd via ADB..." -ForegroundColor Cyan
    & $Adb reboot fastboot
    Start-Sleep -Seconds 3
}

Ensure-Fastbootd

if ($ReturnToAndroid) {
    Write-Host "Switching active slot back to untouched Android slot 'a' and rebooting..." -ForegroundColor Cyan
    Invoke-Fastboot @("set_active", "a") | ForEach-Object { Write-Host $_ }
    if ($LASTEXITCODE -ne 0) { throw "fastboot set_active a failed" }
    Invoke-Fastboot @("reboot") | ForEach-Object { Write-Host $_ }
    exit 0
}

if ([string]::IsNullOrWhiteSpace($BootImg)) {
    $BootImg = Join-Path $RepoRoot "out\boot-test.img"
}
if (-not (Test-Path $BootImg)) {
    throw "Boot image not found: $BootImg"
}

$imgLen = (Get-Item $BootImg).Length
if ($imgLen -ge 41943040) {
    throw "Boot image ($imgLen bytes) exceeds 40 MiB safety cap (ZUI 15 AVB ceiling 40.33 MiB): $BootImg"
}

Write-Host "Flashing ONLY isolated Linux test slot boot_b (boot_a untouched): $BootImg ($([math]::Round($imgLen/1MB,2)) MiB)" -ForegroundColor Yellow
Invoke-Fastboot @("flash", "boot_b", $BootImg) | ForEach-Object { Write-Host $_ }
if ($LASTEXITCODE -ne 0) { throw "fastboot flash boot_b failed" }

$curSlot = (Invoke-Fastboot @("getvar", "current-slot")) -join " "
$unbootB = (Invoke-Fastboot @("getvar", "slot-unbootable:b")) -join " "
if ($curSlot -match "current-slot:\s*b" -and $unbootB -match "slot-unbootable:b:\s*no") {
    Write-Host "Slot b is already active and bootable -> skipping set_active b to preserve slot-successful:b!" -ForegroundColor Green
} else {
    Write-Host "Activating slot b..." -ForegroundColor Cyan
    Invoke-Fastboot @("set_active", "b") | ForEach-Object { Write-Host $_ }
    if ($LASTEXITCODE -ne 0) { throw "fastboot set_active b failed" }
}

Write-Host "Rebooting into Mainline Linux..." -ForegroundColor Cyan
Invoke-Fastboot @("reboot") | ForEach-Object { Write-Host $_ }
Write-Host "Boot triggered on slot b. To return to Android anytime: enter fastboot -> .\scripts\boot-test.ps1 -ReturnToAndroid" -ForegroundColor Green
