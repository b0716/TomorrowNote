param([switch]$SelfTest)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$script:root = $PSScriptRoot
$script:usedAppDataFallback = $false
if ($SelfTest) {
    $script:root = Join-Path ([IO.Path]::GetTempPath()) ('TomorrowNote-QA-' + [guid]::NewGuid().ToString('N'))
    [IO.Directory]::CreateDirectory($script:root) | Out-Null
} else {
    $probe = Join-Path $PSScriptRoot ('.write-probe-' + [guid]::NewGuid().ToString('N'))
    try {
        [IO.File]::WriteAllText($probe, 'ok')
        [IO.File]::Delete($probe)
    } catch {
        $script:root = Join-Path $env:LOCALAPPDATA 'TomorrowNote'
        [IO.Directory]::CreateDirectory($script:root) | Out-Null
        $script:usedAppDataFallback = $true
    }
}
if (-not $SelfTest) {
    $script:mutex = New-Object Threading.Mutex($false, 'Local\TomorrowNotePlanner')
    if (-not $script:mutex.WaitOne(0)) {
        try {
            $wake = [Threading.EventWaitHandle]::OpenExisting('Local\TomorrowNotePlanner_Wake')
            [void]$wake.Set()
            $wake.Dispose()
        } catch {
            [Windows.MessageBox]::Show('明日便签已经在运行，请查看桌面悬浮图标或右下角系统托盘。', '明日便签') | Out-Null
        }
        $script:mutex.Dispose()
        exit
    }
    $script:wakeEvent = New-Object Threading.EventWaitHandle($false, [Threading.EventResetMode]::AutoReset, 'Local\TomorrowNotePlanner_Wake')
}
$script:dataFile = Join-Path $script:root '计划数据.json'
$script:store = @{}
$script:loading = $false
$script:day = (Get-Date).ToString('yyyy-MM-dd')
$script:today = $script:day
$script:saveError = $null
function Get-Day([string]$key) {
    if (-not $script:store.ContainsKey($key)) { $script:store[$key] = @{ tasks = @(); summary = ''; summaryRich = ''; images = @(); draft = ''; draftStartTime = ''; draftEndTime = ''; draftRepeatWeekly = $false; draftRepeatDays = @(); taskOrder = @(); deleted = @() } }
    return $script:store[$key]
}
function Save-Data {
    try {
        $json = ConvertTo-Json -InputObject $script:store -Depth 10
        $temp = "$script:dataFile.tmp"
        [IO.File]::WriteAllText($temp, $json, (New-Object Text.UTF8Encoding($true)))
        if (Test-Path $script:dataFile) { Copy-Item -LiteralPath $script:dataFile -Destination "$script:dataFile.bak" -Force; Move-Item -LiteralPath $temp -Destination $script:dataFile -Force }
        else { [IO.File]::Move($temp, $script:dataFile) }

        $archive = Join-Path $script:root '记录归档'
        [IO.Directory]::CreateDirectory($archive) | Out-Null
        if ($null -eq $script:archiveHashes) { $script:archiveHashes = @{} }
        $archiveWrites = 0
        foreach ($key in $script:store.Keys) {
            $d = Get-Day $key
            if ($d.tasks.Count -eq 0 -and -not $d.summary -and -not $d.summaryRich -and -not $d.draft -and $d.deleted.Count -eq 0) { continue }
            $lines = @("# $key", '', '## 工作计划', '')
            foreach ($t in $d.tasks) {
                $mark = if ($t.done) { 'x' } else { ' ' }
                $suffix = if ($t.forwardedTo) { " （已接续至 $($t.forwardedTo)）" } else { '' }
                $timeSuffix = if ($t.startTime -and $t.endTime) { " · $($t.startTime)-$($t.endTime)" } else { '' }
                $repeatSuffix = if ($t.repeatWeekly) { ' · 每周' + ((@($t.repeatDays) | ForEach-Object { @('','一','二','三','四','五','六','日')[[int]$_] }) -join '、') } else { '' }
                $lines += "- [$mark] [$($t.priority)] $($t.text)$(if ($t.label) { " [$($t.label)]" })$suffix（$($t.startDate) 至 $($t.endDate)$repeatSuffix$timeSuffix）"
                foreach ($sub in @($t.subtasks)) {
                    if ($null -eq $sub -or -not $sub.text) { continue }
                    $sMark = if ($sub.done) { 'x' } else { ' ' }
                    $lines += "  - [$sMark] $($sub.text)"
                }
                if ($t.notes -and ([string]$t.notes).Trim()) {
                    $lines += ('  > 备注：' + (([string]$t.notes).Trim() -replace '\r?\n', ' / '))
                }
            }
            $lines += @('', '## 今日总结', '', [string]$d.summary)
            foreach ($img in $d.images) { $lines += @('', ('![总结截图](../' + ([string]$img).Replace('\','/') + ')')) }
            $lines += @('', '## 未添加的计划草稿', '', [string]$d.draft, '', '## 回收站', '')
            foreach ($t in $d.deleted) { $lines += "- $($t.text) （删除于 $($t.deletedAt)）" }
            $archiveFile = Join-Path $archive "$key.md"
            $archiveContent = $lines -join "`r`n"
            $needsWrite = $true
            if ($script:archiveHashes.ContainsKey($archiveFile)) {
                if ($script:archiveHashes[$archiveFile] -eq $archiveContent -and (Test-Path -LiteralPath $archiveFile)) { $needsWrite = $false }
            } elseif (Test-Path -LiteralPath $archiveFile) {
                try {
                    if ([IO.File]::ReadAllText($archiveFile) -eq $archiveContent) { $script:archiveHashes[$archiveFile] = $archiveContent; $needsWrite = $false }
                } catch { }
            }
            if ($needsWrite) {
                [IO.File]::WriteAllText($archiveFile, $archiveContent, (New-Object Text.UTF8Encoding($true)))
                $script:archiveHashes[$archiveFile] = $archiveContent
                $archiveWrites++
            }
        }
        $script:lastArchiveWriteCount = $archiveWrites
        $backupDir = Join-Path $script:root '每日备份'
        [IO.Directory]::CreateDirectory($backupDir) | Out-Null
        $snapshot = Join-Path $backupDir ((Get-Date -Format 'yyyy-MM-dd') + '.json')
        if (-not (Test-Path -LiteralPath $snapshot)) { [IO.File]::WriteAllText($snapshot, $json, (New-Object Text.UTF8Encoding($true))) }
        $script:saveError = $null
        if ($script:status) { $script:status.Text = '已自动保存 · ' + (Get-Date -Format 'HH:mm') }
        if (-not $SelfTest -and (Get-Command Write-DueWeeks -ErrorAction SilentlyContinue)) { Write-DueWeeks (Get-Date) }
    } catch {
        $script:saveError = $_.Exception.Message
        if ($script:status) { $script:status.Text = '保存失败，请勿关闭：' + $script:saveError }
    }
}
if (Test-Path $script:dataFile) {
    try {
        $obj = Get-Content -LiteralPath $script:dataFile -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($null -eq $obj -or $obj -is [array] -or $obj -is [string]) { throw '无效的数据格式' }
        foreach ($p in $obj.PSObject.Properties) {
            $tasks = @($p.Value.tasks | ForEach-Object { @{ id = [string]$_.id; text = [string]$_.text; done = [bool]$_.done; forwardedTo = [string]$_.forwardedTo; sourceId = [string]$_.sourceId; startDate = [string]$_.startDate; endDate = [string]$_.endDate; startTime = [string]$_.startTime; endTime = [string]$_.endTime; priority = [string]$_.priority; label = [string]$_.label; completedAt = [string]$_.completedAt; completionEstimated = [bool]$_.completionEstimated; remindedFor = [string]$_.remindedFor; repeatWeekly = [bool]$_.repeatWeekly; repeatDays = @($_.repeatDays | ForEach-Object { [int]$_ }); completedDates = @($_.completedDates | ForEach-Object { [string]$_ }); notes = [string]$_.notes; subtasks = @($_.subtasks | Where-Object { $null -ne $_ } | ForEach-Object { @{ id = [string]$_.id; text = [string]$_.text; done = [bool]$_.done } }) } })
            $script:store[$p.Name] = @{ tasks = $tasks; summary = [string]$p.Value.summary; summaryRich = [string]$p.Value.summaryRich; images = @($p.Value.images | Where-Object { $_ }); draft = [string]$p.Value.draft; taskOrder = @($p.Value.taskOrder); sharedTaskOrder = @($p.Value.sharedTaskOrder); sharedOrderRevision = [long]$p.Value.sharedOrderRevision; draftStart = [string]$p.Value.draftStart; draftEnd = [string]$p.Value.draftEnd; draftStartTime = [string]$p.Value.draftStartTime; draftEndTime = [string]$p.Value.draftEndTime; draftPriority = [string]$p.Value.draftPriority; draftLabel = [string]$p.Value.draftLabel; draftRepeatWeekly = [bool]$p.Value.draftRepeatWeekly; draftRepeatDays = @($p.Value.draftRepeatDays | ForEach-Object { [int]$_ }); deleted = @($p.Value.deleted | Where-Object { $null -ne $_ } | ForEach-Object { @{ id = [string]$_.id; text = [string]$_.text; done = [bool]$_.done; deletedAt = [string]$_.deletedAt; forwardedTo = [string]$_.forwardedTo; sourceId = [string]$_.sourceId; startDate = [string]$_.startDate; endDate = [string]$_.endDate; startTime = [string]$_.startTime; endTime = [string]$_.endTime; priority = [string]$_.priority; label = [string]$_.label; completedAt = [string]$_.completedAt; completionEstimated = [bool]$_.completionEstimated; remindedFor = [string]$_.remindedFor; repeatWeekly = [bool]$_.repeatWeekly; repeatDays = @($_.repeatDays | ForEach-Object { [int]$_ }); completedDates = @($_.completedDates | ForEach-Object { [string]$_ }); notes = [string]$_.notes; subtasks = @($_.subtasks | Where-Object { $null -ne $_ } | ForEach-Object { @{ id = [string]$_.id; text = [string]$_.text; done = [bool]$_.done } }) } }) }
        }
    } catch {
        [Windows.MessageBox]::Show('计划文件无法读取。为保护原记录，程序不会覆盖它。请保留计划数据.json 和 .bak 文件。' + "`n" + $_.Exception.Message, '明日便签') | Out-Null
        exit 1
    }
}
[xml]$xaml = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '界面.xaml'))
$reader = New-Object Xml.XmlNodeReader $xaml
$script:window = [Windows.Markup.XamlReader]::Load($reader)
foreach ($name in @('Pin','LockPos','PrevDay','NextDayBtn','OpenSearch','GoToday','Date','DateLabel','Tabs','ProgressText','Progress','ShowTodayComposer','TodayComposerPanel','HideTodayComposer','TodayOptions','AddToday','TodayInput','TodayFilterBar','TodayList','Summary','TomorrowLabel','ShowTomorrowComposer','TomorrowComposerPanel','HideTomorrowComposer','TomorrowOptions','AddTomorrow','TomorrowInput','TomorrowFilterBar','TomorrowList','DigestTab','DigestSubtitle','RefreshDigest','DigestSettings','DigestFilterBar','DigestList','Status','DragArea','Close','Minimize','OpenArchive','Recycle','InsertImage','ImportSchedule','PasteSchedule','TodayPriority','TodayStart','TodayStartTime','TodayEnd','TodayEndTime','TodayRepeatWeekly','TodayRepeatMon','TodayRepeatTue','TodayRepeatWed','TodayRepeatThu','TodayRepeatFri','TodayRepeatSat','TodayRepeatSun','TomorrowPriority','TomorrowStart','TomorrowStartTime','TomorrowEnd','TomorrowEndTime','TomorrowRepeatWeekly','TomorrowRepeatMon','TomorrowRepeatTue','TomorrowRepeatWed','TomorrowRepeatThu','TomorrowRepeatFri','TomorrowRepeatSat','TomorrowRepeatSun','Weekly','Reminder','ExportBackup','ImportBackup','SummaryBold','SummaryItalic','SummaryUnderline','SummaryFontSize','SummaryColor','SummaryLeft','SummaryCenter','SummaryRight')) {
    Set-Variable -Scope Script -Name $name -Value $window.FindName($name)
}
function Initialize-DatePickerVisual($picker) {
    if (-not $picker) { return }
    $picker.Template = $script:window.FindResource('PlannerDatePickerTemplate')
    $picker.ApplyTemplate() | Out-Null
    $box = $picker.Template.FindName('PART_TextBox', $picker)
    if ($box) { $box.VerticalContentAlignment = 'Center'; $box.Padding = '6,0'; $box.Height = 30 }
    $button = $picker.Template.FindName('PART_Button', $picker)
    if ($button) {
        $button.Template = $script:window.FindResource('PlannerDatePickerButtonTemplate')
        $button.Background = [Windows.Media.Brushes]::Transparent
        $button.BorderThickness = 0
        $button.Padding = '2,1'
        $button.Width = 28
        $button.Height = 27
        $button.Content = [Windows.Markup.XamlReader]::Parse('<Path xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" Width="16" Height="16" Stretch="Uniform" Stroke="#56816D" StrokeThickness="1.5" StrokeStartLineCap="Round" StrokeEndLineCap="Round" Data="M3,4 L15,4 Q17,4 17,6 L17,16 Q17,18 15,18 L3,18 Q1,18 1,16 L1,6 Q1,4 3,4 M1,8 L17,8 M5,1 L5,6 M13,1 L13,6 M5,11 L7,11 M11,11 L13,11 M5,14 L7,14"/>')
        $button.FontFamily = 'Segoe UI Symbol'
        $button.FontSize = 15
        $button.Foreground = [Windows.Media.BrushConverter]::new().ConvertFromString('#6C8B74')
        $button.ToolTip = '打开日历'
    }
}
function Test-IsDescendantOf($source, $ancestor) {
    $current = $source
    while ($null -ne $current) {
        if ([Object]::ReferenceEquals($current, $ancestor)) { return $true }
        if ($current -is [Windows.Media.Visual] -or $current -is [Windows.Media.Media3D.Visual3D]) {
            $parent = [Windows.Media.VisualTreeHelper]::GetParent($current)
            if ($null -eq $parent) { $parent = [Windows.LogicalTreeHelper]::GetParent($current) }
            $current = $parent
        } elseif ($current -is [Windows.DependencyObject]) {
            $current = [Windows.LogicalTreeHelper]::GetParent($current)
        } else {
            break
        }
    }
    return $false
}
function Clear-TaskEditFocus {
    $focused = [Windows.Input.Keyboard]::FocusedElement
    if ($focused -is [Windows.Controls.TextBox] -and $focused.Tag -eq 'TaskTitleEdit') {
        $scope = [Windows.Input.FocusManager]::GetFocusScope($focused)
        if ($scope) { [Windows.Input.FocusManager]::SetFocusedElement($scope, $null) }
        [Windows.Input.Keyboard]::ClearFocus()
    }
}
function Next-Day { return ([datetime]::ParseExact($script:day, 'yyyy-MM-dd', $null)).AddDays(1).ToString('yyyy-MM-dd') }
function Set-ComposerOpen([string]$prefix, [bool]$isOpen) {
    $panel = $script:window.FindName($prefix + 'ComposerPanel')
    $show = $script:window.FindName('Show' + $prefix + 'Composer')
    if (-not $panel -or -not $show) { return }
    $panel.Visibility = if ($isOpen) { 'Visible' } else { 'Collapsed' }
    $show.Visibility = if ($isOpen) { 'Collapsed' } else { 'Visible' }
    if ($isOpen) {
        $options = $script:window.FindName($prefix + 'Options')
        if ($options) { $options.IsExpanded = $true }
    }
}
function Get-SummaryRange {
    return New-Object Windows.Documents.TextRange($script:Summary.Document.ContentStart, $script:Summary.Document.ContentEnd)
}
function Save-Summary {
    if ($script:loading) { return }
    try {
        $range = Get-SummaryRange
        $memory = New-Object IO.MemoryStream
        try {
            $range.Save($memory, [Windows.DataFormats]::XamlPackage)
            $d = Get-Day $script:day
            $d.summaryRich = [Convert]::ToBase64String($memory.ToArray())
            $d.summary = $range.Text.TrimEnd([char[]]"`r`n")
        } finally { $memory.Dispose() }
        Save-Data
    } catch {
        $script:saveError = $_.Exception.Message
        $script:status.Text = '总结保存失败，请勿关闭：' + $script:saveError
    }
}
function Load-Summary {
    $d = Get-Day $script:day
    $doc = New-Object Windows.Documents.FlowDocument
    $doc.PagePadding = '0'
    $script:Summary.Document = $doc
    $range = Get-SummaryRange
    if ($d.summaryRich) {
        $memory = New-Object IO.MemoryStream(,[Convert]::FromBase64String($d.summaryRich))
        try { $range.Load($memory, [Windows.DataFormats]::XamlPackage) } finally { $memory.Dispose() }
    } else { $range.Text = [string]$d.summary }
}
function Insert-SummaryBitmap($bitmap) {
    if (-not $bitmap) { return }
    # Keep an original PNG as well as embedding the image in the saved document.
    $relative = '总结图片/' + $script:day + '/' + [guid]::NewGuid().ToString('N') + '.png'
    $path = Join-Path $script:root $relative
    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path)) | Out-Null
    $png = New-Object Windows.Media.Imaging.PngBitmapEncoder
    $png.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bitmap))
    $file = [IO.File]::Create($path)
    try { $png.Save($file) } finally { $file.Dispose() }
    $d = Get-Day $script:day
    $d.images = @($d.images) + $relative
    $script:loading = $true
    try {
        $img = New-Object Windows.Controls.Image
        $img.Source = $bitmap
        $img.Width = [Math]::Min(290, $bitmap.PixelWidth)
        $img.Stretch = 'Uniform'; $img.Margin = '0,8,0,8'
        $img.ToolTip = '截图已随总结保存'
        $inline = New-Object Windows.Documents.InlineUIContainer($img, $script:Summary.CaretPosition)
        $script:Summary.CaretPosition = $inline.ElementEnd
        $script:Summary.CaretPosition.InsertTextInRun("`r`n")
    } finally { $script:loading = $false }
    Save-Summary
    $script:Summary.Focus() | Out-Null
}
function Import-SummaryImage([string]$path) {
    $bitmap = New-Object Windows.Media.Imaging.BitmapImage
    $bitmap.BeginInit()
    $bitmap.CacheOption = 'OnLoad'
    $bitmap.UriSource = New-Object Uri($path, [UriKind]::Absolute)
    $bitmap.EndInit(); $bitmap.Freeze()
    Insert-SummaryBitmap $bitmap
}
function Handle-SummaryPaste($data, $event) {
    try {
        if ($data.GetDataPresent([Windows.DataFormats]::Bitmap)) {
            $event.CancelCommand()
            Insert-SummaryBitmap ($data.GetData([Windows.DataFormats]::Bitmap))
        } elseif ($data.GetDataPresent([Windows.DataFormats]::FileDrop)) {
            $event.CancelCommand()
            foreach ($path in $data.GetData([Windows.DataFormats]::FileDrop)) {
                if ([IO.Path]::GetExtension($path) -match '^\.(png|jpe?g|bmp|gif|tiff?)$') { Import-SummaryImage $path }
            }
        } elseif ($data.GetDataPresent([Windows.DataFormats]::UnicodeText)) {
            $event.FormatToApply = [Windows.DataFormats]::UnicodeText
        }
    } catch { $script:status.Text = '无法插入图片：' + $_.Exception.Message }
}
function Get-SummarySelection {
    $current = $script:Summary.Selection
    if ($current -and $current.Start.CompareTo($current.End) -ne 0) {
        $script:summarySelectionStart = $current.Start
        $script:summarySelectionEnd = $current.End
        $script:summarySelectionStartOffset = $script:Summary.Document.ContentStart.GetOffsetToPosition($current.Start)
        $script:summarySelectionEndOffset = $script:Summary.Document.ContentStart.GetOffsetToPosition($current.End)
        return $current
    }
    if ($null -ne $script:summarySelectionStartOffset -and $null -ne $script:summarySelectionEndOffset) {
        try {
            $start = $script:Summary.Document.ContentStart.GetPositionAtOffset($script:summarySelectionStartOffset, [System.Windows.Documents.LogicalDirection]::Forward)
            $end = $script:Summary.Document.ContentStart.GetPositionAtOffset($script:summarySelectionEndOffset, [System.Windows.Documents.LogicalDirection]::Forward)
            return New-Object Windows.Documents.TextRange($start, $end)
        } catch { }
    }
    if ($script:summarySelectionStart -and $script:summarySelectionEnd) {
        try { return New-Object Windows.Documents.TextRange($script:summarySelectionStart, $script:summarySelectionEnd) } catch { }
    }
    return $current
}
function Toggle-SummaryStyle([string]$kind) {
    try {
        $range = Get-SummarySelection
        if ($range -and $range.Start.CompareTo($range.End) -ne 0) {
            if ($kind -eq 'Bold') {
                $old = $range.GetPropertyValue([Windows.Documents.TextElement]::FontWeightProperty); $value = if ($old -eq [Windows.FontWeights]::Bold) { [Windows.FontWeights]::Normal } else { [Windows.FontWeights]::Bold }
                $range.ApplyPropertyValue([Windows.Documents.TextElement]::FontWeightProperty, $value)
            } elseif ($kind -eq 'Italic') {
                $old = $range.GetPropertyValue([Windows.Documents.TextElement]::FontStyleProperty); $value = if ($old -eq [Windows.FontStyles]::Italic) { [Windows.FontStyles]::Normal } else { [Windows.FontStyles]::Italic }
                $range.ApplyPropertyValue([Windows.Documents.TextElement]::FontStyleProperty, $value)
            } else {
                [Windows.Documents.EditingCommands]::ToggleUnderline.Execute($null, $script:Summary)
            }
            Save-Summary
        } else {
            $command = if ($kind -eq 'Bold') { [Windows.Documents.EditingCommands]::ToggleBold } elseif ($kind -eq 'Italic') { [Windows.Documents.EditingCommands]::ToggleItalic } else { [Windows.Documents.EditingCommands]::ToggleUnderline }
            $command.Execute($null, $script:Summary)
        }
        $script:Summary.Focus() | Out-Null
    } catch { $script:status.Text = '请先选中要格式化的文字。' }
}
function Apply-SummaryProperty([Windows.DependencyProperty]$property, $value) {
    try {
        if ($script:loading -or $null -eq $value) { return }
        $range = Get-SummarySelection
        if ($range -and $range.Start.CompareTo($range.End) -ne 0) {
            $range.ApplyPropertyValue($property, $value)
            Save-Summary
        }
        $script:Summary.Focus() | Out-Null
    } catch { Write-Output ('Format property error: ' + $_.Exception.Message); $script:status.Text = '当前选择无法应用格式。' }
}
function Set-SummaryAlignment([Windows.TextAlignment]$alignment) {
    try {
        (Get-SummarySelection).ApplyPropertyValue([Windows.Documents.Paragraph]::TextAlignmentProperty, $alignment)
        Save-Summary; $script:Summary.Focus() | Out-Null
    } catch { $script:status.Text = '当前段落无法调整对齐方式。' }
}
$script:SummaryBold.Add_Click({ Toggle-SummaryStyle 'Bold' })
$script:SummaryItalic.Add_Click({ Toggle-SummaryStyle 'Italic' })
$script:SummaryUnderline.Add_Click({ Toggle-SummaryStyle 'Underline' })
$script:SummaryLeft.Add_Click({ Set-SummaryAlignment ([Windows.TextAlignment]::Left) })
$script:SummaryCenter.Add_Click({ Set-SummaryAlignment ([Windows.TextAlignment]::Center) })
$script:SummaryRight.Add_Click({ Set-SummaryAlignment ([Windows.TextAlignment]::Right) })
$script:SummaryFontSize.Add_SelectionChanged({
    try { if (-not $script:loading -and $script:SummaryFontSize.SelectedItem -and $script:SummaryFontSize.SelectedItem.Tag) { Apply-SummaryProperty ([Windows.Documents.TextElement]::FontSizeProperty) ([double]$script:SummaryFontSize.SelectedItem.Tag) } } catch { $script:status.Text = '字号暂时无法应用，请先选中文字。' }
})
$script:SummaryColor.Add_SelectionChanged({
    try { if (-not $script:loading -and $script:SummaryColor.SelectedItem -and $script:SummaryColor.SelectedItem.Tag) { Apply-SummaryProperty ([Windows.Documents.TextElement]::ForegroundProperty) ([Windows.Media.BrushConverter]::new().ConvertFromString([string]$script:SummaryColor.SelectedItem.Tag)) } } catch { $script:status.Text = '颜色暂时无法应用，请先选中文字。' }
})
$script:Summary.Add_PreviewKeyDown({
    $mods = [Windows.Input.Keyboard]::Modifiers
    if ($mods -band [Windows.Input.ModifierKeys]::Control) {
        if ($_.Key -eq 'B' -and -not ($mods -band [Windows.Input.ModifierKeys]::Shift)) { Toggle-SummaryStyle 'Bold'; $_.Handled = $true }
        elseif ($_.Key -eq 'I' -and -not ($mods -band [Windows.Input.ModifierKeys]::Shift)) { Toggle-SummaryStyle 'Italic'; $_.Handled = $true }
        elseif ($_.Key -eq 'U' -and -not ($mods -band [Windows.Input.ModifierKeys]::Shift)) { Toggle-SummaryStyle 'Underline'; $_.Handled = $true }
        elseif ($_.Key -eq 'L' -and -not ($mods -band [Windows.Input.ModifierKeys]::Shift)) { Set-SummaryAlignment ([Windows.TextAlignment]::Left); $_.Handled = $true }
        elseif ($_.Key -eq 'E' -and -not ($mods -band [Windows.Input.ModifierKeys]::Shift)) { Set-SummaryAlignment ([Windows.TextAlignment]::Center); $_.Handled = $true }
        elseif ($_.Key -eq 'R' -and -not ($mods -band [Windows.Input.ModifierKeys]::Shift)) { Set-SummaryAlignment ([Windows.TextAlignment]::Right); $_.Handled = $true }
    }
})
$script:Summary.Add_SelectionChanged({
    if (-not $script:loading -and $script:Summary.Selection.Start.CompareTo($script:Summary.Selection.End) -ne 0) {
        $script:summarySelectionStart = $script:Summary.Selection.Start
        $script:summarySelectionEnd = $script:Summary.Selection.End
    }
})
function Refresh-View {
    $script:loading = $true
    $dateValue = [datetime]::ParseExact($script:day, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
    $script:DateLabel.Text = $dateValue.ToString('M月d日 dddd', [Globalization.CultureInfo]::GetCultureInfo('zh-CN')) + $(if ($script:day -eq (Get-Date -Format 'yyyy-MM-dd')) { ' · 今天' } else { ' · 历史 / 预览' })
    Load-Summary
    Set-Composer 'Today' $script:day
    Set-Composer 'Tomorrow' (Next-Day)
    $script:TodayInput.Text = (Get-Day $script:day).draft
    $script:TomorrowInput.Text = (Get-Day (Next-Day)).draft
    if ($script:TodayInput.Text) { Set-ComposerOpen 'Today' $true }
    if ($script:TomorrowInput.Text) { Set-ComposerOpen 'Tomorrow' $true }
    $script:TomorrowLabel.Text = (Next-Day) + ' 的计划，会在那一天自动显示。'
    Draw-Tasks $script:TodayList $script:day
    Draw-Tasks $script:TomorrowList (Next-Day)
    if (Get-Command Draw-DailyDigest -ErrorAction SilentlyContinue) { Draw-DailyDigest $script:day }
    Update-Progress
    $script:loading = $false
}
. (Join-Path $PSScriptRoot 'Enhancements.ps1')
. (Join-Path $PSScriptRoot 'Features.ps1')
. (Join-Path $PSScriptRoot 'DailyDigest.ps1')
. (Join-Path $PSScriptRoot 'Migration.ps1')
. (Join-Path $PSScriptRoot 'Ocr.ps1')
Load-PlannerSettings | Out-Null
Initialize-SaveDebounce
Apply-WindowLayout
Apply-DigestTabVisibility
foreach ($name in 'Date','TodayStart','TodayEnd','TomorrowStart','TomorrowEnd') { Initialize-DatePickerVisual $script:window.FindName($name) }
foreach ($name in 'TodayPriority','TomorrowPriority','TodayStartTime','TodayEndTime','TomorrowStartTime','TomorrowEndTime') {
    $combo = $script:window.FindName($name)
    if ($combo) { $combo.VerticalContentAlignment = 'Center' }
}
foreach ($prefix in @('Today','Tomorrow')) {
    Initialize-TimePicker $script:window.FindName($prefix + 'StartTime')
    Initialize-TimePicker $script:window.FindName($prefix + 'EndTime')
    $labelPicker = $script:window.FindName($prefix + 'LabelPicker')
    Initialize-LabelPicker $labelPicker ''
    $labelPicker.Add_SelectionChanged({
        Set-LabelAppearance $labelPicker ([string]$labelPicker.SelectedItem)
        if (-not $script:loading) { Save-Composer $prefix (Get-ComposerDay $prefix) }
    }.GetNewClosure())
    $script:window.FindName($prefix + 'Priority').ItemsSource = @('高','普通','低')
    $script:window.FindName($prefix + 'Priority').Add_SelectionChanged({
        Save-Composer $prefix (Get-ComposerDay $prefix)
    }.GetNewClosure())
    $repeatToggle = $script:window.FindName($prefix + 'RepeatWeekly')
    $repeatToggle.Add_Click({
        $enabled = [bool]$repeatToggle.IsChecked
        $days = @(Get-SelectedRepeatDays $prefix)
        if ($enabled -and -not $days.Count) {
            $startPicker = $script:window.FindName($prefix + 'Start')
            if ($startPicker.SelectedDate) { $days = @(Get-IsoWeekday $startPicker.SelectedDate) }
        }
        if ($enabled) {
            $startPicker = $script:window.FindName($prefix + 'Start'); $endPicker = $script:window.FindName($prefix + 'End')
            if ($startPicker.SelectedDate -and $endPicker.SelectedDate -and $endPicker.SelectedDate -le $startPicker.SelectedDate) { $endPicker.SelectedDate = $startPicker.SelectedDate.AddDays(126) }
        }
        Set-RepeatControls $prefix $enabled $days
        Save-Composer $prefix (Get-ComposerDay $prefix)
    }.GetNewClosure())
    foreach ($repeatDay in @(Get-RepeatDayControls $prefix)) {
        $repeatDay.Add_Click({ Save-Composer $prefix (Get-ComposerDay $prefix) }.GetNewClosure())
    }
    foreach ($suffix in @('Start','End')) {
        $script:window.FindName($prefix + $suffix).Add_SelectedDateChanged({
            Save-Composer $prefix (Get-ComposerDay $prefix)
        }.GetNewClosure())
    }
    foreach ($suffix in @('StartTime','EndTime')) {
        $timeControl = $script:window.FindName($prefix + $suffix)
        if ($timeControl -is [Windows.Controls.ComboBox]) {
            $timeControl.Add_SelectionChanged({
                Save-Composer $prefix (Get-ComposerDay $prefix)
            }.GetNewClosure())
        } else {
            $timeControl.Add_TextChanged({
                Save-Composer $prefix (Get-ComposerDay $prefix)
            }.GetNewClosure())
        }
    }
}
$script:ShowTodayComposer.Add_Click({ Set-ComposerOpen 'Today' $true; $script:TodayInput.Focus() | Out-Null })
$script:HideTodayComposer.Add_Click({ Set-ComposerOpen 'Today' $false })
$script:ShowTomorrowComposer.Add_Click({ Set-ComposerOpen 'Tomorrow' $true; $script:TomorrowInput.Focus() | Out-Null })
$script:HideTomorrowComposer.Add_Click({ Set-ComposerOpen 'Tomorrow' $false })
$script:Weekly.Add_Click({ Show-Week })
$script:ExportBackup.Add_Click({
    try {
        $saved = Export-PlannerBackup
        if ($saved) { $script:status.Text = '完整迁移包已保存：' + [IO.Path]::GetFileName($saved) }
    } catch { [Windows.MessageBox]::Show('备份失败：' + $_.Exception.Message, '明日便签') | Out-Null }
})
$script:ImportBackup.Add_Click({ Start-PlannerImport })
$script:DragArea.Add_MouseLeftButtonDown({
    if ($script:settings -and $script:settings.windowLocked) { return }
    if ($_.OriginalSource -is [Windows.Controls.TextBlock] -or $_.OriginalSource -is [Windows.Controls.Border] -or $_.OriginalSource -is [Windows.Controls.Grid]) {
        try { $script:window.DragMove(); Request-SaveWindowBounds } catch { }
    }
})
$script:window.Add_LocationChanged({ Request-SaveWindowBounds })
$script:window.Add_SizeChanged({ Request-SaveWindowBounds })
$script:Close.Add_Click({ $script:window.Close() })
$script:Minimize.Add_Click({ Hide-ToMiniIcon })
$script:window.Add_StateChanged({
    if (-not $SelfTest -and $script:window.WindowState -eq 'Minimized' -and -not $script:isHiddenToIcon) {
        $script:window.WindowState = 'Normal'
        Hide-ToMiniIcon
    }
})
$script:OpenArchive.Add_Click({
    Flush-PendingSave
    Save-Data
    $path = Join-Path $script:root '记录归档'
    Start-Process explorer.exe -ArgumentList ('"' + $path + '"')
})
function Restore-Deleted {
    $all = @(foreach ($key in $script:store.Keys) { foreach ($t in (Get-Day $key).deleted) { @{ key = $key; task = $t } } })
    $last = $all | Sort-Object { $_.task.deletedAt } -Descending | Select-Object -First 1
    if (-not $last) { $script:status.Text = '回收站为空，没有需要恢复的计划。'; return }
    $d = Get-Day $last.key
    $d.deleted = @($d.deleted | Where-Object { $_.id -ne $last.task.id })
    $d.tasks = @($d.tasks) + $last.task
    Save-Data
    $script:Date.SelectedDate = [datetime]::ParseExact($last.key, 'yyyy-MM-dd', $null)
    Refresh-View
    $script:status.Text = '已恢复至 ' + $last.key + ' · 可再次点击恢复更早的删除'
}
$script:Recycle.ToolTip = '恢复最近删除的一项；关闭后重新打开也能恢复'
$script:Recycle.Add_Click({ Restore-Deleted })
$script:TodayInput.Add_TextChanged({ if (-not $script:loading) { (Get-Day $script:day).draft = $script:TodayInput.Text; Request-DebouncedSave } })
$script:TomorrowInput.Add_TextChanged({ if (-not $script:loading) { (Get-Day (Next-Day)).draft = $script:TomorrowInput.Text; Request-DebouncedSave } })
$script:TodayInput.Add_LostKeyboardFocus({ Flush-PendingSave })
$script:TomorrowInput.Add_LostKeyboardFocus({ Flush-PendingSave })
$script:Pin.Add_Click({ Set-WindowTopmost ([bool]$script:Pin.IsChecked) })
$script:LockPos.Add_Click({ Set-WindowLocked ([bool]$script:LockPos.IsChecked) })
$script:PrevDay.Add_Click({ if ($script:Date.SelectedDate) { $script:Date.SelectedDate = $script:Date.SelectedDate.AddDays(-1) } })
$script:NextDayBtn.Add_Click({ if ($script:Date.SelectedDate) { $script:Date.SelectedDate = $script:Date.SelectedDate.AddDays(1) } })
$script:OpenSearch.Add_Click({ Show-SearchDialog })
$script:GoToday.Add_Click({ $script:Date.SelectedDate = (Get-Date).Date })
$script:Date.Add_SelectedDateChanged({
    if ($script:Date.SelectedDate) {
        Flush-PendingSave
        $script:day = $script:Date.SelectedDate.ToString('yyyy-MM-dd')
        Refresh-View
    }
})
$script:Summary.Add_TextChanged({ if (-not $script:loading) { Request-DebouncedSave -IncludeSummary } })
$script:Summary.Add_LostKeyboardFocus({ Flush-PendingSave })
[Windows.DataObject]::AddPastingHandler($script:Summary, [Windows.DataObjectPastingEventHandler]{ param($sender, $eventArgs) Handle-SummaryPaste $eventArgs.DataObject $eventArgs })
$script:InsertImage.Add_Click({
    $dialog = New-Object Microsoft.Win32.OpenFileDialog
    $dialog.Title = '选择要放入总结的图片'
    $dialog.Filter = '图片|*.png;*.jpg;*.jpeg;*.bmp;*.gif;*.tif;*.tiff'
    $dialog.Multiselect = $true
    if ($dialog.ShowDialog($script:window)) {
        try { foreach ($path in $dialog.FileNames) { Import-SummaryImage $path } }
        catch { $script:status.Text = '无法插入图片：' + $_.Exception.Message }
    }
})
$script:ImportSchedule.Add_Click({ Start-ScheduleImport })
$script:PasteSchedule.Add_Click({ Start-ScheduleImport -FromClipboard })
$script:RefreshDigest.Add_Click({ Start-DailyDigestRefresh })
$script:DigestSettings.Add_Click({ Show-DigestSettings })
$script:Tabs.Add_SelectionChanged({
    if ($script:DigestTab -and $script:Tabs.SelectedItem -eq $script:DigestTab) {
        Sync-DailyDigestIfChanged
    }
})
$script:window.Add_Activated({
    if ($script:DigestTab -and $script:Tabs.SelectedItem -eq $script:DigestTab) {
        Sync-DailyDigestIfChanged
    }
})
$script:AddToday.Add_Click({ Add-Task $script:TodayInput $script:day })
$script:AddTomorrow.Add_Click({ Add-Task $script:TomorrowInput (Next-Day) })
$script:TodayInput.Add_KeyDown({ if ($_.Key -eq 'Return') { Add-Task $script:TodayInput $script:day; $_.Handled = $true } })
$script:TomorrowInput.Add_KeyDown({ if ($_.Key -eq 'Return') { Add-Task $script:TomorrowInput (Next-Day); $_.Handled = $true } })
$script:window.Add_PreviewMouseDown({
    $focused = [Windows.Input.Keyboard]::FocusedElement
    if ($focused -is [Windows.Controls.TextBox] -and $focused.Tag -eq 'TaskTitleEdit' -and -not (Test-IsDescendantOf $_.OriginalSource $focused)) {
        Clear-TaskEditFocus
    }
})
$script:window.Add_PreviewKeyDown({
    $mods = [Windows.Input.Keyboard]::Modifiers
    if ($_.Key -eq 'F' -and ($mods -band [Windows.Input.ModifierKeys]::Control)) {
        Show-SearchDialog; $_.Handled = $true; return
    }
    if (($mods -band [Windows.Input.ModifierKeys]::Alt) -and -not ($_.OriginalSource -is [Windows.Controls.TextBox]) -and -not $script:Summary.IsKeyboardFocusWithin) {
        $altKey = if ($_.Key -eq 'System') { $_.SystemKey } else { $_.Key }
        if ($altKey -eq 'Left' -and $script:Date.SelectedDate) { $script:Date.SelectedDate = $script:Date.SelectedDate.AddDays(-1); $_.Handled = $true; return }
        if ($altKey -eq 'Right' -and $script:Date.SelectedDate) { $script:Date.SelectedDate = $script:Date.SelectedDate.AddDays(1); $_.Handled = $true; return }
    }
    if ($_.Key -eq 'Z' -and ($mods -band [Windows.Input.ModifierKeys]::Control) -and -not ($_.OriginalSource -is [Windows.Controls.TextBox]) -and -not $script:Summary.IsKeyboardFocusWithin) {
        Restore-Deleted; $_.Handled = $true
    }
})
$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromSeconds(20)
$timer.Add_Tick({
    Run-PlannerSchedule (Get-Date)
    $now = Get-Date -Format 'yyyy-MM-dd'
    if ($script:today -ne $now) {
        $wasToday = $script:day -eq $script:today
        $script:today = $now
        if ($wasToday) { $script:Date.SelectedDate = (Get-Date).Date }
        Invoke-AutoDigestIfNeeded
    }
    Sync-DailyDigestIfChanged
})
$script:Date.SelectedDate = (Get-Date).Date
$script:window.Add_Closing({
    Save-WindowBounds
    Flush-PendingSave
    Save-Data
    if ($script:saveError) { $_.Cancel = $true; [Windows.MessageBox]::Show('保存失败，请检查文件夹是否可写后重试。', '明日便签') | Out-Null }
})
if ($SelfTest) {
    foreach ($bomFile in @('界面.xaml','Planner.ps1','Enhancements.ps1','Features.ps1','DailyDigest.ps1','FeatureTests.ps1','Migration.ps1','Ocr.ps1')) {
        $bp = Join-Path $PSScriptRoot $bomFile
        $hdr = [IO.File]::ReadAllBytes($bp)
        if ($hdr.Length -lt 3 -or $hdr[0] -ne 239 -or $hdr[1] -ne 187 -or $hdr[2] -ne 191) { throw ('UTF-8 BOM missing on ' + $bomFile) }
    }
    $originalStore = $script:store; $originalFile = $script:dataFile
    $script:dataFile = Join-Path $script:root ('planner-test-' + [guid]::NewGuid().ToString() + '.json')
    $script:store = @{}
    Add-Task $script:TodayInput $script:day
    if ((Get-Day $script:day).tasks.Count -ne 0) { throw 'Empty task test failed' }
    $script:TodayInput.Text = '完成今天最重要的一件事'
    Add-Task $script:TodayInput $script:day
    $testRow = $script:TodayList.Children[0].Child.Children[0]
    $testCheck = $testRow.Children[0]
    $testCheck.IsChecked = $true
    $testCheck.RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
    if (-not (Get-Day $script:day).tasks[0].done) { throw 'Check event failed' }
    $testCheck.IsChecked = $false
    $testCheck.RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
    $testRow.Children[1].RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
    if ((Get-Day $script:day).tasks.Count -ne 0 -or (Get-Day $script:day).deleted.Count -ne 1) { throw 'Delete event failed' }
    Restore-Deleted
    if ((Get-Day $script:day).deleted.Count -ne 0 -or (Get-Day $script:day).tasks.Count -ne 1) { throw 'Persistent restore failed' }
    $script:TomorrowInput.Text = '为明天留出专注的时间'
    Add-Task $script:TomorrowInput (Next-Day)
    if ((Get-Day (Next-Day)).tasks.Count -ne 1) { throw 'Tomorrow test failed' }
    (Get-Day $script:day).summary = '今天有进展，也为明天留好了方向。'
    Save-Data; Save-Data
    if ($script:saveError) { throw $script:saveError }
    $loaded = Get-Content $script:dataFile -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($loaded.PSObject.Properties[$script:day].Value.tasks[0].text -ne '完成今天最重要的一件事') { throw 'Persistence test failed' }
    $script:TodayInput.Text = '这是一段尚未添加的草稿'
    $testDay = $script:day
    $script:Date.SelectedDate = (Get-Date).AddDays(2).Date
    if ($script:TodayInput.Text) { throw 'Draft isolation failed' }
    $script:Date.SelectedDate = [datetime]::ParseExact($testDay, 'yyyy-MM-dd', $null)
    if ($script:TodayInput.Text -ne '这是一段尚未添加的草稿') { throw 'Draft restore failed' }
    (Get-SummaryRange).Text = '完成阶段任务，整理了新的思路。明天继续保持专注。'
    $summaryStart = $script:Summary.Document.ContentStart
    $summaryEnd = $summaryStart.GetPositionAtOffset(4, [System.Windows.Documents.LogicalDirection]::Forward)
    $script:Summary.Selection.Select($summaryStart, $summaryEnd)
    Toggle-SummaryStyle 'Bold'
    if ($script:Summary.Selection.GetPropertyValue([Windows.Documents.TextElement]::FontWeightProperty).ToString() -eq [Windows.FontWeights]::Bold.ToString()) { } else { Write-Output ('Bold value: ' + $script:Summary.Selection.GetPropertyValue([Windows.Documents.TextElement]::FontWeightProperty)); throw 'Bold formatting failed' }
    Toggle-SummaryStyle 'Underline'
    $underlineValue = $script:Summary.Selection.GetPropertyValue([Windows.Documents.Inline]::TextDecorationsProperty)
    if (-not ($underlineValue -is [Windows.TextDecorationCollection]) -or $underlineValue.Count -eq 0) { throw 'Underline formatting failed' }
    Toggle-SummaryStyle 'Underline'
    $underlineValue = $script:Summary.Selection.GetPropertyValue([Windows.Documents.Inline]::TextDecorationsProperty)
    if (($underlineValue -is [Windows.TextDecorationCollection]) -and $underlineValue.Count -gt 0) { throw 'Underline toggle-off failed' }
    Toggle-SummaryStyle 'Underline'
    $script:SummaryFontSize.SelectedIndex = 2
    Apply-SummaryProperty ([Windows.Documents.TextElement]::FontSizeProperty) ([double]18)
    if ([double]$script:Summary.Selection.GetPropertyValue([Windows.Documents.TextElement]::FontSizeProperty) -ne 18) { Write-Output ('Size value: ' + $script:Summary.Selection.GetPropertyValue([Windows.Documents.TextElement]::FontSizeProperty)); throw 'Font size formatting failed' }
    $script:SummaryColor.SelectedIndex = 1
    if ($script:Summary.Selection.GetPropertyValue([Windows.Documents.TextElement]::ForegroundProperty).ToString() -notmatch '2F6B4F') { throw 'Color formatting failed' }
    Set-SummaryAlignment ([Windows.TextAlignment]::Center)
    $script:Summary.Selection.ApplyPropertyValue([Windows.Documents.TextElement]::ForegroundProperty, ([Windows.Media.BrushConverter]::new().ConvertFromString('#B25545')))
    Save-Summary
    $script:Summary.Selection.Select($summaryStart, $summaryEnd)
    $roundTrip = Get-Content $script:dataFile -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($roundTrip.$testDay.draft -ne '这是一段尚未添加的草稿' -or $roundTrip.$testDay.summary -ne (Get-Day $testDay).summary) { throw 'Draft/summary persistence failed' }
    if (-not (Test-Path (Join-Path $script:root ('记录归档/' + $testDay + '.md')))) { throw 'Readable archive missing' }
    $script:TodayInput.Text = '整理项目资料与下一步安排'
    Add-Task $script:TodayInput $script:day
    $script:TodayInput.Text = '留出半小时，阅读与思考'
    Add-Task $script:TodayInput $script:day
    (Get-Day $script:day).tasks[0].done = $true
    Refresh-View
    $script:window.Show()
    $script:window.UpdateLayout()
    $script:TodayInput.Text = '输入可见测试 ABC 123'
    $script:window.UpdateLayout()
    $hostView = $script:TodayInput.Template.FindName('PART_ContentHost', $script:TodayInput)
    if ($hostView.ViewportHeight -lt 18) { throw ('Input text viewport too small: ' + $hostView.ViewportHeight) }
    $charRect = $script:TodayInput.GetRectFromCharacterIndex(0)
    if ($charRect.IsEmpty -or $charRect.Height -lt 10 -or $charRect.Bottom -gt $script:TodayInput.ActualHeight) { throw 'Input glyph is clipped' }
    $script:Tabs.SelectedIndex = 1
    $drawing = New-Object Windows.Media.DrawingVisual
    $dc = $drawing.RenderOpen()
    $dc.DrawRectangle([Windows.Media.Brushes]::LightSteelBlue, $null, (New-Object Windows.Rect(0,0,280,100)))
    $dc.DrawRectangle([Windows.Media.Brushes]::SeaGreen, $null, (New-Object Windows.Rect(20,20,150,60)))
    $dc.Close()
    $testImage = New-Object Windows.Media.Imaging.RenderTargetBitmap(280,100,96,96,[Windows.Media.PixelFormats]::Pbgra32)
    $testImage.Render($drawing); $testImage.Freeze()
    $script:Summary.CaretPosition = $script:Summary.Document.ContentEnd
    $pasteData = New-Object Windows.DataObject
    $pasteData.SetData([Windows.DataFormats]::Bitmap, $testImage)
    $pasteEvent = New-Object Windows.DataObjectPastingEventArgs($pasteData, $false, [Windows.DataFormats]::Bitmap)
    $script:Summary.RaiseEvent($pasteEvent)
    if ($script:saveError) { throw $script:saveError }
    $imageDay = $script:day
    $serialized = (Get-Day $imageDay).summaryRich
    $imagePath = Join-Path $script:root (Get-Day $imageDay).images[0]
    if (-not (Test-Path -LiteralPath $imagePath)) { throw 'Image original missing' }
    $script:Date.SelectedDate = (Get-Date).AddDays(4).Date
    $script:Date.SelectedDate = [datetime]::ParseExact($imageDay, 'yyyy-MM-dd', $null)
    $ms = New-Object IO.MemoryStream
    (Get-SummaryRange).Save($ms, [Windows.DataFormats]::Xaml)
    $restored = [Windows.Markup.XamlWriter]::Save($script:Summary.Document); $ms.Dispose()
    if ($restored -notmatch '<Image' -or (Get-Day $imageDay).summaryRich -ne $serialized) { throw 'Rich image date roundtrip failed' }
    $script:Tabs.SelectedIndex = 0
    $script:window.UpdateLayout()
    $bitmap = New-Object Windows.Media.Imaging.RenderTargetBitmap(480,800,96,96,[Windows.Media.PixelFormats]::Pbgra32)
    $bitmap.Render($script:window)
    $encoder = New-Object Windows.Media.Imaging.PngBitmapEncoder
    $encoder.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bitmap))
    $stream = [IO.File]::Create((Join-Path $script:root '界面预览.png'))
    $encoder.Save($stream); $stream.Dispose()
    foreach ($view in @(@{ index = 1; name = '总结预览.png' }, @{ index = 2; name = '明日预览.png' })) {
        $script:Tabs.SelectedIndex = $view.index
        if ($view.index -eq 2) { $script:TomorrowInput.Text = '明日输入也能看见 ABC 123' }
        $script:window.UpdateLayout()
        $shot = New-Object Windows.Media.Imaging.RenderTargetBitmap(480,800,96,96,[Windows.Media.PixelFormats]::Pbgra32)
        $shot.Render($script:window)
        $png = New-Object Windows.Media.Imaging.PngBitmapEncoder
        $png.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($shot))
        $out = [IO.File]::Create((Join-Path $script:root $view.name))
        $png.Save($out); $out.Dispose()
    }
    . (Join-Path $PSScriptRoot 'FeatureTests.ps1')
    $script:Tabs.SelectedIndex = 0
    $script:window.Width = 390; $script:window.Height = 520; $script:window.UpdateLayout()
    if ($script:TodayList.ActualWidth -le 0 -or $script:TodayInput.ActualWidth -lt 100) { throw 'Minimum size layout failed' }
    $script:window.Close()
    $qaRoot = $script:root
    $script:store = $originalStore; $script:dataFile = $originalFile
    Remove-Item -LiteralPath $qaRoot -Recurse -Force -ErrorAction SilentlyContinue
    Write-Output 'PASS: BOM check, XAML/render, check/uncheck, persistent recycle/restore, draft date isolation, summary/draft persistence, readable archive, backup, all tabs, compact minimum size (390x520), input glyph visibility, rich image save/load, image originals.'
    exit
}
$script:window.Add_ContentRendered({
    Run-PlannerSchedule (Get-Date)
    Invoke-AutoDigestIfNeeded
    if ($script:usedAppDataFallback -and $script:status) { $script:status.Text = '程序目录只读，数据已自动保存至 LocalAppData\TomorrowNote' }
})
Initialize-TrayAndMiniIcon
Start-WakeListener
$timer.Start()
$app = [Windows.Application]::Current
if ($null -eq $app) { $app = New-Object Windows.Application }
$app.ShutdownMode = [Windows.ShutdownMode]::OnExplicitShutdown
$script:window.Add_Closed({
    if ($app) { $app.Shutdown() }
}.GetNewClosure())
try {
    $script:window.Show()
    $app.Run() | Out-Null
} finally {
    $timer.Stop()
    Dispose-TrayAndMiniIcon
    $script:mutex.ReleaseMutex()
    $script:mutex.Dispose()
}
