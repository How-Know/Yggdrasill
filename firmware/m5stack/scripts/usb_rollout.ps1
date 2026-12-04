# USB rollout of the 16MB-layout firmware to one connected M5 device.
#
# What it does (one device per run):
#   1. finds the single USB serial port
#   2. resets the device and reads its boot log to learn which unit it is (device id stored on the device)
#   3. uploads the shared build (env m5-usb-16mb); the device id is NOT baked in, it stays as stored
#   4. reads the boot log again: same id, new version, no crash, server connection
#   5. appends a row to USB_UPDATE_LOG.md
#
# Usage:  powershell -ExecutionPolicy Bypass -File scripts\usb_rollout.ps1 [-IdentifyOnly] [-Force]
#   -IdentifyOnly : only report which unit is connected, upload nothing
#   -Force        : upload even if the device already runs the target version
param(
  [switch]$IdentifyOnly,
  [switch]$Force
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$envName = 'm5-usb-16mb'
$pio = Join-Path $env:USERPROFILE '.platformio\penv\Scripts\pio.exe'
$logFile = Join-Path $root 'USB_UPDATE_LOG.md'

$verLine = Select-String -Path (Join-Path $root 'src\version.h') -Pattern '#define FIRMWARE_VERSION "([^"]+)"'
$targetVersion = $verLine.Matches[0].Groups[1].Value

function Find-Port {
  $names = Get-CimInstance Win32_PnPEntity |
    Where-Object { $_.Name -match '\((COM\d+)\)' -and $_.Name -match 'CH9102|CP210|USB.*SERIAL|USB Serial' } |
    ForEach-Object { if ($_.Name -match '\((COM\d+)\)') { $Matches[1] } }
  $names = @($names | Sort-Object -Unique)
  if ($names.Count -eq 0) { throw 'No USB serial device found. Plug in one M5 device.' }
  if ($names.Count -gt 1) { throw "More than one USB serial device found ($($names -join ', ')). Leave only one plugged in." }
  return $names[0]
}

# Reads the serial log for $seconds. With -Reset the device is restarted first (RTS pulse on EN).
function Read-Boot([string]$port, [int]$seconds, [switch]$Reset) {
  $p = New-Object System.IO.Ports.SerialPort $port, 115200
  $p.DtrEnable = $false; $p.RtsEnable = $false; $p.ReadTimeout = 500
  $p.Open()
  try {
    if ($Reset) {
      $p.RtsEnable = $true; Start-Sleep -Milliseconds 150
      $p.RtsEnable = $false
    }
    $sw = [Diagnostics.Stopwatch]::StartNew(); $buf = ''
    while ($sw.Elapsed.TotalSeconds -lt $seconds) {
      try { $buf += $p.ReadExisting() } catch {}
      Start-Sleep -Milliseconds 150
    }
    return $buf
  } finally { $p.Close() }
}

function Parse-Boot([string]$text) {
  $r = [ordered]@{ Id = ''; IdSource = ''; Version = ''; Crash = $false; Mqtt = $false }
  if ($text -match '\[NVS\] device_id (loaded|provisioned|fallback): (\S+)') { $r.IdSource = $Matches[1]; $r.Id = $Matches[2] }
  if ($text -match '\[FW\] version=(\S+)') { $r.Version = $Matches[1] }
  if ($text -match 'Guru Meditation|Backtrace:|abort\(\) was called') { $r.Crash = $true }
  if ($text -match '\[HB\][^\r\n]*mqtt=1') { $r.Mqtt = $true }
  return $r
}

function Add-LogRow([string]$unit, [string]$port, [string]$result, [string]$notes) {
  $today = (Get-Date).ToString('yyyy-MM-dd')
  $header = "## $today KST - 16MB layout + new UI (v$targetVersion, USB)"
  $content = Get-Content -Path $logFile -Raw -Encoding UTF8
  if ($content -notmatch [regex]::Escape($header)) {
    $block = "`r`n$header`r`n`r`n| Device | Env | Port | Result | Notes |`r`n| --- | --- | --- | --- | --- |`r`n"
    [IO.File]::AppendAllText($logFile, $block, (New-Object Text.UTF8Encoding $false))
  }
  $time = (Get-Date).ToString('HH:mm')
  $row = "| $unit | ``$envName`` | $port | $result | $time $notes |`r`n"
  [IO.File]::AppendAllText($logFile, $row, (New-Object Text.UTF8Encoding $false))
}

$port = Find-Port
Write-Output "PORT=$port TARGET=$targetVersion"

$before = Parse-Boot (Read-Boot $port 7 -Reset)
Write-Output "BEFORE id=$($before.Id) source=$($before.IdSource) version=$($before.Version)"
if ($before.Id -notmatch '^m5-device-(\d{3})$') {
  throw "Could not read a valid device id before upload (got '$($before.Id)'). Nothing was uploaded."
}
$unit = [int]$Matches[1]
Write-Output "UNIT=$unit"
if ($IdentifyOnly) { return }

if ($before.Version -eq $targetVersion -and -not $Force) {
  Write-Output "RESULT=SKIPPED already on v$targetVersion (use -Force to upload anyway)"
  return
}

Push-Location $root
try {
  $out = & $pio run -e $envName -t upload --upload-port $port 2>&1 | Out-String
} finally { Pop-Location }
if ($out -notmatch '\[SUCCESS\]') {
  $tail = ($out -split "`n" | Select-Object -Last 15) -join "`n"
  Add-LogRow $unit $port 'FAILED' "Upload failed (was v$($before.Version))."
  throw "Upload failed:`n$tail"
}

$after = Parse-Boot (Read-Boot $port 30)
Write-Output "AFTER id=$($after.Id) source=$($after.IdSource) version=$($after.Version) crash=$($after.Crash) mqtt=$($after.Mqtt)"

$problems = @()
if ($after.Id -ne $before.Id) { $problems += "device id changed to '$($after.Id)'" }
if ($after.Version -ne $targetVersion) { $problems += "version is '$($after.Version)'" }
if ($after.Crash) { $problems += 'crash seen in boot log' }
if (-not $after.Mqtt) { $problems += 'server connection not seen within 30s' }

if ($problems.Count -eq 0) {
  Add-LogRow $unit $port 'Uploaded' "v$($before.Version) -> v$($after.Version). Boot confirmed as ``$($after.Id)``, server connected."
  Write-Output "RESULT=OK unit $unit"
} else {
  Add-LogRow $unit $port 'CHECK' "v$($before.Version) -> v$($after.Version). Problems: $($problems -join '; ')."
  Write-Output "RESULT=CHECK unit $unit : $($problems -join '; ')"
}
