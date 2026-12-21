@echo off
setlocal
set "DEST=%LOCALAPPDATA%\Programs\Cronos"
if not exist "%DEST%" mkdir "%DEST%"
for %%F in (Cronos.exe cronos-cli.exe claudecode.png codex.png googlecloud.png aws.png Icons-LICENSE.txt) do (
 copy /Y "%~dp0%%F" "%DEST%\%%F" >nul || exit /b 1
)
powershell.exe -NoProfile -Command "$s=(New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path ([Environment]::GetFolderPath('Programs')) 'Cronos.lnk'));$s.TargetPath=Join-Path $env:DEST 'Cronos.exe';$s.Save()" || exit /b 1
if /i "%~1"=="--no-setup" exit /b 0
"%DEST%\cronos-cli.exe" setup
if errorlevel 1 pause
start "" "%DEST%\Cronos.exe"
