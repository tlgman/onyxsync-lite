<#
.SYNOPSIS
Installs or updates the plugin on the e-reader over ADB.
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

function Invoke-Adb {
    $all = if ($Serial) { @('-s', $Serial) + $args } else { $args }
    $output = & $Adb @all
    if ($LASTEXITCODE -ne 0) {
        Write-Host "Échec de la commande : adb $($args -join ' ')" -ForegroundColor Red
        exit 1
    }
    return ($output -join "`n").Trim()
}

Write-Host "Appareil : $(Invoke-Adb shell getprop ro.product.model)" -ForegroundColor Cyan
Invoke-Adb shell "mkdir -p '$Target'" | Out-Null
foreach ($file in Get-ChildItem $PSScriptRoot -Filter *.lua) {
    Invoke-Adb push $file.FullName "$Target/$($file.Name)" | Out-Null
}
Write-Host "Plugin copié : $Target" -ForegroundColor Green

# BOOX freezes apps by disabling them: they can then only be opened on the device
$frozen = (Invoke-Adb shell pm list packages -d $Package) -match [regex]::Escape($Package)
if ($Restart -and -not $frozen) {
    Invoke-Adb shell am force-stop $Package | Out-Null
    Invoke-Adb shell am start -n "$Package/.MainActivity" | Out-Null
    Write-Host "KOReader redémarré." -ForegroundColor Green
} else {
    Write-Host "Quittez puis rouvrez KOReader depuis la liseuse pour charger le plugin." -ForegroundColor Yellow
}
