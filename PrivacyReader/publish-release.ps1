# ============================================================
#  PrivacyReader 一键发版脚本
#  自动完成：改版本号 → 编译 → 打免安装 zip → 编译安装包 → 生成 version.json
#
#  用法（在 PrivacyReader 目录打开 PowerShell）：
#     .\publish-release.ps1 -Version 1.8.1
#
#  可选参数：
#     -Version        必填，新版本号（如 1.8.1，或 1.8.1.0）
#     -Repo           你的更新仓库（默认 Asenjolip/update）
#     -Branch         仓库分支（默认 master）
#     -SubDir         仓库内子文件夹（默认 PrivacyReader，便于区分不同软件）
#     -SkipBuild      跳过 MSBuild 编译（用现有 bin\x64\Release）
#     -SkipInstaller  跳过安装包编译（只打免安装 zip）
#
#  发版完成后，把 dist 目录里的三个文件上传到 GitHub 仓库根目录：
#     PrivacyReader-Setup-<版本>.exe   （安装版更新包）
#     PrivacyReader-<版本>.zip          （免安装版更新包）
#     version.json                       （更新清单）
# ============================================================
param(
    [Parameter(Mandatory = $true)][string]$Version,
    [string]$Repo = "Asenjolip/update",
    [string]$Branch = "master",
    [string]$SubDir = "PrivacyReader",
    [switch]$SkipBuild,
    [switch]$SkipInstaller
)

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path   # PrivacyReader 目录
$RepoRoot = Split-Path -Parent $Root                       # 项目根（含 version.json 模板）
$ReleaseDir = Join-Path $Root "bin\x64\Release"
$DistDir = Join-Path $Root "dist"

# ---------- 1. 解析版本号 ----------
$parts = $Version -split '\.'
if ($parts.Count -lt 3) { throw "版本号格式错误：应为 x.y.z（如 1.8.1）" }
$ver3 = "$($parts[0]).$($parts[1]).$($parts[2])"
$ver4 = $ver3 + ".0"

Write-Host "== 发版版本：$ver3 (程序集 $ver4) ==" -ForegroundColor Cyan

# ---------- 2. 同步三处版本号 ----------
Write-Host "[1/6] 同步版本号到 AssemblyInfo.cs / setup.iss ..."

$aiPath = Join-Path $Root "Properties\AssemblyInfo.cs"
if (Test-Path $aiPath) {
    $ai = Get-Content $aiPath -Raw
    $ai = $ai -replace 'AssemblyVersion\("[^"]+"\)', "AssemblyVersion(""$ver4"")"
    $ai = $ai -replace 'AssemblyFileVersion\("[^"]+"\)', "AssemblyFileVersion(""$ver4"")"
    Set-Content -Path $aiPath -Value $ai -Encoding UTF8
}

$issPath = Join-Path $Root "setup.iss"
if (Test-Path $issPath) {
    $iss = Get-Content $issPath -Raw
    $iss = $iss -replace '#define\s+MyAppVersion\s+"[^"]+"', "#define MyAppVersion ""$ver3"""
    Set-Content -Path $issPath -Value $iss -Encoding UTF8
}

# ---------- 3. 编译 ----------
if ($SkipBuild) {
    Write-Host "[2/6] 跳过编译（使用现有 $ReleaseDir）" -ForegroundColor Yellow
}
else {
    Write-Host "[2/6] 使用 MSBuild 编译 Release|x64 ..."
    $msbuild = $null
    # 优先用 vswhere 定位
    $vswhere = "C:\Program Files (x86)\Microsoft Visual Studio\Installer\vswhere.exe"
    if (Test-Path $vswhere) {
        $vs = & $vswhere -latest -products * -requires Microsoft.Component.MSBuild -find "MSBuild\**\Bin\MSBuild.exe" | Select-Object -First 1
        if ($vs) { $msbuild = $vs }
    }
    if (-not $msbuild) {
        # 回退：遍历常见 VS 安装目录
        $candidates = @()
        foreach ($ver in @("2022", "2019")) {
            foreach ($base in @("${env:ProgramFiles}\Microsoft Visual Studio\$ver", "${env:ProgramFiles(x86)}\Microsoft Visual Studio\$ver")) {
                if (Test-Path $base) {
                    $candidates += Get-ChildItem -Path $base -Filter "MSBuild.exe" -Recurse -ErrorAction SilentlyContinue | Where-Object { $_.FullName -match "\\Bin\\MSBuild.exe$" }
                }
            }
        }
        if ($candidates.Count -gt 0) { $msbuild = $candidates[0].FullName }
    }
    if (-not $msbuild) {
        Write-Host "  未找到 MSBuild，跳过编译（将使用现有产物）。" -ForegroundColor Yellow
        Write-Host "  若需自动编译，请在安装 VS 后重试，或用 -SkipBuild 并先在 VS 里手动 Release+x64 编译。" -ForegroundColor Yellow
    }
    else {
        Write-Host "  MSBuild: $msbuild"
        & $msbuild (Join-Path $Root "PrivacyReader.csproj") /p:Configuration=Release /p:Platform=x64 /t:Build /m /v:minimal
        if ($LASTEXITCODE -ne 0) { throw "编译失败，请检查 VS 错误列表。" }
    }
}

if (-not (Test-Path (Join-Path $ReleaseDir "PrivacyReader.exe"))) {
    throw "未找到 PrivacyReader.exe，请先在 VS 里以 Release+x64 编译。"
}

# ---------- 4. 打免安装 zip ----------
Write-Host "[3/6] 打免安装 zip ..."
$stage = Join-Path $env:TEMP ("prportable_" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Force -Path $DistDir | Out-Null
New-Item -ItemType Directory -Force -Path $stage | Out-Null
Copy-Item -Path (Join-Path $ReleaseDir "*") -Destination $stage -Recurse -Force
Get-ChildItem -Path $stage -Recurse -Include "*.pdb","*.xml","*.vshost.exe","*.vshost.exe.config" | Remove-Item -Force
Remove-Item (Join-Path $stage "PrivacyReader.application") -Force -ErrorAction SilentlyContinue
Remove-Item (Join-Path $stage "PrivacyReader.exe.manifest") -Force -ErrorAction SilentlyContinue
Remove-Item (Join-Path $stage "app.publish") -Recurse -Force -ErrorAction SilentlyContinue
$zip = Join-Path $DistDir ("PrivacyReader-" + $ver3 + ".zip")
if (Test-Path $zip) { Remove-Item $zip -Force }
Compress-Archive -Path (Join-Path $stage "*") -DestinationPath $zip -CompressionLevel Optimal
Remove-Item $stage -Recurse -Force
Write-Host "  OK: $zip"

# ---------- 5. 编译安装包 ----------
$installerExe = $null
if ($SkipInstaller) {
    Write-Host "[4/6] 跳过安装包编译" -ForegroundColor Yellow
}
else {
    Write-Host "[4/6] 编译安装包（Inno Setup）..."
    $iscc = $null
    foreach ($p in @("${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe", "${env:ProgramFiles}\Inno Setup 6\ISCC.exe", "${env:ProgramFiles(x86)}\Inno Setup 5\ISCC.exe")) {
        if (Test-Path $p) { $iscc = $p; break }
    }
    if (-not $iscc) {
        Write-Host "  未找到 Inno Setup 编译器(ISCC.exe)，跳过安装包编译。" -ForegroundColor Yellow
        Write-Host "  请安装 Inno Setup 6 后用其 GUI 打开 setup.iss 手动编译。" -ForegroundColor Yellow
    }
    else {
        Write-Host "  ISCC: $iscc"
        & $iscc (Join-Path $Root "setup.iss")
        if ($LASTEXITCODE -ne 0) { throw "安装包编译失败。" }
        $installerExe = Join-Path $Root ("installer\PrivacyReader-Setup-" + $ver3 + ".exe")
        if (Test-Path $installerExe) {
            Copy-Item $installerExe -Destination $DistDir -Force
            $installerExe = Join-Path $DistDir ("PrivacyReader-Setup-" + $ver3 + ".exe")
            Write-Host "  OK: $installerExe"
        }
    }
}

# ---------- 6. 生成 version.json ----------
Write-Host "[5/6] 生成 version.json ..."
$base = "https://raw.githubusercontent.com/$Repo/$Branch/$SubDir"
$json = @{
    version = $ver3
    url     = "$base/PrivacyReader-Setup-$ver3.exe"
    zipUrl  = "$base/PrivacyReader-$ver3.zip"
    notes   = "1. 更新说明写在这里`n2. 更新说明写在这里"
} | ConvertTo-Json
$jsonPath = Join-Path $RepoRoot "version.json"
Set-Content -Path $jsonPath -Value $json -Encoding UTF8
Copy-Item $jsonPath -Destination $DistDir -Force
Write-Host "  OK: $jsonPath"

# ---------- 汇总 ----------
Write-Host ""
Write-Host "============================================================" -ForegroundColor Green
Write-Host " 发版完成！请把 dist 目录下三个文件上传到 GitHub 仓库根目录：" -ForegroundColor Green
Write-Host "============================================================" -ForegroundColor Green
Write-Host "  1. $DistDir\PrivacyReader-Setup-$ver3.exe" -ForegroundColor White
Write-Host "  2. $DistDir\PrivacyReader-$ver3.zip" -ForegroundColor White
Write-Host "  3. $DistDir\version.json" -ForegroundColor White
Write-Host ""
Write-Host " 上传后，使用者打开程序（或点底部 🔄 图标）即可检测到 v$ver3 并自动更新。" -ForegroundColor Cyan
Write-Host " 记得确认 version.json 里的 notes 更新说明已填写。"
