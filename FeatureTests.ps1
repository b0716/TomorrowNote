# Runs only inside the isolated -SelfTest data directory.
$savedStore = $script:store; $savedDay = $script:day
$script:store = @{}
$script:day = '2026-09-07'
$multi = @{ id = 'multi'; text = '多日任务'; done = $false; startDate = '2026-09-07'; endDate = '2026-09-10'; priority = '高' }
$second = @{ id = 'second'; text = '第二项'; done = $false; startDate = '2026-09-07'; endDate = '2026-09-10'; priority = '低' }
(Get-Day '2026-09-07').tasks = @($multi, $second)
if (@(Get-VisibleTasks '2026-09-09')[0].task.id -ne 'multi') { throw 'Stable default order failed' }
$expectedExpired = if ((Get-Date).ToString('yyyy-MM-dd') -eq '2026-09-11') { 2 } else { 0 }
if (@(Get-VisibleTasks '2026-09-09').Count -ne 2 -or @(Get-VisibleTasks '2026-09-11').Count -ne $expectedExpired) { throw 'Multi-day visibility failed' }
Move-Task '2026-09-09' 'second' 'multi' $false
if (@(Get-VisibleTasks '2026-09-09')[0].task.id -ne 'second') { throw 'Drag ordering failed' }
Move-Task '2026-09-09' 'second' 'multi' $true
if (@(Get-VisibleTasks '2026-09-09')[1].task.id -ne 'second') { throw 'Drop-after ordering failed' }
if (@(Get-DueTasks ([datetime]'2026-09-09')).Count -ne 2 -or @(Get-DueTasks ([datetime]'2026-09-08')).Count -ne 0) { throw 'Deadline one-day boundary failed' }
$multi.done = $true; $multi.completedAt = '2026-09-09'
if (@(Get-DueTasks ([datetime]'2026-09-09')).Count -ne 1) { throw 'Completed task reminder suppression failed' }
(Get-Day '2026-09-08').summary = '周二总结测试'
$report = Get-WeekText ([datetime]'2026-09-13')
if ($report -notmatch '本周完成 1 项' -or $report -notmatch '未完成 1 项' -or $report -notmatch '周二总结测试') { throw 'Weekly content failed' }
if ((Get-WeekText ([datetime]'2026-12-31')) -notmatch '2026-12-28 — 2027-01-03') { throw 'Cross-year week boundary failed' }
$testWeekImg = Join-Path $script:root '总结图片\2026-09-08\sample.png'
[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($testWeekImg)) | Out-Null
$imgVisual = New-Object Windows.Media.DrawingVisual
$imgCtx = $imgVisual.RenderOpen(); $imgCtx.DrawRectangle([Windows.Media.Brushes]::MediumSeaGreen, $null, (New-Object Windows.Rect(0,0,120,60))); $imgCtx.Close()
$imgBmp = New-Object Windows.Media.Imaging.RenderTargetBitmap(120,60,96,96,[Windows.Media.PixelFormats]::Pbgra32)
$imgBmp.Render($imgVisual); $imgBmp.Freeze()
$imgEnc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $imgEnc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($imgBmp))
$imgFs = [IO.File]::Create($testWeekImg); try { $imgEnc.Save($imgFs) } finally { $imgFs.Dispose() }
(Get-Day '2026-09-08').images = @('总结图片/2026-09-08/sample.png')
$docxOut = Join-Path $script:root '周回顾测试.docx'
$docxSaved = Export-WeekWord -Text (Get-WeekText ([datetime]'2026-09-13')) -ReviewRoot $script:root -Destination $docxOut
if ($docxSaved -ne $docxOut -or -not (Test-Path -LiteralPath $docxOut)) { throw 'Weekly Word export failed' }
$docxZip = [IO.Compression.ZipFile]::OpenRead($docxOut)
try {
    $docxNames = @($docxZip.Entries.FullName)
    foreach ($req in @('[Content_Types].xml','_rels/.rels','word/_rels/document.xml.rels','word/styles.xml','word/document.xml','word/media/image1.png')) {
        if ($docxNames -notcontains $req) { throw ('Weekly Word export missing part: ' + $req) }
    }
    foreach ($xmlPart in @('[Content_Types].xml','_rels/.rels','word/_rels/document.xml.rels','word/styles.xml','word/document.xml')) {
        $sr = New-Object IO.StreamReader($docxZip.GetEntry($xmlPart).Open(), [Text.Encoding]::UTF8)
        try { $xmlText = $sr.ReadToEnd() } finally { $sr.Dispose() }
        [xml]$parsedXml = $xmlText
        if ($xmlPart -eq 'word/document.xml' -and ($xmlText -notmatch '周二总结测试' -or $xmlText -notmatch '<w:drawing>')) { throw 'Weekly Word document content incomplete' }
    }
} finally { $docxZip.Dispose() }
Show-Week
Write-DueWeeks ([datetime]'2026-09-14')
$weekFile = Join-Path $script:root '每周回顾/2026-09-13.md'
if (-not (Test-Path -LiteralPath $weekFile)) { throw 'Missed Sunday catch-up failed' }
$snapshot = [IO.File]::ReadAllText($weekFile)
$second.done = $true; $second.completedAt = '2026-09-14'
Write-DueWeeks ([datetime]'2026-09-14')
if ([IO.File]::ReadAllText($weekFile) -ne $snapshot) { throw 'Historical weekly snapshot changed' }
Save-Data
$persisted = Get-Content -LiteralPath $script:dataFile -Raw -Encoding UTF8 | ConvertFrom-Json
if ($persisted.'2026-09-07'.tasks[0].priority -ne '高' -or $persisted.'2026-09-09'.taskOrder[1] -ne 'second') { throw 'Feature persistence failed' }
$legacy = @{ id = 'old'; text = '旧记录'; done = $true }
Normalize-Task $legacy '2026-08-10' | Out-Null
if ($legacy.startDate -ne '2026-08-10' -or $legacy.priority -ne '普通' -or -not $legacy.completionEstimated) { throw 'Legacy migration failed' }
$migrationZip = Join-Path $script:root '迁移测试.zip'
$exported = Export-PlannerBackup $migrationZip
if ($exported -ne $migrationZip -or -not (Test-Path -LiteralPath $migrationZip)) { throw 'Portable export failed' }
$zip = [IO.Compression.ZipFile]::OpenRead($migrationZip)
try {
    $names = @($zip.Entries.FullName | ForEach-Object { $_.Replace('\','/') })
    if ($names -notcontains 'manifest.json' -or $names -notcontains '明日便签/计划数据.json' -or $names -notcontains '明日便签/启动便签.vbs' -or $names -notcontains '明日便签/明日便签.ico') { throw 'Portable package is incomplete' }
} finally { $zip.Dispose() }
$importTarget = Join-Path $script:root '迁移导入测试'
[IO.Directory]::CreateDirectory($importTarget) | Out-Null
[IO.File]::WriteAllText((Join-Path $importTarget '计划数据.json'), '{"旧电脑当前记录":{"summary":"导入前记录"}}', (New-Object Text.UTF8Encoding($true)))
$preImportBackup = Invoke-PlannerImport -PackagePath $migrationZip -TargetRoot $importTarget -SkipLaunch -Silent
$imported = Get-Content -LiteralPath (Join-Path $importTarget '计划数据.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$preserved = Get-Content -LiteralPath (Join-Path $preImportBackup '计划数据.json') -Raw -Encoding UTF8 | ConvertFrom-Json
if (-not $imported.'2026-09-07' -or $preserved.'旧电脑当前记录'.summary -ne '导入前记录') { throw 'Import or pre-import recovery backup failed' }
$weeklyTask = @{ id = 'weekly'; text = '每周课程'; done = $false; startDate = '2026-10-05'; endDate = '2027-01-31'; startTime = '08:00'; endTime = '09:35'; priority = '普通'; repeatWeekly = $true; repeatDays = @(1,3); completedDates = @('2026-10-07') }
(Get-Day '2026-10-05').tasks = @($weeklyTask)
if (@(Get-VisibleTasks '2026-10-05').Count -ne 1 -or @(Get-VisibleTasks '2026-10-06').Count -ne 0 -or @(Get-VisibleTasks '2026-10-07').Count -ne 1) { throw 'Weekly weekday visibility failed' }
if ((Test-TaskDoneForDay $weeklyTask '2026-10-05') -or -not (Test-TaskDoneForDay $weeklyTask '2026-10-07')) { throw 'Per-occurrence completion failed' }
if (@(Get-DueTasks ([datetime]'2027-01-30') | Where-Object { $_.task.id -eq 'weekly' }).Count) { throw 'Weekly course incorrectly entered deadline reminders' }
$script:TodayInput.Text = '界面添加的周课'
$script:TodayStart.SelectedDate = [datetime]'2026-10-06'; $script:TodayEnd.SelectedDate = [datetime]'2027-01-31'
Set-RepeatControls 'Today' $true @(2)
Add-Task $script:TodayInput $script:day
$uiWeekly = @(Get-AllTasks | Where-Object { $_.task.text -eq '界面添加的周课' } | Select-Object -First 1)
if (-not $uiWeekly -or -not $uiWeekly.task.repeatWeekly -or @($uiWeekly.task.repeatDays)[0] -ne 2) { throw 'Weekly composer add failed' }
$ocrWeekly = [pscustomobject]@{ Include = $true; Text = '课表导入周课'; StartDate = '2026-10-07'; EndDate = '2027-01-31'; StartTime = '08:00'; EndTime = '11:35'; Priority = '普通'; RepeatWeekly = $true; RepeatDays = @(3) }
$ocrResult = Add-ImportedScheduleItems @($ocrWeekly)
$ocrTask = @(Get-AllTasks | Where-Object { $_.task.text -eq '课表导入周课' } | Select-Object -First 1)
if ($ocrResult.Added -ne 1 -or -not $ocrTask.task.repeatWeekly -or @($ocrTask.task.repeatDays)[0] -ne 3) { throw 'Weekly timetable import persistence failed' }
$script:TodayInput.Text = '不应添加的日期测试'
$script:TodayStart.SelectedDate = [datetime]'2026-09-12'
$script:TodayEnd.SelectedDate = [datetime]'2026-09-10'
$countBefore = @(Get-AllTasks).Count
Add-Task $script:TodayInput $script:day
if (@(Get-AllTasks).Count -ne $countBefore -or $script:TodayInput.Text -ne '不应添加的日期测试') { throw 'Invalid interval accepted or draft lost' }
# 1) Ended weekly recurring course must NOT appear in future weeks' pending list
$activeWeek = Get-WeekText ([datetime]'2026-10-11')
if ($activeWeek -notmatch '每周课程（完成：2026-10-07' -or $activeWeek -notmatch '每周课程（2026-10-05') { throw 'Active weekly recurring task split failed' }
$endedWeek = Get-WeekText ([datetime]'2027-02-07')
if ($endedWeek -match '每周课程') { throw 'Ended weekly recurring course leaked into future week pending list' }
# 2) Compact weekly review hides 0-item categories and empty summary dates
$compact = Format-WeekCompact (Get-WeekText ([datetime]'2026-09-13')) $true $true
if ($compact -match '（0 项）' -or $compact -match '(?m)^### 2026-09-07\s*$') { throw 'Compact weekly review failed to hide empty sections' }
if ($compact -notmatch '周二总结测试' -or $compact -notmatch '未分类（1 项）' -or $compact -notmatch '(?m)^### 2026-09-08\s*$') { throw 'Compact weekly review dropped real content' }
# 3) Incremental archive & debounced save
Save-Data
Save-Data
if ($script:lastArchiveWriteCount -ne 0) { throw ('Expected 0 incremental archive writes on unchanged store, got ' + $script:lastArchiveWriteCount) }
(Get-Day '2026-09-08').summary = '周二总结增量测试'
Request-DebouncedSave
Flush-PendingSave
if ($script:lastArchiveWriteCount -ne 1) { throw ('Expected 1 incremental archive write on single-day edit, got ' + $script:lastArchiveWriteCount) }
# 4) Subtasks, notes, search, custom label, filter bar, postpone, date arrows, DPI layout & lock
$detailTask = @{ id = 'detail-1'; text = '项目阶段汇报与图表整理'; done = $false; startDate = '2026-09-07'; endDate = '2026-09-07'; priority = '高'; label = '重点项目'; notes = '整理季度数据并导出高清图表'; subtasks = @(@{ id = 's1'; text = '核对实验与业务数据'; done = $true }, @{ id = 's2'; text = '校对图表标注'; done = $false }) }
(Get-Day '2026-09-07').tasks = @((Get-Day '2026-09-07').tasks) + $detailTask
$script:settings.labels = @(Get-PlannerLabels) + @{ name = '重点项目'; weekTitle = '重点项目'; bg = '#FDECE8'; fg = '#B25545'; border = '#EFCBC2'; accent = '#DFA194' }
Save-PlannerSettings; Load-PlannerSettings | Out-Null
if (-not (Get-LabelDefinition '重点项目')) { throw 'Custom label persistence failed' }
$hits1 = @(Search-PlannerRecords '业务数据' 'task')
$hits2 = @(Search-PlannerRecords '高清图表' 'task')
$hits3 = @(Search-PlannerRecords '增量测试' 'summary')
if ($hits1.Count -lt 1 -or $hits2.Count -lt 1 -or $hits3.Count -lt 1) { throw 'Global search failed across subtasks/notes/summary' }
$script:filterState.Today.label = '重点项目'
Draw-Tasks $script:TodayList '2026-09-07'
if ($script:TodayList.Children.Count -ne 1) { throw 'Label filter failed' }
# Subtask checkbox toggle & text edit must survive Refresh-TaskLists (Today + Tomorrow + Update-Progress)
[void]$script:expandedTaskIds.Add('detail-1')
Refresh-TaskLists
function Find-VisualByTag($node, [string]$tag) {
    if ($null -eq $node) { return $null }
    if ($node -is [Windows.FrameworkElement] -and [string]$node.Tag -eq $tag) { return $node }
    if ($node -is [Windows.Controls.Panel]) {
        foreach ($ch in $node.Children) { $hit = Find-VisualByTag $ch $tag; if ($hit) { return $hit } }
    } elseif ($node -is [Windows.Controls.Decorator]) {
        return Find-VisualByTag $node.Child $tag
    }
    return $null
}
$subCb = Find-VisualByTag $script:TodayList 'SubtaskCheck:s2'
if (-not $subCb) { throw 'Rendered subtask checkbox not found' }
$subCb.IsChecked = $true
$subCb.RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
$s2After = @($detailTask.subtasks | Where-Object { $_.id -eq 's2' } | Select-Object -First 1)
if (-not $s2After -or -not $s2After[0].done) { throw 'Subtask checkbox click did not persist done=true after Refresh-TaskLists' }
$subCbReloaded = Find-VisualByTag $script:TodayList 'SubtaskCheck:s2'
if (-not $subCbReloaded -or -not $subCbReloaded.IsChecked) { throw 'Subtask checkbox did not remain checked after UI refresh' }
$subCbReloaded.IsChecked = $false
$subCbReloaded.RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
$s2Unchecked = @($detailTask.subtasks | Where-Object { $_.id -eq 's2' } | Select-Object -First 1)
if ($s2Unchecked[0].done) { throw 'Subtask checkbox uncheck did not persist done=false' }
$script:filterState.Today.label = ''
Postpone-TaskToTomorrow $detailTask
$expectedTomorrow = (Get-Date).Date.AddDays(1).ToString('yyyy-MM-dd')
if ($detailTask.endDate -ne $expectedTomorrow) { throw ('Postpone to tomorrow failed: ' + $detailTask.endDate) }
if ((Parse-IsoDate '2026-12-31').ToString('yyyy-MM-dd') -ne '2026-12-31') { throw 'Parse-IsoDate failed' }
$script:settings.windowHeight = 9999; $script:settings.windowLeft = -99999; $script:settings.windowTop = -99999
Apply-WindowLayout
$workH = [Windows.SystemParameters]::WorkArea.Height
if ($script:window.Height -gt [Math]::Ceiling($workH * 0.90) + 1) { throw ('DPI WorkArea height clamp failed: ' + $script:window.Height) }
Set-WindowLocked $true -SkipSave
if ($script:window.ResizeMode -ne 'NoResize') { throw 'Window lock failed' }
Set-WindowLocked $false -SkipSave
if ($script:window.ResizeMode -ne 'CanResizeWithGrip') { throw 'Window unlock failed' }
$beforeDay = $script:Date.SelectedDate
$script:PrevDay.RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
if ($script:Date.SelectedDate -ne $beforeDay.AddDays(-1)) { throw 'PrevDay button failed' }
$script:NextDayBtn.RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
if ($script:Date.SelectedDate -ne $beforeDay) { throw 'NextDayBtn button failed' }
# 5) Daily Digest offline tests (RSS/Atom/HF JSON parsing, external import, star, convert to task, visibility toggle)
$sampleRss = '<?xml version="1.0" encoding="utf-8"?><rss><channel><item><title>新一代开源推理模型发布</title><link>https://example.com/model-1</link><description>&lt;p&gt;支持超长上下文与工具调用&lt;/p&gt;</description><pubDate>Sat, 02 Jan 2027 08:00:00 GMT</pubDate></item></channel></rss>'
$rssParsed = @(Parse-RssFeedItems $sampleRss '测试源' 'AI 要闻' 5)
if ($rssParsed.Count -ne 1 -or $rssParsed[0].title -ne '新一代开源推理模型发布' -or $rssParsed[0].summary -notmatch '超长上下文') { throw 'RSS feed parser failed' }
$sampleHf = '[{"paper":{"id":"2701.00001","title":"Fast Agent Planning","ai_summary":"Efficient tree search for reasoning agents.","upvotes":42}}]'
$hfParsed = @(Parse-HfDailyPapersItems $sampleHf 'HF Daily Papers' 5)
if ($hfParsed.Count -ne 1 -or $hfParsed[0].category -ne '科研' -or $hfParsed[0].url -ne 'https://huggingface.co/papers/2701.00001') { throw 'HF daily papers parser failed' }
$extJson = '{"overview":["AI 开源模型持续迭代。","科研工作流工具更新。"],"items":[{"title":"LINUX DO 科研写作与 Agent 实战经验","summary":"汇总了文献阅读与自动化整理方案","url":"https://linux.do/t/topic/12345","source":"LINUX DO","category":"LINUX DO"}]}'
$impRes = Import-DigestFromText $extJson '2026-09-07'
if ($impRes.Added -ne 1) { throw 'Digest JSON import failed' }
$loadedDig = Load-DailyDigest '2026-09-07'
if (-not $loadedDig -or $loadedDig.overview.Count -ne 2 -or $loadedDig.items.Count -ne 1) { throw 'Digest persistence roundtrip failed' }
Toggle-DigestStar '2026-09-07' $loadedDig.items[0].id
if (-not (Load-DailyDigest '2026-09-07').items[0].starred) { throw 'Digest star toggle failed' }
$convertedTask = Convert-DigestItemToTask $loadedDig.items[0] '2026-09-07'
if (-not $convertedTask -or $convertedTask.notes -notmatch 'https://linux.do/t/topic/12345') { throw 'Digest convert to task failed' }
Draw-DailyDigest '2026-09-07'
if ($script:DigestList.Children.Count -lt 2) { throw 'Digest UI render failed' }
$exListTest = @((Get-DefaultDigestExcludeKeywords) -split '[,，]+')
if (-not (Test-DigestItemExcluded '两年抱仨：OpenAI CEO 奥尔特曼与丈夫迎来第三个孩子，晒出一家五口合照' 'IT之家消息' $exListTest)) { throw 'Noise blacklist failed to block family gossip' }
if (Test-DigestItemExcluded 'OpenAI 发布新一代开源推理模型，科研与编程评测大幅领先' '支持长上下文与工具调用' $exListTest) { throw 'Noise blacklist falsely blocked genuine AI news' }
if (-not (Test-HasChinese '人工智能科研进展') -or (Test-HasChinese 'Scaling Multimodal Reasoning')) { throw 'Test-HasChinese failed' }
$portablePrompt = Get-ExternalDigestPrompt 'D:\CustomPath\每日日报' '高校科研政策与AI工具'
if ($portablePrompt -notmatch 'D:\\CustomPath\\每日日报' -or $portablePrompt -notmatch '高校科研政策与AI工具' -or $portablePrompt -match 'C:\\Users\\') { throw 'Portable external prompt failed' }
$manyItems = @(1..14 | ForEach-Object { @{ title = "政策动态条目 $_"; summary = '测试上限裁剪'; url = "https://example.com/p/$_"; source = '测试源'; category = '政策动态' } })
$capImp = Import-DigestFromText ((@{ items = $manyItems } | ConvertTo-Json -Depth 4)) '2026-09-08'
if ((Load-DailyDigest '2026-09-08').items.Count -gt [int](Get-DigestSettings).maxItems -or (Load-DailyDigest '2026-09-08').items[0].category -ne '政策动态') { throw 'Digest maxItems cap or policy category failed' }
$script:digestFilter = 'all'
$script:expandedTaskIds.Clear()
$script:subtaskComposerIds.Clear()
$script:notesComposerIds.Clear()
$script:filterState.Today.label = ''; $script:filterState.Today.pendingOnly = $false
$script:filterState.Tomorrow.label = ''; $script:filterState.Tomorrow.pendingOnly = $false
$script:store = $savedStore; $script:day = $savedDay; Refresh-View
Write-Output 'PASS: date intervals, weekly recurrence/per-occurrence completion, ended recurring review fix, compact review, docx export, incremental archive & debounce, custom labels & filters, subtasks/notes, global search, postpone, DPI clamp & lock, date arrows, daily digest.'
