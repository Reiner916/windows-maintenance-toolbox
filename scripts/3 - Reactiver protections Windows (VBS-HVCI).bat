@echo off
:: =====================================================================
::  3 - Remise en place des protections Windows
::  A lancer apres une intervention qui les a coupees (pilote ancien,
::  logiciel incompatible...) :
::  - securite basee sur la virtualisation (VBS)
::  - integrite de la memoire (HVCI)
::  - liste de blocage des pilotes vulnerables de Microsoft
::  Affiche l'etat avant / apres. Journal : logs\protections.log
:: =====================================================================
title Remise en place des protections Windows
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
set "LOG=%~dp0logs\protections.log"

echo ================================================
echo    REMISE EN PLACE DES PROTECTIONS WINDOWS
echo ================================================
echo.

powershell -NoProfile -ExecutionPolicy Bypass -Command "$m=':'+'::PS:::'; $c=(Get-Content -LiteralPath '%~f0' -Raw) -split [regex]::Escape($m); Invoke-Expression $c[1]; exit $global:code"
set "CODE=%errorlevel%"

echo.
if "%CODE%"=="0" (
    echo Redemarre le PC pour que les protections soient actives.
) else (
    echo Une ou plusieurs etapes ont echoue. Details : %LOG%
)
echo.
pause
exit /b %CODE%

:::PS:::
$global:code = 0
function Write-Log($msg, $color = 'Gray') {
    Write-Host $msg -ForegroundColor $color
    Add-Content -LiteralPath $env:LOG -Value ("{0}  {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg)
}

$dg = 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard'
$settings = @(
    @{ Label = 'Securite basee sur la virtualisation (VBS)'; Path = $dg; Name = 'EnableVirtualizationBasedSecurity' },
    @{ Label = 'VBS : exiger le demarrage securise'; Path = $dg; Name = 'RequirePlatformSecurityFeatures' },
    @{ Label = 'Integrite de la memoire (HVCI)'; Path = "$dg\Scenarios\HypervisorEnforcedCodeIntegrity"; Name = 'Enabled' },
    @{ Label = 'Blocage des pilotes vulnerables'; Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\CI\Config'; Name = 'VulnerableDriverBlocklistEnable' }
)

# Etat reel en cours (avant redemarrage) d'apres Windows
try {
    $state = Get-CimInstance -Namespace root\Microsoft\Windows\DeviceGuard -ClassName Win32_DeviceGuard -ErrorAction Stop
    $vbs = @('desactivee', 'activee, pas encore en marche', 'en marche')[[int]$state.VirtualizationBasedSecurityStatus]
    $hvci = if ($state.SecurityServicesRunning -contains 2) { 'en marche' } else { 'arretee' }
    Write-Host "Etat actuel : VBS $vbs, integrite de la memoire $hvci"
    Write-Host ''
}
catch { Write-Host "Etat actuel illisible ($($_.Exception.Message)), on continue." -ForegroundColor Yellow }

foreach ($s in $settings) {
    try {
        if (-not (Test-Path -LiteralPath $s.Path)) { New-Item -Path $s.Path -Force | Out-Null }
        $before = (Get-ItemProperty -LiteralPath $s.Path -Name $s.Name -ErrorAction SilentlyContinue).($s.Name)
        Set-ItemProperty -LiteralPath $s.Path -Name $s.Name -Value 1 -Type DWord -ErrorAction Stop
        $after = (Get-ItemProperty -LiteralPath $s.Path -Name $s.Name).($s.Name)
        if ($after -ne 1) { throw 'la valeur n''a pas ete prise en compte' }

        $was = if ($null -eq $before) { 'absent' } else { $before }
        if ($before -eq 1) { Write-Log ("[ok]      {0} : deja active" -f $s.Label) Green }
        else { Write-Log ("[reactive] {0} : {1} -> 1" -f $s.Label, $was) Green }
    }
    catch {
        Write-Log ("[echec]   {0} : {1}" -f $s.Label, $_.Exception.Message) Red
        $global:code = 1
    }
}

# Une strategie de groupe (GPO) peut ecraser ces reglages : on le signale
if (Test-Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard') {
    Write-Log 'Note : une strategie de groupe DeviceGuard existe sur ce poste, elle peut remplacer ces reglages.' Yellow
}
