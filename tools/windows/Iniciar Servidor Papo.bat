@echo off
chcp 65001 >nul
title Servidor Papo
cd /d "%~dp0"
set PORT=8080
set DATA_DIR=%~dp0dados
set LIVEKIT_BIN=%~dp0bin\livekit-server.exe
if exist "%~dp0config.bat" call "%~dp0config.bat"
echo.
echo  ==================================================
echo                 SERVIDOR DO PAPO
echo  ==================================================
echo   Deixe esta janela aberta enquanto voces usam o Papo.
echo   Para desligar o servidor, feche esta janela.
echo.
"%~dp0bin\node.exe" --disable-warning=ExperimentalWarning "%~dp0app\src\index.js"
echo.
echo  O servidor parou. Veja a mensagem acima.
pause
