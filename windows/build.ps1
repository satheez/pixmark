<#
 Builds Pixmark for Windows.
   ./windows/build.ps1                 build x64 into windows/dist/x64
   ./windows/build.ps1 -Arch arm64     build for ARM64
   ./windows/build.ps1 -Zip            also make windows/dist/Pixmark-<version>-win-<arch>.zip + .sha256
 Needs the .NET 8 SDK. The result runs on a PC that has the WebView2 runtime
 (Windows 11, and current Windows 10, have it).
#>
param(
    [ValidateSet('x64', 'arm64')][string]$Arch = 'x64',
    [switch]$Zip
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$project = Join-Path $root 'Pixmark/Pixmark.csproj'
$out = Join-Path $root "dist/$Arch"

if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) {
    throw 'The .NET 8 SDK is missing. Install it from https://dotnet.microsoft.com/download'
}

# Stop a running copy so the files can be replaced.
Get-Process -Name Pixmark -ErrorAction SilentlyContinue | Stop-Process -Force

if (Test-Path $out) { Remove-Item $out -Recurse -Force }
dotnet publish $project -c Release -r "win-$Arch" --self-contained false -o $out `
    -p:DebugType=none -p:DebugSymbols=false
if ($LASTEXITCODE -ne 0) { throw 'dotnet publish failed' }

if (-not (Test-Path (Join-Path $out 'web/editor.html'))) { throw 'The web folder was not copied next to Pixmark.exe' }
Write-Host "Built: $out\Pixmark.exe"

if ($Zip) {
    [xml]$xml = Get-Content $project
    $version = ($xml.Project.PropertyGroup | Where-Object { $_.Version } | Select-Object -First 1).Version
    $zipPath = Join-Path $root "dist/Pixmark-$version-win-$Arch.zip"
    if (Test-Path $zipPath) { Remove-Item $zipPath }
    Compress-Archive -Path "$out/*" -DestinationPath $zipPath
    $hash = (Get-FileHash $zipPath -Algorithm SHA256).Hash.ToLower()
    "$hash  $(Split-Path $zipPath -Leaf)" | Set-Content "$zipPath.sha256"
    Write-Host "Zip: $zipPath"
    Write-Host "SHA-256: $hash"
}
