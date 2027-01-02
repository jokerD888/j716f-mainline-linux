<#
.SYNOPSIS
    Unified UTF-8-safe overlay sync for Lenovo TB-J716F Ubuntu rootfs.
.DESCRIPTION
    Packages scripts/rootfs/ (excluding source *.patch archives) and scripts/install-rootfs-overlays.sh
    into a tarball, streams it cleanly over SSH, and runs the idempotent installer on the tablet
    (automatically using sudo when SshHost is non-root, e.g. ubuntu@<tablet-ip>).
#>
param(
    [string]$SshHost = "root@172.16.42.1",
    [string]$SshKey = $env:J716F_SSH_KEY
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
$SshArgs = @("-o", "ConnectTimeout=5", "-o", "BatchMode=yes")
if (-not [string]::IsNullOrWhiteSpace($SshKey)) {
    if (-not (Test-Path $SshKey)) {
        throw "Specified -SshKey not found: $SshKey"
    }
    $SshArgs += @("-i", $SshKey)
}

Write-Host "=== Syncing scripts/rootfs overlays to $SshHost ===" -ForegroundColor Cyan
$TarTmp = Join-Path $env:TEMP ("j716f-rootfs-overlays-{0}.tar.gz" -f $PID)
if (Test-Path $TarTmp) { Remove-Item -Force $TarTmp }

Push-Location $RepoRoot
try {
    & tar --exclude="*.patch" -czf $TarTmp "scripts/install-rootfs-overlays.sh" "scripts/rootfs"
    if ($LASTEXITCODE -ne 0) { throw "tar failed" }
} finally {
    Pop-Location
}

$SudoPrefix = if ($SshHost -match "^root@") { "" } else { "sudo " }

try {
    & scp @SshArgs $TarTmp "${SshHost}:/tmp/j716f-rootfs-overlays.tar.gz"
    if ($LASTEXITCODE -ne 0) { throw "scp failed" }

    $remoteCmd = "set -e; TMPD=`$(mktemp -d /tmp/j716f-sync.XXXXXX); trap 'rm -rf `"`$TMPD`" /tmp/j716f-rootfs-overlays.tar.gz' EXIT; tar -xzf /tmp/j716f-rootfs-overlays.tar.gz -C `"`$TMPD`"; sed -i 's/\r`$//' `"`$TMPD/scripts/install-rootfs-overlays.sh`"; ${SudoPrefix}bash `"`$TMPD/scripts/install-rootfs-overlays.sh`" /"
    & ssh @SshArgs $SshHost $remoteCmd
    if ($LASTEXITCODE -ne 0) { throw "remote overlay install failed" }
    Write-Host "=== Sync complete! Reload services or re-login if GNOME extension JS changed. ===" -ForegroundColor Green
} finally {
    if (Test-Path $TarTmp) { Remove-Item -Force $TarTmp }
}
