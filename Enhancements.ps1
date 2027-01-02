# Settings, custom labels, debounced saving, global search, and tray/mini-icon collapsing.
$script:settingsFile = Join-Path $script:root '设置.json'
$script:archiveHashes = @{}
$script:weekFileHashes = @{}
$script:pendingSave = $false
$script:pendingSummarySave = $false
$script:saveTimer = $null
$script:expandedTaskIds = New-Object 'Collections.Generic.HashSet[string]'
$script:subtaskComposerIds = New-Object 'Collections.Generic.HashSet[string]'
$script:notesComposerIds = New-Object 'Collections.Generic.HashSet[string]'
$script:filterState = @{
    Today    = @{ label = ''; pendingOnly = $false }
    Tomorrow = @{ label = ''; pendingOnly = $false }
}
$script:trayIcon = $null
$script:miniWindow = $null
$script:miniBadgeBorder = $null
$script:miniBadgeText = $null
$script:trayTopmostItem = $null
$script:trayLockItem = $null
$script:trayMiniModeItem = $null
if ($null -eq $script:wakeEvent) { $script:wakeEvent = $null }
$script:wakeTimer = $null
$script:boundsTimer = $null
$script:hotkeySource = $null
$script:hotkeyRegistered = $false
$script:hotkeyId = 0x544E
$script:isHiddenToIcon = $false

function Parse-IsoDate([string]$value) {
    if (-not $value) { return (Get-Date).Date }
    $dt = [datetime]::MinValue
    if ([datetime]::TryParseExact($value.Trim(), 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$dt)) {
        return $dt.Date
    }
    return [datetime]::Parse($value, [Globalization.CultureInfo]::InvariantCulture).Date
}
function Fit-DialogToWorkArea($dialog) {
    if (-not $dialog) { return }
    try {
        $work = [Windows.SystemParameters]::WorkArea
        $maxW = [Math]::Max(360.0, [Math]::Floor($work.Width * 0.92))
        $maxH = [Math]::Max(380.0, [Math]::Floor($work.Height * 0.92))
        $dialog.MaxWidth = $maxW
        $dialog.MaxHeight = $maxH
        if ($dialog.MinWidth -gt $maxW) { $dialog.MinWidth = $maxW }
        if ($dialog.MinHeight -gt $maxH) { $dialog.MinHeight = $maxH }
        if ($dialog.Width -gt $maxW) { $dialog.Width = $maxW }
        if ($dialog.Height -gt $maxH) { $dialog.Height = $maxH }
    } catch { }
}
function Get-GeneralLabels {
    return @(
        @{ name = '工作'; weekTitle = '工作'; bg = '#E8F1FC'; fg = '#386E9F'; border = '#D0E1F3'; accent = '#9BC0E6' },
        @{ name = '学习'; weekTitle = '学习'; bg = '#F0EAF8'; fg = '#70549B'; border = '#E0D5EF'; accent = '#B9A2DC' },
        @{ name = '生活'; weekTitle = '生活'; bg = '#FCF1DC'; fg = '#946C25'; border = '#EEDDB9'; accent = '#E2C384' }
    )
}
function Get-AcademicLabels {
    return @(
        @{ name = '科研任务'; weekTitle = '科研'; bg = '#F0EAF8'; fg = '#70549B'; border = '#E0D5EF'; accent = '#B9A2DC' },
        @{ name = '课程作业'; weekTitle = '课程'; bg = '#FCF1DC'; fg = '#946C25'; border = '#EEDDB9'; accent = '#E2C384' },
        @{ name = '学生工作'; weekTitle = '学生工作'; bg = '#E8F1FC'; fg = '#386E9F'; border = '#D0E1F3'; accent = '#9BC0E6' }
    )
}

function Get-LabelColorPresets {
    return @(
        @{ key = 'purple'; name = '浅紫'; bg = '#F0EAF8'; fg = '#70549B'; border = '#E0D5EF'; accent = '#B9A2DC' },
        @{ key = 'blue';   name = '浅蓝'; bg = '#E8F1FC'; fg = '#386E9F'; border = '#D0E1F3'; accent = '#9BC0E6' },
        @{ key = 'amber';  name = '浅琥珀'; bg = '#FCF1DC'; fg = '#946C25'; border = '#EEDDB9'; accent = '#E2C384' },
        @{ key = 'green';  name = '浅松绿'; bg = '#E6F3EC'; fg = '#2F6B4F'; border = '#CBE2D5'; accent = '#8FC1A6' },
        @{ key = 'coral';  name = '浅珊瑚'; bg = '#FDECE8'; fg = '#B25545'; border = '#EFCBC2'; accent = '#DFA194' },
        @{ key = 'teal';   name = '浅青'; bg = '#E6F4F5'; fg = '#2E747B'; border = '#C7E3E6'; accent = '#8DC5CC' },
        @{ key = 'pink';   name = '浅粉'; bg = '#FCECF3'; fg = '#A14E73'; border = '#EBCBD9'; accent = '#D89AB6' },
        @{ key = 'gray';   name = '浅暖灰'; bg = '#F1F3F2'; fg = '#5F6B64'; border = '#DCE1DE'; accent = '#B6C0BA' }
    )
}
function Get-DefaultLabels {
    if ($script:store -and $script:store.Count -gt 0) {
        foreach ($d in $script:store.Values) {
            foreach ($t in @($d.tasks)) {
                if ($t.label -in @('科研任务','课程作业','学生工作')) { return @(Get-AcademicLabels) }
            }
        }
    }
    return @(Get-GeneralLabels)
}
function Get-DefaultSettings {
    return @{
        labels = @(Get-DefaultLabels)
        weekHideEmptyCategories = $false
        weekHideEmptySummaries = $false
        miniIconLeft = $null
        miniIconTop = $null
        hideFloatingIcon = $false
        windowWidth = $null
        windowHeight = $null
        windowLeft = $null
        windowTop = $null
        windowTopmost = $false
        windowLocked = $false
        digest = if (Get-Command Get-DefaultDigestSettings -ErrorAction SilentlyContinue) { Get-DefaultDigestSettings } else { $null }
    }
}
function Load-PlannerSettings {
    $script:settingsFile = Join-Path $script:root '设置.json'
    $defaults = Get-DefaultSettings
    if (-not (Test-Path -LiteralPath $script:settingsFile -PathType Leaf)) {
        $script:settings = $defaults
        return $script:settings
    }
    try {
        $raw = Get-Content -LiteralPath $script:settingsFile -Raw -Encoding UTF8 | ConvertFrom-Json
        $labels = @()
        if ($raw.labels) {
            foreach ($item in @($raw.labels)) {
                $name = ([string]$item.name).Trim()
                if (-not $name -or $name -eq '无标签') { continue }
                $wt = ([string]$item.weekTitle).Trim(); if (-not $wt) { $wt = $name }
                $bg = if ($item.bg) { [string]$item.bg } else { '#F1F3F2' }
                $fg = if ($item.fg) { [string]$item.fg } else { '#5F6B64' }
                $bd = if ($item.border) { [string]$item.border } else { '#DCE1DE' }
                $ac = if ($item.accent) { [string]$item.accent } else { $bd }
                $labels += @{ name = $name; weekTitle = $wt; bg = $bg; fg = $fg; border = $bd; accent = $ac }
            }
        }
        if (-not $labels.Count) { $labels = @(Get-DefaultLabels) }
        $digestObj = $null
        if ($raw.digest) {
            $dRaw = $raw.digest
            $dSources = @()
            if ($dRaw.sources) {
                foreach ($s in @($dRaw.sources)) {
                    if ($null -eq $s -or -not $s.url) { continue }
                    $dSources += @{
                        name = [string]$s.name; url = [string]$s.url
                        category = if ($s.category) { [string]$s.category } else { 'AI 要闻' }
                        type = if ($s.type) { [string]$s.type } else { 'rss' }
                        enabled = [bool]$s.enabled; requireKeyword = [bool]$s.requireKeyword
                    }
                }
            }
            $digestObj = @{
                schemaVersion   = if ($null -ne $dRaw.schemaVersion) { [int]$dRaw.schemaVersion } else { 1 }
                enabled         = if ($null -ne $dRaw.enabled) { [bool]$dRaw.enabled } else { $true }
                autoFetchDaily  = [bool]$dRaw.autoFetchDaily
                forceChinese    = if ($null -ne $dRaw.forceChinese) { [bool]$dRaw.forceChinese } else { $true }
                maxItems        = if ($dRaw.maxItems -and [int]$dRaw.maxItems -ge 4) { [int]$dRaw.maxItems } else { 10 }
                keywords        = if ($null -ne $dRaw.keywords) { [string]$dRaw.keywords } else { '' }
                excludeKeywords = if ($null -ne $dRaw.excludeKeywords) { [string]$dRaw.excludeKeywords } else { $null }
                focusTopic      = if ($null -ne $dRaw.focusTopic) { [string]$dRaw.focusTopic } else { '' }
                apiBaseUrl      = [string]$dRaw.apiBaseUrl
                apiModel        = [string]$dRaw.apiModel
                apiKey          = [string]$dRaw.apiKey
                sources         = @($dSources)
            }
        } elseif (Get-Command Get-DefaultDigestSettings -ErrorAction SilentlyContinue) {
            $digestObj = Get-DefaultDigestSettings
        }
        $script:settings = @{
            labels = @($labels)
            weekHideEmptyCategories = [bool]$raw.weekHideEmptyCategories
            weekHideEmptySummaries = [bool]$raw.weekHideEmptySummaries
            miniIconLeft = $raw.miniIconLeft
            miniIconTop = $raw.miniIconTop
            hideFloatingIcon = [bool]$raw.hideFloatingIcon
            windowWidth = $raw.windowWidth
            windowHeight = $raw.windowHeight
            windowLeft = $raw.windowLeft
            windowTop = $raw.windowTop
            windowTopmost = [bool]$raw.windowTopmost
            windowLocked = [bool]$raw.windowLocked
            digest = $digestObj
        }
    } catch {
        $script:settings = $defaults
    }
    return $script:settings
}
function Save-PlannerSettings {
    if (-not $script:settings) { $script:settings = Get-DefaultSettings }
    $script:settingsFile = Join-Path $script:root '设置.json'
    try {
        [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($script:settingsFile)) | Out-Null
        $json = ConvertTo-Json -InputObject $script:settings -Depth 6
        $tmp = $script:settingsFile + '.tmp'
        [IO.File]::WriteAllText($tmp, $json, (New-Object Text.UTF8Encoding($true)))
        if (Test-Path -LiteralPath $script:settingsFile) { Move-Item -LiteralPath $tmp -Destination $script:settingsFile -Force }
        else { [IO.File]::Move($tmp, $script:settingsFile) }
    } catch {
        if ($script:status) { $script:status.Text = '设置保存失败：' + $_.Exception.Message }
    }
}
function Get-PlannerLabels {
    if (-not $script:settings -or -not $script:settings.labels) { Load-PlannerSettings | Out-Null }
    return @($script:settings.labels)
}
function Get-LabelDefinition([string]$nameOrTitle) {
    $key = if ($null -eq $nameOrTitle) { '' } else { $nameOrTitle.Trim() }
    if (-not $key -or $key -eq '无标签') { return $null }
    foreach ($l in @(Get-PlannerLabels)) {
        if ($l.name -eq $key -or $l.weekTitle -eq $key) { return $l }
    }
    return $null
}
function Normalize-TaskLabel([string]$value) {
    if ($null -eq $value) { return '' }
    $v = $value.Trim()
    if (-not $v -or $v -eq '无标签') { return '' }
    return $v
}
function Set-LabelAppearance($control, [string]$value) {
    $def = Get-LabelDefinition $value
    $colors = if ($def) { @($def.bg, $def.fg, $def.border) } else { @('#F4F5F6','#7C8580','#E4E7E5') }
    $brush = [Windows.Media.BrushConverter]::new()
    $control.Background = $brush.ConvertFromString($colors[0])
    $control.Foreground = $brush.ConvertFromString($colors[1])
    $control.BorderBrush = $brush.ConvertFromString($colors[2])
}
function Initialize-LabelPicker($control, [string]$value) {
    $names = @('无标签') + @(Get-PlannerLabels | ForEach-Object { $_.name })
    $label = Normalize-TaskLabel $value
    if ($label -and ($names -notcontains $label)) { $names += $label }
    $control.ItemsSource = $names
    $control.SelectedItem = if ($label) { $label } else { '无标签' }
    Set-LabelAppearance $control $label
}
function Rename-TaskLabelAcrossStore([string]$oldName, [string]$newName) {
    $changed = $false
    foreach ($key in @($script:store.Keys)) {
        $d = Get-Day $key
        if ($d.draftLabel -eq $oldName) { $d.draftLabel = $newName; $changed = $true }
        foreach ($t in @($d.tasks)) {
            if ($t.label -eq $oldName) { $t.label = $newName; $changed = $true }
        }
        foreach ($t in @($d.deleted)) {
            if ($t.label -eq $oldName) { $t.label = $newName; $changed = $true }
        }
    }
    foreach ($scope in @('Today','Tomorrow')) {
        if ($script:filterState[$scope].label -eq $oldName) { $script:filterState[$scope].label = $newName }
    }
    if ($changed) { Save-Data }
}
function Refresh-AllLabelPickers {
    $prevLoading = $script:loading
    $script:loading = $true
    try {
        foreach ($prefix in @('Today','Tomorrow')) {
            $picker = $script:window.FindName($prefix + 'LabelPicker')
            if ($picker) {
                $cur = Normalize-TaskLabel ([string]$picker.SelectedItem)
                Initialize-LabelPicker $picker $cur
            }
        }
    } finally { $script:loading = $prevLoading }
}
function Show-LabelManager {
    Flush-PendingSave
    [xml]$markup = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Title="管理自定义标签" Width="470" Height="520" MinWidth="400" MinHeight="420" WindowStartupLocation="CenterOwner" Background="#F5F5F7" Foreground="#303C36" FontFamily="Segoe UI, Microsoft YaHei UI">
 <Grid Margin="20">
  <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
  <StackPanel Margin="0,0,0,12">
   <TextBlock Text="管理计划标签" FontSize="19" FontWeight="SemiBold"/>
   <TextBlock Text="添加、改名、换色或删除标签；修改会同步更新已有计划" FontSize="11" Foreground="#86868B" Margin="0,4,0,0"/>
  </StackPanel>
  <Border Grid.Row="1" Background="#FFFFFF" BorderBrush="#E5E7EB" BorderThickness="1" CornerRadius="12" Padding="12" Margin="0,0,0,12">
   <StackPanel>
    <DockPanel LastChildFill="True">
     <Button x:Name="AddLabelBtn" Content="添加标签" DockPanel.Dock="Right" Background="#4E8B6C" Foreground="White" Padding="12,7" Margin="8,0,0,0"/>
     <TextBox x:Name="NewLabelName" Height="34" Padding="10,5" FontSize="13" ToolTip="输入新标签名称，例如：项目推进"/>
    </DockPanel>
    <WrapPanel x:Name="NewColorSwatches" Margin="0,9,0,0"/>
   </StackPanel>
  </Border>
  <Border Grid.Row="2" Background="#FFFFFF" BorderBrush="#E5E7EB" BorderThickness="1" CornerRadius="12" Padding="8">
   <ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel x:Name="LabelRows"/></ScrollViewer>
  </Border>
  <DockPanel Grid.Row="3" Margin="0,12,0,0">
   <Button x:Name="CloseBtn" Content="完成" DockPanel.Dock="Right" Background="#4E8B6C" Foreground="White" Padding="16,7"/>
   <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
    <Button x:Name="PresetGeneral" Content="通用预设" FontSize="10" Padding="8,5" Margin="0,0,5,0" ToolTip="应用：工作 / 学习 / 生活"/>
    <Button x:Name="PresetAcademic" Content="高校科研预设" FontSize="10" Padding="8,5" Margin="0,0,8,0" ToolTip="应用：科研任务 / 课程作业 / 学生工作"/>
    <TextBlock x:Name="MgrStatus" Text="点击色块可切换颜色" FontSize="11" Foreground="#7E8D82" VerticalAlignment="Center"/>
   </StackPanel>
  </DockPanel>
 </Grid>
</Window>
'@
    $dialog = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $markup))
    $dialog.Owner = $script:window
    $dialog.Resources.MergedDictionaries.Add($script:window.Resources)
    Fit-DialogToWorkArea $dialog
    $presets = @(Get-LabelColorPresets)
    $brush = [Windows.Media.BrushConverter]::new()
    $selectedPreset = @{ index = 3 }
    $newNameBox = $dialog.FindName('NewLabelName')
    $addBtn = $dialog.FindName('AddLabelBtn')
    $swatches = $dialog.FindName('NewColorSwatches')
    $rows = $dialog.FindName('LabelRows')
    $mgrStatus = $dialog.FindName('MgrStatus')
    $settingsRef = $script:settings

    $drawSwatches = {
        $swatches.Children.Clear()
        for ($i = 0; $i -lt $presets.Count; $i++) {
            $idx = $i; $p = $presets[$i]
            $btn = New-Object Windows.Controls.Button
            $btn.Content = $p.name; $btn.FontSize = 10; $btn.Padding = '8,4'; $btn.Margin = '0,0,5,5'
            $btn.Background = $brush.ConvertFromString($p.bg)
            $btn.Foreground = $brush.ConvertFromString($p.fg)
            if ($idx -eq $selectedPreset.index) { $btn.FontWeight = 'Bold'; $btn.Content = '✓ ' + $p.name }
            $btn.Add_Click({ $selectedPreset.index = $idx; & $drawSwatches }.GetNewClosure())
            $swatches.Children.Add($btn) | Out-Null
        }
    }.GetNewClosure()

    $drawRows = $null
    $drawRows = {
        $rows.Children.Clear()
        $allLabels = @(Get-PlannerLabels)
        for ($i = 0; $i -lt $allLabels.Count; $i++) {
            $idx = $i; $item = $allLabels[$i]
            $card = New-Object Windows.Controls.Border
            $card.Background = $brush.ConvertFromString('#FAFBF9'); $card.BorderBrush = $brush.ConvertFromString('#E8ECE8')
            $card.BorderThickness = '1'; $card.CornerRadius = '10'; $card.Padding = '10,8'; $card.Margin = '0,0,0,7'
            $dock = New-Object Windows.Controls.DockPanel; $dock.LastChildFill = $true
            $actions = New-Object Windows.Controls.StackPanel; $actions.Orientation = 'Horizontal'; $actions.VerticalAlignment = 'Center'
            [Windows.Controls.DockPanel]::SetDock($actions, 'Right')
            $colorBtn = New-Object Windows.Controls.Button
            $colorBtn.Content = '换色'; $colorBtn.FontSize = 10; $colorBtn.Padding = '8,4'; $colorBtn.Margin = '6,0,0,0'
            $colorBtn.Background = $brush.ConvertFromString($item.bg); $colorBtn.Foreground = $brush.ConvertFromString($item.fg)
            $colorBtn.ToolTip = '循环切换标签颜色'
            $saveNameBtn = New-Object Windows.Controls.Button
            $saveNameBtn.Content = '改名'; $saveNameBtn.FontSize = 10; $saveNameBtn.Padding = '8,4'; $saveNameBtn.Margin = '5,0,0,0'
            $delBtn = New-Object Windows.Controls.Button
            $delBtn.Content = '删除'; $delBtn.FontSize = 10; $delBtn.Padding = '8,4'; $delBtn.Margin = '5,0,0,0'
            $delBtn.Background = [Windows.Media.Brushes]::Transparent; $delBtn.Foreground = $brush.ConvertFromString('#B25545')
            $actions.Children.Add($colorBtn) | Out-Null; $actions.Children.Add($saveNameBtn) | Out-Null; $actions.Children.Add($delBtn) | Out-Null
            $dock.Children.Add($actions) | Out-Null

            $badge = New-Object Windows.Controls.Border
            $badge.Width = 10; $badge.Height = 26; $badge.CornerRadius = '4'; $badge.Margin = '0,0,8,0'; $badge.VerticalAlignment = 'Center'
            $badge.Background = $brush.ConvertFromString($item.accent)
            [Windows.Controls.DockPanel]::SetDock($badge, 'Left'); $dock.Children.Add($badge) | Out-Null

            $nameBox = New-Object Windows.Controls.TextBox
            $nameBox.Text = $item.name; $nameBox.Height = 32; $nameBox.Padding = '8,4'; $nameBox.FontSize = 12
            $dock.Children.Add($nameBox) | Out-Null
            $card.Child = $dock
            $rows.Children.Add($card) | Out-Null

            $colorBtn.Add_Click({
                $curIdx = 0
                for ($k = 0; $k -lt $presets.Count; $k++) { if ($presets[$k].bg -eq $item.bg) { $curIdx = $k; break } }
                $nextP = $presets[($curIdx + 1) % $presets.Count]
                $item.bg = $nextP.bg; $item.fg = $nextP.fg; $item.border = $nextP.border; $item.accent = $nextP.accent
                Save-PlannerSettings; Refresh-AllLabelPickers; Refresh-TaskLists
                $mgrStatus.Text = "已将「$($item.name)」切换为$($nextP.name)"
                & $drawRows
            }.GetNewClosure())
            $saveNameBtn.Add_Click({
                $newVal = $nameBox.Text.Trim()
                if (-not $newVal -or $newVal -eq '无标签') { $mgrStatus.Text = '标签名不能为空或为「无标签」。'; return }
                if ($newVal -eq $item.name) { return }
                if (@(Get-PlannerLabels | Where-Object { $_.name -eq $newVal }).Count) { $mgrStatus.Text = '已存在同名标签。'; return }
                $oldVal = $item.name
                $item.name = $newVal
                $item.weekTitle = $newVal
                Save-PlannerSettings
                Rename-TaskLabelAcrossStore $oldVal $newVal
                Refresh-AllLabelPickers; Refresh-TaskLists
                $mgrStatus.Text = "已将「$oldVal」改名为「$newVal」"
                & $drawRows
            }.GetNewClosure())
            $delBtn.Add_Click({
                $list = @(Get-PlannerLabels)
                if ($list.Count -le 1) { $mgrStatus.Text = '至少保留 1 个标签。'; return }
                $usedCount = @(Get-AllTasks | Where-Object { $_.task.label -eq $item.name }).Count
                if ($usedCount -gt 0) {
                    $ans = [Windows.MessageBox]::Show("有 $usedCount 项计划正在使用标签「$($item.name)」。`n删除后这些计划将变为「无标签」，是否继续？", '删除标签', 'YesNo', 'Question')
                    if ($ans -ne 'Yes') { return }
                }
                $settingsRef.labels = @($list | Where-Object { $_.name -ne $item.name })
                Save-PlannerSettings
                Rename-TaskLabelAcrossStore $item.name ''
                Refresh-AllLabelPickers; Refresh-TaskLists
                $mgrStatus.Text = "已删除标签「$($item.name)」"
                & $drawRows
            }.GetNewClosure())
        }
    }.GetNewClosure()

    $doAdd = {
        $n = $newNameBox.Text.Trim()
        if (-not $n -or $n -eq '无标签') { $mgrStatus.Text = '请输入有效的标签名称。'; return }
        if (@(Get-PlannerLabels | Where-Object { $_.name -eq $n }).Count) { $mgrStatus.Text = '该标签已存在。'; return }
        $p = $presets[$selectedPreset.index]
        $settingsRef.labels = @(Get-PlannerLabels) + @{ name = $n; weekTitle = $n; bg = $p.bg; fg = $p.fg; border = $p.border; accent = $p.accent }
        Save-PlannerSettings; Refresh-AllLabelPickers; Refresh-TaskLists
        $newNameBox.Clear()
        $mgrStatus.Text = "已添加标签「$n」"
        & $drawRows
    }.GetNewClosure()
    $addBtn.Add_Click($doAdd)
    $newNameBox.Add_KeyDown({ if ($_.Key -eq 'Return') { & $doAdd; $_.Handled = $true } }.GetNewClosure())
    $dialog.FindName('PresetGeneral').Add_Click({
        $settingsRef.labels = @(Get-GeneralLabels)
        Save-PlannerSettings; Refresh-AllLabelPickers; Refresh-TaskLists
        $mgrStatus.Text = '已切换为通用预设（工作/学习/生活）'
        & $drawRows
    }.GetNewClosure())
    $dialog.FindName('PresetAcademic').Add_Click({
        $settingsRef.labels = @(Get-AcademicLabels)
        Save-PlannerSettings; Refresh-AllLabelPickers; Refresh-TaskLists
        $mgrStatus.Text = '已切换为高校科研预设'
        & $drawRows
    }.GetNewClosure())
    $dialog.FindName('CloseBtn').Add_Click({ $dialog.Close() })
    & $drawSwatches
    & $drawRows
    $dialog.ShowDialog() | Out-Null
}

# Debounced saving
function Initialize-SaveDebounce {
    $script:saveTimer = New-Object Windows.Threading.DispatcherTimer
    $script:saveTimer.Interval = [TimeSpan]::FromMilliseconds(500)
    $script:saveTimer.Add_Tick({ Flush-PendingSave })
}
function Request-DebouncedSave([switch]$IncludeSummary) {
    if ($script:loading) { return }
    $script:pendingSave = $true
    if ($IncludeSummary) { $script:pendingSummarySave = $true }
    if ($script:status) { $script:status.Text = '正在保存…' }
    if ($script:saveTimer) {
        $script:saveTimer.Stop()
        $script:saveTimer.Start()
    } else {
        Flush-PendingSave
    }
}
function Flush-PendingSave {
    if ($script:saveTimer) { $script:saveTimer.Stop() }
    $needSummary = $script:pendingSummarySave
    $needData = $script:pendingSave
    $script:pendingSummarySave = $false
    $script:pendingSave = $false
    if ($needSummary) { Save-Summary }
    elseif ($needData) { Save-Data }
}

# Global Search (Ctrl+F)
function Search-PlannerRecords([string]$Query, [string]$Scope = 'all') {
    $q = if ($null -eq $Query) { '' } else { $Query.Trim() }
    if (-not $q) { return @() }
    $tokens = @($q -split '\s+' | Where-Object { $_ })
    $results = New-Object Collections.ArrayList
    $seenTasks = New-Object 'Collections.Generic.HashSet[string]'
    foreach ($key in @($script:store.Keys | Sort-Object -Descending)) {
        $d = Get-Day $key
        if ($Scope -in @('all','task')) {
            foreach ($t in @($d.tasks)) {
                $t = Normalize-Task $t $key
                if (-not $seenTasks.Add([string]$t.id)) { continue }
                $subTexts = @($t.subtasks | ForEach-Object { [string]$_.text }) -join ' '
                $haystack = ($t.text + ' ' + $t.notes + ' ' + $subTexts + ' ' + $t.label)
                $matched = $true
                foreach ($tok in $tokens) {
                    if ($haystack.IndexOf($tok, [StringComparison]::OrdinalIgnoreCase) -lt 0) { $matched = $false; break }
                }
                if ($matched) {
                    $detail = if ($t.startDate -eq $t.endDate) { $t.startDate } else { "$($t.startDate) 至 $($t.endDate)" }
                    if ($t.label) { $detail += " · $($t.label)" }
                    if ($t.subtasks.Count) {
                        $subDone = @($t.subtasks | Where-Object { $_.done }).Count
                        $detail += " · 子步骤 $subDone/$($t.subtasks.Count)"
                    }
                    $snippet = ''
                    if ($t.notes -and ($tokens | Where-Object { $t.notes.IndexOf($_, [StringComparison]::OrdinalIgnoreCase) -ge 0 })) {
                        $snippet = '备注：' + ($t.notes -replace '\r?\n', ' ')
                    } elseif ($subTexts -and ($tokens | Where-Object { $subTexts.IndexOf($_, [StringComparison]::OrdinalIgnoreCase) -ge 0 })) {
                        $snippet = '子步骤：' + $subTexts
                    }
                    if ($snippet.Length -gt 70) { $snippet = $snippet.Substring(0, 70) + '…' }
                    [void]$results.Add([pscustomobject]@{
                        Kind = 'task'
                        Date = [string]$t.startDate
                        SortDate = [string]$t.endDate
                        Title = $(if ($t.done) { '✓ ' } else { '○ ' }) + $t.text
                        Meta = $detail
                        Snippet = $snippet
                        Label = [string]$t.label
                        Priority = [string]$t.priority
                    })
                }
            }
        }
        if ($Scope -in @('all','summary') -and $d.summary -and $d.summary.Trim()) {
            $sumText = [string]$d.summary
            $matched = $true
            foreach ($tok in $tokens) {
                if ($sumText.IndexOf($tok, [StringComparison]::OrdinalIgnoreCase) -lt 0) { $matched = $false; break }
            }
            if ($matched) {
                $flat = ($sumText -replace '\r?\n+', ' ').Trim()
                $pos = $flat.IndexOf($tokens[0], [StringComparison]::OrdinalIgnoreCase)
                $startIdx = [Math]::Max(0, $pos - 18)
                $len = [Math]::Min($flat.Length - $startIdx, 82)
                $excerpt = $(if ($startIdx -gt 0) { '…' } else { '' }) + $flat.Substring($startIdx, $len) + $(if (($startIdx + $len) -lt $flat.Length) { '…' } else { '' })
                [void]$results.Add([pscustomobject]@{
                    Kind = 'summary'
                    Date = $key
                    SortDate = $key
                    Title = '📝 ' + $key + ' 每日总结'
                    Meta = '每日总结' + $(if ($d.images.Count) { " · 含 $($d.images.Count) 张图片" } else { '' })
                    Snippet = $excerpt
                    Label = ''
                    Priority = ''
                })
            }
        }
    }
    return @($results | Sort-Object SortDate -Descending)
}
function Show-SearchDialog {
    Flush-PendingSave
    [xml]$markup = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Title="搜索历史记录" Width="540" Height="560" MinWidth="420" MinHeight="420" WindowStartupLocation="CenterOwner" Background="#F5F5F7" Foreground="#303C36" FontFamily="Segoe UI, Microsoft YaHei UI">
 <Grid Margin="20">
  <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
  <TextBlock Text="搜索计划与总结" FontSize="19" FontWeight="SemiBold" Margin="0,0,0,10"/>
  <TextBox x:Name="QueryBox" Grid.Row="1" Height="40" FontSize="14" Padding="12,8" ToolTip="输入关键词，支持空格分隔多个关键词"/>
  <DockPanel Grid.Row="2" Margin="0,10,0,10">
   <TextBlock x:Name="CountText" DockPanel.Dock="Right" FontSize="11" Foreground="#7C8D7E" VerticalAlignment="Center"/>
   <StackPanel Orientation="Horizontal">
    <Button x:Name="ScopeAll" Content="全部" Padding="10,5" FontSize="11" Margin="0,0,6,0"/>
    <Button x:Name="ScopeTask" Content="仅计划" Padding="10,5" FontSize="11" Margin="0,0,6,0"/>
    <Button x:Name="ScopeSummary" Content="仅总结" Padding="10,5" FontSize="11"/>
   </StackPanel>
  </DockPanel>
  <Border Grid.Row="3" Background="#FFFFFF" BorderBrush="#E5E7EB" BorderThickness="1" CornerRadius="12" Padding="8">
   <ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel x:Name="ResultList"/></ScrollViewer>
  </Border>
  <TextBlock Grid.Row="4" Text="点击任意结果跳转到对应日期 · 按 Esc 关闭" FontSize="11" Foreground="#86868B" Margin="0,10,0,0"/>
 </Grid>
</Window>
'@
    $dialog = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $markup))
    $dialog.Owner = $script:window
    $dialog.Resources.MergedDictionaries.Add($script:window.Resources)
    Fit-DialogToWorkArea $dialog
    $queryBox = $dialog.FindName('QueryBox')
    $countText = $dialog.FindName('CountText')
    $resultList = $dialog.FindName('ResultList')
    $scopeBtns = @{ all = $dialog.FindName('ScopeAll'); task = $dialog.FindName('ScopeTask'); summary = $dialog.FindName('ScopeSummary') }
    $brush = [Windows.Media.BrushConverter]::new()
    $state = @{ scope = 'all' }
    $datePickerRef = $script:Date; $tabsRef = $script:Tabs; $statusRef = $script:status

    $updateScopeVisual = {
        foreach ($k in $scopeBtns.Keys) {
            $b = $scopeBtns[$k]
            if ($k -eq $state.scope) {
                $b.Background = $brush.ConvertFromString('#4E8B6C'); $b.Foreground = [Windows.Media.Brushes]::White
            } else {
                $b.Background = $brush.ConvertFromString('#E8EEE7'); $b.Foreground = $brush.ConvertFromString('#365D4C')
            }
        }
    }.GetNewClosure()

    $runSearch = {
        $resultList.Children.Clear()
        $q = $queryBox.Text.Trim()
        if (-not $q) {
            $countText.Text = '输入关键词开始搜索'
            $hint = New-Object Windows.Controls.TextBlock
            $hint.Text = "支持搜索全部历史计划标题、备注、子步骤、标签与每日总结。`n例如输入：周报、项目、复盘"
            $hint.Foreground = $brush.ConvertFromString('#95A097'); $hint.Margin = '12,24,12,12'; $hint.LineHeight = 24; $hint.TextWrapping = 'Wrap'
            $resultList.Children.Add($hint) | Out-Null
            return
        }
        $hits = @(Search-PlannerRecords -Query $q -Scope $state.scope)
        $countText.Text = "找到 $($hits.Count) 条记录"
        if (-not $hits.Count) {
            $empty = New-Object Windows.Controls.TextBlock
            $empty.Text = "没有找到包含「$q」的记录。"
            $empty.Foreground = $brush.ConvertFromString('#95A097'); $empty.Margin = '12,24,12,12'
            $resultList.Children.Add($empty) | Out-Null
            return
        }
        foreach ($hit in $hits) {
            $item = $hit
            $btn = New-Object Windows.Controls.Button
            $btn.HorizontalContentAlignment = 'Stretch'; $btn.Padding = '12,9'; $btn.Margin = '0,0,0,6'
            $btn.Background = $brush.ConvertFromString('#FAFBF9')
            $sp = New-Object Windows.Controls.StackPanel
            $titleTb = New-Object Windows.Controls.TextBlock
            $titleTb.Text = $item.Title; $titleTb.FontSize = 13; $titleTb.FontWeight = 'SemiBold'; $titleTb.Foreground = $brush.ConvertFromString('#2B3A33'); $titleTb.TextWrapping = 'Wrap'
            $sp.Children.Add($titleTb) | Out-Null
            $metaTb = New-Object Windows.Controls.TextBlock
            $metaTb.Text = $item.Meta; $metaTb.FontSize = 11; $metaTb.Foreground = $brush.ConvertFromString('#6F8275'); $metaTb.Margin = '0,3,0,0'
            $sp.Children.Add($metaTb) | Out-Null
            if ($item.Snippet) {
                $snipTb = New-Object Windows.Controls.TextBlock
                $snipTb.Text = $item.Snippet; $snipTb.FontSize = 11; $snipTb.Foreground = $brush.ConvertFromString('#5E6B64'); $snipTb.Margin = '0,4,0,0'; $snipTb.TextWrapping = 'Wrap'
                $sp.Children.Add($snipTb) | Out-Null
            }
            $btn.Content = $sp
            $btn.Add_Click({
                $dialog.Close()
                $targetDate = [datetime]::ParseExact($item.Date, 'yyyy-MM-dd', $null)
                $datePickerRef.SelectedDate = $targetDate
                $tabsRef.SelectedIndex = if ($item.Kind -eq 'summary') { 1 } else { 0 }
                $statusRef.Text = '已跳转到 ' + $item.Date
            }.GetNewClosure())
            $resultList.Children.Add($btn) | Out-Null
        }
    }.GetNewClosure()

    foreach ($k in @('all','task','summary')) {
        $keyName = $k
        $scopeBtns[$keyName].Add_Click({ $state.scope = $keyName; & $updateScopeVisual; & $runSearch }.GetNewClosure())
    }
    $queryBox.Add_TextChanged($runSearch)
    $dialog.Add_PreviewKeyDown({ if ($_.Key -eq 'Escape') { $dialog.Close(); $_.Handled = $true } }.GetNewClosure())
    $dialog.Add_ContentRendered({ $queryBox.Focus() | Out-Null }.GetNewClosure())
    & $updateScopeVisual
    & $runSearch
    $dialog.ShowDialog() | Out-Null
}

# System Tray + Collapsible Floating Mini-Icon
function Get-TodayPendingCount {
    try {
        $todayKey = (Get-Date).ToString('yyyy-MM-dd')
        $items = @((Get-VisibleTasks $todayKey) | Where-Object { -not $_.task.forwardedTo })
        return @($items | Where-Object { -not (Test-TaskDoneForDay $_.task $todayKey) }).Count
    } catch { return 0 }
}
function Update-MiniIconBadge {
    if ($SelfTest) { return }
    $pending = Get-TodayPendingCount
    if ($script:miniBadgeBorder -and $script:miniBadgeText) {
        if ($pending -gt 0) {
            $script:miniBadgeText.Text = if ($pending -gt 99) { '99+' } else { [string]$pending }
            $script:miniBadgeBorder.Visibility = 'Visible'
        } else {
            $script:miniBadgeBorder.Visibility = 'Collapsed'
        }
    }
    if ($script:trayIcon) {
        $tip = if ($pending -gt 0) { "明日便签 · 今日剩余 $pending 项（单击显示/隐藏）" } else { '明日便签 · 今日已全部完成（单击显示/隐藏）' }
        if ($tip.Length -gt 63) { $tip = $tip.Substring(0, 63) }
        $script:trayIcon.Text = $tip
    }
}
function Ensure-MiniIconWindow {
    if ($null -ne $script:miniWindow) { return }
    [xml]$miniXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Title="明日便签图标" Width="62" Height="62" WindowStyle="None" AllowsTransparency="True" Background="Transparent" ShowInTaskbar="False" Topmost="True" ResizeMode="NoResize" ToolTip="单击展开明日便签 · 拖动可移动位置 · 右键菜单">
 <Grid x:Name="MiniRoot" Background="Transparent" Cursor="Hand">
  <Border x:Name="IconCircle" Width="50" Height="50" CornerRadius="25" Background="#EBF3ED" BorderBrush="#4E8B6C" BorderThickness="2" HorizontalAlignment="Center" VerticalAlignment="Center">
   <Border.Effect><DropShadowEffect Color="#294F3D" BlurRadius="10" ShadowDepth="2" Opacity="0.22"/></Border.Effect>
   <Grid>
    <Image x:Name="MiniImage" Width="30" Height="30" Stretch="Uniform" RenderOptions.BitmapScalingMode="HighQuality" HorizontalAlignment="Center" VerticalAlignment="Center" Visibility="Collapsed"/>
    <TextBlock x:Name="MiniFallback" Text="便签" FontSize="12" FontWeight="Bold" Foreground="#2F5B43" HorizontalAlignment="Center" VerticalAlignment="Center"/>
   </Grid>
  </Border>
  <Border x:Name="BadgeBorder" MinWidth="19" Height="19" CornerRadius="9.5" Background="#C95E4B" BorderBrush="#FFFFFF" BorderThickness="1.5" HorizontalAlignment="Right" VerticalAlignment="Top" Margin="0,2,2,0" Padding="4,0" Visibility="Collapsed">
   <TextBlock x:Name="BadgeText" Text="0" Foreground="#FFFFFF" FontSize="10" FontWeight="Bold" HorizontalAlignment="Center" VerticalAlignment="Center"/>
  </Border>
 </Grid>
</Window>
'@
    $mini = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $miniXaml))
    $script:miniWindow = $mini
    $script:miniBadgeBorder = $mini.FindName('BadgeBorder')
    $script:miniBadgeText = $mini.FindName('BadgeText')
    $icoPath = Join-Path $PSScriptRoot '明日便签.ico'
    if (Test-Path -LiteralPath $icoPath -PathType Leaf) {
        try {
            $icoStream = [IO.File]::Open($icoPath, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
            try {
                $icoDec = [Windows.Media.Imaging.BitmapDecoder]::Create($icoStream, [Windows.Media.Imaging.BitmapCreateOptions]::PreservePixelFormat, [Windows.Media.Imaging.BitmapCacheOption]::OnLoad)
                $bestFrame = $icoDec.Frames | Sort-Object PixelWidth -Descending | Select-Object -First 1
                if ($bestFrame) { $bestFrame.Freeze() }
            } finally { $icoStream.Dispose() }
            if ($bestFrame) {
                $imgCtrl = $mini.FindName('MiniImage')
                $imgCtrl.Source = $bestFrame; $imgCtrl.Visibility = 'Visible'
                $mini.FindName('MiniFallback').Visibility = 'Collapsed'
            }
        } catch { }
    }
    $ctx = New-Object Windows.Controls.ContextMenu
    $miOpen = New-Object Windows.Controls.MenuItem; $miOpen.Header = '展开明日便签'
    $miOpen.Add_Click({ Restore-FromMiniIcon })
    $miTrayOnly = New-Object Windows.Controls.MenuItem; $miTrayOnly.Header = '仅收到右下角托盘（隐藏桌面图标）'
    $miTrayOnly.Add_Click({
        $script:settings.hideFloatingIcon = $true; Save-PlannerSettings
        if ($script:trayMiniModeItem) { $script:trayMiniModeItem.Checked = $false }
        $script:miniWindow.Hide()
    })
    $miExit = New-Object Windows.Controls.MenuItem; $miExit.Header = '退出明日便签'
    $miExit.Add_Click({ Restore-FromMiniIcon; $script:window.Close() })
    [void]$ctx.Items.Add($miOpen); [void]$ctx.Items.Add($miTrayOnly); [void]$ctx.Items.Add((New-Object Windows.Controls.Separator)); [void]$ctx.Items.Add($miExit)
    $root = $mini.FindName('MiniRoot')
    $root.ContextMenu = $ctx

    $drag = @{ active = $false; moved = $false; startMouseX = 0; startMouseY = 0; startLeft = 0.0; startTop = 0.0 }
    $settingsRef = $script:settings
    $root.Add_PreviewMouseLeftButtonDown({
        $pt = [Windows.Forms.Control]::MousePosition
        $drag.active = $true; $drag.moved = $false
        $drag.startMouseX = $pt.X; $drag.startMouseY = $pt.Y
        $drag.startLeft = $mini.Left; $drag.startTop = $mini.Top
        [void]$root.CaptureMouse()
        $_.Handled = $true
    }.GetNewClosure())
    $root.Add_PreviewMouseMove({
        if (-not $drag.active) { return }
        $pt = [Windows.Forms.Control]::MousePosition
        $dx = $pt.X - $drag.startMouseX; $dy = $pt.Y - $drag.startMouseY
        if ([Math]::Abs($dx) -gt 4 -or [Math]::Abs($dy) -gt 4) { $drag.moved = $true }
        if ($drag.moved) {
            $dpi = [Windows.Media.VisualTreeHelper]::GetDpi($mini)
            $scaleX = if ($dpi.DpiScaleX -gt 0) { $dpi.DpiScaleX } else { 1.0 }
            $scaleY = if ($dpi.DpiScaleY -gt 0) { $dpi.DpiScaleY } else { 1.0 }
            $newLeft = $drag.startLeft + ($dx / $scaleX)
            $newTop = $drag.startTop + ($dy / $scaleY)
            $vLeft = [Windows.SystemParameters]::VirtualScreenLeft
            $vTop = [Windows.SystemParameters]::VirtualScreenTop
            $vRight = $vLeft + [Windows.SystemParameters]::VirtualScreenWidth - $mini.Width
            $vBottom = $vTop + [Windows.SystemParameters]::VirtualScreenHeight - $mini.Height
            $mini.Left = [Math]::Max($vLeft, [Math]::Min($vRight, $newLeft))
            $mini.Top = [Math]::Max($vTop, [Math]::Min($vBottom, $newTop))
        }
    }.GetNewClosure())
    $root.Add_PreviewMouseLeftButtonUp({
        if (-not $drag.active) { return }
        $drag.active = $false
        $root.ReleaseMouseCapture()
        if ($drag.moved) {
            $settingsRef.miniIconLeft = [Math]::Round($mini.Left, 1)
            $settingsRef.miniIconTop = [Math]::Round($mini.Top, 1)
            Save-PlannerSettings
        } else {
            Restore-FromMiniIcon
        }
        $_.Handled = $true
    }.GetNewClosure())
}
function Apply-WindowLayout {
    if (-not $script:window) { return }
    $work = [Windows.SystemParameters]::WorkArea
    $maxW = [Math]::Max(390.0, [Math]::Floor($work.Width - 24))
    $maxH = [Math]::Max(460.0, [Math]::Floor($work.Height * 0.90))
    if ($script:window.MinHeight -gt $maxH) { $script:window.MinHeight = $maxH }
    if ($script:window.MinWidth -gt $maxW) { $script:window.MinWidth = $maxW }

    $targetW = if ($null -ne $script:settings.windowWidth -and [double]$script:settings.windowWidth -ge $script:window.MinWidth) { [double]$script:settings.windowWidth } else { 500.0 }
    $targetH = if ($null -ne $script:settings.windowHeight -and [double]$script:settings.windowHeight -ge $script:window.MinHeight) { [double]$script:settings.windowHeight } else { 780.0 }
    $script:window.Width = [Math]::Min($maxW, [Math]::Max($script:window.MinWidth, $targetW))
    $script:window.Height = [Math]::Min($maxH, [Math]::Max($script:window.MinHeight, $targetH))

    if ($null -ne $script:settings.windowLeft -and $null -ne $script:settings.windowTop) {
        $vLeft = [Windows.SystemParameters]::VirtualScreenLeft
        $vTop = [Windows.SystemParameters]::VirtualScreenTop
        $vRight = $vLeft + [Windows.SystemParameters]::VirtualScreenWidth
        $vBottom = $vTop + [Windows.SystemParameters]::VirtualScreenHeight
        $savedLeft = [double]$script:settings.windowLeft
        $savedTop = [double]$script:settings.windowTop
        $inBounds = ($savedLeft + 80 -ge $vLeft) -and ($savedLeft -le $vRight - 80) -and ($savedTop -ge $vTop - 10) -and ($savedTop -le $vBottom - 80)
        if ($inBounds) {
            $script:window.WindowStartupLocation = 'Manual'
            $script:window.Left = [Math]::Max($vLeft, [Math]::Min($vRight - $script:window.Width, $savedLeft))
            $script:window.Top = [Math]::Max($vTop, [Math]::Min($vBottom - $script:window.Height, $savedTop))
        }
    }
    Set-WindowTopmost ([bool]$script:settings.windowTopmost) -SkipSave
    Set-WindowLocked ([bool]$script:settings.windowLocked) -SkipSave
}
function Save-WindowBounds {
    if ($SelfTest -or -not $script:window -or -not $script:settings) { return }
    if (-not $script:window.IsVisible -or $script:window.WindowState -ne 'Normal') { return }
    if ([double]::IsNaN($script:window.Left) -or [double]::IsNaN($script:window.Top)) { return }
    $w = if ($script:window.ActualWidth -gt 0) { $script:window.ActualWidth } else { $script:window.Width }
    $h = if ($script:window.ActualHeight -gt 0) { $script:window.ActualHeight } else { $script:window.Height }
    if ($w -lt $script:window.MinWidth -or $h -lt $script:window.MinHeight) { return }
    $script:settings.windowWidth = [Math]::Round($w, 0)
    $script:settings.windowHeight = [Math]::Round($h, 0)
    $script:settings.windowLeft = [Math]::Round($script:window.Left, 0)
    $script:settings.windowTop = [Math]::Round($script:window.Top, 0)
    Save-PlannerSettings
}
function Request-SaveWindowBounds {
    if ($SelfTest -or $script:loading -or -not $script:window.IsVisible) { return }
    if (-not $script:boundsTimer) {
        $script:boundsTimer = New-Object Windows.Threading.DispatcherTimer
        $script:boundsTimer.Interval = [TimeSpan]::FromMilliseconds(450)
        $script:boundsTimer.Add_Tick({ $script:boundsTimer.Stop(); Save-WindowBounds })
    }
    $script:boundsTimer.Stop()
    $script:boundsTimer.Start()
}
function Set-WindowTopmost([bool]$enabled, [switch]$SkipSave) {
    if ($script:window) { $script:window.Topmost = $enabled }
    if ($script:Pin) { $script:Pin.IsChecked = $enabled }
    if ($script:trayTopmostItem) { $script:trayTopmostItem.Checked = $enabled }
    if ($script:settings) {
        $script:settings.windowTopmost = $enabled
        if (-not $SkipSave) { Save-PlannerSettings }
    }
}
function Set-WindowLocked([bool]$locked, [switch]$SkipSave) {
    if ($script:window) {
        $script:window.ResizeMode = if ($locked) { 'NoResize' } else { 'CanResizeWithGrip' }
    }
    if ($script:LockPos) { $script:LockPos.IsChecked = $locked }
    if ($script:trayLockItem) { $script:trayLockItem.Checked = $locked }
    if ($script:settings) {
        $script:settings.windowLocked = $locked
        if (-not $SkipSave) { Save-PlannerSettings }
    }
}
function Start-WakeListener {
    if ($SelfTest) { return }
    try {
        if (-not $script:wakeEvent) {
            $script:wakeEvent = New-Object Threading.EventWaitHandle($false, [Threading.EventResetMode]::AutoReset, 'Local\TomorrowNotePlanner_Wake')
        }
        $script:wakeTimer = New-Object Windows.Threading.DispatcherTimer
        $script:wakeTimer.Interval = [TimeSpan]::FromMilliseconds(250)
        $script:wakeTimer.Add_Tick({
            if ($script:wakeEvent -and $script:wakeEvent.WaitOne(0)) {
                Restore-FromMiniIcon
            }
        })
        $script:wakeTimer.Start()
    } catch { }
}
function Stop-WakeListener {
    if ($script:wakeTimer) { try { $script:wakeTimer.Stop() } catch { }; $script:wakeTimer = $null }
    if ($script:wakeEvent) { try { $script:wakeEvent.Dispose() } catch { }; $script:wakeEvent = $null }
}
function Hide-ToMiniIcon {
    if ($SelfTest) { $script:window.WindowState = 'Minimized'; return }
    Save-WindowBounds
    Flush-PendingSave
    $script:isHiddenToIcon = $true
    $script:window.Hide()
    $script:window.ShowInTaskbar = $false
    if (-not $script:settings.hideFloatingIcon) {
        Ensure-MiniIconWindow
        $work = [Windows.SystemParameters]::WorkArea
        if ($null -ne $script:settings.miniIconLeft -and $null -ne $script:settings.miniIconTop) {
            $script:miniWindow.Left = [Math]::Max([Windows.SystemParameters]::VirtualScreenLeft, [Math]::Min([Windows.SystemParameters]::VirtualScreenLeft + [Windows.SystemParameters]::VirtualScreenWidth - 62, [double]$script:settings.miniIconLeft))
            $script:miniWindow.Top = [Math]::Max([Windows.SystemParameters]::VirtualScreenTop, [Math]::Min([Windows.SystemParameters]::VirtualScreenTop + [Windows.SystemParameters]::VirtualScreenHeight - 62, [double]$script:settings.miniIconTop))
        } else {
            $script:miniWindow.Left = [Math]::Max($work.Left, [Math]::Min($work.Right - 72, $script:window.Left + $script:window.ActualWidth - 68))
            $script:miniWindow.Top = [Math]::Max($work.Top, [Math]::Min($work.Bottom - 72, $script:window.Top + 16))
        }
        Update-MiniIconBadge
        $script:miniWindow.Show()
    } else {
        Update-MiniIconBadge
    }
}
function Restore-FromMiniIcon {
    $script:isHiddenToIcon = $false
    if ($script:miniWindow -and $script:miniWindow.IsVisible) { $script:miniWindow.Hide() }
    $script:window.ShowInTaskbar = $true
    $script:window.Show()
    if ($script:window.WindowState -eq 'Minimized') { $script:window.WindowState = 'Normal' }
    $script:window.Activate() | Out-Null
}
function Toggle-WindowVisibility {
    if ($script:isHiddenToIcon -or -not $script:window.IsVisible) { Restore-FromMiniIcon }
    else { Hide-ToMiniIcon }
}
function Set-HideFloatingIconMode([bool]$hideFloating) {
    $script:settings.hideFloatingIcon = $hideFloating
    Save-PlannerSettings
    if ($script:isHiddenToIcon) {
        if ($script:settings.hideFloatingIcon) { if ($script:miniWindow) { $script:miniWindow.Hide() } }
        else { Hide-ToMiniIcon }
    }
}
function Set-TopmostFromTray([bool]$enabled) {
    Set-WindowTopmost $enabled
}
function Set-LockedFromTray([bool]$locked) {
    Set-WindowLocked $locked
}
function Initialize-TrayAndMiniIcon {
    if ($SelfTest) { return }
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    $icon = New-Object Windows.Forms.NotifyIcon
    $icoPath = Join-Path $PSScriptRoot '明日便签.ico'
    if (Test-Path -LiteralPath $icoPath -PathType Leaf) {
        $icon.Icon = New-Object Drawing.Icon($icoPath)
    } else {
        $icon.Icon = [Drawing.SystemIcons]::Application
    }
    $icon.Text = '明日便签（单击显示/隐藏）'
    $icon.Visible = $true

    $menu = New-Object Windows.Forms.ContextMenuStrip
    $miToggle = New-Object Windows.Forms.ToolStripMenuItem('显示 / 隐藏 明日便签')
    $miToggle.Add_Click({ Toggle-WindowVisibility })
    $miMiniMode = New-Object Windows.Forms.ToolStripMenuItem('隐藏时显示桌面悬浮图标')
    $miMiniMode.CheckOnClick = $true
    $miMiniMode.Checked = -not [bool]$script:settings.hideFloatingIcon
    $miMiniMode.Add_Click({
        Set-HideFloatingIconMode (-not $miMiniMode.Checked)
    }.GetNewClosure())
    $script:trayMiniModeItem = $miMiniMode
    $miTop = New-Object Windows.Forms.ToolStripMenuItem('窗口置顶')
    $miTop.CheckOnClick = $true
    $miTop.Checked = [bool]$script:Pin.IsChecked
    $miTop.Add_Click({
        Set-TopmostFromTray $miTop.Checked
    }.GetNewClosure())
    $script:trayTopmostItem = $miTop
    $miLock = New-Object Windows.Forms.ToolStripMenuItem('固定窗口位置与大小')
    $miLock.CheckOnClick = $true
    $miLock.Checked = [bool]$script:settings.windowLocked
    $miLock.Add_Click({
        Set-LockedFromTray $miLock.Checked
    }.GetNewClosure())
    $script:trayLockItem = $miLock
    $miWeek = New-Object Windows.Forms.ToolStripMenuItem('打开每周回顾')
    $miWeek.Add_Click({ Restore-FromMiniIcon; Show-Week })
    $miDigest = New-Object Windows.Forms.ToolStripMenuItem('日报设置与导入')
    $miDigest.Add_Click({ Restore-FromMiniIcon; Show-DigestSettings })
    $miExit = New-Object Windows.Forms.ToolStripMenuItem('退出明日便签')
    $miExit.Add_Click({ Restore-FromMiniIcon; $script:window.Close() })
    [void]$menu.Items.Add($miToggle)
    [void]$menu.Items.Add($miMiniMode)
    [void]$menu.Items.Add($miTop)
    [void]$menu.Items.Add($miLock)
    [void]$menu.Items.Add($miWeek)
    [void]$menu.Items.Add($miDigest)
    [void]$menu.Items.Add((New-Object Windows.Forms.ToolStripSeparator))
    [void]$menu.Items.Add($miExit)
    $icon.ContextMenuStrip = $menu
    $icon.Add_MouseClick({
        if ($_.Button -eq [Windows.Forms.MouseButtons]::Left) { Toggle-WindowVisibility }
    })
    $script:trayIcon = $icon
    Update-MiniIconBadge

    # Register optional global hotkey Alt+Shift+M to summon/hide from anywhere
    try {
        if (-not ('TomorrowNoteHotkey' -as [type])) {
            Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class TomorrowNoteHotkey {
    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);
    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool UnregisterHotKey(IntPtr hWnd, int id);
}
'@
        }
        $script:window.Add_SourceInitialized({
            try {
                $helper = New-Object Windows.Interop.WindowInteropHelper($script:window)
                $hwnd = $helper.Handle
                $script:hotkeySource = [Windows.Interop.HwndSource]::FromHwnd($hwnd)
                $script:hotkeySource.AddHook([Windows.Interop.HwndSourceHook]{
                    param([IntPtr]$h, [int]$msg, [IntPtr]$wParam, [IntPtr]$lParam, [ref]$handled)
                    if ($msg -eq 0x0312 -and $wParam.ToInt32() -eq $script:hotkeyId) {
                        Toggle-WindowVisibility
                        $handled.Value = $true
                    }
                    return [IntPtr]::Zero
                })
                # MOD_ALT (0x0001) | MOD_SHIFT (0x0004) = 0x0005, VK_M = 0x4D
                $script:hotkeyRegistered = [TomorrowNoteHotkey]::RegisterHotKey($hwnd, $script:hotkeyId, 0x0005, 0x4D)
            } catch { }
        })
    } catch { }
}
function Dispose-TrayAndMiniIcon {
    Stop-WakeListener
    if ($script:digestPollTimer) { try { $script:digestPollTimer.Stop() } catch { }; $script:digestPollTimer = $null }
    if ($script:digestAsync -and $script:digestAsync.ps) { try { $script:digestAsync.ps.Dispose() } catch { }; $script:digestAsync = $null }
    if ($script:boundsTimer) { try { $script:boundsTimer.Stop() } catch { }; $script:boundsTimer = $null }
    if ($script:hotkeyRegistered -and $script:window) {
        try {
            $helper = New-Object Windows.Interop.WindowInteropHelper($script:window)
            [void][TomorrowNoteHotkey]::UnregisterHotKey($helper.Handle, $script:hotkeyId)
        } catch { }
        $script:hotkeyRegistered = $false
    }
    if ($script:miniWindow) {
        try { $script:miniWindow.Close() } catch { }
        $script:miniWindow = $null
    }
    if ($script:trayIcon) {
        try { $script:trayIcon.Visible = $false; $script:trayIcon.Dispose() } catch { }
        $script:trayIcon = $null
    }
}
