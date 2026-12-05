@echo off
chcp 65001 >nul
rem Igual ao outro, mas anuncia o seu IP publico para as chamadas.
rem Use quando seus amigos estao em outras casas e voce abriu as portas no roteador
rem (8080 TCP, 7881 TCP e 7882 UDP). Veja o LEIA-ME.
set LIVEKIT_USE_EXTERNAL_IP=true
call "%~dp0Iniciar Servidor Papo.bat"
