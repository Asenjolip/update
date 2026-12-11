# Pack PrivacyReader portable (green) zip from bin\x64\Release
# Usage:
#   .\pack-portable.ps1              # version auto-read from setup.iss
#   .\pack-portable.ps1 -Version 1.8.0
param([string]$Version = "")

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$ReleaseDir = Join-Path $Root "bin\x64\Release"
$OutDir = Join-Path $Root "dist"

# read version from setup.iss if not given
if (-not $Version) {
    $iss = Join-Path $Root "setup.iss"
    if (Test-Path $iss) {
        $txt = Get-Content $iss -Raw
        if ($txt -match '#define\s+MyAppVersion\s+"([^"]+)"') { $Version = $Matches[1] }
    }
}
if (-not $Version) { $Version = "1.0.0" }

$exe = Join-Path $ReleaseDir "PrivacyReader.exe"
if (-not (Test-Path $exe)) {
    throw "PrivacyReader.exe not found. Build Release+x64 in Visual Studio first."
}

$zip = Join-Path $OutDir ("PrivacyReader-" + $Version + ".zip")
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
if (Test-Path $zip) { Remove-Item $zip -Force }

# stage to a temp dir, strip unneeded files, then zip
$stage = Join-Path $env:TEMP ("prportable_" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Force -Path $stage | Out-Null

Copy-Item -Path (Join-Path $ReleaseDir "*") -Destination $stage -Recurse -Force

Get-ChildItem -Path $stage -Recurse -Include "*.pdb","*.xml","*.vshost.exe","*.vshost.exe.config" | Remove-Item -Force
Remove-Item (Join-Path $stage "PrivacyReader.application") -Force -ErrorAction SilentlyContinue
Remove-Item (Join-Path $stage "PrivacyReader.exe.manifest") -Force -ErrorAction SilentlyContinue
Remove-Item (Join-Path $stage "app.publish") -Recurse -Force -ErrorAction SilentlyContinue

Compress-Archive -Path (Join-Path $stage "*") -DestinationPath $zip -CompressionLevel Optimal

Remove-Item $stage -Recurse -Force
Write-Host "DONE: $zip"
