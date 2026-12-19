<#
.SYNOPSIS
Installs or updates the plugin on the e-reader over ADB (Windows).
USB debugging must be enabled on the e-reader.
.EXAMPLE
./install.ps1 -Restart
#>
param(
    [switch]$Restart,
    [string]$Serial,
    [string]$DataDir = '/sdcard/koreader',
    [string]$Adb = 'adb'
)

$ErrorActionPreference = 'Stop'
$Package = 'org.koreader.launcher'
$Target = "$DataDir/plugins/onyxsync-lite.koplugin"

function Stop-Install([string]$Message) {
    Write-Host $Message -ForegroundColor Red
    exit 1
}

function Invoke-Adb {
    $all = if ($Serial) { @('-s', $Serial) + $args } else { $args }
    $output = & $Adb @all
    if ($LASTEXITCODE -ne 0) { Stop-Install "Command failed: adb $($args -join ' ')" }
    return ($output -join "`n").Trim()
}

if (-not (Get-Command $Adb -ErrorAction SilentlyContinue)) {
    Stop-Install 'adb not found: install the Android platform-tools.'
}
$state = if ($Serial) { & $Adb -s $Serial get-state 2>$null } else { & $Adb get-state 2>$null }
if ($state -ne 'device') {
    Stop-Install "No usable device. Enable USB debugging on the e-reader, plug it in and accept the prompt on its screen. With several devices, use -Serial (see 'adb devices')."
}

Write-Host "Device: $(Invoke-Adb shell getprop ro.product.model)" -ForegroundColor Cyan
Invoke-Adb shell "mkdir -p '$Target'" | Out-Null
foreach ($file in Get-ChildItem $PSScriptRoot -Filter *.lua) {
    Invoke-Adb push $file.FullName "$Target/$($file.Name)" | Out-Null
}
Write-Host "Plugin copied: $Target" -ForegroundColor Green

# BOOX freezes apps by disabling them: they can then only be opened on the device
$frozen = (Invoke-Adb shell pm list packages -d $Package) -match [regex]::Escape($Package)
if ($Restart -and -not $frozen) {
    Invoke-Adb shell am force-stop $Package | Out-Null
    # 'am start' exits with 0 even when it fails
    if ((Invoke-Adb shell "am start -n $Package/.MainActivity 2>&1") -match 'Error') {
        Stop-Install 'KOReader could not be restarted: open it on the e-reader.'
    }
    Write-Host 'KOReader restarted.' -ForegroundColor Green
} else {
    Write-Host 'Quit and reopen KOReader on the e-reader to load the plugin.' -ForegroundColor Yellow
}
