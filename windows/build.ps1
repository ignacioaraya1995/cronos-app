$ErrorActionPreference="Stop"
Set-Location "$PSScriptRoot\.."
New-Item -ItemType Directory -Force .build\windows | Out-Null
Push-Location engine
go build -trimpath -ldflags="-s -w" -o ..\.build\windows\cronos-cli.exe .
if ($LASTEXITCODE) {throw 'Go build failed'}
Pop-Location
Copy-Item Resources\*.png,Resources\Icons-LICENSE.txt,windows\install.cmd .build\windows\
& "$env:windir\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo /utf8output /codepage:65001 /win32icon:Resources\Cronos.ico /target:winexe /optimize+ /out:.build\windows\Cronos.exe /reference:System.Windows.Forms.dll /reference:System.Drawing.dll /reference:System.Web.Extensions.dll windows\Cronos.cs
if ($LASTEXITCODE) {throw 'WinForms build failed'}
Compress-Archive -Force .build\windows\* .build\Cronos-Windows-x64.zip
