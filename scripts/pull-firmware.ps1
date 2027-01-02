<#
.SYNOPSIS
    Read-only extraction of matching signed hardware firmware blobs from live TB-J716F.
.DESCRIPTION
    Pulls GPU, ADSP, CDSP, SLPI, Venus, QCA6390 Wi-Fi, QCA6390 Bluetooth, Goodix Touch,
    and CS35L41 speaker firmware directly from the running rooted tablet (100% read-only)
    and generates a SHA-256 manifest.
#>
$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
$Adb = Join-Path $RepoRoot "tools\platform-tools\adb.exe"
$FwRoot = Join-Path $RepoRoot "firmware\extracted"

New-Item -ItemType Directory -Force -Path "$FwRoot\qcom\sm8250\lenovo\j716f" | Out-Null
New-Item -ItemType Directory -Force -Path "$FwRoot\ath11k\QCA6390\hw2.0" | Out-Null
New-Item -ItemType Directory -Force -Path "$FwRoot\qca" | Out-Null
New-Item -ItemType Directory -Force -Path "$FwRoot\goodix" | Out-Null
New-Item -ItemType Directory -Force -Path "$FwRoot\cirrus" | Out-Null

function Pull-RemoteFile {
    param([string]$RemotePath, [string]$LocalPath)
    $parent = Split-Path -Parent $LocalPath
    New-Item -ItemType Directory -Force -Path $parent | Out-Null
    $proc = Start-Process -FilePath $Adb -ArgumentList 'exec-out', "su -c `"cat '$RemotePath'`"" -RedirectStandardOutput $LocalPath -NoNewWindow -Wait -PassThru
    $len = if (Test-Path $LocalPath) { (Get-Item $LocalPath).Length } else { 0 }
    if ($proc.ExitCode -ne 0 -or $len -eq 0) {
        Write-Warning "Failed or empty pull (exit=$($proc.ExitCode)): $RemotePath"
        if ($len -eq 0 -and (Test-Path $LocalPath)) { Remove-Item -Force $LocalPath }
    } else {
        Write-Host ("  [OK] {0} ({1:N0} bytes)" -f $RemotePath, $len)
    }
}

Write-Host "=== 1. GPU Firmware (Adreno 650) ===" -ForegroundColor Cyan
Write-Host "  NOTE: Android 11 a650_sqe.fw is incompatible with Mesa 25.x; use upstream linux-firmware v274 a650_sqe.fw on Linux." -ForegroundColor Yellow
foreach ($f in @("a650_sqe.fw", "a650_gmu.bin", "a650_zap.mdt", "a650_zap.b00", "a650_zap.b01", "a650_zap.b02", "a650_zap.elf")) {
    Pull-RemoteFile "/vendor/firmware/$f" "$FwRoot\qcom\$f"
}

Write-Host "=== 2. Goodix Touchscreen Firmware ===" -ForegroundColor Cyan
foreach ($f in @("goodix_firmware.bin", "goodix_cfg_group.bin")) {
    Pull-RemoteFile "/vendor/firmware/$f" "$FwRoot\goodix\$f"
}

Write-Host "=== 3. CS35L41 Speaker Protection Firmware ===" -ForegroundColor Cyan
foreach ($f in @("cs35l41-dsp1-spk-prot.wmfw", "cs35l41-dsp1-spk-cali.bin", "cs35l41-dsp1-spk-prot1.bin", "cs35l41-dsp1-spk-prot2.bin", "cs35l41-dsp1-spk-prot3.bin", "cs35l41-dsp1-spk-prot4.bin")) {
    Pull-RemoteFile "/vendor/firmware/$f" "$FwRoot\cirrus\$f"
}

Write-Host "=== 4. Bluetooth Firmware (QCA6390 Hastings) ===" -ForegroundColor Cyan
foreach ($f in @("htbtfw20.tlv", "htnv20.bin")) {
    Pull-RemoteFile "/vendor/bt_firmware/image/$f" "$FwRoot\qca\$f"
}

Write-Host "=== 5. Wi-Fi Firmware (QCA6390) ===" -ForegroundColor Cyan
Pull-RemoteFile "/vendor/firmware_mnt/image/qca6390/amss20.bin" "$FwRoot\ath11k\QCA6390\hw2.0\amss.bin"
Pull-RemoteFile "/vendor/firmware_mnt/image/qca6390/m3.bin" "$FwRoot\ath11k\QCA6390\hw2.0\m3.bin"
Pull-RemoteFile "/vendor/firmware_mnt/image/qca6390/bdwlan.elf" "$FwRoot\ath11k\QCA6390\hw2.0\bdwlan.elf"

Write-Host "=== 6. Subsystem Split Firmware (ADSP / CDSP / SLPI / Venus) ===" -ForegroundColor Cyan
$rawDir = "$FwRoot\raw_modem"
New-Item -ItemType Directory -Force -Path $rawDir | Out-Null
$subsysFiles = & $Adb shell 'su -c "ls /vendor/firmware_mnt/image/adsp.* /vendor/firmware_mnt/image/cdsp.* /vendor/firmware_mnt/image/slpi.* /vendor/firmware_mnt/image/venus.* /vendor/firmware_mnt/image/adspr.jsn /vendor/firmware_mnt/image/adspua.jsn /vendor/firmware_mnt/image/cdspr.jsn /vendor/firmware_mnt/image/slpir.jsn /vendor/firmware_mnt/image/slpius.jsn 2>/dev/null"'
foreach ($remote in $subsysFiles) {
    $r = $remote.Trim()
    if ([string]::IsNullOrWhiteSpace($r)) { continue }
    $name = Split-Path -Leaf $r
    Pull-RemoteFile $r (Join-Path $rawDir $name)
}

Write-Host "=== 7. Generating SHA-256 Manifest (UTF-8 no-BOM LF) ===" -ForegroundColor Cyan
$manifest = Join-Path $FwRoot "SHA256SUMS.txt"
$lines = Get-ChildItem -Recurse -File $FwRoot | Where-Object { $_.Name -ne "SHA256SUMS.txt" -and $_.Length -gt 0 } | Sort-Object FullName | ForEach-Object {
    $h = (Get-FileHash -Algorithm SHA256 $_.FullName).Hash.ToLower()
    $rel = $_.FullName.Substring($FwRoot.Length + 1).Replace("\", "/")
    "$h  $rel"
}
[IO.File]::WriteAllText($manifest, (($lines -join "`n") + "`n"), (New-Object System.Text.UTF8Encoding($false)))

Write-Host "Firmware extraction complete! Manifest: $manifest" -ForegroundColor Green
