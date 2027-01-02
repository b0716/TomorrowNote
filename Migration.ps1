param(
    [switch]$ImportPackage,
    [string]$Package,
    [string]$Target,
    [int]$WaitPid = 0,
    [switch]$NoLaunch,
    [switch]$Quiet
)

Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$script:migrationAppRoot = $PSScriptRoot

function Get-MigrationDataNames { @('计划数据.json','计划数据.json.bak','设置.json','总结图片','记录归档','每周回顾','每日备份','每日日报') }

function Copy-MigrationItem([string]$SourceRoot, [string]$DestinationRoot, [string]$Name) {
    $source = Join-Path $SourceRoot $Name
    if (-not (Test-Path -LiteralPath $source)) { return }
    [IO.Directory]::CreateDirectory($DestinationRoot) | Out-Null
    Copy-Item -LiteralPath $source -Destination (Join-Path $DestinationRoot $Name) -Recurse -Force
}

function Export-PlannerBackup([string]$Destination) {
    if (Get-Command Flush-PendingSave -ErrorAction SilentlyContinue) { Flush-PendingSave }
    if (Get-Command Save-PlannerSettings -ErrorAction SilentlyContinue) { Save-PlannerSettings }
    Save-Data
    if ($script:saveError) { throw '当前数据尚未保存成功，已取消备份。' }
    if (-not $Destination) {
        $dialog = New-Object Microsoft.Win32.SaveFileDialog
        $dialog.Title = '保存完整迁移包'
        $dialog.Filter = '明日便签完整备份 (*.zip)|*.zip'
        $dialog.FileName = '明日便签完整备份_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.zip'
        if (-not $dialog.ShowDialog($script:window)) { return $null }
        $Destination = $dialog.FileName
    }
    if ([IO.Path]::GetExtension($Destination) -ne '.zip') { $Destination += '.zip' }
    $temp = Join-Path ([IO.Path]::GetTempPath()) ('TomorrowNoteExport-' + [guid]::NewGuid().ToString('N'))
    $packageRoot = Join-Path $temp '明日便签'
    try {
        [IO.Directory]::CreateDirectory($packageRoot) | Out-Null
        foreach ($name in @('Planner.ps1','Enhancements.ps1','Features.ps1','DailyDigest.ps1','FeatureTests.ps1','Migration.ps1','Ocr.ps1','界面.xaml','启动便签.vbs','启动便签.bat','使用说明.md','明日便签.ico')) {
            Copy-MigrationItem $script:migrationAppRoot $packageRoot $name
        }
        Copy-Item -LiteralPath $script:dataFile -Destination (Join-Path $packageRoot '计划数据.json') -Force
        foreach ($name in Get-MigrationDataNames) {
            if ($name -ne '计划数据.json') { Copy-MigrationItem $script:root $packageRoot $name }
        }
        $manifest = [ordered]@{ format = 'TomorrowNotePortableBackup'; version = 1; exportedAt = (Get-Date).ToString('o'); appFolder = '明日便签'; dataFile = '计划数据.json' }
        [IO.File]::WriteAllText((Join-Path $temp 'manifest.json'), ($manifest | ConvertTo-Json), (New-Object Text.UTF8Encoding($true)))
        $instructions = '明日便签完整迁移包' + "`r`n`r`n" + '新电脑：解压整个压缩包，打开「明日便签」文件夹，双击「启动便签.vbs」。' + "`r`n" + '已有明日便签：在原便签底部点击「导入」，选择本压缩包。' + "`r`n`r`n" + '请保留整个「明日便签」文件夹，数据与图片都在其中。'
        [IO.File]::WriteAllText((Join-Path $temp '迁移说明.txt'), $instructions, (New-Object Text.UTF8Encoding($true)))
        if (Test-Path -LiteralPath $Destination) { Remove-Item -LiteralPath $Destination -Force }
        [IO.Compression.ZipFile]::CreateFromDirectory($temp, $Destination, [IO.Compression.CompressionLevel]::Optimal, $false)
        return $Destination
    } finally {
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
    }
}

function Start-PlannerImport {
    $dialog = New-Object Microsoft.Win32.OpenFileDialog
    $dialog.Title = '选择明日便签完整备份'
    $dialog.Filter = '明日便签完整备份 (*.zip)|*.zip'
    if (-not $dialog.ShowDialog($script:window)) { return }
    $answer = [Windows.MessageBox]::Show(('导入会用备份中的全部记录替换当前记录。' + "`n" + '当前数据会先保存到「导入前备份」文件夹，可以恢复。' + "`n`n" + '便签将自动关闭并重新打开。'), '导入完整备份', 'OKCancel', 'Information')
    if ($answer -ne 'OK') { return }
    if (Get-Command Flush-PendingSave -ErrorAction SilentlyContinue) { Flush-PendingSave }
    Save-Data
    if ($script:saveError) { [Windows.MessageBox]::Show('当前数据保存失败，已取消导入。', '明日便签') | Out-Null; return }
    $exe = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $migration = Join-Path $script:root 'Migration.ps1'
    $args = '-NoProfile -STA -ExecutionPolicy Bypass -File "' + $migration + '" -ImportPackage -Package "' + $dialog.FileName + '" -Target "' + $script:root + '" -WaitPid ' + $PID
    Start-Process -FilePath $exe -ArgumentList $args -WindowStyle Hidden
    $script:window.Close()
}

function Test-SafeArchive([IO.Compression.ZipArchive]$Archive, [string]$Staging) {
    $base = [IO.Path]::GetFullPath($Staging).TrimEnd('\') + '\'
    foreach ($entry in $Archive.Entries) {
        $resolved = [IO.Path]::GetFullPath((Join-Path $Staging $entry.FullName))
        if (-not $resolved.StartsWith($base, [StringComparison]::OrdinalIgnoreCase)) { throw '备份包包含不安全的文件路径。' }
    }
}

function Invoke-PlannerImport([string]$PackagePath, [string]$TargetRoot, [int]$ProcessId = 0, [switch]$SkipLaunch, [switch]$Silent) {
    if ($ProcessId -gt 0) { Wait-Process -Id $ProcessId -ErrorAction SilentlyContinue }
    if (-not (Test-Path -LiteralPath $PackagePath -PathType Leaf)) { throw '找不到所选备份文件。' }
    [IO.Directory]::CreateDirectory($TargetRoot) | Out-Null
    $staging = Join-Path ([IO.Path]::GetTempPath()) ('TomorrowNoteImport-' + [guid]::NewGuid().ToString('N'))
    $backupRoot = Join-Path $TargetRoot ('导入前备份\' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
    $changed = $false
    try {
        [IO.Directory]::CreateDirectory($staging) | Out-Null
        $zip = [IO.Compression.ZipFile]::OpenRead($PackagePath)
        try { Test-SafeArchive $zip $staging } finally { $zip.Dispose() }
        [IO.Compression.ZipFile]::ExtractToDirectory($PackagePath, $staging)
        $manifestPath = Join-Path $staging 'manifest.json'
        if (-not (Test-Path -LiteralPath $manifestPath)) { throw '这不是明日便签生成的完整备份。' }
        $manifest = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($manifest.format -ne 'TomorrowNotePortableBackup' -or [int]$manifest.version -ne 1) { throw '备份格式不受支持。' }
        $sourceRoot = Join-Path $staging ([string]$manifest.appFolder)
        $sourceData = Join-Path $sourceRoot '计划数据.json'
        if (-not (Test-Path -LiteralPath $sourceData)) { throw '备份中缺少计划数据。' }
        $parsed = Get-Content -LiteralPath $sourceData -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($null -eq $parsed -or $parsed -is [array] -or $parsed -is [string]) { throw '备份中的计划数据无效。' }
        [IO.Directory]::CreateDirectory($backupRoot) | Out-Null
        foreach ($name in Get-MigrationDataNames) { Copy-MigrationItem $TargetRoot $backupRoot $name }
        $changed = $true
        foreach ($name in Get-MigrationDataNames) {
            $current = Join-Path $TargetRoot $name
            if (Test-Path -LiteralPath $current) { Remove-Item -LiteralPath $current -Recurse -Force }
            Copy-MigrationItem $sourceRoot $TargetRoot $name
        }
        [IO.File]::WriteAllText((Join-Path $TargetRoot '最近导入记录.txt'), ("导入时间：{0}`r`n备份文件：{1}`r`n导入前数据：{2}" -f (Get-Date), $PackagePath, $backupRoot), (New-Object Text.UTF8Encoding($true)))
        if (-not $SkipLaunch) { Start-Process -FilePath (Join-Path $env:WINDIR 'System32\wscript.exe') -ArgumentList ('"' + (Join-Path $TargetRoot '启动便签.vbs') + '"') }
        if (-not $Silent) { Add-Type -AssemblyName PresentationFramework; [Windows.MessageBox]::Show('全部记录、图片和周回顾已导入。原数据已保存在：' + "`n" + $backupRoot, '明日便签') | Out-Null }
        return $backupRoot
    } catch {
        if ($changed -and (Test-Path -LiteralPath $backupRoot)) {
            foreach ($name in Get-MigrationDataNames) {
                $current = Join-Path $TargetRoot $name
                if (Test-Path -LiteralPath $current) { Remove-Item -LiteralPath $current -Recurse -Force }
                Copy-MigrationItem $backupRoot $TargetRoot $name
            }
        }
        if (-not $Silent) { Add-Type -AssemblyName PresentationFramework; [Windows.MessageBox]::Show('导入失败，当前数据已保留。' + "`n" + $_.Exception.Message, '明日便签') | Out-Null }
        throw
    } finally {
        if (Test-Path -LiteralPath $staging) { Remove-Item -LiteralPath $staging -Recurse -Force }
    }
}

if ($ImportPackage) {
    try { Invoke-PlannerImport -PackagePath $Package -TargetRoot $Target -ProcessId $WaitPid -SkipLaunch:$NoLaunch -Silent:$Quiet | Out-Null; exit 0 }
    catch { exit 1 }
}
