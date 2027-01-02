<#
.SYNOPSIS
    Lossless A/B dual-boot switcher for Lenovo TB-J716F (Android slot a <-> Ubuntu slot b).
.DESCRIPTION
    Safely switches active boot slot using Qualcomm's signed userspace `fastbootd` (bootctrl HAL)
    without ever modifying boot_a, vbmeta*, dtbo*, or UFS userdata.
    Supports multi-device -Serial safety, optional -SshKey, and both root@ and ubuntu@ SSH hosts.
#>
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet("android", "ubuntu", "status")]
    [string]$Target,

    [string]$SshHost = "root@172.16.42.1",
    [string]$SshKey = $env:J716F_SSH_KEY,
    [string]$Serial = ""
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
$Adb = Join-Path $RepoRoot "tools\platform-tools\adb.exe"
$Fastboot = Join-Path $RepoRoot "tools\platform-tools\fastboot.exe"

$SshBaseArgs = @("-o", "ConnectTimeout=4", "-o", "BatchMode=yes")
if (-not [string]::IsNullOrWhiteSpace($SshKey)) {
    if (-not (Test-Path $SshKey)) { throw "Specified -SshKey not found: $SshKey" }
    $SshBaseArgs += @("-i", $SshKey)
}

function Test-UbuntuSsh {
    $old = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $out = & ssh @SshBaseArgs $SshHost "echo UBUNTU_OK" 2>$null
        return [bool]($LASTEXITCODE -eq 0 -and ($out -join "") -match "UBUNTU_OK")
    } finally {
        $ErrorActionPreference = $old
    }
}

function Get-AdbDevices {
    if (-not (Test-Path $Adb)) { return ,@() }
    $old = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $lines = & $Adb devices 2>$null
        $list = @()
        foreach ($l in $lines) {
            $t = "$l".Trim()
            if ($t -match "^(\S+)\s+device$") { $list += $Matches[1] }
        }
        return ,$list
    } finally {
        $ErrorActionPreference = $old
    }
}

function Test-AndroidAdb {
    $devs = Get-AdbDevices
    if ($devs.Count -eq 0) { return $false }
    if (-not [string]::IsNullOrWhiteSpace($Serial)) { return ($devs -contains $Serial) }
    if ($devs.Count -gt 1) { throw "SAFETY ABORT: Multiple ADB devices detected ($($devs -join ', ')). Pass -Serial <id>." }
    return $true
}

function Get-FastbootDevices {
    if (-not (Test-Path $Fastboot)) { return ,@() }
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

function Test-FastbootDevice {
    $devs = Get-FastbootDevices
    if ($devs.Count -eq 0) { return $false }
    if (-not [string]::IsNullOrWhiteSpace($Serial)) { return ($devs -contains $Serial) }
    if ($devs.Count -gt 1) { throw "SAFETY ABORT: Multiple fastboot devices detected ($($devs -join ', ')). Pass -Serial <id>." }
    return $true
}

function Invoke-Fastboot([string[]]$FbArgs) {
    if (-not (Test-Path $Fastboot)) { throw "fastboot.exe not found at $Fastboot" }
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

function Invoke-Adb([string[]]$AdbArgs) {
    if (-not (Test-Path $Adb)) { throw "adb.exe not found at $Adb" }
    [string[]]$allArgs = if (-not [string]::IsNullOrWhiteSpace($Serial)) { @("-s", $Serial) + @($AdbArgs) } else { @($AdbArgs) }
    & $Adb @allArgs
}

function Wait-Fastboot([int]$Seconds = 35) {
    for ($i = 0; $i -lt $Seconds; $i++) {
        if (Test-FastbootDevice) { return $true }
        Start-Sleep -Seconds 1
    }
    return $false
}

function Ensure-Fastbootd {
    if (-not (Wait-Fastboot 35)) {
        throw "No fastboot device detected. Enter fastboot manually (Power + VolDown) and re-run."
    }
    $us = (Invoke-Fastboot @("getvar", "is-userspace")) -join " "
    if ($us -notmatch "is-userspace:\s*yes") {
        Write-Host "In bootloader fastboot -> rebooting into userspace fastbootd..." -ForegroundColor Cyan
        Invoke-Fastboot @("reboot", "fastboot") | ForEach-Object { Write-Host $_ }
        if ($LASTEXITCODE -ne 0) { throw "fastboot reboot fastboot failed." }
        Start-Sleep -Seconds 2
        if (-not (Wait-Fastboot 35)) { throw "fastbootd did not come online." }
        $us2 = (Invoke-Fastboot @("getvar", "is-userspace")) -join " "
        if ($us2 -notmatch "is-userspace:\s*yes") { throw "Failed to enter fastbootd ($us2)." }
    }
    Write-Host "Confirmed userspace fastbootd (is-userspace: yes)" -ForegroundColor Green
}

$inUbuntu = Test-UbuntuSsh
$inAndroid = (-not $inUbuntu) -and (Test-AndroidAdb)
$inFastboot = (-not $inUbuntu) -and (-not $inAndroid) -and (Test-FastbootDevice)

if ($Target -eq "status") {
    if ($inUbuntu) {
        $info = & ssh @SshBaseArgs $SshHost "uname -r; cat /sys/class/power_supply/bq27541-0/capacity /sys/class/power_supply/bq27541-0/status 2>/dev/null | tr '\n' ' '; echo"
        Write-Host "Current OS : Mainline Linux Ubuntu (slot b, SSH $SshHost)" -ForegroundColor Green
        Write-Host "Kernel     : $($info[0])"
        Write-Host "Battery    : $($info[1])"
    } elseif ($inAndroid) {
        $slot = (Invoke-Adb @("shell", "getprop", "ro.boot.slot_suffix") 2>$null) -join ""
        $batt = (Invoke-Adb @("shell", "dumpsys", "battery") 2>$null | Select-String "level:") -join ""
        Write-Host "Current OS : Stock Android ZUI (ADB online, slot='$($slot.Trim())')" -ForegroundColor Cyan
        if ($batt) { Write-Host "Battery    : $($batt.Trim())" }
    } elseif ($inFastboot) {
        $us = (Invoke-Fastboot @("getvar", "is-userspace")) -join " "
        $slot = (Invoke-Fastboot @("getvar", "current-slot")) -join " "
        Write-Host "Current OS : Fastboot ($($us.Trim()))" -ForegroundColor Yellow
        Write-Host "Active Slot: $($slot.Trim())"
    } else {
        Write-Host "Current OS : No device detected via SSH ($SshHost), ADB, or Fastboot." -ForegroundColor Red
        exit 1
    }
    exit 0
}

if ($Target -eq "android") {
    if ($inAndroid) {
        Write-Host "Tablet is already booted in Stock Android (ADB online). Nothing to do." -ForegroundColor Green
        exit 0
    }
    if ($inUbuntu) {
        Write-Host "Detected Ubuntu ($SshHost) -> syncing and rebooting to bootloader..." -ForegroundColor Cyan
        $rebootCmd = if ($SshHost -match "^root@") { "sync; /sbin/reboot bootloader" } else { "sudo -n /usr/local/sbin/j716f-switch-slot fastboot" }
        & ssh @SshBaseArgs $SshHost $rebootCmd
        if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne 255) {
            throw "Failed to reboot tablet from Ubuntu into bootloader (exit $LASTEXITCODE)."
        }
        Start-Sleep -Seconds 5
    } elseif (-not $inFastboot) {
        throw "Tablet not detected via Ubuntu SSH or Fastboot. Connect USB or enter fastboot (Power + VolDown)."
    }

    Ensure-Fastbootd
    Write-Host "Switching active slot to untouched Android slot 'a' (boot_a untouched)..." -ForegroundColor Cyan
    Invoke-Fastboot @("set_active", "a") | ForEach-Object { Write-Host $_ }
    if ($LASTEXITCODE -ne 0) { throw "fastboot set_active a failed." }
    Write-Host "Rebooting into Stock Android..." -ForegroundColor Green
    Invoke-Fastboot @("reboot") | ForEach-Object { Write-Host $_ }
    if ($LASTEXITCODE -ne 0) { throw "fastboot reboot failed." }
    exit 0
}

if ($Target -eq "ubuntu") {
    if ($inUbuntu) {
        Write-Host "Tablet is already booted in Mainline Linux Ubuntu ($SshHost). Nothing to do." -ForegroundColor Green
        exit 0
    }
    if ($inAndroid) {
        Write-Host "Detected Android (ADB) -> rebooting directly into userspace fastbootd..." -ForegroundColor Cyan
        Invoke-Adb @("reboot", "fastboot")
        if ($LASTEXITCODE -ne 0) { throw "adb reboot fastboot failed." }
        Start-Sleep -Seconds 4
    } elseif (-not $inFastboot) {
        throw "Tablet not detected via Android ADB or Fastboot. Connect USB or enter fastboot (Power + VolDown)."
    }

    Ensure-Fastbootd
    $curSlot = (Invoke-Fastboot @("getvar", "current-slot")) -join " "
    $unbootB = (Invoke-Fastboot @("getvar", "slot-unbootable:b")) -join " "
    $succB   = (Invoke-Fastboot @("getvar", "slot-successful:b")) -join " "
    if ($curSlot -match "current-slot:\s*b" -and $unbootB -match "slot-unbootable:b:\s*no" -and $succB -match "slot-successful:b:\s*yes") {
        Write-Host "Slot b is already active, bootable, and marked successful -> preserving slot-successful:b!" -ForegroundColor Green
    } else {
        Write-Host "Activating Mainline Linux Ubuntu slot 'b'..." -ForegroundColor Cyan
        Invoke-Fastboot @("set_active", "b") | ForEach-Object { Write-Host $_ }
        if ($LASTEXITCODE -ne 0) { throw "fastboot set_active b failed." }
    }
    Write-Host "Rebooting into Mainline Linux Ubuntu..." -ForegroundColor Green
    Invoke-Fastboot @("reboot") | ForEach-Object { Write-Host $_ }
    if ($LASTEXITCODE -ne 0) { throw "fastboot reboot failed." }
    exit 0
}
