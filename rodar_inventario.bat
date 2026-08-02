@echo off
:: =========================================================================
:: DISPARADOR DE INVENTARIO (via GPO - script de pre-logon)
:: =========================================================================

:: CONFIGURACAO: valor padrao (ficticio) - use o mesmo caminho definido em inventario.ps1
set SERVIDOR_INVENTARIO=\\SEU-SERVIDOR\compart\Script\inventario

:: Se existir um config.local.bat na mesma pasta (nao versionado, ver .gitignore),
:: ele pode sobrescrever SERVIDOR_INVENTARIO com o caminho real do seu ambiente.
if exist "%~dp0config.local.bat" call "%~dp0config.local.bat"

:: Roda o PowerShell apontando para o script atualizado na rede
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%SERVIDOR_INVENTARIO%\inventario.ps1"

:: Mata o processo do prompt de comando imediatamente apos disparar o PowerShell
exit
