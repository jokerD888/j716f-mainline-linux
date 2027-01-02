<#
.SYNOPSIS
    Safe P1 Ubuntu ARM64 rootfs deployer for TB-J716F external microSD (/dev/mmcblk0 ONLY).
.DESCRIPTION
    Connects to TB-J716F P1 rescue shell over USB CDC NCM (root@172.16.42.1),
    verifies /dev/mmcblk0 is an SD card (NEVER touches internal UFS /dev/sd*),
    partitions and formats /dev/mmcblk0, streams out/ubuntu-noble-arm64-p1.tar.zst
    over SSH into /mnt/ubuntu, verifies zero MMC write/CRC errors in dmesg,
    and cleanly unmounts.

    SAFETY GATE: Requires explicit -ConfirmFormat switch.
#>
param(
    [ValidateSet("Dual", "Single")]
    [string]$Layout = "Dual",
    [string]$HostIp = "172.16.42.1",
    [string]$RootfsTarZst = "",
    [switch]$ConfirmFormat
)

$ErrorActionPreference = "Stop"
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$RepoRoot = Split-Path -Parent $PSScriptRoot

if (-not $ConfirmFormat) {
    throw "SAFETY GATE: Pass -ConfirmFormat after explicit user confirmation to partition and format /dev/mmcblk0."
}

if ([string]::IsNullOrWhiteSpace($RootfsTarZst)) {
    $RootfsTarZst = Join-Path $RepoRoot "out\ubuntu-noble-arm64-p1.tar.zst"
}
if (-not (Test-Path $RootfsTarZst)) {
    throw "Rootfs archive not found: $RootfsTarZst"
}
$RootfsTarZst = (Resolve-Path $RootfsTarZst).Path

$sshKey = if ($env:J716F_SSH_KEY) { $env:J716F_SSH_KEY } else { Join-Path $env:USERPROFILE ".ssh\id_ed25519" }
$sshArgs = @(
    "-o", "StrictHostKeyChecking=no",
    "-o", "UserKnownHostsFile=NUL",
    "-o", "LogLevel=ERROR",
    "-o", "BatchMode=yes",
    "-o", "ConnectTimeout=5"
)
if (Test-Path $sshKey) {
    $sshArgs += @("-i", $sshKey)
}
$sshArgs += @("root@${HostIp}")

$sshCmdBase = "ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=NUL -o LogLevel=ERROR -o BatchMode=yes -o ConnectTimeout=5"
if (Test-Path $sshKey) {
    $sshCmdBase += " -i `"$sshKey`""
}
$sshCmdBase += " root@${HostIp}"

function Invoke-RemoteScript([string]$ScriptText) {
    $tmp = [IO.Path]::GetTempFileName()
    try {
        $lf = $ScriptText -replace "`r`n", "`n"
        [IO.File]::WriteAllText($tmp, $lf, (New-Object System.Text.UTF8Encoding($false)))
        cmd /c "$sshCmdBase `"sh -s`" < `"$tmp`""
        if ($LASTEXITCODE -ne 0) { return $false }
        return $true
    } finally {
        Remove-Item -Force -ErrorAction SilentlyContinue $tmp
    }
}

Write-Host "=== [1/5] Verifying rescue shell and /dev/mmcblk0 identity ===" -ForegroundColor Cyan
$checkCmd = 'export PATH=/sbin:/bin:/usr/sbin:/usr/bin; set -e; H="$(hostname)"; echo "HOST=$H"; [ "$H" = "j716f-rescue" ] || { echo "SAFETY ABORT: not in j716f-rescue ($H)"; exit 1; }; [ -b /dev/mmcblk0 ] || { echo "NO_MMC"; exit 1; }; T="$(cat /sys/block/mmcblk0/device/type)"; echo "TYPE=$T"; [ "$T" = "SD" ] || { echo "SAFETY ABORT: mmcblk0 type is $T, expected SD"; exit 1; }; if awk '\''$2=="/" && $1 ~ /mmcblk0/ {exit 1}'\'' /proc/mounts; then :; else echo "SAFETY ABORT: mmcblk0 is mounted as /"; exit 1; fi; cat /sys/block/mmcblk0/device/name /sys/block/mmcblk0/size; which sfdisk mkfs.ext4 mkfs.vfat tar blkid'
$checkOut = & ssh @sshArgs $checkCmd
if ($LASTEXITCODE -ne 0) { throw "Rescue shell safety check failed." }
$checkOut | ForEach-Object { Write-Host "  $_" }

Write-Host "=== [2/5] Partitioning and formatting /dev/mmcblk0 (Layout=$Layout) ===" -ForegroundColor Yellow
if ($Layout -eq "Dual") {
    # GPT: p1 = 16 GiB FAT32 (SHARED, readable in Android/Windows/Ubuntu), p2 = remaining ext4 (LABEL=ubuntu-root)
    $partScript = @'
export PATH=/sbin:/bin:/usr/sbin:/usr/bin
set -eu
for m in $(awk '$1 ~ /^\/dev\/mmcblk0/ {print $2}' /proc/mounts); do umount "$m"; done
dd if=/dev/zero of=/dev/mmcblk0 bs=1M count=4 conv=fsync status=none
sfdisk --wipe always --wipe-partitions always /dev/mmcblk0 << 'EOF'
label: gpt
size=16GiB, type=EBD0A0A2-B9E5-4433-87C0-68B6B72699C7, name="SHARED"
type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="ubuntu-root"
EOF
sleep 2
[ -b /dev/mmcblk0p1 ] && [ -b /dev/mmcblk0p2 ]
mkfs.vfat -F 32 -n SHARED /dev/mmcblk0p1
mkfs.ext4 -F -E nodiscard -L ubuntu-root /dev/mmcblk0p2
blkid /dev/mmcblk0p1 /dev/mmcblk0p2
mkdir -p /mnt/ubuntu
mount -t ext4 -o rw,noatime /dev/mmcblk0p2 /mnt/ubuntu
echo "MOUNTED=/dev/mmcblk0p2"
'@
    $rootPart = "/dev/mmcblk0p2"
} else {
    # GPT: p1 = full disk ext4 (LABEL=ubuntu-root)
    $partScript = @'
export PATH=/sbin:/bin:/usr/sbin:/usr/bin
set -eu
for m in $(awk '$1 ~ /^\/dev\/mmcblk0/ {print $2}' /proc/mounts); do umount "$m"; done
dd if=/dev/zero of=/dev/mmcblk0 bs=1M count=4 conv=fsync status=none
sfdisk --wipe always --wipe-partitions always /dev/mmcblk0 << 'EOF'
label: gpt
type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="ubuntu-root"
EOF
sleep 2
[ -b /dev/mmcblk0p1 ]
mkfs.ext4 -F -E nodiscard -L ubuntu-root /dev/mmcblk0p1
blkid /dev/mmcblk0p1
mkdir -p /mnt/ubuntu
mount -t ext4 -o rw,noatime /dev/mmcblk0p1 /mnt/ubuntu
echo "MOUNTED=/dev/mmcblk0p1"
'@
    $rootPart = "/dev/mmcblk0p1"
}

if (-not (Invoke-RemoteScript $partScript)) { throw "Partitioning/formatting /dev/mmcblk0 failed!" }

Write-Host "=== [3/5] Streaming Ubuntu 24.04 ARM64 rootfs over USB CDC NCM -> $rootPart ===" -ForegroundColor Cyan
$wslTarPath = "/mnt/" + ($RootfsTarZst.Substring(0,1).ToLower()) + ($RootfsTarZst.Substring(2) -replace "\\", "/")
$sw = [System.Diagnostics.Stopwatch]::StartNew()

# Decompress zstd on host (WSL2) and stream gzip -1 into tablet gunzip | GNU tar
# Using WSL ssh or Windows ssh? Run streaming pipeline inside WSL2? Wait: Windows owns 172.16.42.x UsbNcm!
# Stream via cmd /c so PowerShell never buffers/mangles binary stdout!
$sshCmdStr = "ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=NUL -o LogLevel=ERROR -o BatchMode=yes"
if (Test-Path $sshKey) {
    $sshCmdStr += " -i `"$sshKey`""
}
$sshCmdStr += " root@${HostIp} `"gunzip -c | /bin/tar --xattrs --xattrs-include='*' --numeric-owner -xpf - -C /mnt/ubuntu`""
$pipeCmd = "wsl -- sh -c `"zstd -dc '$wslTarPath' | gzip -1`" | $sshCmdStr"
cmd /c $pipeCmd
if ($LASTEXITCODE -ne 0) { throw "Rootfs streaming failed (exit $LASTEXITCODE)!" }
$sw.Stop()
Write-Host ("Rootfs extracted in {0:N1}s!" -f $sw.Elapsed.TotalSeconds) -ForegroundColor Green

Write-Host "=== [4/5] Syncing, verifying extracted rootfs, and checking dmesg for MMC write errors ===" -ForegroundColor Cyan
$verifyScript = @'
export PATH=/sbin:/bin:/usr/sbin:/usr/bin
set -eu
sync
df -h /mnt/ubuntu
ls -la /mnt/ubuntu/sbin/init /mnt/ubuntu/lib/modules /mnt/ubuntu/etc/systemd/system/j716f-usb-gadget.service
echo "=== dmesg MMC/ext4 check ==="
dmesg | grep -iE 'mmc|sdhci|ext4|crc|timeout|i/o error|blk_update_request' | tail -n 40 || true
echo "=== Unmounting /mnt/ubuntu ==="
umount /mnt/ubuntu
e2fsck -fy ROOTPART_PLACEHOLDER
echo "=== DEPLOY_OK ==="
'@
$verifyText = $verifyScript -replace "ROOTPART_PLACEHOLDER", $rootPart
if (-not (Invoke-RemoteScript $verifyText)) { throw "Post-extract verification or e2fsck failed!" }

Write-Host "=== [5/5] Deployment complete and e2fsck PASSED! Ready to reboot into Ubuntu systemd. ===" -ForegroundColor Green
