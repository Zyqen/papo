@echo off
chcp 65001 >nul
net session >nul 2>&1
if %errorlevel% neq 0 (
  echo.
  echo  Clique com o botao direito neste arquivo e escolha
  echo  "Executar como administrador".
  echo.
  pause
  exit /b 1
)
echo Liberando as portas do Papo no Firewall do Windows...
netsh advfirewall firewall delete rule name="Papo - servidor (TCP 8080)" >nul 2>&1
netsh advfirewall firewall delete rule name="Papo - chamadas (TCP 7881)" >nul 2>&1
netsh advfirewall firewall delete rule name="Papo - chamadas (UDP 7882)" >nul 2>&1
netsh advfirewall firewall add rule name="Papo - servidor (TCP 8080)" dir=in action=allow protocol=TCP localport=8080
netsh advfirewall firewall add rule name="Papo - chamadas (TCP 7881)" dir=in action=allow protocol=TCP localport=7881
netsh advfirewall firewall add rule name="Papo - chamadas (UDP 7882)" dir=in action=allow protocol=UDP localport=7882
echo.
echo  Pronto! As portas 8080 (TCP), 7881 (TCP) e 7882 (UDP) estao liberadas.
pause
