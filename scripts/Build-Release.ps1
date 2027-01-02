param(
    [string]$Version = '1.2.2',
    [switch]$SkipTests
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

$repoRoot = Split-Path -Parent $PSScriptRoot
$distDir = Join-Path $repoRoot 'dist'
[IO.Directory]::CreateDirectory($distDir) | Out-Null

# 1. Verify UTF-8 BOM on all PS1 and XAML files for Windows PowerShell 5.1 compatibility
$bomFiles = @('界面.xaml','Planner.ps1','Enhancements.ps1','Features.ps1','DailyDigest.ps1','FeatureTests.ps1','Migration.ps1','Ocr.ps1')
foreach ($f in $bomFiles) {
    $path = Join-Path $repoRoot $f
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing required file: $f" }
    $bytes = [IO.File]::ReadAllBytes($path)
    if ($bytes.Length -lt 3 -or $bytes[0] -ne 239 -or $bytes[1] -ne 187 -or $bytes[2] -ne 191) {
        throw "UTF-8 BOM missing on $f (required by Windows PowerShell 5.1)"
    }
}
Write-Output 'OK: UTF-8 BOM verified on all scripts and XAML.'

# 2. Run automated self-test unless skipped
if (-not $SkipTests) {
    Write-Output 'Running Planner.ps1 -SelfTest...'
    $psExe = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    & $psExe -NoProfile -STA -ExecutionPolicy Bypass -File (Join-Path $repoRoot 'Planner.ps1') -SelfTest
    if ($LASTEXITCODE -ne 0) { throw "SelfTest failed with exit code $LASTEXITCODE" }
}

# 3. Package strictly whitelisted runtime files (never includes user data)
$releaseFiles = @(
    'Planner.ps1',
    'Enhancements.ps1',
    'Features.ps1',
    'DailyDigest.ps1',
    'FeatureTests.ps1',
    'Migration.ps1',
    'Ocr.ps1',
    '界面.xaml',
    '启动便签.vbs',
    '启动便签.bat',
    '明日便签.ico',
    '使用说明.md',
    'LICENSE'
)

$staging = Join-Path ([IO.Path]::GetTempPath()) ('TomorrowNote-Release-' + [guid]::NewGuid().ToString('N'))
$appDir = Join-Path $staging '明日便签'
$zipPath = Join-Path $distDir ("TomorrowNote-v$Version-Windows.zip")

try {
    [IO.Directory]::CreateDirectory($appDir) | Out-Null
    foreach ($file in $releaseFiles) {
        $srcFile = Join-Path $repoRoot $file
        if (-not (Test-Path -LiteralPath $srcFile -PathType Leaf)) { throw "Missing release file: $file" }
        Copy-Item -LiteralPath $srcFile -Destination (Join-Path $appDir $file) -Force
    }
    $quickGuide = @(
        '明日便签 (TomorrowNote) v' + $Version,
        '',
        '使用方式：',
        '1. 将整个「明日便签」文件夹解压到任意目录。',
        '2. 双击「启动便签.vbs」运行（若系统禁用 VBScript，可双击「启动便签.bat」）。',
        '3. 如遇 Windows 安全拦截提示，请先右键压缩包 → 属性 → 勾选「解除锁定」后再解压。',
        '',
        '所有计划、总结和图片均纯本地保存；日报仅在你手动刷新或主动开启时按需联网。'
    ) -join "`r`n"
    [IO.File]::WriteAllText((Join-Path $staging '快速开始.txt'), $quickGuide, (New-Object Text.UTF8Encoding($true)))

    if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
    [IO.Compression.ZipFile]::CreateFromDirectory($staging, $zipPath, [IO.Compression.CompressionLevel]::Optimal, $false)
    $sizeKB = [Math]::Round((Get-Item -LiteralPath $zipPath).Length / 1024, 1)
    Write-Output "Built clean release package: $zipPath ($sizeKB KB)"
} finally {
    if (Test-Path -LiteralPath $staging) { Remove-Item -LiteralPath $staging -Recurse -Force }
}
