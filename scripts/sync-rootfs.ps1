<#
.SYNOPSIS
    Unified UTF-8-safe overlay sync for Lenovo TB-J716F Ubuntu rootfs.
.DESCRIPTION
    Packages scripts/rootfs/ and scripts/install-rootfs-overlays.sh into a tarball,
    streams it cleanly over SSH (zero PowerShell encoding corruption), and runs the
    idempotent installer directly on the tablet.
.PARAMETER SshHost
    Target SSH host (default: root@172.16.42.1; override e.g. root@192.168.1.x for Wi-Fi).
.PARAMETER SshKey
    Optional SSH private key path (defaults to $env:J716F_SSH_KEY or OpenSSH defaults).
#>
param(
    [string]$SshHost = "root@172.16.42.1",
    [string]$SshKey = $env:J716F_SSH_KEY
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
$SshArgs = @("-o", "ConnectTimeout=5", "-o", "BatchMode=yes")
if (-not [string]::IsNullOrWhiteSpace($SshKey) -and (Test-Path $SshKey)) {
    $SshArgs += @("-i", $SshKey)
}

Write-Host "=== Syncing scripts/rootfs overlays to $SshHost ===" -ForegroundColor Cyan
$TarTmp = Join-Path $env:TEMP "j716f-rootfs-overlays.tar.gz"
if (Test-Path $TarTmp) { Remove-Item -Force $TarTmp }

Push-Location $RepoRoot
try {
    & tar -czf $TarTmp "scripts/install-rootfs-overlays.sh" "scripts/rootfs"
    if ($LASTEXITCODE -ne 0) { throw "tar failed" }
} finally {
    Pop-Location
}

try {
    & scp @SshArgs $TarTmp "${SshHost}:/tmp/j716f-rootfs-overlays.tar.gz"
    if ($LASTEXITCODE -ne 0) { throw "scp failed" }

    & ssh @SshArgs $SshHost "set -e; rm -rf /tmp/j716f-sync; mkdir -p /tmp/j716f-sync; tar -xzf /tmp/j716f-rootfs-overlays.tar.gz -C /tmp/j716f-sync; sed -i 's/\r$//' /tmp/j716f-sync/scripts/install-rootfs-overlays.sh; bash /tmp/j716f-sync/scripts/install-rootfs-overlays.sh /; rm -rf /tmp/j716f-sync /tmp/j716f-rootfs-overlays.tar.gz"
    if ($LASTEXITCODE -ne 0) { throw "remote overlay install failed" }
    Write-Host "=== Sync complete! Restart gdm3 or reboot if GNOME extension JS changed. ===" -ForegroundColor Green
} finally {
    if (Test-Path $TarTmp) { Remove-Item -Force $TarTmp }
}
