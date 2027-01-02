# Scheduling, ordering and weekly reviews. All dates use local calendar days.
if (-not (Get-Command Get-PlannerLabels -ErrorAction SilentlyContinue)) {
    $enhPath = Join-Path $PSScriptRoot 'Enhancements.ps1'
    if (Test-Path -LiteralPath $enhPath) { . $enhPath }
}
function Normalize-TimeText([string]$value) {
    $normalized = if ($null -eq $value) { '' } else { ([string]$value).Trim() }
    if (-not $normalized) { return '' }
    $isPm = $normalized -match '下午|晚上|PM|pm'
    $isAm = $normalized -match '上午|AM|am'
    $normalized = $normalized -replace '\s+', ''
    $normalized = $normalized -replace '上午|下午|晚上|AM|PM|am|pm', ''
    if ($normalized -match '^(?<hour>\d{1,2})点$') { $normalized = $matches.hour + ':00' }
    else { $normalized = $normalized -replace '点', ':' }
    $normalized = $normalized -replace '分$', ''
    if ($normalized -notmatch '^(?<hour>\d{1,2})(?::(?<minute>\d{1,2}))?$') { return $null }
    $hour = [int]$matches.hour
    $minute = if ($matches.minute) { [int]$matches.minute } else { 0 }
    if ($isPm -and $hour -lt 12) { $hour += 12 }
    if ($isAm -and $hour -eq 12) { $hour = 0 }
    if ($hour -gt 23 -or $minute -gt 59) { return $null }
    return '{0:00}:{1:00}' -f $hour, $minute
}
function Initialize-TimePicker($control) {
    if (-not ($control -is [Windows.Controls.ComboBox])) { return }
    $control.Items.Clear()
    [void]$control.Items.Add('不设置')
    for ($hour = 0; $hour -lt 24; $hour++) {
        for ($minute = 0; $minute -lt 60; $minute += 5) {
            [void]$control.Items.Add(('{0:00}:{1:00}' -f $hour, $minute))
        }
    }
    $control.SelectedIndex = 0
}
function Get-TimeText($control) {
    if ($control -is [Windows.Controls.ComboBox]) {
        $value = [string]$control.SelectedItem
        if (-not $value -or $value -eq '不设置') { return '' }
        return $value.Trim()
    }
    return if ($control) { [string]$control.Text.Trim() } else { '' }
}
function Set-TimeText($control, [string]$value) {
    if (-not $control) { return }
    if ($control -is [Windows.Controls.ComboBox]) {
        $normalized = Normalize-TimeText $value
        if (-not $normalized) { $control.SelectedIndex = 0; return }
        $match = @($control.Items | Where-Object { [string]$_ -eq $normalized } | Select-Object -First 1)
        if (-not $match) { [void]$control.Items.Add($normalized) }
        $control.SelectedItem = $normalized
        return
    }
    $control.Text = [string]$value
}
function Get-ComposerDay([string]$prefix) { if ($prefix -eq 'Today') { return $script:day } else { return Next-Day } }
function Get-IsoWeekday([datetime]$date) { $value = [int]$date.DayOfWeek; if ($value -eq 0) { return 7 }; return $value }
function Get-RepeatDayControls([string]$prefix, $root = $script:window) {
    $suffixes = @('Mon','Tue','Wed','Thu','Fri','Sat','Sun')
    return @(foreach ($suffix in $suffixes) { $root.FindName($prefix + 'Repeat' + $suffix) })
}
function Get-SelectedRepeatDays([string]$prefix, $root = $script:window) {
    $controls = @(Get-RepeatDayControls $prefix $root); $days = @()
    for ($i = 0; $i -lt $controls.Count; $i++) { if ($controls[$i] -and $controls[$i].IsChecked) { $days += ($i + 1) } }
    return @($days)
}
function Set-RepeatControls([string]$prefix, [bool]$enabled, $days, $root = $script:window) {
    $toggle = $root.FindName($prefix + 'RepeatWeekly'); if ($toggle) { $toggle.IsChecked = $enabled }
    $selected = @($days | ForEach-Object { [int]$_ })
    $controls = @(Get-RepeatDayControls $prefix $root)
    for ($i = 0; $i -lt $controls.Count; $i++) { if ($controls[$i]) { $controls[$i].IsChecked = $selected -contains ($i + 1); $controls[$i].IsEnabled = $enabled } }
}
function Get-RepeatLabel($days) {
    $labels = @('','一','二','三','四','五','六','日')
    return ((@($days | ForEach-Object { $labels[[int]$_] })) -join '、')
}
function Test-TaskDoneForDay($task, [string]$key) {
    if ($task.repeatWeekly) { return @($task.completedDates) -contains $key }
    return [bool]$task.done
}
function Normalize-Task($task, [string]$owner) {
    if (-not $task.startDate) { $task.startDate = $owner }
    if (-not $task.endDate) { $task.endDate = $task.startDate }
    if (-not $task.priority) { $task.priority = '普通' }
    $task.label = Normalize-TaskLabel ([string]$task.label)
    if ($null -eq $task.startTime) { $task.startTime = '' } else { $task.startTime = [string]$task.startTime }
    if ($null -eq $task.endTime) { $task.endTime = '' } else { $task.endTime = [string]$task.endTime }
    if ($null -eq $task.repeatWeekly) { $task.repeatWeekly = $false } else { $task.repeatWeekly = [bool]$task.repeatWeekly }
    if ($null -eq $task.repeatDays) { $task.repeatDays = @() } else { $task.repeatDays = @($task.repeatDays | ForEach-Object { [int]$_ }) }
    if ($null -eq $task.completedDates) { $task.completedDates = @() } else { $task.completedDates = @($task.completedDates | ForEach-Object { [string]$_ }) }
    if ($null -eq $task.notes) { $task.notes = '' } else { $task.notes = [string]$task.notes }
    if ($null -eq $task.subtasks) { $task.subtasks = @() }
    else {
        $normalizedSubs = @()
        foreach ($st in @($task.subtasks)) {
            if ($null -eq $st) { continue }
            if ($st -is [hashtable]) {
                $st.id = if ($st.id) { [string]$st.id } else { [guid]::NewGuid().ToString() }
                $st.text = [string]$st.text
                $st.done = [bool]$st.done
                $normalizedSubs += $st
            } else {
                $sid = if ($st.id) { [string]$st.id } else { [guid]::NewGuid().ToString() }
                $normalizedSubs += @{ id = $sid; text = [string]$st.text; done = [bool]$st.done }
            }
        }
        $task.subtasks = $normalizedSubs
    }
    if (-not $task.completedAt -and $task.done) { $task.completedAt = $owner; $task.completionEstimated = $true }
    return $task
}
function Get-AllTasks {
    foreach ($key in @($script:store.Keys | Sort-Object)) {
        foreach ($task in (Get-Day $key).tasks) {
            $task = Normalize-Task $task $key
            @{ task = $task; owner = $key }
        }
    }
}
function Get-SharedTaskOrderState {
    $latest = $null
    foreach ($day in $script:store.Values) {
        if ($day.sharedOrderRevision -and ($null -eq $latest -or [long]$day.sharedOrderRevision -gt [long]$latest.sharedOrderRevision)) { $latest = $day }
    }
    return $latest
}
function Get-VisibleTasks([string]$key) {
    $visible = @(Get-AllTasks | Where-Object {
        $t = $_.task
        if ($t.repeatWeekly) {
            $weekday = Get-IsoWeekday ([datetime]::ParseExact($key, 'yyyy-MM-dd', $null))
            $t.startDate -le $key -and $t.endDate -ge $key -and @($t.repeatDays) -contains $weekday
        } else {
            ($t.startDate -le $key -and $t.endDate -ge $key) -or
            ($key -eq (Get-Date -Format 'yyyy-MM-dd') -and $t.endDate -lt $key -and -not $t.done -and -not $t.forwardedTo)
        }
    })
    $order = @((Get-Day $key).taskOrder)
    $fallback = @{}
    for ($n = 0; $n -lt $visible.Count; $n++) { $fallback[$visible[$n].task.id] = $n }
    $sorted = @($visible | Sort-Object @{ Expression = { $i = [array]::IndexOf($order, $_.task.id); if ($i -lt 0) { 100000 } else { $i } } }, @{ Expression = { $fallback[$_.task.id] } })
    $state = Get-SharedTaskOrderState
    if ($null -ne $state) {
        $ranks = @{}; $rank = 0
        foreach ($id in @($state.sharedTaskOrder)) { $ranks[[string]$id] = $rank; $rank++ }
        $shared = @($sorted | Where-Object { $ranks.ContainsKey([string]$_.task.id) } | Sort-Object { $ranks[[string]$_.task.id] })
        $next = 0
        for ($i = 0; $i -lt $sorted.Count; $i++) {
            if ($ranks.ContainsKey([string]$sorted[$i].task.id)) { $sorted[$i] = $shared[$next]; $next++ }
        }
    }
    return $sorted
}
function Refresh-TaskLists {
    Draw-Tasks $script:TodayList $script:day
    Draw-Tasks $script:TomorrowList (Next-Day)
    Update-Progress
}
function Move-Task([string]$key, [string]$sourceId, [string]$targetId, [bool]$after) {
    if ($sourceId -eq $targetId) { return }
    $ids = @((Get-VisibleTasks $key) | ForEach-Object { $_.task.id })
    if ($ids -notcontains $sourceId -or $ids -notcontains $targetId) { return }
    $list = New-Object 'Collections.Generic.List[string]'
    foreach ($id in $ids) { if ($id -ne $sourceId) { $list.Add($id) } }
    $index = $list.IndexOf($targetId)
    if ($after) { $index++ }
    $list.Insert($index, $sourceId)
    $state = Get-SharedTaskOrderState
    $revision = if ($null -ne $state) { [long]$state.sharedOrderRevision + 1 } else { 1L }
    $merged = New-Object 'Collections.Generic.List[string]'
    $seen = New-Object 'Collections.Generic.HashSet[string]'
    foreach ($id in @($state.sharedTaskOrder) + @($list.ToArray())) {
        if ($id -and $seen.Add([string]$id)) { $merged.Add([string]$id) }
    }
    $selected = New-Object 'Collections.Generic.HashSet[string]'
    foreach ($id in $list) { [void]$selected.Add($id) }
    $next = 0
    for ($i = 0; $i -lt $merged.Count; $i++) {
        if ($selected.Contains($merged[$i])) { $merged[$i] = $list[$next]; $next++ }
    }
    $day = Get-Day $key
    $day.taskOrder = @($list.ToArray())
    $day.sharedTaskOrder = @($merged.ToArray()); $day.sharedOrderRevision = $revision
    Save-Data
    Draw-Tasks $script:TodayList $script:day
    Draw-Tasks $script:TomorrowList (Next-Day)
}
function Update-Progress {
    $items = @((Get-VisibleTasks $script:day) | Where-Object { -not $_.task.forwardedTo })
    $count = @($items | Where-Object { Test-TaskDoneForDay $_.task $script:day }).Count
    $script:ProgressText.Text = "已完成 $count / $($items.Count) 项"
    $script:Progress.Value = if ($items.Count) { 100 * $count / $items.Count } else { 0 }
    if (Get-Command Update-MiniIconBadge -ErrorAction SilentlyContinue) { Update-MiniIconBadge }
}
function Set-Composer([string]$prefix, [string]$key) {
    $d = Get-Day $key
    $start = $script:window.FindName($prefix + 'Start')
    $end = $script:window.FindName($prefix + 'End')
    $startTime = $script:window.FindName($prefix + 'StartTime')
    $endTime = $script:window.FindName($prefix + 'EndTime')
    $priority = $script:window.FindName($prefix + 'Priority')
    $start.SelectedDate = Parse-IsoDate $(if ($d.draftStart) { $d.draftStart } else { $key })
    $end.SelectedDate = Parse-IsoDate $(if ($d.draftEnd) { $d.draftEnd } else { $key })
    Set-TimeText $startTime ([string]$d.draftStartTime)
    Set-TimeText $endTime ([string]$d.draftEndTime)
    $priority.SelectedItem = $(if ($d.draftPriority) { $d.draftPriority } else { '普通' })
    Set-RepeatControls $prefix ([bool]$d.draftRepeatWeekly) @($d.draftRepeatDays)
    $labelPicker = $script:window.FindName($prefix + 'LabelPicker')
    $labelPicker.SelectedItem = if ($d.draftLabel) { $d.draftLabel } else { '无标签' }
    Set-LabelAppearance $labelPicker ([string]$d.draftLabel)
}
function Save-Composer([string]$prefix, [string]$key) {
    if ($script:loading) { return }
    $d = Get-Day $key
    $a = $script:window.FindName($prefix + 'Start').SelectedDate
    $b = $script:window.FindName($prefix + 'End').SelectedDate
    $startTimeBox = $script:window.FindName($prefix + 'StartTime')
    $endTimeBox = $script:window.FindName($prefix + 'EndTime')
    $startTime = Normalize-TimeText (Get-TimeText $startTimeBox)
    $endTime = Normalize-TimeText (Get-TimeText $endTimeBox)
    $d.draftStart = if ($a) { $a.ToString('yyyy-MM-dd') } else { '' }
    $d.draftEnd = if ($b) { $b.ToString('yyyy-MM-dd') } else { '' }
    $d.draftStartTime = if ($null -eq $startTime) { [string]$startTimeBox.Text.Trim() } else { $startTime }
    $d.draftEndTime = if ($null -eq $endTime) { [string]$endTimeBox.Text.Trim() } else { $endTime }
    $d.draftPriority = [string]$script:window.FindName($prefix + 'Priority').SelectedItem
    $d.draftRepeatWeekly = [bool]$script:window.FindName($prefix + 'RepeatWeekly').IsChecked
    $d.draftRepeatDays = @(Get-SelectedRepeatDays $prefix)
    $d.draftLabel = Normalize-TaskLabel ([string]$script:window.FindName($prefix + 'LabelPicker').SelectedItem)
    Save-Data
}
function Add-Task($inputBox, [string]$key) {
    $value = $inputBox.Text.Trim()
    if (-not $value) { return }
    $prefix = if ($inputBox -eq $script:TodayInput) { 'Today' } else { 'Tomorrow' }
    $a = $script:window.FindName($prefix + 'Start').SelectedDate
    $b = $script:window.FindName($prefix + 'End').SelectedDate
    $startTime = Normalize-TimeText (Get-TimeText $script:window.FindName($prefix + 'StartTime'))
    $endTime = Normalize-TimeText (Get-TimeText $script:window.FindName($prefix + 'EndTime'))
    $repeatWeekly = [bool]$script:window.FindName($prefix + 'RepeatWeekly').IsChecked
    $repeatDays = @(Get-SelectedRepeatDays $prefix)
    if (-not $a -or -not $b -or $b -lt $a) { $script:status.Text = '请选择有效日期，截止日期不能早于开始日期。'; return }
    if ($null -eq $startTime -or $null -eq $endTime) { $script:status.Text = '时间格式请使用 24 小时制，例如 14:00。'; return }
    if (($startTime -and -not $endTime) -or (-not $startTime -and $endTime)) { $script:status.Text = '请同时填写开始和结束时间，或都留空。'; return }
    if ($startTime -and $endTime -and $a.Date -eq $b.Date -and ([TimeSpan]::Parse($endTime) -lt [TimeSpan]::Parse($startTime))) { $script:status.Text = '结束时间不能早于开始时间。'; return }
    if ($repeatWeekly -and -not $repeatDays.Count) { $script:status.Text = '请选择每周需要开展的星期。'; return }
    $task = @{ id = [guid]::NewGuid().ToString(); text = $value; done = $false; startDate = $a.ToString('yyyy-MM-dd'); endDate = $b.ToString('yyyy-MM-dd'); startTime = $startTime; endTime = $endTime; priority = [string]$script:window.FindName($prefix + 'Priority').SelectedItem; completedAt = ''; repeatWeekly = $repeatWeekly; repeatDays = @($repeatDays); completedDates = @(); notes = ''; subtasks = @() }
    $task.label = Normalize-TaskLabel ([string]$script:window.FindName($prefix + 'LabelPicker').SelectedItem)
    $d = Get-Day $task.startDate
    $d.tasks = @($d.tasks) + $task
    (Get-Day $key).draft = ''; $inputBox.Clear(); Save-Data; Refresh-View
    if ($repeatWeekly) { $script:status.Text = '已添加每周' + (Get-RepeatLabel $repeatDays) + '的重复计划。' }
    if ($task.startDate -gt $key) { $script:status.Text = '已保存，将从 ' + $task.startDate + ' 开始显示。' }
    $inputBox.Focus() | Out-Null
}
function Edit-Schedule($task) {
    [xml]$markup = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Title="计划时间" Width="460" Height="470" ResizeMode="NoResize" WindowStartupLocation="CenterOwner" Background="#F5F5F7" Foreground="#303C36" FontFamily="Segoe UI, Microsoft YaHei UI"><Border Margin="8" CornerRadius="16" Background="#F5F5F7" BorderBrush="#E2E3E7" BorderThickness="1"><StackPanel Margin="22"><TextBlock Text="编辑计划时间" FontSize="19" FontWeight="SemiBold"/><TextBlock Text="日期必填，时间从列表中选择" Foreground="#86868B" FontSize="11" Margin="0,6,0,17"/><Grid><Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="12"/><ColumnDefinition/></Grid.ColumnDefinitions><StackPanel Grid.Column="0"><TextBlock Text="开始日期" FontSize="11" Foreground="#6E8173"/><DatePicker x:Name="Start" Height="31" Margin="0,5,0,0"/></StackPanel><StackPanel Grid.Column="2"><TextBlock Text="截止日期" FontSize="11" Foreground="#6E8173"/><DatePicker x:Name="End" Height="31" Margin="0,5,0,0"/></StackPanel></Grid><Grid Margin="0,16,0,0"><Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="12"/><ColumnDefinition/></Grid.ColumnDefinitions><StackPanel Grid.Column="0"><TextBlock Text="开始时间" FontSize="11" Foreground="#6E8173"/><ComboBox x:Name="StartTime" Height="31" HorizontalContentAlignment="Center" IsEditable="False" IsTextSearchEnabled="False" MaxDropDownHeight="230" ToolTip="从列表中选择开始时间"/></StackPanel><StackPanel Grid.Column="2"><TextBlock Text="结束时间" FontSize="11" Foreground="#6E8173"/><ComboBox x:Name="EndTime" Height="31" HorizontalContentAlignment="Center" IsEditable="False" IsTextSearchEnabled="False" MaxDropDownHeight="230" ToolTip="从列表中选择结束时间"/></StackPanel></Grid><StackPanel Margin="0,16,0,0"><DockPanel><TextBlock DockPanel.Dock="Right" Text="截止日期控制最后一周" FontSize="10" Foreground="#86868B" VerticalAlignment="Center"/><CheckBox x:Name="RepeatWeekly" Content="每周重复" FontSize="11" FontWeight="SemiBold"/></DockPanel><WrapPanel Margin="0,8,0,0"><CheckBox x:Name="RepeatMon" Content="一" Margin="0,0,12,0"/><CheckBox x:Name="RepeatTue" Content="二" Margin="0,0,12,0"/><CheckBox x:Name="RepeatWed" Content="三" Margin="0,0,12,0"/><CheckBox x:Name="RepeatThu" Content="四" Margin="0,0,12,0"/><CheckBox x:Name="RepeatFri" Content="五" Margin="0,0,12,0"/><CheckBox x:Name="RepeatSat" Content="六" Margin="0,0,12,0"/><CheckBox x:Name="RepeatSun" Content="日"/></WrapPanel></StackPanel><TextBlock Text="留空时间则按全天计划处理 · 每 5 分钟一个选项" Foreground="#86868B" FontSize="10" Margin="0,11,0,0"/><TextBlock x:Name="Error" Foreground="#B25545" FontSize="11" TextWrapping="Wrap" Margin="0,8,0,6"/><Button x:Name="Save" Content="保存" Background="#4E8B6C" Foreground="White" Padding="15,8" HorizontalAlignment="Right"/></StackPanel></Border></Window>
'@
    $dialog = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $markup)); $dialog.Owner = $script:window
    $dialog.Resources.MergedDictionaries.Add($script:window.Resources)
    Fit-DialogToWorkArea $dialog
    $start = $dialog.FindName('Start'); $end = $dialog.FindName('End'); $startTime = $dialog.FindName('StartTime'); $endTime = $dialog.FindName('EndTime'); $repeatWeekly = $dialog.FindName('RepeatWeekly'); $errorText = $dialog.FindName('Error')
    $calendarStyle = $script:window.FindResource('PlannerCalendar')
    $start.CalendarStyle = $calendarStyle; $end.CalendarStyle = $calendarStyle
    Initialize-DatePickerVisual $start; Initialize-DatePickerVisual $end
    Initialize-TimePicker $startTime; Initialize-TimePicker $endTime
    $start.SelectedDate = Parse-IsoDate $task.startDate; $end.SelectedDate = Parse-IsoDate $task.endDate
    Set-TimeText $startTime ([string]$task.startTime); Set-TimeText $endTime ([string]$task.endTime)
    Set-RepeatControls '' ([bool]$task.repeatWeekly) @($task.repeatDays) $dialog
    $repeatWeekly.Add_Click({
        $enabled = [bool]$repeatWeekly.IsChecked; $days = @(Get-SelectedRepeatDays '' $dialog)
        if ($enabled -and -not $days.Count -and $start.SelectedDate) { $days = @(Get-IsoWeekday $start.SelectedDate) }
        if ($enabled -and $start.SelectedDate -and $end.SelectedDate -and $end.SelectedDate -le $start.SelectedDate) { $end.SelectedDate = $start.SelectedDate.AddDays(126) }
        Set-RepeatControls '' $enabled $days $dialog
    }.GetNewClosure())
    $dialog.FindName('Save').Add_Click({
        if (-not $start.SelectedDate -or -not $end.SelectedDate -or $end.SelectedDate -lt $start.SelectedDate) { $errorText.Text = '截止日期不能早于开始日期。'; return }
        $startTimeValue = Normalize-TimeText (Get-TimeText $startTime); $endTimeValue = Normalize-TimeText (Get-TimeText $endTime)
        if ($null -eq $startTimeValue -or $null -eq $endTimeValue) { $errorText.Text = '时间格式请使用 24 小时制，例如 14:00。'; return }
        if (($startTimeValue -and -not $endTimeValue) -or (-not $startTimeValue -and $endTimeValue)) { $errorText.Text = '请同时填写开始和结束时间，或都留空。'; return }
        if ($startTimeValue -and $endTimeValue -and $start.SelectedDate.Date -eq $end.SelectedDate.Date -and ([TimeSpan]::Parse($endTimeValue) -lt [TimeSpan]::Parse($startTimeValue))) { $errorText.Text = '结束时间不能早于开始时间。'; return }
        $repeatDays = @(Get-SelectedRepeatDays '' $dialog)
        if ($repeatWeekly.IsChecked -and -not $repeatDays.Count) { $errorText.Text = '请选择每周需要开展的星期。'; return }
        $task.repeatWeekly = [bool]$repeatWeekly.IsChecked; $task.repeatDays = @($repeatDays)
        if (-not $task.repeatWeekly) { $task.completedDates = @() }
        $task.startDate = $start.SelectedDate.ToString('yyyy-MM-dd'); $task.endDate = $end.SelectedDate.ToString('yyyy-MM-dd'); $task.startTime = $startTimeValue; $task.endTime = $endTimeValue
        $task.remindedFor = ''; Save-Data; $dialog.DialogResult = $true
    }.GetNewClosure())
    $dialog.ShowDialog() | Out-Null
    Refresh-View
    if ($script:window) { $script:window.UpdateLayout() }
}
function Postpone-TaskToTomorrow($task) {
    $todayDate = (Get-Date).Date
    $tomorrowDate = $todayDate.AddDays(1)
    $curEnd = Parse-IsoDate $task.endDate
    $newEnd = if ($curEnd -le $todayDate) { $tomorrowDate } else { $curEnd.AddDays(1) }
    $task.endDate = $newEnd.ToString('yyyy-MM-dd')
    $task.remindedFor = ''
    Save-Data
    Refresh-TaskLists
    if ($script:status) { $script:status.Text = '已将「' + $task.text + '」截止日期顺延至 ' + $task.endDate }
}
function Render-FilterBar($bar, [string]$scope) {
    if (-not $bar) { return }
    $bar.Children.Clear()
    $state = $script:filterState[$scope]
    $brush = [Windows.Media.BrushConverter]::new()
    $allBtn = New-Object Windows.Controls.Button
    $allBtn.Content = '全部'; $allBtn.FontSize = 10.5; $allBtn.Padding = '9,4'; $allBtn.Margin = '0,0,5,5'
    if (-not $state.label) {
        $allBtn.Background = $brush.ConvertFromString('#4E8B6C'); $allBtn.Foreground = [Windows.Media.Brushes]::White
    } else {
        $allBtn.Background = $brush.ConvertFromString('#EAEFEA'); $allBtn.Foreground = $brush.ConvertFromString('#4F6658')
    }
    $allBtn.Add_Click({ $state.label = ''; Refresh-TaskLists }.GetNewClosure())
    $bar.Children.Add($allBtn) | Out-Null

    foreach ($lbl in @(Get-PlannerLabels)) {
        $item = $lbl
        $btn = New-Object Windows.Controls.Button
        $btn.Content = if ($item.weekTitle) { $item.weekTitle } else { $item.name }
        $btn.FontSize = 10.5; $btn.Padding = '9,4'; $btn.Margin = '0,0,5,5'
        $btn.ToolTip = '筛选：' + $item.name
        if ($state.label -eq $item.name) {
            $btn.Background = $brush.ConvertFromString($item.bg); $btn.Foreground = $brush.ConvertFromString($item.fg); $btn.FontWeight = 'SemiBold'
        } else {
            $btn.Background = $brush.ConvertFromString('#EAEFEA'); $btn.Foreground = $brush.ConvertFromString('#4F6658')
        }
        $btn.Add_Click({
            $state.label = if ($state.label -eq $item.name) { '' } else { $item.name }
            Refresh-TaskLists
        }.GetNewClosure())
        $bar.Children.Add($btn) | Out-Null
    }

    $pendBtn = New-Object Windows.Controls.Button
    $pendBtn.Content = '仅未完成'; $pendBtn.FontSize = 10.5; $pendBtn.Padding = '9,4'; $pendBtn.Margin = '0,0,5,5'
    if ($state.pendingOnly) {
        $pendBtn.Background = $brush.ConvertFromString('#4E8B6C'); $pendBtn.Foreground = [Windows.Media.Brushes]::White
    } else {
        $pendBtn.Background = $brush.ConvertFromString('#EAEFEA'); $pendBtn.Foreground = $brush.ConvertFromString('#4F6658')
    }
    $pendBtn.Add_Click({ $state.pendingOnly = -not $state.pendingOnly; Refresh-TaskLists }.GetNewClosure())
    $bar.Children.Add($pendBtn) | Out-Null

    $mgrBtn = New-Object Windows.Controls.Button
    $mgrBtn.Content = '⚙ 标签'; $mgrBtn.FontSize = 10.5; $mgrBtn.Padding = '8,4'; $mgrBtn.Margin = '0,0,0,5'
    $mgrBtn.Background = [Windows.Media.Brushes]::Transparent; $mgrBtn.Foreground = $brush.ConvertFromString('#6F8275')
    $mgrBtn.ToolTip = '添加、编辑或删除自定义标签'
    $mgrBtn.Add_Click({ Show-LabelManager })
    $bar.Children.Add($mgrBtn) | Out-Null
}
function Draw-Tasks($panel, [string]$key) {
    $statusLabel = $script:status; $expanded = $script:expandedTaskIds; $subComposers = $script:subtaskComposerIds; $notesComposers = $script:notesComposerIds
    $scope = if ($panel -eq $script:TomorrowList) { 'Tomorrow' } else { 'Today' }
    $filterBar = if ($scope -eq 'Tomorrow') { $script:TomorrowFilterBar } else { $script:TodayFilterBar }
    Render-FilterBar $filterBar $scope
    $panel.Children.Clear()
    $allEntries = @(Get-VisibleTasks $key)
    $fState = $script:filterState[$scope]
    $entries = @($allEntries | Where-Object {
        $ok = $true
        if ($fState.label -and $_.task.label -ne $fState.label) { $ok = $false }
        if ($ok -and $fState.pendingOnly -and (Test-TaskDoneForDay $_.task $key)) { $ok = $false }
        $ok
    })
    if (-not $allEntries.Count) {
        $empty = New-Object Windows.Controls.TextBlock
        $empty.Text = "还没有计划。`n从一件重要的小事开始吧。"; $empty.Margin = '16,28,16,12'; $empty.LineHeight = 26; $empty.Foreground = [Windows.Media.Brushes]::Gray
        $panel.Children.Add($empty) | Out-Null
    } elseif (-not $entries.Count) {
        $emptyBox = New-Object Windows.Controls.StackPanel; $emptyBox.Margin = '16,24,16,12'
        $empty = New-Object Windows.Controls.TextBlock
        $empty.Text = '当前筛选条件下没有匹配的计划。'; $empty.Foreground = [Windows.Media.Brushes]::Gray; $empty.FontSize = 13
        $resetBtn = New-Object Windows.Controls.Button
        $resetBtn.Content = '清除筛选'; $resetBtn.HorizontalAlignment = 'Left'; $resetBtn.Margin = '0,10,0,0'; $resetBtn.Padding = '10,5'; $resetBtn.FontSize = 11
        $resetBtn.Add_Click({ $fState.label = ''; $fState.pendingOnly = $false; Refresh-TaskLists }.GetNewClosure())
        $emptyBox.Children.Add($empty) | Out-Null; $emptyBox.Children.Add($resetBtn) | Out-Null
        $panel.Children.Add($emptyBox) | Out-Null
    }
    $brushConv = [Windows.Media.BrushConverter]::new()
    foreach ($entry in $entries) {
        $task = $entry.task; $owner = $entry.owner
        $occurrenceDone = Test-TaskDoneForDay $task $key
        $row = New-Object Windows.Controls.DockPanel; $row.Margin = '12,10,10,0'
        $check = New-Object Windows.Controls.CheckBox; $check.IsChecked = $occurrenceDone; $check.VerticalAlignment = 'Center'; $check.Margin = '3,0,4,0'
        [Windows.Controls.DockPanel]::SetDock($check, 'Left'); $row.Children.Add($check) | Out-Null
        $remove = New-Object Windows.Controls.Button; $remove.Content = '×'; $remove.ToolTip = '移入回收站'; $remove.Padding = '7,4'; $remove.Background = [Windows.Media.Brushes]::Transparent
        [Windows.Controls.DockPanel]::SetDock($remove, 'Right'); $row.Children.Add($remove) | Out-Null
        $grip = New-Object Windows.Controls.TextBlock; $grip.Text = '⠿'; $grip.Cursor = [Windows.Input.Cursors]::SizeAll; $grip.ToolTip = '按住拖动，调整当天顺序'; $grip.FontSize = 20; $grip.Foreground = [Windows.Media.Brushes]::DarkGray; $grip.Margin = '2,0,4,0'; $grip.VerticalAlignment = 'Center'
        [Windows.Controls.DockPanel]::SetDock($grip, 'Left'); $row.Children.Add($grip) | Out-Null
        $edit = New-Object Windows.Controls.TextBox; $edit.Style = $script:window.FindResource('TaskTitleTextBox'); $edit.Tag = 'TaskTitleEdit'; $edit.Text = $task.text; $edit.TextWrapping = 'Wrap'
        $edit.Add_KeyDown({ if ($_.Key -eq 'Return' -or $_.Key -eq 'Escape') { Clear-TaskEditFocus; $_.Handled = $true } })
        $edit.Add_LostKeyboardFocus({ Flush-PendingSave })
        if ($occurrenceDone) { $edit.Opacity = 0.48; $edit.TextDecorations = [Windows.TextDecorations]::Strikethrough }
        if ($task.forwardedTo) { $check.IsEnabled = $false; $edit.Opacity = 0.5 }
        $row.Children.Add($edit) | Out-Null
        $meta = New-Object Windows.Controls.WrapPanel; $meta.Margin = '38,2,10,10'
        $priority = New-Object Windows.Controls.ComboBox; $priority.ItemsSource = @('高','普通','低'); $priority.SelectedItem = $task.priority; $priority.Width = 58; $priority.Height = 28; $priority.VerticalContentAlignment = 'Center'; $priority.FontSize = 11; $priority.ToolTip = '重要程度'; $priority.Margin = '0,0,5,4'
        $priority.Foreground = $brushConv.ConvertFromString($(if ($task.priority -eq '高') { '#B25545' } elseif ($task.priority -eq '低') { '#7D897B' } else { '#426B4E' }))
        if ($task.priority -eq '高') { $priority.Background = $brushConv.ConvertFromString('#FFF0E9'); $priority.BorderBrush = $brushConv.ConvertFromString('#E5B09C') }
        [Windows.Controls.DockPanel]::SetDock($priority, 'Left'); $meta.Children.Add($priority) | Out-Null
        $schedule = New-Object Windows.Controls.Button; $schedule.FontSize = 10; $schedule.Padding = '2,3'; $schedule.Margin = '0,0,0,4'; $schedule.HorizontalAlignment = 'Left'; $schedule.Background = [Windows.Media.Brushes]::Transparent; $schedule.ToolTip = '点击修改日期和时间'
        $a = Parse-IsoDate $task.startDate; $b = Parse-IsoDate $task.endDate
        if ($task.repeatWeekly) {
            $schedule.Content = '↻ 每周' + (Get-RepeatLabel $task.repeatDays)
            if ($task.startTime -and $task.endTime) { $schedule.Content += ' · ' + $task.startTime + '–' + $task.endTime }
            $schedule.Content += ' · 至' + $b.ToString('M月d日')
        } elseif ($task.startTime -and $task.endTime) {
            if ($a.Date -eq $b.Date) { $schedule.Content = '◷ ' + $a.ToString('M月d日') + ' ' + $task.startTime + '–' + $task.endTime }
            else { $schedule.Content = '◷ ' + $a.ToString('M月d日') + ' ' + $task.startTime + ' → ' + $b.ToString('M月d日') + ' ' + $task.endTime }
        } else { $schedule.Content = $a.ToString('M月d日') + ' – ' + $b.ToString('M月d日') }
        $left = ($b.Date - (Get-Date).Date).Days
        if (-not $task.repeatWeekly -and -not $occurrenceDone -and -not $task.forwardedTo) {
            if ($left -eq 1) { $schedule.Content += ' · 明天截止'; $schedule.Foreground = ($brushConv.ConvertFromString('#B77932')) }
            elseif ($left -eq 0) { $schedule.Content += ' · 今天截止' }
            elseif ($left -lt 0) { $schedule.Content += ' · 已逾期'; $schedule.Foreground = [Windows.Media.Brushes]::IndianRed }
        }
        $meta.Children.Add($schedule) | Out-Null
        $labelPicker = New-Object Windows.Controls.ComboBox
        $labelPicker.Width = 92; $labelPicker.Height = 28; $labelPicker.FontSize = 10
        $labelPicker.Margin = '5,0,0,4'; $labelPicker.VerticalAlignment = 'Center'
        $labelPicker.ToolTip = '计划标签 · 点击更改或清除'; $labelPicker.Tag = 'TaskLabel'
        Initialize-LabelPicker $labelPicker ([string]$task.label)
        $labelPicker.Add_SelectionChanged({
            $task.label = Normalize-TaskLabel ([string]$labelPicker.SelectedItem)
            Set-LabelAppearance $labelPicker ([string]$task.label)
            Save-Data
            if ($fState.label) { Refresh-TaskLists }
        }.GetNewClosure())
        $meta.Children.Add($labelPicker) | Out-Null

        $subList = @($task.subtasks)
        $subCount = $subList.Count
        $subDone = @($subList | Where-Object { $_.done }).Count
        $hasNotes = [bool]($task.notes -and ([string]$task.notes).Trim())
        $isExpanded = $script:expandedTaskIds.Contains([string]$task.id)
        $arrow = if ($isExpanded) { '▾' } else { '▸' }
        $detailLabelText = if ($subCount -gt 0 -and $hasNotes) { "$subDone/$subCount · 备注" } elseif ($subCount -gt 0) { "$subDone/$subCount" } elseif ($hasNotes) { '备注' } else { '拆解' }
        $detailContent = New-Object Windows.Controls.StackPanel; $detailContent.Orientation = 'Horizontal'
        $arrowTb = New-Object Windows.Controls.TextBlock; $arrowTb.Text = $arrow; $arrowTb.Width = 10; $arrowTb.TextAlignment = 'Center'; $arrowTb.VerticalAlignment = 'Center'
        $labelTb = New-Object Windows.Controls.TextBlock; $labelTb.Text = $detailLabelText; $labelTb.Margin = '2,0,0,0'; $labelTb.VerticalAlignment = 'Center'
        $detailContent.Children.Add($arrowTb) | Out-Null; $detailContent.Children.Add($labelTb) | Out-Null
        $detailBtn = New-Object Windows.Controls.Button
        $detailBtn.Content = $detailContent; $detailBtn.FontSize = 10; $detailBtn.Padding = '6,3'; $detailBtn.Margin = '5,0,0,4'; $detailBtn.VerticalAlignment = 'Center'
        $detailBtn.Tag = 'DetailToggle'
        $detailBtn.ToolTip = '展开或收起子步骤与备注'
        if ($subCount -gt 0 -or $hasNotes -or $isExpanded) {
            $detailBtn.Background = $brushConv.ConvertFromString('#EDF3EE'); $detailBtn.Foreground = $brushConv.ConvertFromString('#38614B')
        } else {
            $detailBtn.Background = [Windows.Media.Brushes]::Transparent; $detailBtn.Foreground = $brushConv.ConvertFromString('#8A988E')
        }
        $detailBtn.Add_Click({
            Flush-PendingSave
            $tid = [string]$task.id
            if ($expanded.Contains($tid)) {
                [void]$expanded.Remove($tid)
                [void]$subComposers.Remove($tid)
                [void]$notesComposers.Remove($tid)
            } else {
                [void]$expanded.Add($tid)
                if ($subCount -eq 0 -and -not $hasNotes) { [void]$subComposers.Add($tid) }
            }
            Refresh-TaskLists
        }.GetNewClosure())
        $meta.Children.Add($detailBtn) | Out-Null

        if (-not $task.repeatWeekly -and -not $occurrenceDone -and -not $task.forwardedTo -and $left -le 0) {
            $postponeBtn = New-Object Windows.Controls.Button
            $postponeBtn.Content = '顺延明天'; $postponeBtn.FontSize = 10; $postponeBtn.Padding = '7,3'; $postponeBtn.Margin = '5,0,0,4'; $postponeBtn.VerticalAlignment = 'Center'
            $postponeBtn.ToolTip = '一键将截止日期顺延至明天'
            if ($left -lt 0) {
                $postponeBtn.Background = $brushConv.ConvertFromString('#FFF1E2'); $postponeBtn.Foreground = $brushConv.ConvertFromString('#A86022')
            } else {
                $postponeBtn.Background = $brushConv.ConvertFromString('#E8F2EC'); $postponeBtn.Foreground = $brushConv.ConvertFromString('#2F6B4F')
            }
            $postponeBtn.Add_Click({ Postpone-TaskToTomorrow $task }.GetNewClosure())
            $meta.Children.Add($postponeBtn) | Out-Null
        }

        $body = New-Object Windows.Controls.StackPanel; $body.Children.Add($row) | Out-Null; $body.Children.Add($meta) | Out-Null

        if ($isExpanded) {
            $tidCur = [string]$task.id
            $showSubComposer = $subComposers.Contains($tidCur)
            $showNotesBox = $hasNotes -or $notesComposers.Contains($tidCur)
            $detailsBorder = New-Object Windows.Controls.Border
            $detailsBorder.BorderBrush = $brushConv.ConvertFromString($(if ($task.priority -eq '高') { '#F0D5C8' } else { '#EAEFED' }))
            $detailsBorder.BorderThickness = '0,1,0,0'; $detailsBorder.Margin = '12,0,12,10'; $detailsBorder.Padding = '31,8,0,0'
            $detailsStack = New-Object Windows.Controls.StackPanel

            foreach ($sub in $subList) {
                $subItem = $sub
                $subId = [string]$subItem.id
                $sRow = New-Object Windows.Controls.DockPanel; $sRow.Margin = '0,0,0,4'
                $sCheck = New-Object Windows.Controls.CheckBox
                $sCheck.IsChecked = [bool]$subItem.done; $sCheck.VerticalAlignment = 'Center'; $sCheck.Margin = '0,0,4,0'
                $sCheck.Tag = ('SubtaskCheck:' + $subId); $sCheck.ToolTip = '标记子步骤完成或未完成'
                $sCheck.LayoutTransform = New-Object Windows.Media.ScaleTransform(0.82, 0.82)
                [Windows.Controls.DockPanel]::SetDock($sCheck, 'Left'); $sRow.Children.Add($sCheck) | Out-Null
                $sDel = New-Object Windows.Controls.Button
                $sDel.Content = '×'; $sDel.FontSize = 11; $sDel.Padding = '5,1'; $sDel.Background = [Windows.Media.Brushes]::Transparent; $sDel.Foreground = $brushConv.ConvertFromString('#9AA59D'); $sDel.ToolTip = '删除此子步骤'
                [Windows.Controls.DockPanel]::SetDock($sDel, 'Right'); $sRow.Children.Add($sDel) | Out-Null
                $sEdit = New-Object Windows.Controls.TextBox
                $sEdit.Style = $script:window.FindResource('TaskTitleTextBox'); $sEdit.Tag = 'TaskTitleEdit'
                $sEdit.Text = [string]$subItem.text; $sEdit.TextWrapping = 'Wrap'; $sEdit.FontSize = 12; $sEdit.Padding = '4,3'
                if ($subItem.done) { $sEdit.Opacity = 0.5; $sEdit.TextDecorations = [Windows.TextDecorations]::Strikethrough }
                $sEdit.Add_KeyDown({ if ($_.Key -eq 'Return' -or $_.Key -eq 'Escape') { Clear-TaskEditFocus; $_.Handled = $true } })
                $sEdit.Add_TextChanged({
                    $targetSub = @($task.subtasks | Where-Object { [string]$_.id -eq $subId } | Select-Object -First 1)
                    if ($targetSub) { $targetSub[0].text = $sEdit.Text; Request-DebouncedSave }
                }.GetNewClosure())
                $sEdit.Add_LostKeyboardFocus({ Flush-PendingSave })
                $sCheck.Add_Click({
                    $targetSub = @($task.subtasks | Where-Object { [string]$_.id -eq $subId } | Select-Object -First 1)
                    if ($targetSub) { $targetSub[0].done = [bool]$sCheck.IsChecked; Save-Data; Refresh-TaskLists }
                }.GetNewClosure())
                $sDel.Add_Click({ $task.subtasks = @($task.subtasks | Where-Object { [string]$_.id -ne $subId }); Save-Data; Refresh-TaskLists }.GetNewClosure())
                $sRow.Children.Add($sEdit) | Out-Null
                $detailsStack.Children.Add($sRow) | Out-Null
            }

            if ($showSubComposer) {
                $addSubRow = New-Object Windows.Controls.DockPanel; $addSubRow.Margin = '0,3,0,6'
                $subBtns = New-Object Windows.Controls.StackPanel; $subBtns.Orientation = 'Horizontal'
                [Windows.Controls.DockPanel]::SetDock($subBtns, 'Right')
                $addSubBtn = New-Object Windows.Controls.Button
                $addSubBtn.Content = '添加'; $addSubBtn.FontSize = 10; $addSubBtn.Padding = '9,4'; $addSubBtn.Margin = '6,0,0,0'
                $addSubBtn.Background = $brushConv.ConvertFromString('#4E8B6C'); $addSubBtn.Foreground = [Windows.Media.Brushes]::White
                $closeSubBtn = New-Object Windows.Controls.Button
                $closeSubBtn.Content = '收起'; $closeSubBtn.FontSize = 10; $closeSubBtn.Padding = '7,4'; $closeSubBtn.Margin = '4,0,0,0'
                $closeSubBtn.Background = [Windows.Media.Brushes]::Transparent; $closeSubBtn.Foreground = $brushConv.ConvertFromString('#7E8C83'); $closeSubBtn.ToolTip = '关闭子步骤输入框（Esc）'
                $subBtns.Children.Add($addSubBtn) | Out-Null; $subBtns.Children.Add($closeSubBtn) | Out-Null
                $addSubRow.Children.Add($subBtns) | Out-Null
                $subInputGrid = New-Object Windows.Controls.Grid
                $addSubBox = New-Object Windows.Controls.TextBox
                $addSubBox.Height = 30; $addSubBox.FontSize = 12; $addSubBox.Padding = '8,4'; $addSubBox.ToolTip = '输入子步骤，回车添加，按 Esc 收起'
                $subHint = New-Object Windows.Controls.TextBlock
                $subHint.Text = '添加子步骤，回车确认…'; $subHint.FontSize = 11; $subHint.Foreground = $brushConv.ConvertFromString('#9AA69E'); $subHint.VerticalAlignment = 'Center'; $subHint.Margin = '10,0,0,0'; $subHint.IsHitTestVisible = $false
                $addSubBox.Add_TextChanged({ $subHint.Visibility = if ($addSubBox.Text) { 'Collapsed' } else { 'Visible' } }.GetNewClosure())
                $subInputGrid.Children.Add($addSubBox) | Out-Null; $subInputGrid.Children.Add($subHint) | Out-Null
                $addSubRow.Children.Add($subInputGrid) | Out-Null
                $commitSub = {
                    $val = $addSubBox.Text.Trim()
                    if (-not $val) { return }
                    $task.subtasks = @($task.subtasks) + @{ id = [guid]::NewGuid().ToString(); text = $val; done = $false }
                    Save-Data; Refresh-TaskLists
                }.GetNewClosure()
                $closeSub = {
                    [void]$subComposers.Remove($tidCur)
                    if (@($task.subtasks).Count -eq 0 -and -not ($task.notes -and ([string]$task.notes).Trim()) -and -not $notesComposers.Contains($tidCur)) {
                        [void]$expanded.Remove($tidCur)
                    }
                    Refresh-TaskLists
                }.GetNewClosure()
                $addSubBtn.Add_Click($commitSub)
                $closeSubBtn.Add_Click($closeSub)
                $addSubBox.Add_KeyDown({
                    if ($_.Key -eq 'Return') { & $commitSub; $_.Handled = $true }
                    elseif ($_.Key -eq 'Escape') { & $closeSub; $_.Handled = $true }
                }.GetNewClosure())
                $detailsStack.Children.Add($addSubRow) | Out-Null
            }

            if ($showNotesBox) {
                $notesHdr = New-Object Windows.Controls.DockPanel; $notesHdr.Margin = '0,4,0,4'
                if (-not $hasNotes) {
                    $closeNotesBtn = New-Object Windows.Controls.Button
                    $closeNotesBtn.Content = '收起'; $closeNotesBtn.FontSize = 10; $closeNotesBtn.Padding = '6,1'
                    $closeNotesBtn.Background = [Windows.Media.Brushes]::Transparent; $closeNotesBtn.Foreground = $brushConv.ConvertFromString('#8A988E')
                    [Windows.Controls.DockPanel]::SetDock($closeNotesBtn, 'Right')
                    $closeNotesBtn.Add_Click({
                        Flush-PendingSave
                        [void]$notesComposers.Remove($tidCur)
                        if (@($task.subtasks).Count -eq 0 -and -not $subComposers.Contains($tidCur) -and -not ($task.notes -and ([string]$task.notes).Trim())) {
                            [void]$expanded.Remove($tidCur)
                        }
                        Refresh-TaskLists
                    }.GetNewClosure())
                    $notesHdr.Children.Add($closeNotesBtn) | Out-Null
                }
                $notesLabel = New-Object Windows.Controls.TextBlock
                $notesLabel.Text = '备注'; $notesLabel.FontSize = 10; $notesLabel.Foreground = $brushConv.ConvertFromString('#7E8C83'); $notesLabel.VerticalAlignment = 'Center'
                $notesHdr.Children.Add($notesLabel) | Out-Null
                $notesBox = New-Object Windows.Controls.TextBox
                $notesBox.Text = [string]$task.notes; $notesBox.AcceptsReturn = $true; $notesBox.TextWrapping = 'Wrap'
                $notesBox.MinHeight = 46; $notesBox.MaxHeight = 140; $notesBox.VerticalScrollBarVisibility = 'Auto'; $notesBox.VerticalContentAlignment = 'Top'
                $notesBox.FontSize = 12; $notesBox.Padding = '8,6'; $notesBox.ToolTip = '补充进展说明、参考链接或细节，自动保存'
                $notesBox.Add_TextChanged({ $task.notes = $notesBox.Text; Request-DebouncedSave }.GetNewClosure())
                $notesBox.Add_LostKeyboardFocus({ Flush-PendingSave })
                $detailsStack.Children.Add($notesHdr) | Out-Null; $detailsStack.Children.Add($notesBox) | Out-Null
            }

            if (-not $showSubComposer -or -not $showNotesBox) {
                $actionRow = New-Object Windows.Controls.StackPanel; $actionRow.Orientation = 'Horizontal'; $actionRow.Margin = '0,4,0,0'
                if (-not $showSubComposer) {
                    $openSubBtn = New-Object Windows.Controls.Button
                    $openSubBtn.Content = '＋ 添加步骤'; $openSubBtn.FontSize = 10; $openSubBtn.Padding = '8,3'; $openSubBtn.Margin = '0,0,6,0'
                    $openSubBtn.Background = $brushConv.ConvertFromString('#E4EFE7'); $openSubBtn.Foreground = $brushConv.ConvertFromString('#2F5B43')
                    $openSubBtn.Add_Click({ [void]$subComposers.Add($tidCur); Refresh-TaskLists }.GetNewClosure())
                    $actionRow.Children.Add($openSubBtn) | Out-Null
                }
                if (-not $showNotesBox) {
                    $openNotesBtn = New-Object Windows.Controls.Button
                    $openNotesBtn.Content = '＋ 备注'; $openNotesBtn.FontSize = 10; $openNotesBtn.Padding = '7,3'
                    $openNotesBtn.Background = [Windows.Media.Brushes]::Transparent; $openNotesBtn.Foreground = $brushConv.ConvertFromString('#7E8C83')
                    $openNotesBtn.Add_Click({ [void]$notesComposers.Add($tidCur); Refresh-TaskLists }.GetNewClosure())
                    $actionRow.Children.Add($openNotesBtn) | Out-Null
                }
                $detailsStack.Children.Add($actionRow) | Out-Null
            }
            $detailsBorder.Child = $detailsStack
            $body.Children.Add($detailsBorder) | Out-Null
        }

        $cardBackground = $brushConv.ConvertFromString($(if ($task.priority -eq '高') { '#FFF9F5' } else { '#FFFFFF' }))
        $card = New-Object Windows.Controls.Border; $card.CornerRadius = '12'; $card.Background = $cardBackground; $card.BorderBrush = $brushConv.ConvertFromString($(if ($task.priority -eq '高') { '#E5B09C' } else { '#E5E7EB' })); $card.BorderThickness = $(if ($task.priority -eq '高') { '3,1,1,1' } else { '1' }); $card.Margin = '0,0,0,8'; $card.Child = $body; $card.AllowDrop = $true
        $drag = @{ point = $null }
        $grip.Add_PreviewMouseLeftButtonDown({ $drag.point = $_.GetPosition($grip) }.GetNewClosure())
        $grip.Add_MouseMove({
            if ($_.LeftButton -eq 'Pressed' -and $null -ne $drag.point) {
                $point = $_.GetPosition($grip)
                if ([Math]::Abs($point.Y - $drag.point.Y) -gt 4 -or [Math]::Abs($point.X - $drag.point.X) -gt 4) {
                    $drag.point = $null
                    $data = New-Object Windows.DataObject('TomorrowNote.Task', [string]$task.id)
                    [Windows.DragDrop]::DoDragDrop($grip, $data, [Windows.DragDropEffects]::Move) | Out-Null
                }
            }
        }.GetNewClosure())
        $card.Add_DragOver({
            $_.Effects = if ($_.Data.GetDataPresent('TomorrowNote.Task')) { [Windows.DragDropEffects]::Move } else { [Windows.DragDropEffects]::None }
            if ($_.Data.GetDataPresent('TomorrowNote.Task')) { $card.Background = [Windows.Media.Brushes]::Honeydew }
            $_.Handled = $true
        }.GetNewClosure())
        $card.Add_DragLeave({ $card.Background = $cardBackground }.GetNewClosure())
        $card.Add_Drop({
            if ($_.Data.GetDataPresent('TomorrowNote.Task')) {
                $after = $_.GetPosition($card).Y -gt ($card.ActualHeight / 2)
                Move-Task $key ([string]$_.Data.GetData('TomorrowNote.Task')) $task.id $after
                $_.Handled = $true
            }
        }.GetNewClosure())
        $priority.Add_SelectionChanged({ $task.priority = [string]$priority.SelectedItem; Save-Data; Refresh-TaskLists }.GetNewClosure())
        $schedule.Add_Click({ Edit-Schedule $task }.GetNewClosure())
        $check.Add_Click({
            if ($task.repeatWeekly) {
                $completed = @($task.completedDates | Where-Object { $_ -ne $key })
                if ($check.IsChecked) { $completed += $key }
                $task.completedDates = @($completed | Sort-Object -Unique)
            } else {
                $task.done = [bool]$check.IsChecked
                $task.completedAt = if ($task.done) { Get-Date -Format 'yyyy-MM-dd' } else { '' }
                $task.completionEstimated = $false
            }
            Save-Data; Refresh-TaskLists
        }.GetNewClosure())
        $edit.Add_TextChanged({ $task.text = $edit.Text; Request-DebouncedSave }.GetNewClosure())
        $remove.Add_Click({
            $d = Get-Day $owner
            $task.deletedAt = Get-Date -Format 'yyyy-MM-dd HH:mm:ss.fffffff'; $d.deleted = @($d.deleted) + $task
            $d.tasks = @($d.tasks | Where-Object { $_.id -ne $task.id })
            [void]$expanded.Remove([string]$task.id)
            [void]$subComposers.Remove([string]$task.id)
            [void]$notesComposers.Remove([string]$task.id)
            Save-Data; Refresh-TaskLists; $statusLabel.Text = '已移入回收站，可在底部恢复。'
        }.GetNewClosure())
        $panel.Children.Add($card) | Out-Null
    }
}
function Get-DueTasks([datetime]$now) {
    $tomorrow = $now.Date.AddDays(1).ToString('yyyy-MM-dd')
    Get-AllTasks | Where-Object { -not $_.task.repeatWeekly -and -not $_.task.done -and -not $_.task.forwardedTo -and $_.task.endDate -eq $tomorrow }
}
function Get-WeekLabelSections($entries) {
    $groups = @(Get-PlannerLabels | ForEach-Object { @{ Label = [string]$_.name; Title = $(if ($_.weekTitle) { [string]$_.weekTitle } else { [string]$_.name }) } })
    $known = @($groups | ForEach-Object { $_.Label })
    $extraLabels = @($entries | ForEach-Object { [string]$_.Label } | Where-Object { $_ -and ($known -notcontains $_) } | Sort-Object -Unique)
    foreach ($ex in $extraLabels) { $groups += @{ Label = $ex; Title = $ex } }
    if (@($entries | Where-Object { -not $_.Label }).Count) { $groups += @{ Label = ''; Title = '未分类' } }
    $lines = @()
    foreach ($group in $groups) {
        $items = @($entries | Where-Object { $_.Label -eq $group.Label })
        $lines += @("### $($group.Title)（$($items.Count) 项）", '')
        if ($items.Count) { $lines += @($items | ForEach-Object { $_.Line }) }
        else { $lines += '暂无事项。' }
        $lines += ''
    }
    return $lines
}
function Convert-ArchivedWeekGroups([string]$text) {
    if ($text -match '(?m)^### [^\r\n]+（\d+ 项）') { return $text }
    $all = @(Get-AllTasks)
    $lines = @($text -split "`r?`n"); $result = @(); $section = $false; $entries = @()
    foreach ($line in $lines) {
        if ($line -match '^## ') {
            if ($section) { $result += @(Get-WeekLabelSections $entries); $entries=@() }
            $section = $line -match '^## (本周完成|未完成事项|本周未完成)$'
            $result += $line; continue
        }
        if ($section) {
            if ($line -match '^- \[(x| )\] ') {
                $labels = @($all | Where-Object {
                    $prefix = $line.Substring(0,6) + "[$($_.task.priority)] $($_.task.text)（"
                    $line.StartsWith($prefix)
                } | ForEach-Object { Normalize-TaskLabel ([string]$_.task.label) } | Sort-Object -Unique)
                $label = if ($labels.Count -eq 1) { [string]$labels[0] } else { '' }
                $entries += @{ Label=$label; Line=$line }
            }
        } else { $result += $line }
    }
    if ($section) { $result += @(Get-WeekLabelSections $entries) }
    return $result -join "`r`n"
}
function Get-WeekText([datetime]$date) {
    $monday = $date.Date.AddDays(-(([int]$date.DayOfWeek + 6) % 7)); $sunday = $monday.AddDays(6)
    $a = $monday.ToString('yyyy-MM-dd'); $b = $sunday.ToString('yyyy-MM-dd')
    $all = @(Get-AllTasks | Where-Object { -not $_.task.forwardedTo })
    $completedEntries = New-Object Collections.ArrayList
    $pendingEntries = New-Object Collections.ArrayList
    foreach ($e in $all) {
        $t = $e.task
        $lbl = Normalize-TaskLabel ([string]$t.label)
        $timeSuffix = if ($t.startTime -and $t.endTime) { " · $($t.startTime)-$($t.endTime)" } else { '' }
        if ($t.repeatWeekly) {
            $repLabel = Get-RepeatLabel $t.repeatDays
            for ($i = 0; $i -lt 7; $i++) {
                $occDt = $monday.AddDays($i)
                $occKey = $occDt.ToString('yyyy-MM-dd')
                $wd = Get-IsoWeekday $occDt
                if ($occKey -ge $t.startDate -and $occKey -le $t.endDate -and @($t.repeatDays) -contains $wd) {
                    if (@($t.completedDates) -contains $occKey) {
                        [void]$completedEntries.Add(@{ Label = $lbl; Line = "- [x] [$($t.priority)] $($t.text)（完成：$occKey · 每周$repLabel）" })
                    } else {
                        [void]$pendingEntries.Add(@{ Label = $lbl; Line = "- [ ] [$($t.priority)] $($t.text)（$occKey$timeSuffix · 每周$repLabel）" })
                    }
                }
            }
        } else {
            if ($t.done -and $t.completedAt -ge $a -and $t.completedAt -le $b) {
                $note = if ($t.completionEstimated) { '；旧记录按原日期归入' } else { '' }
                [void]$completedEntries.Add(@{ Label = $lbl; Line = "- [x] [$($t.priority)] $($t.text)（完成：$($t.completedAt)$note）" })
            }
            if ($t.startDate -le $b -and (-not $t.done -or $t.completedAt -gt $b)) {
                [void]$pendingEntries.Add(@{ Label = $lbl; Line = "- [ ] [$($t.priority)] $($t.text)（$($t.startDate) 至 $($t.endDate)$timeSuffix）" })
            }
        }
    }
    $lines = @("# 每周回顾 | $a — $b", '', "本周完成 $($completedEntries.Count) 项；截至周末未完成 $($pendingEntries.Count) 项（包含此前遗留事项）。", '', '## 本周完成', '')
    $lines += @(Get-WeekLabelSections @($completedEntries))
    $lines += @('', '## 本周未完成', '')
    $lines += @(Get-WeekLabelSections @($pendingEntries))
    $lines += @('', '## 每日总结', '')
    for ($i = 0; $i -lt 7; $i++) {
        $key = $monday.AddDays($i).ToString('yyyy-MM-dd'); $lines += @("### $key", '')
        if ($script:store.ContainsKey($key)) {
            $d = Get-Day $key
            $lines += $(if ($d.summary) { $d.summary } else { '未填写文字总结。' })
            foreach ($img in $d.images) { $lines += ('![总结图片](../' + ([string]$img).Replace('\','/') + ')') }
        } else { $lines += '未填写总结。' }
        $lines += ''
    }
    return $lines -join "`r`n"
}
function Format-WeekCompact([string]$text, [bool]$hideEmptyCategories = $false, [bool]$hideEmptySummaries = $false) {
    if (-not $hideEmptyCategories -and -not $hideEmptySummaries) { return $text }
    $rawLines = @($text -split "`r?`n")
    $out = New-Object Collections.ArrayList
    $section = ''
    $sectionKeptCount = 0
    $i = 0
    while ($i -lt $rawLines.Count) {
        $line = $rawLines[$i]
        if ($line -match '^## (.+)$') {
            if ($section -in @('tasks') -and $hideEmptyCategories -and $sectionKeptCount -eq 0) {
                [void]$out.Add('暂无事项。'); [void]$out.Add('')
            } elseif ($section -eq 'summary' -and $hideEmptySummaries -and $sectionKeptCount -eq 0) {
                [void]$out.Add('本周未填写每日文字总结。'); [void]$out.Add('')
            }
            $h2 = $matches[1].Trim()
            $section = if ($h2 -eq '每日总结') { 'summary' } elseif ($h2 -in @('本周完成','本周未完成','未完成事项')) { 'tasks' } else { '' }
            $sectionKeptCount = 0
            [void]$out.Add($line)
            $i++; continue
        }
        if ($line -match '^### ') {
            $block = New-Object Collections.ArrayList
            [void]$block.Add($line)
            $i++
            while ($i -lt $rawLines.Count -and $rawLines[$i] -notmatch '^#{2,3} ') {
                [void]$block.Add($rawLines[$i])
                $i++
            }
            $bodyLines = @($block | Select-Object -Skip 1 | Where-Object { $_.Trim() })
            if ($section -eq 'tasks' -and $hideEmptyCategories -and $line -match '（0 项）\s*$') {
                continue
            }
            if ($section -eq 'summary' -and $hideEmptySummaries) {
                $hasRealContent = @($bodyLines | Where-Object { $_.Trim() -notin @('未填写文字总结。','未填写总结。') }).Count -gt 0
                if (-not $hasRealContent) { continue }
            }
            $sectionKeptCount++
            foreach ($bLine in $block) { [void]$out.Add($bLine) }
            continue
        }
        [void]$out.Add($line)
        $i++
    }
    if ($section -eq 'tasks' -and $hideEmptyCategories -and $sectionKeptCount -eq 0) {
        [void]$out.Add('暂无事项。')
    } elseif ($section -eq 'summary' -and $hideEmptySummaries -and $sectionKeptCount -eq 0) {
        [void]$out.Add('本周未填写每日文字总结。')
    }
    return ($out -join "`r`n")
}
function Write-DueWeeks([datetime]$now) {
    $keys = @($script:store.Keys | Where-Object { $_ -match '^\d{4}-\d{2}-\d{2}$' } | Sort-Object)
    if (-not $keys.Count) { return }
    $first = Parse-IsoDate $keys[0]; $end = $first.Date.AddDays((7 - [int]$first.DayOfWeek) % 7)
    $folder = Join-Path $script:root '每周回顾'; [IO.Directory]::CreateDirectory($folder) | Out-Null
    if ($null -eq $script:weekFileHashes) { $script:weekFileHashes = @{} }
    while ($end.Date -le $now.Date) {
        $file = Join-Path $folder ($end.ToString('yyyy-MM-dd') + '.md')
        if (-not (Test-Path -LiteralPath $file) -or $end.Date -eq $now.Date) {
            $weekContent = Get-WeekText $end
            if ($script:weekFileHashes[$file] -ne $weekContent -or -not (Test-Path -LiteralPath $file)) {
                [IO.File]::WriteAllText($file, $weekContent, (New-Object Text.UTF8Encoding($true)))
                $script:weekFileHashes[$file] = $weekContent
            }
        }
        $end = $end.AddDays(7)
    }
}
function ConvertTo-DocxXmlText([string]$value) {
    if ($null -eq $value) { return '' }
    $clean = [regex]::Replace($value, '[\x00-\x08\x0B\x0C\x0E-\x1F]', '')
    return [Security.SecurityElement]::Escape($clean)
}
function New-DocxRunXml([string]$text, [string]$color = '303C36', [int]$sizeHalfPt = 21, [bool]$bold = $false) {
    $rPr = '<w:rPr><w:rFonts w:ascii="Microsoft YaHei" w:hAnsi="Microsoft YaHei" w:eastAsia="Microsoft YaHei" w:cs="Microsoft YaHei"/>'
    if ($bold) { $rPr += '<w:b/><w:bCs/>' }
    if ($color) { $rPr += '<w:color w:val="' + $color + '"/>' }
    if ($sizeHalfPt -gt 0) { $rPr += '<w:sz w:val="' + $sizeHalfPt + '"/><w:szCs w:val="' + $sizeHalfPt + '"/>' }
    $rPr += '</w:rPr>'
    return '<w:r>' + $rPr + '<w:t xml:space="preserve">' + (ConvertTo-DocxXmlText $text) + '</w:t></w:r>'
}
function Resolve-WeekImagePath([string]$rawPath, [string]$reviewRoot) {
    if (-not $rawPath) { return $null }
    $normalized = $rawPath.Trim().Replace('/', '\')
    $candidates = @()
    if ([IO.Path]::IsPathRooted($normalized)) { $candidates += $normalized }
    else {
        $candidates += [IO.Path]::GetFullPath((Join-Path (Join-Path $reviewRoot '每周回顾') $normalized))
        $trimmed = $normalized -replace '^(\.\.\\)+', ''
        $candidates += [IO.Path]::GetFullPath((Join-Path $reviewRoot $trimmed))
    }
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
    }
    return $null
}
function Get-DocxImageInfo([string]$path) {
    $ext = ([IO.Path]::GetExtension($path)).TrimStart('.').ToLowerInvariant()
    $contentType = switch ($ext) {
        'png'  { 'image/png' }
        'jpg'  { 'image/jpeg' }
        'jpeg' { 'image/jpeg' }
        'bmp'  { 'image/bmp' }
        'gif'  { 'image/gif' }
        'tif'  { 'image/tiff' }
        'tiff' { 'image/tiff' }
        default { $null }
    }
    if (-not $contentType) { return $null }
    $stream = [IO.File]::Open($path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
    try {
        $decoder = [Windows.Media.Imaging.BitmapDecoder]::Create($stream, [Windows.Media.Imaging.BitmapCreateOptions]::DelayCreation, [Windows.Media.Imaging.BitmapCacheOption]::None)
        $frame = $decoder.Frames[0]
        $pxW = [Math]::Max(1, [int]$frame.PixelWidth)
        $pxH = [Math]::Max(1, [int]$frame.PixelHeight)
    } finally { $stream.Dispose() }
    $maxCx = 5200000.0
    $maxCy = 5400000.0
    $cx = [double]$pxW * 9525.0
    $cy = [double]$pxH * 9525.0
    $scale = [Math]::Min(1.0, [Math]::Min($maxCx / $cx, $maxCy / $cy))
    return @{
        Path = $path
        Extension = $ext
        ContentType = $contentType
        Cx = [long][Math]::Max(9525, [Math]::Round($cx * $scale))
        Cy = [long][Math]::Max(9525, [Math]::Round($cy * $scale))
    }
}
function Export-WeekWord {
    param(
        [Parameter(Mandatory = $true)][string]$Text,
        [string]$ReviewRoot = $script:root,
        [string]$Destination = '',
        [string]$DefaultFileName = '',
        $Owner = $script:window
    )
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    if (-not $Destination) {
        $dialog = New-Object Microsoft.Win32.SaveFileDialog
        $dialog.Title = '导出每周回顾为 Word'
        $dialog.Filter = 'Word 文档 (*.docx)|*.docx'
        $dialog.FileName = if ($DefaultFileName) { $DefaultFileName } else { '每周回顾_' + (Get-Date -Format 'yyyy-MM-dd') + '.docx' }
        if (-not $dialog.ShowDialog($Owner)) { return $null }
        $Destination = $dialog.FileName
    }
    if ([IO.Path]::GetExtension($Destination) -ne '.docx') { $Destination += '.docx' }

    $paragraphs = New-Object Collections.ArrayList
    $images = New-Object Collections.ArrayList
    $imageTypes = @{}
    $nextRelId = 2
    $nextDocPrId = 1

    foreach ($rawLine in ($Text -split "`r?`n")) {
        $line = $rawLine.TrimEnd()
        if (-not $line.Trim()) { continue }

        if ($line -match '^# (.+)$') {
            $title = $matches[1].Trim()
            [void]$paragraphs.Add('<w:p><w:pPr><w:pBdr><w:bottom w:val="single" w:sz="12" w:space="6" w:color="4E8B6C"/></w:pBdr><w:spacing w:before="0" w:after="200" w:line="320" w:lineRule="auto"/></w:pPr>' + (New-DocxRunXml $title '2F5B43' 36 $true) + '</w:p>')
            continue
        }
        if ($line -match '^本周完成 \d+ 项') {
            [void]$paragraphs.Add('<w:p><w:pPr><w:pBdr><w:top w:val="single" w:sz="4" w:space="6" w:color="EEF4F0"/><w:left w:val="single" w:sz="18" w:space="10" w:color="4E8B6C"/><w:bottom w:val="single" w:sz="4" w:space="6" w:color="EEF4F0"/><w:right w:val="single" w:sz="4" w:space="6" w:color="EEF4F0"/></w:pBdr><w:shd w:val="clear" w:color="auto" w:fill="EEF4F0"/><w:spacing w:before="40" w:after="200" w:line="320" w:lineRule="auto"/></w:pPr>' + (New-DocxRunXml $line.Trim() '365D4C' 21 $false) + '</w:p>')
            continue
        }
        if ($line -match '^## (.+)$') {
            $h2 = $matches[1].Trim()
            [void]$paragraphs.Add('<w:p><w:pPr><w:pStyle w:val="Heading1"/><w:keepNext/><w:pBdr><w:bottom w:val="single" w:sz="6" w:space="4" w:color="DCE6DC"/></w:pBdr><w:spacing w:before="260" w:after="130" w:line="320" w:lineRule="auto"/></w:pPr>' + (New-DocxRunXml $h2 '294F3D' 27 $true) + '</w:p>')
            continue
        }
        if ($line -match '^### (?<cat>[^（）\r\n]+)（\d+ 项）') {
            $category = $matches.cat.Trim()
            $headingText = ($line -replace '^### ', '').Trim()
            $def = Get-LabelDefinition $category
            $palette = if ($def) {
                @($def.bg.TrimStart('#'), $def.fg.TrimStart('#'), $def.accent.TrimStart('#'))
            } else {
                @('F1F3F2','748078','C5CEC9')
            }
            $fill = $palette[0]; $fg = $palette[1]; $accent = $palette[2]
            [void]$paragraphs.Add('<w:p><w:pPr><w:pStyle w:val="Heading2"/><w:keepNext/><w:pBdr><w:top w:val="single" w:sz="4" w:space="4" w:color="' + $fill + '"/><w:left w:val="single" w:sz="18" w:space="8" w:color="' + $accent + '"/><w:bottom w:val="single" w:sz="4" w:space="4" w:color="' + $fill + '"/><w:right w:val="single" w:sz="4" w:space="4" w:color="' + $fill + '"/></w:pBdr><w:shd w:val="clear" w:color="auto" w:fill="' + $fill + '"/><w:spacing w:before="150" w:after="90" w:line="300" w:lineRule="auto"/></w:pPr>' + (New-DocxRunXml $headingText $fg 22 $true) + '</w:p>')
            continue
        }
        if ($line -match '^### (.+)$') {
            $sub = $matches[1].Trim()
            [void]$paragraphs.Add('<w:p><w:pPr><w:pStyle w:val="Heading2"/><w:keepNext/><w:pBdr><w:left w:val="single" w:sz="12" w:space="8" w:color="709678"/></w:pBdr><w:spacing w:before="180" w:after="80" w:line="300" w:lineRule="auto"/></w:pPr>' + (New-DocxRunXml $sub '365D4C' 22 $true) + '</w:p>')
            continue
        }
        if ($line -match '^- \[(?<mark>x| )\] (?<body>.+)$') {
            $done = $matches.mark -eq 'x'
            $bodyText = $matches.body.Trim()
            $priorityTag = ''
            if ($bodyText -match '^\[(?<prio>高|普通|低)\]\s*(?<rest>.+)$') {
                $priorityTag = '[' + $matches.prio + '] '
                $bodyText = $matches.rest
            }
            $metaText = ''
            if ($bodyText -match '^(?<main>.+?)(?<meta>（[^（）]+）)$') {
                $bodyText = $matches.main
                $metaText = $matches.meta
            }
            $symbol = if ($done) { '✓  ' } else { '○  ' }
            $symbolColor = if ($done) { '4E8B6C' } elseif ($priorityTag -eq '[高] ') { 'B25545' } else { '86868B' }
            $runs = New-DocxRunXml $symbol $symbolColor 21 $true
            if ($priorityTag) {
                $prioColor = if ($priorityTag -eq '[高] ') { 'B25545' } else { '6E7F74' }
                $runs += New-DocxRunXml $priorityTag $prioColor 20 ($priorityTag -eq '[高] ')
            }
            $runs += New-DocxRunXml $bodyText '303C36' 21 $false
            if ($metaText) { $runs += New-DocxRunXml (' ' + $metaText) '7A857E' 19 $false }
            [void]$paragraphs.Add('<w:p><w:pPr><w:spacing w:before="30" w:after="75" w:line="320" w:lineRule="auto"/><w:ind w:left="280" w:hanging="240"/></w:pPr>' + $runs + '</w:p>')
            continue
        }
        if ($line -match '^!\[[^\]]*\]\((?<imgPath>[^)]+)\)\s*$') {
            $rawImg = $matches.imgPath
            $resolvedImg = Resolve-WeekImagePath $rawImg $ReviewRoot
            $imgInfo = if ($resolvedImg) { try { Get-DocxImageInfo $resolvedImg } catch { $null } } else { $null }
            if ($imgInfo) {
                $relId = 'rId' + $nextRelId; $nextRelId++
                $docPrId = $nextDocPrId; $nextDocPrId++
                $mediaName = 'image' + $docPrId + '.' + $imgInfo.Extension
                $imageTypes[$imgInfo.Extension] = $imgInfo.ContentType
                [void]$images.Add(@{ RelId = $relId; MediaName = $mediaName; Path = $imgInfo.Path })
                $cx = $imgInfo.Cx; $cy = $imgInfo.Cy
                $drawing = '<w:r><w:drawing><wp:inline distT="0" distB="0" distL="0" distR="0"><wp:extent cx="' + $cx + '" cy="' + $cy + '"/><wp:effectExtent l="0" t="0" r="0" b="0"/><wp:docPr id="' + $docPrId + '" name="Picture ' + $docPrId + '"/><wp:cNvGraphicFramePr><a:graphicFrameLocks xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" noChangeAspect="1"/></wp:cNvGraphicFramePr><a:graphic xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture"><pic:pic xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"><pic:nvPicPr><pic:cNvPr id="' + $docPrId + '" name="' + (ConvertTo-DocxXmlText $mediaName) + '"/><pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip r:embed="' + $relId + '"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="' + $cx + '" cy="' + $cy + '"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r>'
                [void]$paragraphs.Add('<w:p><w:pPr><w:spacing w:before="80" w:after="120"/><w:ind w:left="140"/></w:pPr>' + $drawing + '</w:p>')
            } else {
                $fallback = '[总结图片：' + [IO.Path]::GetFileName($rawImg) + '（原图未找到）]'
                [void]$paragraphs.Add('<w:p><w:pPr><w:spacing w:before="40" w:after="80"/><w:ind w:left="140"/></w:pPr>' + (New-DocxRunXml $fallback '8C968F' 19 $false) + '</w:p>')
            }
            continue
        }
        if ($line.Trim() -in @('暂无事项。','未填写文字总结。','未填写总结。','本周未填写每日文字总结。')) {
            [void]$paragraphs.Add('<w:p><w:pPr><w:spacing w:before="20" w:after="80" w:line="300" w:lineRule="auto"/><w:ind w:left="140"/></w:pPr>' + (New-DocxRunXml $line.Trim() '8C968F' 20 $false) + '</w:p>')
            continue
        }
        [void]$paragraphs.Add('<w:p><w:pPr><w:spacing w:before="30" w:after="80" w:line="320" w:lineRule="auto"/><w:ind w:left="140"/></w:pPr>' + (New-DocxRunXml $line '303C36' 21 $false) + '</w:p>')
    }

    $footerText = '导出自明日便签 · ' + (Get-Date -Format 'yyyy-MM-dd HH:mm')
    [void]$paragraphs.Add('<w:p><w:pPr><w:pBdr><w:top w:val="single" w:sz="4" w:space="6" w:color="E2E7E3"/></w:pBdr><w:spacing w:before="260" w:after="0"/><w:jc w:val="right"/></w:pPr>' + (New-DocxRunXml $footerText '9BA59E' 17 $false) + '</w:p>')

    $contentTypesEntries = @('  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>','  <Default Extension="xml" ContentType="application/xml"/>')
    foreach ($extKey in ($imageTypes.Keys | Sort-Object)) {
        $contentTypesEntries += ('  <Default Extension="' + $extKey + '" ContentType="' + $imageTypes[$extKey] + '"/>')
    }
    $contentTypesEntries += '  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
    $contentTypesEntries += '  <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>'
    $contentTypesXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' + "`n" + '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">' + "`n" + ($contentTypesEntries -join "`n") + "`n" + '</Types>'

    $rootRelsXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' + "`n" + '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>'

    $docRelsEntries = @('  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>')
    foreach ($img in $images) {
        $docRelsEntries += ('  <Relationship Id="' + $img.RelId + '" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/' + $img.MediaName + '"/>')
    }
    $docRelsXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' + "`n" + '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' + "`n" + ($docRelsEntries -join "`n") + "`n" + '</Relationships>'

    $stylesXml = @'
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:docDefaults>
    <w:rPrDefault>
      <w:rPr>
        <w:rFonts w:ascii="Microsoft YaHei" w:hAnsi="Microsoft YaHei" w:eastAsia="Microsoft YaHei" w:cs="Microsoft YaHei"/>
        <w:color w:val="303C36"/>
        <w:sz w:val="21"/>
        <w:szCs w:val="21"/>
      </w:rPr>
    </w:rPrDefault>
    <w:pPrDefault>
      <w:pPr>
        <w:spacing w:after="100" w:line="320" w:lineRule="auto"/>
      </w:pPr>
    </w:pPrDefault>
  </w:docDefaults>
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal">
    <w:name w:val="Normal"/>
    <w:qFormat/>
  </w:style>
  <w:style w:type="paragraph" w:styleId="Heading1">
    <w:name w:val="heading 1"/>
    <w:basedOn w:val="Normal"/>
    <w:next w:val="Normal"/>
    <w:qFormat/>
    <w:pPr><w:keepNext/><w:outlineLvl w:val="0"/></w:pPr>
    <w:rPr><w:b/><w:bCs/><w:color w:val="294F3D"/><w:sz w:val="27"/><w:szCs w:val="27"/></w:rPr>
  </w:style>
  <w:style w:type="paragraph" w:styleId="Heading2">
    <w:name w:val="heading 2"/>
    <w:basedOn w:val="Normal"/>
    <w:next w:val="Normal"/>
    <w:qFormat/>
    <w:pPr><w:keepNext/><w:outlineLvl w:val="1"/></w:pPr>
    <w:rPr><w:b/><w:bCs/><w:color w:val="365D4C"/><w:sz w:val="22"/><w:szCs w:val="22"/></w:rPr>
  </w:style>
</w:styles>
'@

    $documentXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' + "`n" + '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing"><w:body>' + ($paragraphs -join '') + '<w:sectPr><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="1134" w:right="1247" w:bottom="1134" w:left="1247" w:header="708" w:footer="708" w:gutter="0"/></w:sectPr></w:body></w:document>'

    $parentDir = [IO.Path]::GetDirectoryName($Destination)
    if ($parentDir) { [IO.Directory]::CreateDirectory($parentDir) | Out-Null }
    $tempFile = $Destination + '.tmp-' + [guid]::NewGuid().ToString('N')
    $utf8NoBom = New-Object Text.UTF8Encoding($false)
    try {
        $fs = [IO.File]::Create($tempFile)
        try {
            $zip = New-Object IO.Compression.ZipArchive($fs, [IO.Compression.ZipArchiveMode]::Create, $false)
            try {
                foreach ($part in @(
                    @{ Name = '[Content_Types].xml'; Content = $contentTypesXml },
                    @{ Name = '_rels/.rels'; Content = $rootRelsXml },
                    @{ Name = 'word/_rels/document.xml.rels'; Content = $docRelsXml },
                    @{ Name = 'word/styles.xml'; Content = $stylesXml },
                    @{ Name = 'word/document.xml'; Content = $documentXml }
                )) {
                    $entry = $zip.CreateEntry($part.Name, [IO.Compression.CompressionLevel]::Optimal)
                    $es = $entry.Open()
                    try {
                        $bytes = $utf8NoBom.GetBytes($part.Content)
                        $es.Write($bytes, 0, $bytes.Length)
                    } finally { $es.Dispose() }
                }
                foreach ($img in $images) {
                    $entry = $zip.CreateEntry(('word/media/' + $img.MediaName), [IO.Compression.CompressionLevel]::Optimal)
                    $es = $entry.Open()
                    $src = [IO.File]::Open($img.Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
                    try { $src.CopyTo($es) } finally { $src.Dispose(); $es.Dispose() }
                }
            } finally { $zip.Dispose() }
        } finally { $fs.Dispose() }
        if (Test-Path -LiteralPath $Destination) { Copy-Item -LiteralPath $tempFile -Destination $Destination -Force; Remove-Item -LiteralPath $tempFile -Force }
        else { [IO.File]::Move($tempFile, $Destination) }
        return $Destination
    } catch {
        if (Test-Path -LiteralPath $tempFile) { Remove-Item -LiteralPath $tempFile -Force -ErrorAction SilentlyContinue }
        throw
    }
}
function Show-Week {
    Flush-PendingSave
    [xml]$markup = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Title="每周回顾" Width="640" Height="740" MinWidth="420" MinHeight="440" WindowStartupLocation="CenterOwner" Background="#F5F5F7" Foreground="#303C36" FontFamily="Segoe UI, Microsoft YaHei UI"><Grid Margin="22"><Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition/><RowDefinition Height="Auto"/></Grid.RowDefinitions><DockPanel Margin="0,0,0,10"><StackPanel Orientation="Horizontal" DockPanel.Dock="Right" VerticalAlignment="Center"><DatePicker x:Name="Week" Width="145" Height="32"/><Button x:Name="ExportWord" Content="导出 Word" Background="#4E8B6C" Foreground="White" Padding="12,7" Margin="8,0,0,0" FontSize="12" ToolTip="将当前周回顾导出为 Word 文档（.docx）"/></StackPanel><TextBlock Text="每周回顾" FontSize="22" VerticalAlignment="Center"/></DockPanel><WrapPanel Grid.Row="1" Margin="0,0,0,12"><CheckBox x:Name="HideEmptyCat" Content="隐藏 0 项分类" FontSize="11" Foreground="#52705D" Margin="0,0,18,0"/><CheckBox x:Name="HideEmptySum" Content="隐藏无总结日期" FontSize="11" Foreground="#52705D"/></WrapPanel><RichTextBox x:Name="Body" Grid.Row="2" IsReadOnly="True" VerticalScrollBarVisibility="Auto" FontSize="14" Padding="15" BorderThickness="0"/><TextBlock x:Name="WeekStatus" Grid.Row="3" Text="选择任意日期查看该周 · 精简选项同步作用于预览与导出 Word" FontSize="11" Foreground="Gray" Margin="0,12,0,0" TextWrapping="Wrap"/></Grid></Window>
'@
    $dialog = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $markup)); $dialog.Owner = $script:window
    $dialog.Resources.MergedDictionaries.Add($script:window.Resources)
    Fit-DialogToWorkArea $dialog
    $reviewRoot = $script:root
    $picker = $dialog.FindName('Week'); $body = $dialog.FindName('Body'); $exportWord = $dialog.FindName('ExportWord'); $weekStatus = $dialog.FindName('WeekStatus')
    $hideCat = $dialog.FindName('HideEmptyCat'); $hideSum = $dialog.FindName('HideEmptySum')
    $hideCat.IsChecked = [bool]$script:settings.weekHideEmptyCategories
    $hideSum.IsChecked = [bool]$script:settings.weekHideEmptySummaries
    $picker.CalendarStyle = $script:window.FindResource('PlannerCalendar')
    Initialize-DatePickerVisual $picker
    $weekState = @{ raw = ''; text = ''; start = ''; end = '' }
    $settingsRef = $script:settings
    $renderWeek = {
        if (-not $weekState.raw) { return }
        $displayText = Format-WeekCompact $weekState.raw ([bool]$hideCat.IsChecked) ([bool]$hideSum.IsChecked)
        $weekState.text = $displayText
        Set-WeekBody $body $displayText
    }.GetNewClosure()
    $picker.Add_SelectedDateChanged({
        if ($picker.SelectedDate) {
            $selected = $picker.SelectedDate
            $monday = $selected.Date.AddDays(-(([int]$selected.DayOfWeek + 6) % 7))
            $end = $monday.AddDays(6)
            $file = Join-Path $reviewRoot ('每周回顾/' + $end.ToString('yyyy-MM-dd') + '.md')
            $text = if ($end.Date -lt (Get-Date).Date -and (Test-Path -LiteralPath $file)) { [IO.File]::ReadAllText($file) } else { Get-WeekText $selected }
            $weekState.raw = Convert-ArchivedWeekGroups $text
            $weekState.start = $monday.ToString('yyyy-MM-dd')
            $weekState.end = $end.ToString('yyyy-MM-dd')
            & $renderWeek
        }
    }.GetNewClosure())
    $hideCat.Add_Click({
        $settingsRef.weekHideEmptyCategories = [bool]$hideCat.IsChecked
        Save-PlannerSettings
        & $renderWeek
    }.GetNewClosure())
    $hideSum.Add_Click({
        $settingsRef.weekHideEmptySummaries = [bool]$hideSum.IsChecked
        Save-PlannerSettings
        & $renderWeek
    }.GetNewClosure())
    $exportWord.Add_Click({
        if (-not $weekState.text) { return }
        try {
            $defaultName = '每周回顾_' + $weekState.start + '_' + $weekState.end + '.docx'
            $saved = Export-WeekWord -Text $weekState.text -ReviewRoot $reviewRoot -DefaultFileName $defaultName -Owner $dialog
            if ($saved) {
                $weekStatus.Text = '已导出 Word：' + [IO.Path]::GetFileName($saved)
                $open = [Windows.MessageBox]::Show("周回顾已导出为 Word 文档：`n$saved`n`n是否立即打开查看？", '导出 Word 成功', 'YesNo', 'Information')
                if ($open -eq 'Yes') { Start-Process -FilePath $saved }
            }
        } catch {
            [Windows.MessageBox]::Show('导出 Word 失败：' + $_.Exception.Message + "`n`n如果文件正在 Word 中打开，请先关闭后重试。", '明日便签', 'OK', 'Warning') | Out-Null
        }
    }.GetNewClosure())
    $picker.SelectedDate = Parse-IsoDate $script:day
    if ($SelfTest) {
        $dialog.Show(); $dialog.UpdateLayout()
        $shot = New-Object Windows.Media.Imaging.RenderTargetBitmap(640,740,96,96,[Windows.Media.PixelFormats]::Pbgra32)
        $shot.Render($dialog)
        $png = New-Object Windows.Media.Imaging.PngBitmapEncoder
        $png.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($shot))
        $out = [IO.File]::Create((Join-Path $script:root '每周回顾预览.png'))
        $png.Save($out); $out.Dispose(); $dialog.Close(); return
    }
    $dialog.ShowDialog() | Out-Null
}
function Set-WeekBody($body, [string]$text) {
    $document = New-Object Windows.Documents.FlowDocument; $document.PagePadding = '0'
    foreach ($line in ($text -split "`r?`n")) {
        if (-not $line.Trim()) { continue }
        $p = New-Object Windows.Documents.Paragraph; $p.Margin = '0,0,0,10'
        $value = $line
        if ($line -match '^#{1,3} ') { $value = $line -replace '^#+ ', ''; $p.FontWeight = 'SemiBold'; $p.FontSize = if ($line.StartsWith('###')) { 13 } else { 17 }; $p.Margin = '0,12,0,10' }
        if ($line -match '^### (?<cat>[^（）\r\n]+)（\d+ 项）') {
            $category = $matches.cat.Trim()
            $def = Get-LabelDefinition $category
            $palette = if ($def) { @($def.bg, $def.fg) } else { @('#F1F3F2','#748078') }
            $brush=[Windows.Media.BrushConverter]::new()
            $p.Background=$brush.ConvertFromString($palette[0]); $p.Foreground=$brush.ConvertFromString($palette[1])
            $p.Padding='10,7'; $p.Margin='0,10,0,8'
        }
        $value = $value.Replace('- [x] ', '✓  ').Replace('- [ ] ', '○  ')
        if ($value.StartsWith('![')) { $value = '附有总结图片，可在对应日期的总结中查看。'; $p.FontSize = 11 }
        $p.Inlines.Add((New-Object Windows.Documents.Run($value)))
        $document.Blocks.Add($p)
    }
    $body.Document = $document
}
function Run-PlannerSchedule([datetime]$now) {
    Write-DueWeeks $now
    $due = @(Get-DueTasks $now)
    $script:Reminder.Text = if ($due.Count) { '◷ 明天截止：' + (($due | ForEach-Object { $_.task.text }) -join '、') } else { '' }
    $script:Reminder.Visibility = if ($due.Count) { 'Visible' } else { 'Collapsed' }
    $new = @($due | Where-Object { $_.task.remindedFor -ne $_.task.endDate })
    if ($new.Count -and -not $SelfTest) {
        $message = ($new | ForEach-Object { '• ' + $_.task.text }) -join "`n"
        [Windows.MessageBox]::Show("以下计划还有 1 天截止：`n`n" + $message, '明日便签 · 截止提醒', 'OK', 'Information') | Out-Null
        foreach ($e in $new) { $e.task.remindedFor = $e.task.endDate }
        Save-Data
    }
}
