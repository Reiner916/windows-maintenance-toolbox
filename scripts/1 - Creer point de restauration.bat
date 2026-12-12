@echo off
:: =====================================================================
::  1 - Point de restauration
::  A lancer AVANT toute intervention (pilote, nettoyage, registre).
::  - active la protection systeme sur C: si elle est coupee
::  - cree un point de restauration horodate
::  - verifie qu'il existe vraiment et l'ecrit dans logs\
:: =====================================================================
title Point de restauration
chcp 65001 >nul
setlocal

:: --- Relance automatique en administrateur ---
net session >nul 2>&1
if %errorlevel%==0 goto :admin
echo Droits administrateur necessaires : une fenetre de confirmation Windows va s'ouvrir.
powershell -NoProfile -Command "try { Start-Process -FilePath '%~f0' -Verb RunAs -ErrorAction Stop } catch { exit 1 }"
if errorlevel 1 (
    echo.
    echo Annule : le script n'a pas recu les droits administrateur.
    pause
)
exit /b
:admin

if not exist "%~dp0logs" mkdir "%~dp0logs"
set "LOG=%~dp0logs\point-de-restauration.log"

echo ================================================
echo    CREATION D'UN POINT DE RESTAURATION
echo ================================================
echo.

powershell -NoProfile -ExecutionPolicy Bypass -Command "$m=':'+'::PS:::'; $c=(Get-Content -LiteralPath '%~f0' -Raw) -split [regex]::Escape($m); Invoke-Expression $c[1]; exit $global:code"
set "CODE=%errorlevel%"

echo.
if "%CODE%"=="0" (
    echo Pour revenir en arriere : touche Windows, tape "rstrui", Entree.
) else (
    echo Le point de restauration n'a pas pu etre cree. Details : %LOG%
)
echo.
pause
exit /b %CODE%

:::PS:::
$log = $env:LOG
$global:code = 1
function Write-Log($msg, $color = 'Gray') {
    Write-Host $msg -ForegroundColor $color
    Add-Content -LiteralPath $log -Value ("{0}  {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg)
}

$key = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
$name = 'SystemRestorePointCreationFrequency'
$old = (Get-ItemProperty -LiteralPath $key -Name $name -ErrorAction SilentlyContinue).$name

try {
    Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction Stop

    # Windows refuse un 2e point en moins de 24 h : on leve la limite le temps de la creation
    Set-ItemProperty -LiteralPath $key -Name $name -Value 0 -Type DWord

    $desc = 'Point manuel ' + (Get-Date -Format 'yyyy-MM-dd HH:mm')
    Checkpoint-Computer -Description $desc -RestorePointType MODIFY_SETTINGS -ErrorAction Stop

    $point = Get-ComputerRestorePoint | Where-Object Description -eq $desc | Select-Object -Last 1
    if (-not $point) { throw 'Windows n''a pas enregistre le point (protection systeme desactivee par une strategie ?)' }

    Write-Log "Point de restauration cree : $desc (no $($point.SequenceNumber))" Green
    $global:code = 0
}
catch {
    Write-Log "Erreur : $($_.Exception.Message)" Red
}
finally {
    # Remet la limite d'origine (ou la supprime si elle n'existait pas)
    if ($null -eq $old) { Remove-ItemProperty -LiteralPath $key -Name $name -ErrorAction SilentlyContinue }
    else { Set-ItemProperty -LiteralPath $key -Name $name -Value $old -Type DWord }
}
