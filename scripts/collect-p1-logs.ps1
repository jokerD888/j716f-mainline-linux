<#
.SYNOPSIS
    Automated P1 Ubuntu ARM64 SSH verification & log collector for TB-J716F.
.DESCRIPTION
    Waits for the physical USB CDC NCM adapter (MAC 02-71-6F-00-00-02, IP 172.16.42.x),
    verifies passwordless SSH for both root and ubuntu users, and saves full P1 DoD
    diagnostic evidence into logs/p1-ubuntu-<ts>/.
#>
param(
    [string]$HostIp = "172.16.42.1",
    [int]$TimeoutSeconds = 90,
    [string]$OutDir = ""
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot

if ([string]::IsNullOrWhiteSpace($OutDir)) {
    $ts = Get-Date -Format "yyyyMMdd-HHmmss"
    $OutDir = Join-Path $RepoRoot "logs\p1-ubuntu-$ts"
}
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

Write-Host "Waiting up to ${TimeoutSeconds}s for TB-J716F USB CDC NCM adapter (MAC 02-71-6F-00-00-02)..." -ForegroundColor Cyan
$deadline = (Get-Date).AddSeconds($TimeoutSeconds)
$nic = $null
$ipReady = $false

while ((Get-Date) -lt $deadline) {
    $nic = Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object {
        $_.MacAddress -eq "02-71-6F-00-00-02" -or $_.InterfaceDescription -match "UsbNcm|NCM"
    } | Select-Object -First 1

    if ($nic -and $nic.Status -eq "Up") {
        $addr = Get-NetIPAddress -InterfaceIndex $nic.InterfaceIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue |
            Where-Object { $_.IPAddress -like "172.16.42.*" } | Select-Object -First 1
        if ($addr) {
            Write-Host "USB NCM adapter UP: $($nic.Name) ($($nic.InterfaceDescription)) -> $($addr.IPAddress)/$($addr.PrefixLength)" -ForegroundColor Green
            $ipReady = $true
            break
        }
    }
    Start-Sleep -Seconds 1
}

if (-not $ipReady) {
    Write-Host "USB NCM adapter did not get 172.16.42.x IP within ${TimeoutSeconds}s." -ForegroundColor Red
    Get-NetAdapter | Format-Table Name, InterfaceDescription, Status, MacAddress -AutoSize
    throw "USB CDC NCM gadget did not enumerate or obtain DHCP lease."
}

$sshKey = if ($env:J716F_SSH_KEY) { $env:J716F_SSH_KEY } else { Join-Path $env:USERPROFILE ".ssh\id_ed25519" }
$baseSshArgs = @(
    "-o", "StrictHostKeyChecking=no",
    "-o", "UserKnownHostsFile=NUL",
    "-o", "LogLevel=ERROR",
    "-o", "BatchMode=yes",
    "-o", "ConnectTimeout=5"
)
if (Test-Path $sshKey) {
    $baseSshArgs += @("-i", $sshKey)
}
$rootSsh = $baseSshArgs + @("root@${HostIp}")
$ubuntuSsh = $baseSshArgs + @("ubuntu@${HostIp}")

Write-Host "Waiting for OpenSSH at ${HostIp}:22..." -ForegroundColor Cyan
$sshReady = $false
$prev = $ErrorActionPreference
$ErrorActionPreference = "Continue"
for ($i = 0; $i -lt 30; $i++) {
    $probe = & ssh @rootSsh "echo READY" 2>&1
    if ($LASTEXITCODE -eq 0 -and (($probe -join "") -match "READY")) {
        $sshReady = $true
        break
    }
    Start-Sleep -Seconds 1
}
$ErrorActionPreference = $prev
if (-not $sshReady) {
    throw "USB NCM IP is up ($($nic.Name)), but SSH to root@${HostIp} failed."
}

Write-Host "SSH authenticated to root@${HostIp}! Collecting P1 Ubuntu verification logs -> $OutDir" -ForegroundColor Green

function Run-SshDump([string[]]$SshCmd, [string]$FileName, [string]$RemoteCmd) {
    $outPath = Join-Path $OutDir $FileName
    $p = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    & ssh @SshCmd $RemoteCmd 2>&1 | Out-File -Encoding utf8 $outPath
    $ErrorActionPreference = $p
}

Run-SshDump $rootSsh "os-release.txt" "cat /etc/os-release; echo '---'; uname -a; echo '---'; hostname; uptime"
Run-SshDump $rootSsh "systemd.txt" "systemctl is-system-running --wait 2>&1 || true; echo '=== failed ==='; systemctl --failed --no-pager 2>&1; echo '=== analyze ==='; systemd-analyze 2>&1; echo '=== blame ==='; systemd-analyze blame --no-pager 2>&1 | head -n 30"
Run-SshDump $rootSsh "storage.txt" "lsblk -f -o NAME,SIZE,TYPE,FSTYPE,LABEL,MOUNTPOINT,MODEL; echo '=== df ==='; df -h; echo '=== swaps ==='; cat /proc/swaps; echo '=== mmc0 ios ==='; cat /sys/kernel/debug/mmc0/ios 2>&1 || true; echo '=== hdparm ==='; hdparm -tT /dev/mmcblk0 2>&1"
Run-SshDump $rootSsh "services.txt" "systemctl status j716f-usb-gadget j716f-usb-dhcp j716f-zram ssh --no-pager 2>&1; echo '=== ip addr ==='; ip addr"
Run-SshDump $rootSsh "hardware.txt" "echo '=== lsmod ==='; lsmod; echo '=== bq27541 ==='; cat /sys/class/power_supply/bq27541-0/uevent 2>&1 || true; echo '=== pstore ==='; ls -la /sys/fs/pstore /var/lib/systemd/pstore 2>&1 || true"
Run-SshDump $rootSsh "journal-err.txt" "journalctl -b -p err --no-pager 2>&1"
Run-SshDump $rootSsh "dmesg.txt" "dmesg"
Run-SshDump $rootSsh "dmesg-mmc.txt" "dmesg | grep -iE 'mmc|sdhci|blk|ext4|crc|timeout|error' || true"
Run-SshDump $ubuntuSsh "ubuntu-user-test.txt" "id; sudo -n id; whoami"

Write-Host "=== P1 Live Ubuntu Summary ===" -ForegroundColor Cyan
Get-Content (Join-Path $OutDir "os-release.txt") | Select-Object -First 8
Write-Host "--- systemd ---" -ForegroundColor Cyan
Get-Content (Join-Path $OutDir "systemd.txt") | Select-Object -First 15
Write-Host "--- ubuntu user ---" -ForegroundColor Cyan
Get-Content (Join-Path $OutDir "ubuntu-user-test.txt")
Write-Host "Saved full P1 Ubuntu logs to: $OutDir" -ForegroundColor Green
