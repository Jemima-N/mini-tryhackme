@echo off
setlocal enabledelayedexpansion
title Mini-TryHackMe - Installation Windows

echo.
echo  ==========================================
echo   Mini-TryHackMe - Installation Windows
echo  ==========================================
echo.

:: Vérifier Docker
docker --version >nul 2>&1
if errorlevel 1 (
    echo [ERREUR] Docker non trouve.
    echo Installez Docker Desktop : https://www.docker.com/products/docker-desktop/
    pause
    exit /b 1
)
echo [OK] Docker trouve

:: Vérifier que Docker daemon tourne
docker info >nul 2>&1
if errorlevel 1 (
    echo [ERREUR] Docker Desktop n'est pas demarre.
    echo Lancez Docker Desktop et reessayez.
    pause
    exit /b 1
)
echo [OK] Docker Desktop actif

:: Vérifier que "Expose daemon on tcp without TLS" est activé OU named pipe
echo.
echo [*] Verification de l'acces au daemon Docker...
docker ps >nul 2>&1
if errorlevel 1 (
    echo [ERREUR] Impossible d'acceder au daemon Docker.
    echo Dans Docker Desktop ^> Settings ^> General :
    echo   Activez "Expose daemon on tcp://localhost:2375 without TLS"
    pause
    exit /b 1
)
echo [OK] Daemon Docker accessible

:: Build des images rooms
echo.
echo [*] Build des images Docker des rooms...
echo     (peut prendre 5-10 min la premiere fois)
echo.

docker build -t mini-thm-web-vuln rooms\web-vuln\
if errorlevel 1 ( echo [ERREUR] Build web-vuln echoue & pause & exit /b 1 )
echo [OK] mini-thm-web-vuln

docker build -t mini-thm-forensics rooms\forensics\
if errorlevel 1 ( echo [ERREUR] Build forensics echoue & pause & exit /b 1 )
echo [OK] mini-thm-forensics

docker build -t mini-thm-ad-lab rooms\ad-lab\
if errorlevel 1 ( echo [ERREUR] Build ad-lab echoue & pause & exit /b 1 )
echo [OK] mini-thm-ad-lab

:: Démarrer les services
echo.
echo [*] Demarrage backend + nginx...
docker compose up -d --build
if errorlevel 1 ( echo [ERREUR] docker compose up a echoue & pause & exit /b 1 )

:: Attendre le backend
echo [*] Attente du backend (30s max)...
set /a count=0
:wait_loop
timeout /t 2 /nobreak >nul
curl -sf http://localhost:8000/api/health >nul 2>&1
if not errorlevel 1 goto ready
set /a count+=1
if !count! lss 15 goto wait_loop
echo [ERREUR] Backend non disponible. Verifiez : docker compose logs backend
pause
exit /b 1

:ready
echo.
echo  ==========================================
echo   Installation terminee !
echo  ==========================================
echo.
echo   Interface web  : http://localhost
echo   API            : http://localhost:8000/api
echo   API Docs       : http://localhost:8000/docs
echo.
echo  Commandes utiles :
echo    docker compose logs -f       (voir les logs)
echo    docker compose down          (arreter)
echo.
start http://localhost
pause
