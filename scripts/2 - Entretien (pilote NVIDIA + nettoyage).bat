@echo off
:: =====================================================================
::  2 - Entretien : pilote NVIDIA + nettoyage
::  Partie 1 : cherche le dernier pilote Game Ready officiel (WHQL),
::             le telecharge, verifie la signature NVIDIA, l'installe
::             en silencieux, puis retire le raccourci "NVIDIA App".
::  Partie 2 : vide les fichiers temporaires et les caches de Windows,
::             affiche l'espace libere.
::  Journal : logs\entretien.log
:: =====================================================================
title Entretien : pilote NVIDIA + nettoyage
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
set "LOG=%~dp0logs\entretien.log"
>>"%LOG%" echo.
>>"%LOG%" echo ===== %date% %time% =====

:: ===== PARTIE 1 : pilote NVIDIA (code PowerShell en bas du fichier) =====
powershell -NoProfile -ExecutionPolicy Bypass -Command "$m=':'+'::PS:::'; $c=(Get-Content -LiteralPath '%~f0' -Raw) -split [regex]::Escape($m); Invoke-Expression $c[1]"
echo.
echo.

:: ===== PARTIE 2 : nettoyage des fichiers temporaires =====
echo ================================================
echo    NETTOYAGE DES FICHIERS TEMPORAIRES
echo ================================================
echo.

call :freespace AVANT
echo Espace libre avant : %AVANT% Go
echo.

echo [1/8] Fichiers temporaires utilisateur...
call :purge "%TEMP%"

echo [2/8] Fichiers temporaires Windows...
call :purge "%WINDIR%\Temp"

echo [3/8] Cache de Windows Update...
net stop wuauserv >nul 2>&1
net stop bits >nul 2>&1
call :purge "%WINDIR%\SoftwareDistribution\Download"
net start bits >nul 2>&1
net start wuauserv >nul 2>&1
sc query wuauserv | find "RUNNING" >nul || (
    echo       Attention : le service Windows Update n'a pas redemarre. Il repartira au prochain demarrage.
    >>"%LOG%" echo Nettoyage : wuauserv non redemarre
)

echo [4/8] Cache d'optimisation de la distribution...
powershell -NoProfile -Command "Delete-DeliveryOptimizationCache -Force -ErrorAction SilentlyContinue" >nul 2>&1

echo [5/8] Rapports d'erreurs Windows...
call :purge "%PROGRAMDATA%\Microsoft\Windows\WER\ReportArchive"
call :purge "%PROGRAMDATA%\Microsoft\Windows\WER\ReportQueue"

echo [6/8] Restes d'installation des pilotes NVIDIA...
if exist "%SystemDrive%\NVIDIA" rd /s /q "%SystemDrive%\NVIDIA" >nul 2>&1
call :purge "%PROGRAMDATA%\NVIDIA Corporation\Downloader"

echo [7/8] Cache des miniatures...
del /f /q "%LOCALAPPDATA%\Microsoft\Windows\Explorer\thumbcache_*.db" >nul 2>&1

echo [8/8] Corbeille
choice /c ON /n /m "Vider la corbeille ? (O = oui / N = non) : "
if %errorlevel%==1 (
    powershell -NoProfile -Command "Clear-RecycleBin -Force -ErrorAction SilentlyContinue" >nul 2>&1
    echo Corbeille videe.
) else (
    echo Corbeille conservee.
)

echo.
call :freespace APRES
for /f %%a in ('powershell -NoProfile -Command "([math]::Round(%APRES% - %AVANT%,2)).ToString([Globalization.CultureInfo]::InvariantCulture)"') do set GAIN=%%a
>>"%LOG%" echo Nettoyage : %AVANT% Go libres avant, %APRES% Go apres (gain %GAIN% Go)

echo ================================================
echo    Termine !
echo    Espace libre apres : %APRES% Go
echo    Espace libere      : %GAIN% Go
echo ================================================
echo.
echo (Quelques fichiers peuvent rester s'ils sont utilises par un programme ouvert, c'est normal.)
echo Journal : %LOG%
echo.
pause
exit /b

:: --- Vide le contenu d'un dossier sans supprimer le dossier lui-meme ---
:purge
if not exist "%~1\" exit /b
del /f /s /q "%~1\*" >nul 2>&1
for /d %%i in ("%~1\*") do rd /s /q "%%i" >nul 2>&1
exit /b

:: --- Espace libre sur le disque systeme, en Go ---
:freespace
for /f %%a in ('powershell -NoProfile -Command "([math]::Round((Get-PSDrive %SystemDrive:~0,1%).Free/1GB,2)).ToString([Globalization.CultureInfo]::InvariantCulture)"') do set %1=%%a
exit /b

:::PS:::
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = 'Tls12'

# Recherche NVIDIA : identifiants d'une GeForce RTX 3060 (psid 120 / pfid 933).
# Le pilote Game Ready est le meme pour toutes les GeForce RTX : ces valeurs marchent pour les autres RTX.
$Psid = 120
$Pfid = 933
$MinFreeGB = 3   # telechargement (~900 Mo) + extraction

function Write-Log($msg, $color = 'Gray') {
    Write-Host $msg -ForegroundColor $color
    Add-Content -LiteralPath $env:LOG -Value ("NVIDIA : " + $msg)
}

Write-Host '================================================'
Write-Host '   MISE A JOUR DU PILOTE NVIDIA (Game Ready)'
Write-Host '================================================'
Write-Host ''
$file = $null
try {
    $gpu = Get-CimInstance Win32_VideoController | Where-Object Name -match 'NVIDIA' | Select-Object -First 1
    if (-not $gpu) { Write-Log 'Aucune carte NVIDIA detectee : partie ignoree.' Yellow; return }
    if ($gpu.Name -notmatch 'RTX') {
        Write-Log "$($gpu.Name) n'est pas une GeForce RTX : adapte `$Psid / `$Pfid en bas du script. Partie ignoree." Yellow
        return
    }

    # 32.0.15.6094 -> 560.94 (les 5 derniers chiffres de la version Windows)
    $d = $gpu.DriverVersion -replace '\.', ''
    $cur = $d.Substring($d.Length - 5).Insert(3, '.')
    Write-Host "Carte            : $($gpu.Name)"
    Write-Host "Pilote installe  : $cur"

    $url = "https://gfwsl.geforce.com/services_toolkit/services/com/nvidia/services/AjaxDriverService.php?func=DriverManualLookup&psid=$Psid&pfid=$Pfid&osID=57&languageCode=1033&beta=0&isWHQL=1&dltype=-1&dch=1&upCRD=0&qnf=0&sort1=0&numberOfResults=1"
    try { $info = (Invoke-RestMethod -Uri $url -UseBasicParsing -TimeoutSec 30).IDS[0].downloadInfo }
    catch { throw "Impossible de joindre le site NVIDIA (connexion Internet ?) : $($_.Exception.Message)" }
    if (-not $info.Version -or -not $info.DownloadURL) { throw 'Reponse NVIDIA inattendue : aucun pilote trouve.' }

    $latest = $info.Version
    Write-Host "Derniere version : $latest  ($($info.ReleaseDateTime))"
    Write-Host ''

    if ([version]$latest -le [version]$cur) {
        Write-Log "Pilote $cur deja a jour." Green
        return
    }

    $free = (Get-PSDrive ($env:TEMP.Substring(0, 1))).Free / 1GB
    if ($free -lt $MinFreeGB) { throw ("Pas assez d'espace libre ({0:N1} Go, il en faut {1})." -f $free, $MinFreeGB) }

    $file = Join-Path $env:TEMP "nvidia-$latest.exe"
    Write-Host 'Nouvelle version disponible. Telechargement (~900 Mo, patiente)...' -ForegroundColor Yellow
    Invoke-WebRequest -Uri $info.DownloadURL -OutFile $file -UseBasicParsing

    $sig = Get-AuthenticodeSignature -LiteralPath $file
    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch 'NVIDIA') {
        throw "Signature NVIDIA invalide ($($sig.Status)) : installation annulee par securite."
    }
    Write-Host 'Signature NVIDIA verifiee.'

    Write-Host 'Installation silencieuse en cours (l''ecran peut clignoter, ne touche a rien)...' -ForegroundColor Yellow
    $p = Start-Process -FilePath $file -ArgumentList '-s', '-noreboot', '-noeula' -Wait -PassThru

    # L'installateur recree le raccourci "NVIDIA App" sur le bureau : on le retire
    foreach ($desk in @([Environment]::GetFolderPath('CommonDesktopDirectory'), [Environment]::GetFolderPath('Desktop'))) {
        Get-ChildItem -LiteralPath $desk -Filter 'NVIDIA*.lnk' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    }

    Write-Host ''
    if ($p.ExitCode -eq 0) {
        Write-Log "Pilote $cur -> $latest installe. Redemarre le PC pour finir." Green
    } else {
        Write-Log "L'installateur a renvoye le code $($p.ExitCode) : verifie la version dans le Gestionnaire de peripheriques apres redemarrage." Yellow
    }
}
catch {
    Write-Log "Erreur : $($_.Exception.Message)" Red
    Write-Host 'Le nettoyage continue quand meme.'
}
finally {
    if ($file -and (Test-Path -LiteralPath $file)) { Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue }
}
