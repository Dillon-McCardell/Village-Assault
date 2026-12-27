# Installs, runs, updates and removes the game on a real Windows PC, checking each
# step. It leaves the PC as it was. Needs no administrator.
#
#   powershell -ExecutionPolicy Bypass -File test_windows_installer.ps1 `
#       -Installer VillageAssault-Setup-0.1.0.exe -Version 0.1.0
param(
    [Parameter(Mandatory = $true)][string]$Installer,
    [Parameter(Mandatory = $true)][string]$Version
)
$ErrorActionPreference = "Stop"

$InstallDir = Join-Path $env:LOCALAPPDATA "Programs\Village Assault"
$Game = Join-Path $InstallDir "VillageAssault.exe"
$Shortcut = Join-Path $env:APPDATA "Microsoft\Windows\Start Menu\Programs\Village Assault.lnk"
$Registry = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\VillageAssault"
$UserData = Join-Path $env:APPDATA "Godot\app_userdata\Village Assault"
$Log = Join-Path $UserData "logs\godot.log"
$Marker = Join-Path $UserData "installer_test_marker.txt"

function Check([bool]$Passed, [string]$What) {
    if (-not $Passed) { throw "FAILED: $What" }
    Write-Host "ok: $What"
}

function Install { (Start-Process -FilePath $Installer -ArgumentList "/S" -Wait -PassThru).ExitCode }

$Installer = (Resolve-Path $Installer).Path
if (Test-Path $InstallDir) {
    throw "Village Assault is already installed here. Remove it first, so this test can't disturb it."
}

try {
    Check ((Install) -eq 0) "installs without questions"
    foreach ($File in $Game, (Join-Path $InstallDir "VillageAssault.pck"), $Shortcut) {
        Check (Test-Path $File) "created $File"
    }
    Check ((Get-ItemProperty $Registry).DisplayVersion -eq $Version) "Installed apps lists version $Version"
    $Numbers = $Version.Split("-")[0]
    Check ((Get-Item $Game).VersionInfo.ProductVersion -like "$Numbers*") "the game file says version $Numbers"

    $Run = Start-Process -FilePath $Game -ArgumentList "--headless", "--quit-after", "120" -Wait -PassThru
    Check ($Run.ExitCode -eq 0) "the installed game starts and closes"
    Check (-not (Select-String -Path $Log -Pattern "ERROR" -Quiet)) "its log has no errors"

    Set-Content -Path $Marker -Value "keep me"
    $Running = Start-Process -FilePath $Game -ArgumentList "--headless" -PassThru
    Start-Sleep -Seconds 3
    Check (-not $Running.HasExited) "the game keeps running"
    Check ((Install) -eq 2) "an update refuses to replace a running game"
    Stop-Process -Id $Running.Id
    $Running.WaitForExit()
    Start-Sleep -Seconds 1
    Check ((Install) -eq 0) "an update installs over the old version"
    Check (Test-Path $Marker) "the player's files survive the update"
}
finally {
    $Uninstaller = Join-Path $InstallDir "Uninstall.exe"
    if (Test-Path $Uninstaller) {
        # It continues from a copy of itself, so wait for the result, not the process.
        Start-Process -FilePath $Uninstaller -ArgumentList "/S" -Wait
        for ($Try = 0; $Try -lt 60 -and (Test-Path $InstallDir); $Try++) { Start-Sleep -Milliseconds 500 }
    }
}
Check (-not (Test-Path $InstallDir)) "uninstalling removes the game"
Check (-not (Test-Path $Shortcut)) "uninstalling removes the shortcut"
Check (-not (Test-Path $Registry)) "uninstalling removes it from Installed apps"
Check (Test-Path $Marker) "uninstalling keeps the player's files"
Remove-Item $Marker
Write-Host "Windows installer passed."
