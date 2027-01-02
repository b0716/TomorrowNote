# Daily Digest (AI / Tech News & LINUX DO / Research) — decoupled, async, zero-bloat module.
$script:digestFilter = 'all'
$script:digestBusy = $false
$script:digestAsync = $null
$script:digestPollTimer = $null
$script:digestAutoTriggeredDate = ''

function Get-DefaultDigestSettings {
    return @{
        enabled        = $true
        autoFetchDaily = $false
        maxItems       = 10
        keywords       = 'AI,大模型,LLM,Agent,模型,开源,科研,论文,DeepSeek,Claude,Gemini,GPT,OpenAI,Transformer,机器人,具身,强化学习,多模态,算力,芯片,编程,MCP,LINUX DO'
        apiBaseUrl     = ''
        apiModel       = ''
        apiKey         = ''
        sources        = @(
            @{ name = '量子位'; url = 'https://www.qbitai.com/feed'; category = 'AI 要闻'; type = 'rss'; enabled = $true; requireKeyword = $false },
            @{ name = 'IT之家'; url = 'https://www.ithome.com/rss/'; category = 'AI 要闻'; type = 'rss'; enabled = $true; requireKeyword = $true },
            @{ name = 'OpenAI'; url = 'https://openai.com/news/rss.xml'; category = 'AI 要闻'; type = 'rss'; enabled = $true; requireKeyword = $false },
            @{ name = 'DeepMind'; url = 'https://deepmind.google/blog/rss.xml'; category = 'AI 要闻'; type = 'rss'; enabled = $true; requireKeyword = $false },
            @{ name = 'HuggingFace'; url = 'https://huggingface.co/blog/feed.xml'; category = 'AI 要闻'; type = 'rss'; enabled = $true; requireKeyword = $false },
            @{ name = 'HF Daily Papers'; url = 'https://huggingface.co/api/daily_papers'; category = '科研'; type = 'hf_papers'; enabled = $true; requireKeyword = $false },
            @{ name = 'Hacker News'; url = 'https://hnrss.org/frontpage'; category = 'AI 要闻'; type = 'rss'; enabled = $true; requireKeyword = $true },
            @{ name = 'LINUX DO'; url = 'https://linux.do/latest.rss'; category = 'LINUX DO'; type = 'rss'; enabled = $false; requireKeyword = $true }
        )
    }
}
function Get-DigestSettings {
    if (-not $script:settings) { Load-PlannerSettings | Out-Null }
    $def = Get-DefaultDigestSettings
    if (-not $script:settings.digest) {
        $script:settings.digest = $def
        return $script:settings.digest
    }
    $d = $script:settings.digest
    if ($null -eq $d.enabled) { $d.enabled = $true }
    if ($null -eq $d.autoFetchDaily) { $d.autoFetchDaily = $false }
    if (-not $d.maxItems -or [int]$d.maxItems -lt 4) { $d.maxItems = 10 }
    if ($null -eq $d.keywords) { $d.keywords = $def.keywords }
    if ($null -eq $d.apiBaseUrl) { $d.apiBaseUrl = '' }
    if ($null -eq $d.apiModel) { $d.apiModel = '' }
    if ($null -eq $d.apiKey) { $d.apiKey = '' }
    if (-not $d.sources -or @($d.sources).Count -eq 0) { $d.sources = @($def.sources) }
    return $d
}
function Apply-DigestTabVisibility {
    if (-not $script:DigestTab) { return }
    $cfg = Get-DigestSettings
    $visible = [bool]$cfg.enabled
    $script:DigestTab.Visibility = if ($visible) { 'Visible' } else { 'Collapsed' }
    if (-not $visible -and $script:Tabs -and $script:Tabs.SelectedItem -eq $script:DigestTab) {
        $script:Tabs.SelectedIndex = 0
    }
}
function Get-DigestFilePath([string]$dateKey) {
    $folder = Join-Path $script:root '每日日报'
    return Join-Path $folder ($dateKey + '.json')
}
function Normalize-DigestRecord($raw, [string]$dateKey) {
    $overview = @()
    if ($raw -and $raw.overview) {
        $overview = @($raw.overview | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ })
    }
    $items = @()
    if ($raw -and $raw.items) {
        foreach ($it in @($raw.items)) {
            if ($null -eq $it) { continue }
            $title = ([string]$it.title).Trim()
            if (-not $title) { continue }
            $id = if ($it.id) { [string]$it.id } else { [guid]::NewGuid().ToString('N') }
            $cat = ([string]$it.category).Trim()
            if ($cat -notin @('AI 要闻','LINUX DO','科研')) { $cat = 'AI 要闻' }
            $items += @{
                id          = $id
                title       = $title
                summary     = ([string]$it.summary).Trim()
                url         = ([string]$it.url).Trim()
                source      = if ($it.source) { ([string]$it.source).Trim() } else { $cat }
                category    = $cat
                publishedAt = ([string]$it.publishedAt).Trim()
                starred     = [bool]$it.starred
                origin      = if ($it.origin) { [string]$it.origin } else { 'rss' }
            }
        }
    }
    return @{
        date      = if ($raw -and $raw.date) { [string]$raw.date } else { $dateKey }
        updatedAt = if ($raw -and $raw.updatedAt) { [string]$raw.updatedAt } else { '' }
        overview  = @($overview)
        items     = @($items)
        note      = if ($raw -and $raw.note) { [string]$raw.note } else { '' }
    }
}
function Load-DailyDigest([string]$dateKey) {
    $path = Get-DigestFilePath $dateKey
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $null }
    try {
        $raw = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
        return Normalize-DigestRecord $raw $dateKey
    } catch {
        return $null
    }
}
function Save-DailyDigest([string]$dateKey, $digest) {
    $path = Get-DigestFilePath $dateKey
    $dir = [IO.Path]::GetDirectoryName($path)
    [IO.Directory]::CreateDirectory($dir) | Out-Null
    $normalized = Normalize-DigestRecord $digest $dateKey
    $json = ConvertTo-Json -InputObject $normalized -Depth 8
    $tmp = $path + '.tmp'
    [IO.File]::WriteAllText($tmp, $json, (New-Object Text.UTF8Encoding($true)))
    if (Test-Path -LiteralPath $path) { Move-Item -LiteralPath $tmp -Destination $path -Force }
    else { [IO.File]::Move($tmp, $path) }
    return $normalized
}
function Clean-DigestHtml([string]$raw, [int]$maxLen = 110) {
    if (-not $raw) { return '' }
    $s = [Net.WebUtility]::HtmlDecode($raw)
    $s = [regex]::Replace($s, '<script[\s\S]*?</script>|<style[\s\S]*?</style>', ' ', 'IgnoreCase')
    $s = [regex]::Replace($s, '<[^>]+>', ' ')
    $s = ($s -replace '\s+', ' ').Trim()
    if ($s.Length -gt $maxLen) { $s = $s.Substring(0, $maxLen).TrimEnd() + '…' }
    return $s
}
function Parse-RssFeedItems([string]$xmlText, [string]$sourceName, [string]$category, [int]$limit = 20) {
    $out = New-Object Collections.ArrayList
    if (-not $xmlText) { return @() }
    try {
        $cleanXml = [regex]::Replace($xmlText, '[\x00-\x08\x0B\x0C\x0E-\x1F]', '')
        [xml]$doc = $cleanXml
    } catch { return @() }
    $nodes = @($doc.SelectNodes('//*[local-name()="item"]'))
    if (-not $nodes.Count) { $nodes = @($doc.SelectNodes('//*[local-name()="entry"]')) }
    foreach ($n in $nodes) {
        if ($out.Count -ge $limit) { break }
        $tNode = $n.SelectSingleNode('*[local-name()="title"]')
        $title = if ($tNode) { Clean-DigestHtml $tNode.InnerText 140 } else { '' }
        if (-not $title) { continue }
        $link = ''
        $lNodes = @($n.SelectNodes('*[local-name()="link"]'))
        foreach ($ln in $lNodes) {
            $href = $ln.GetAttribute('href')
            if ($href) { $link = $href.Trim(); break }
            if ($ln.InnerText -and $ln.InnerText.Trim()) { $link = $ln.InnerText.Trim(); break }
        }
        $descNode = $n.SelectSingleNode('*[local-name()="description"]')
        if (-not $descNode) { $descNode = $n.SelectSingleNode('*[local-name()="summary"]') }
        if (-not $descNode) { $descNode = $n.SelectSingleNode('*[local-name()="content"]') }
        $summary = if ($descNode) { Clean-DigestHtml $descNode.InnerText 110 } else { '' }
        if ($summary -eq $title) { $summary = '' }
        $dateNode = $n.SelectSingleNode('*[local-name()="pubDate"]')
        if (-not $dateNode) { $dateNode = $n.SelectSingleNode('*[local-name()="published"]') }
        if (-not $dateNode) { $dateNode = $n.SelectSingleNode('*[local-name()="updated"]') }
        $pubText = ''; $sortTicks = 0L
        if ($dateNode -and $dateNode.InnerText) {
            $dt = [datetime]::MinValue
            if ([datetime]::TryParse($dateNode.InnerText.Trim(), [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$dt)) {
                $localDt = $dt.ToLocalTime()
                $pubText = $localDt.ToString('MM-dd HH:mm')
                $sortTicks = $localDt.Ticks
            }
        }
        [void]$out.Add(@{
            id          = [guid]::NewGuid().ToString('N')
            title       = $title
            summary     = $summary
            url         = $link
            source      = $sourceName
            category    = $category
            publishedAt = $pubText
            sortTicks   = $sortTicks
            starred     = $false
            origin      = 'rss'
        })
    }
    return @($out)
}
function Parse-HfDailyPapersItems([string]$jsonText, [string]$sourceName = 'HF Daily Papers', [int]$limit = 8) {
    $out = New-Object Collections.ArrayList
    if (-not $jsonText) { return @() }
    try { $arr = $jsonText | ConvertFrom-Json } catch { return @() }
    foreach ($entry in @($arr)) {
        if ($out.Count -ge $limit) { break }
        $paper = if ($entry.paper) { $entry.paper } else { $entry }
        $title = Clean-DigestHtml ([string]$paper.title) 140
        if (-not $title) { continue }
        $paperId = [string]$paper.id
        $url = if ($paperId) { 'https://huggingface.co/papers/' + $paperId } else { '' }
        $rawSum = if ($paper.ai_summary) { [string]$paper.ai_summary } elseif ($entry.summary) { [string]$entry.summary } else { [string]$paper.summary }
        $summary = Clean-DigestHtml $rawSum 110
        $upvotes = if ($null -ne $paper.upvotes) { [int]$paper.upvotes } else { 0 }
        $pubText = if ($upvotes -gt 0) { "▲ $upvotes" } else { '' }
        $sortTicks = (Get-Date).Ticks + ($upvotes * 10000000L)
        [void]$out.Add(@{
            id          = [guid]::NewGuid().ToString('N')
            title       = $title
            summary     = $summary
            url         = $url
            source      = $sourceName
            category    = '科研'
            publishedAt = $pubText
            sortTicks   = $sortTicks
            starred     = $false
            origin      = 'rss'
        })
    }
    return @($out)
}
function Import-DigestFromText([string]$rawText, [string]$dateKey) {
    $txt = if ($null -eq $rawText) { '' } else { $rawText.Trim() }
    if (-not $txt) { throw '剪贴板内容为空。' }
    $existing = Load-DailyDigest $dateKey
    $overview = if ($existing) { @($existing.overview) } else { @() }
    $mergedItems = New-Object Collections.ArrayList
    $seenKeys = New-Object 'Collections.Generic.HashSet[string]'

    # Try JSON first (standard external feed / AI output)
    $parsedJson = $null
    $jsonCandidate = $txt
    if ($jsonCandidate -match '(?s)```(?:json)?\s*(\{.*\}|\[.*\])\s*```') { $jsonCandidate = $matches[1] }
    if ($jsonCandidate.TrimStart().StartsWith('{') -or $jsonCandidate.TrimStart().StartsWith('[')) {
        try { $parsedJson = $jsonCandidate | ConvertFrom-Json } catch { $parsedJson = $null }
    }
    $newItems = @()
    if ($null -ne $parsedJson) {
        if ($parsedJson -is [array]) {
            $parsedJson = @{ items = $parsedJson }
        }
        $norm = Normalize-DigestRecord $parsedJson $dateKey
        if ($norm.overview.Count) { $overview = @($norm.overview) }
        foreach ($it in $norm.items) { $it.origin = 'external'; $newItems += $it }
    } else {
        # Fallback: parse Markdown links / bullets
        foreach ($line in ($txt -split "`r?`n")) {
            $l = $line.Trim()
            if (-not $l) { continue }
            $title = ''; $url = ''; $summary = ''; $cat = 'AI 要闻'; $src = '导入'
            if ($l -match '^[-*•\d.)\s]*\[(?<t>[^\]]+)\]\((?<u>https?://[^)\s]+)\)(?<rest>.*)$') {
                $title = $matches.t.Trim(); $url = $matches.u.Trim()
                $summary = ($matches.rest -replace '^[\s\-—:：]+', '').Trim()
            } elseif ($l -match '^[-*•\d.)\s]+(?<t>.+?)\s+(?<u>https?://\S+)$') {
                $title = $matches.t.Trim(); $url = $matches.u.Trim()
            } else { continue }
            if ($url -match 'linux\.do' -or $title -match 'linux\.?do') { $cat = 'LINUX DO'; $src = 'LINUX DO' }
            elseif ($url -match 'arxiv\.org|huggingface\.co/papers' -or $title -match '论文|科研|arXiv') { $cat = '科研'; $src = '科研' }
            $newItems += @{
                id = [guid]::NewGuid().ToString('N'); title = $title; summary = $summary; url = $url
                source = $src; category = $cat; publishedAt = (Get-Date -Format 'MM-dd HH:mm'); starred = $false; origin = 'external'
            }
        }
    }
    if (-not $newItems.Count -and -not $overview.Count) {
        throw '未识别到有效的日报 JSON 或 Markdown 链接条目。'
    }
    foreach ($it in $newItems) {
        $k = if ($it.url) { $it.url.ToLowerInvariant() } else { $it.title.ToLowerInvariant() }
        if ($seenKeys.Add($k)) { [void]$mergedItems.Add($it) }
    }
    if ($existing) {
        foreach ($it in @($existing.items)) {
            $k = if ($it.url) { $it.url.ToLowerInvariant() } else { $it.title.ToLowerInvariant() }
            if ($seenKeys.Add($k)) { [void]$mergedItems.Add($it) }
        }
    }
    $saved = Save-DailyDigest $dateKey @{
        date      = $dateKey
        updatedAt = (Get-Date -Format 'yyyy-MM-dd HH:mm')
        overview  = @($overview)
        items     = @($mergedItems)
        note      = "已导入 $($newItems.Count) 条内容"
    }
    return @{ Added = $newItems.Count; Digest = $saved }
}
function Convert-DigestItemToTask($item, [string]$targetKey = $script:day) {
    if (-not $item -or -not $item.title) { return $null }
    $noteParts = @()
    if ($item.source) { $noteParts += ('来源：' + $item.source) }
    if ($item.url) { $noteParts += ('链接：' + $item.url) }
    if ($item.summary) { $noteParts += ('摘要：' + $item.summary) }
    $label = ''
    $allLabels = @(Get-PlannerLabels)
    if ($item.category -eq '科研') {
        $m = @($allLabels | Where-Object { $_.name -match '科研|学习' } | Select-Object -First 1)
        if ($m) { $label = [string]$m[0].name }
    } else {
        $m = @($allLabels | Where-Object { $_.name -match '学习|科研|工作' } | Select-Object -First 1)
        if ($m) { $label = [string]$m[0].name }
    }
    $task = @{
        id = [guid]::NewGuid().ToString()
        text = [string]$item.title
        done = $false
        startDate = $targetKey
        endDate = $targetKey
        startTime = ''
        endTime = ''
        priority = '普通'
        label = $label
        completedAt = ''
        repeatWeekly = $false
        repeatDays = @()
        completedDates = @()
        notes = ($noteParts -join "`r`n")
        subtasks = @()
    }
    $d = Get-Day $targetKey
    $d.tasks = @($d.tasks) + $task
    Save-Data
    Refresh-TaskLists
    if ($script:status) { $script:status.Text = '已转入计划：' + $item.title }
    return $task
}
function Get-DigestCategoryPalette([string]$cat) {
    switch ($cat) {
        'LINUX DO' { return @('#F0EAF8','#70549B') }
        '科研'     { return @('#FCF1DC','#946C25') }
        default    { return @('#E8F1FC','#386E9F') }
    }
}
function Render-DigestFilterBar {
    if (-not $script:DigestFilterBar) { return }
    $bar = $script:DigestFilterBar
    $bar.Children.Clear()
    $brush = [Windows.Media.BrushConverter]::new()
    $cur = $script:digestFilter
    $pills = @(
        @{ key = 'all';      label = '全部';     bg = '#4E8B6C'; fg = '#FFFFFF' },
        @{ key = 'AI 要闻';   label = 'AI 要闻';   bg = '#E8F1FC'; fg = '#386E9F' },
        @{ key = 'LINUX DO'; label = 'LINUX DO'; bg = '#F0EAF8'; fg = '#70549B' },
        @{ key = '科研';      label = '科研';      bg = '#FCF1DC'; fg = '#946C25' },
        @{ key = 'starred';  label = '已收藏';    bg = '#FDECE8'; fg = '#B25545' }
    )
    foreach ($p in $pills) {
        $pill = $p
        $btn = New-Object Windows.Controls.Button
        $btn.Content = $pill.label; $btn.FontSize = 10.5; $btn.Padding = '9,4'; $btn.Margin = '0,0,5,5'
        if ($cur -eq $pill.key) {
            $btn.Background = $brush.ConvertFromString($pill.bg)
            $btn.Foreground = $brush.ConvertFromString($pill.fg)
            $btn.FontWeight = 'SemiBold'
        } else {
            $btn.Background = $brush.ConvertFromString('#EAEFEA')
            $btn.Foreground = $brush.ConvertFromString('#4F6658')
        }
        $btn.Add_Click({ Set-DigestFilter $pill.key }.GetNewClosure())
        $bar.Children.Add($btn) | Out-Null
    }
}
function Set-DigestFilter([string]$key) {
    $script:digestFilter = $key
    Draw-DailyDigest $script:day
}
function Toggle-DigestStar([string]$dateKey, [string]$itemId) {
    $dig = Load-DailyDigest $dateKey
    if (-not $dig) { return }
    foreach ($it in @($dig.items)) {
        if ($it.id -eq $itemId) { $it.starred = -not [bool]$it.starred; break }
    }
    Save-DailyDigest $dateKey $dig | Out-Null
    Draw-DailyDigest $dateKey
}
function Draw-DailyDigest([string]$dateKey = $script:day) {
    Apply-DigestTabVisibility
    if (-not $script:DigestList) { return }
    Render-DigestFilterBar
    $panel = $script:DigestList
    $panel.Children.Clear()
    $brush = [Windows.Media.BrushConverter]::new()
    $todayKey = (Get-Date).ToString('yyyy-MM-dd')
    $isToday = ($dateKey -eq $todayKey)
    $dig = Load-DailyDigest $dateKey

    if ($script:DigestSubtitle) {
        if ($script:digestBusy -and $isToday) {
            $script:DigestSubtitle.Text = '正在后台拉取最新科技与社区动态…'
        } elseif ($dig) {
            $tStr = if ($dig.updatedAt) { "更新于 $($dig.updatedAt.Split(' ')[-1])" } else { '已缓存' }
            $extra = if ($dig.note) { ' · ' + $dig.note } else { '' }
            $script:DigestSubtitle.Text = "$tStr · 共 $($dig.items.Count) 条$extra"
        } else {
            $script:DigestSubtitle.Text = if ($isToday) { '点击右侧「刷新」获取今日精选，或导入外部日报 JSON。' } else { "$dateKey 暂无本地日报存档。" }
        }
    }

    if ($script:digestBusy -and $isToday -and -not $dig) {
        $loadingCard = New-Object Windows.Controls.Border
        $loadingCard.Background = [Windows.Media.Brushes]::White; $loadingCard.BorderBrush = $brush.ConvertFromString('#E5E7EB'); $loadingCard.BorderThickness = '1'; $loadingCard.CornerRadius = '12'; $loadingCard.Padding = '16,22'; $loadingCard.Margin = '0,4,0,8'
        $tb = New-Object Windows.Controls.TextBlock
        $tb.Text = "正在抓取 AI 要闻与科研前沿，完成后自动显示…`n你可以先切回「今天」正常使用，不会卡顿。"; $tb.Foreground = $brush.ConvertFromString('#6F8275'); $tb.FontSize = 12; $tb.LineHeight = 22; $tb.TextWrapping = 'Wrap'
        $loadingCard.Child = $tb
        $panel.Children.Add($loadingCard) | Out-Null
        return
    }

    if (-not $dig -or ($dig.items.Count -eq 0 -and $dig.overview.Count -eq 0)) {
        $emptyBox = New-Object Windows.Controls.Border
        $emptyBox.Background = [Windows.Media.Brushes]::White; $emptyBox.BorderBrush = $brush.ConvertFromString('#E5E7EB'); $emptyBox.BorderThickness = '1'; $emptyBox.CornerRadius = '12'; $emptyBox.Padding = '16,18'; $emptyBox.Margin = '0,4,0,8'
        $sp = New-Object Windows.Controls.StackPanel
        $tb = New-Object Windows.Controls.TextBlock
        $tb.Text = if ($isToday) { "今天还没有生成日报。`n点击下方按钮立即拉取公开 AI / 科研源，或在 ⚙ 中配置 API 与导入外部日报。" } else { "$dateKey 没有保存过日报记录。" }
        $tb.Foreground = $brush.ConvertFromString('#7E8C83'); $tb.FontSize = 12; $tb.LineHeight = 22; $tb.TextWrapping = 'Wrap'
        $sp.Children.Add($tb) | Out-Null
        if ($isToday) {
            $btnRow = New-Object Windows.Controls.StackPanel; $btnRow.Orientation = 'Horizontal'; $btnRow.Margin = '0,12,0,0'
            $goBtn = New-Object Windows.Controls.Button
            $goBtn.Content = '立即获取今日日报'; $goBtn.Background = $brush.ConvertFromString('#4E8B6C'); $goBtn.Foreground = [Windows.Media.Brushes]::White; $goBtn.Padding = '12,7'; $goBtn.FontSize = 11.5; $goBtn.Margin = '0,0,8,0'
            $goBtn.Add_Click({ Start-DailyDigestRefresh })
            $cfgBtn = New-Object Windows.Controls.Button
            $cfgBtn.Content = '⚙ 配置源与 API'; $cfgBtn.Padding = '11,7'; $cfgBtn.FontSize = 11.5
            $cfgBtn.Add_Click({ Show-DigestSettings })
            $btnRow.Children.Add($goBtn) | Out-Null; $btnRow.Children.Add($cfgBtn) | Out-Null
            $sp.Children.Add($btnRow) | Out-Null
        }
        $emptyBox.Child = $sp
        $panel.Children.Add($emptyBox) | Out-Null
        return
    }

    # Optional 3-bullet overview callout
    if ($dig.overview.Count -gt 0 -and $script:digestFilter -eq 'all') {
        $ovCard = New-Object Windows.Controls.Border
        $ovCard.Background = $brush.ConvertFromString('#EEF5F0')
        $ovCard.BorderBrush = $brush.ConvertFromString('#4E8B6C')
        $ovCard.BorderThickness = '3,0,0,0'
        $ovCard.CornerRadius = '10'
        $ovCard.Padding = '12,10'
        $ovCard.Margin = '0,0,0,10'
        $ovStack = New-Object Windows.Controls.StackPanel
        $ovTitle = New-Object Windows.Controls.TextBlock
        $ovTitle.Text = '今日速览'; $ovTitle.FontSize = 11.5; $ovTitle.FontWeight = 'SemiBold'; $ovTitle.Foreground = $brush.ConvertFromString('#2F5B43'); $ovTitle.Margin = '0,0,0,5'
        $ovStack.Children.Add($ovTitle) | Out-Null
        foreach ($pt in @($dig.overview)) {
            $lineTb = New-Object Windows.Controls.TextBlock
            $lineTb.Text = '• ' + $pt; $lineTb.FontSize = 11.5; $lineTb.Foreground = $brush.ConvertFromString('#385746'); $lineTb.TextWrapping = 'Wrap'; $lineTb.Margin = '0,0,0,3'; $lineTb.LineHeight = 18
            $ovStack.Children.Add($lineTb) | Out-Null
        }
        $ovCard.Child = $ovStack
        $panel.Children.Add($ovCard) | Out-Null
    }

    $items = @($dig.items | Where-Object {
        if ($script:digestFilter -eq 'all') { $true }
        elseif ($script:digestFilter -eq 'starred') { [bool]$_.starred }
        else { $_.category -eq $script:digestFilter }
    })
    if (-not $items.Count) {
        $noMatch = New-Object Windows.Controls.TextBlock
        $noMatch.Text = '当前分类下暂无条目。'; $noMatch.Foreground = $brush.ConvertFromString('#8B988E'); $noMatch.Margin = '12,20,12,12'; $noMatch.FontSize = 12
        $panel.Children.Add($noMatch) | Out-Null
        return
    }

    $curDateKey = $dateKey
    foreach ($it in $items) {
        $item = $it
        $card = New-Object Windows.Controls.Border
        $card.Background = [Windows.Media.Brushes]::White
        $card.BorderBrush = $brush.ConvertFromString('#E5E7EB')
        $card.BorderThickness = '1'; $card.CornerRadius = '12'; $card.Padding = '12,10'; $card.Margin = '0,0,0,8'
        $stack = New-Object Windows.Controls.StackPanel

        $titleTb = New-Object Windows.Controls.TextBlock
        $titleTb.Text = $item.title; $titleTb.FontSize = 13; $titleTb.FontWeight = 'SemiBold'
        $titleTb.Foreground = $brush.ConvertFromString('#273730'); $titleTb.TextWrapping = 'Wrap'; $titleTb.LineHeight = 19
        if ($item.url) {
            $titleTb.Cursor = [Windows.Input.Cursors]::Hand
            $titleTb.ToolTip = '点击在浏览器中打开：' + $item.url
            $titleTb.Add_MouseLeftButtonUp({
                try { Start-Process -FilePath $item.url } catch { }
            }.GetNewClosure())
            $titleTb.Add_MouseEnter({ $titleTb.Foreground = ([Windows.Media.BrushConverter]::new().ConvertFromString('#2F6B4F')) }.GetNewClosure())
            $titleTb.Add_MouseLeave({ $titleTb.Foreground = ([Windows.Media.BrushConverter]::new().ConvertFromString('#273730')) }.GetNewClosure())
        }
        $stack.Children.Add($titleTb) | Out-Null

        if ($item.summary) {
            $sumTb = New-Object Windows.Controls.TextBlock
            $sumTb.Text = $item.summary; $sumTb.FontSize = 11.5; $sumTb.Foreground = $brush.ConvertFromString('#66746C')
            $sumTb.TextWrapping = 'Wrap'; $sumTb.Margin = '0,5,0,0'; $sumTb.LineHeight = 17.5
            $stack.Children.Add($sumTb) | Out-Null
        }

        $footer = New-Object Windows.Controls.DockPanel; $footer.Margin = '0,8,0,0'
        $rightBtns = New-Object Windows.Controls.StackPanel; $rightBtns.Orientation = 'Horizontal'; $rightBtns.VerticalAlignment = 'Center'
        [Windows.Controls.DockPanel]::SetDock($rightBtns, 'Right')

        $toTaskBtn = New-Object Windows.Controls.Button
        $toTaskBtn.Content = '＋ 转计划'; $toTaskBtn.FontSize = 10; $toTaskBtn.Padding = '7,3'; $toTaskBtn.Margin = '0,0,4,0'
        $toTaskBtn.Background = $brush.ConvertFromString('#E8F2EC'); $toTaskBtn.Foreground = $brush.ConvertFromString('#2F6B4F')
        $toTaskBtn.ToolTip = '添加到当前日期的计划列表（原文链接自动写入备注）'
        $toTaskBtn.Add_Click({ Convert-DigestItemToTask $item $curDateKey | Out-Null }.GetNewClosure())

        $starBtn = New-Object Windows.Controls.Button
        $starBtn.Content = if ($item.starred) { '★' } else { '☆' }
        $starBtn.FontSize = 12; $starBtn.Padding = '6,2'
        $starBtn.Background = [Windows.Media.Brushes]::Transparent
        $starBtn.Foreground = $brush.ConvertFromString($(if ($item.starred) { '#C98A2E' } else { '#95A299' }))
        $starBtn.ToolTip = if ($item.starred) { '取消收藏' } else { '收藏此条日报' }
        $starBtn.Add_Click({ Toggle-DigestStar $curDateKey $item.id }.GetNewClosure())

        $rightBtns.Children.Add($toTaskBtn) | Out-Null
        $rightBtns.Children.Add($starBtn) | Out-Null
        $footer.Children.Add($rightBtns) | Out-Null

        $leftMeta = New-Object Windows.Controls.WrapPanel; $leftMeta.VerticalAlignment = 'Center'
        $pal = Get-DigestCategoryPalette $item.category
        $catBorder = New-Object Windows.Controls.Border
        $catBorder.Background = $brush.ConvertFromString($pal[0]); $catBorder.CornerRadius = '6'; $catBorder.Padding = '6,2'; $catBorder.Margin = '0,0,6,0'
        $catTb = New-Object Windows.Controls.TextBlock
        $catTb.Text = $item.category; $catTb.FontSize = 10; $catTb.FontWeight = 'SemiBold'; $catTb.Foreground = $brush.ConvertFromString($pal[1])
        $catBorder.Child = $catTb
        $leftMeta.Children.Add($catBorder) | Out-Null

        $metaText = $item.source
        if ($item.publishedAt) { $metaText += ' · ' + $item.publishedAt }
        $metaTb = New-Object Windows.Controls.TextBlock
        $metaTb.Text = $metaText; $metaTb.FontSize = 10; $metaTb.Foreground = $brush.ConvertFromString('#859289'); $metaTb.VerticalAlignment = 'Center'
        $leftMeta.Children.Add($metaTb) | Out-Null
        $footer.Children.Add($leftMeta) | Out-Null

        $stack.Children.Add($footer) | Out-Null
        $card.Child = $stack
        $panel.Children.Add($card) | Out-Null
    }
}
function Start-DailyDigestRefresh {
    if ($SelfTest -or $script:digestBusy) { return }
    $cfg = Get-DigestSettings
    $todayKey = (Get-Date).ToString('yyyy-MM-dd')
    $script:digestBusy = $true
    if ($script:RefreshDigest) { $script:RefreshDigest.IsEnabled = $false; $script:RefreshDigest.Content = '拉取中…' }
    if ($script:day -eq $todayKey) { Draw-DailyDigest $todayKey }

    $sourcesSnap = @($cfg.sources | Where-Object { [bool]$_.enabled } | ForEach-Object {
        @{ name = [string]$_.name; url = [string]$_.url; category = [string]$_.category; type = [string]$_.type; requireKeyword = [bool]$_.requireKeyword }
    })
    $kwList = @(([string]$cfg.keywords) -split '[,，\r\n]+' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    $maxItems = [int]$cfg.maxItems
    $apiBase = ([string]$cfg.apiBaseUrl).Trim()
    $apiModel = ([string]$cfg.apiModel).Trim()
    $apiKey = ([string]$cfg.apiKey).Trim()

    $worker = {
        param($sources, $keywords, $maxItems, $apiBase, $apiModel, $apiKey)
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        function Clean-Html([string]$raw, [int]$lim = 110) {
            if (-not $raw) { return '' }
            $s = [Net.WebUtility]::HtmlDecode($raw)
            $s = [regex]::Replace($s, '<script[\s\S]*?</script>|<style[\s\S]*?</style>', ' ', 'IgnoreCase')
            $s = [regex]::Replace($s, '<[^>]+>', ' ')
            $s = ($s -replace '\s+', ' ').Trim()
            if ($s.Length -gt $lim) { $s = $s.Substring(0, $lim).TrimEnd() + '…' }
            return $s
        }
        $fetched = New-Object Collections.ArrayList
        $errors = New-Object Collections.ArrayList
        foreach ($src in $sources) {
            try {
                $req = [Net.HttpWebRequest]::Create($src.url)
                $req.Timeout = 7000; $req.ReadWriteTimeout = 7000
                $req.UserAgent = 'TomorrowNote/1.1 (+https://github.com/b0716/TomorrowNote)'
                $resp = $req.GetResponse()
                $sr = New-Object IO.StreamReader($resp.GetResponseStream(), [Text.Encoding]::UTF8)
                $body = $sr.ReadToEnd(); $sr.Dispose(); $resp.Dispose()

                if ($src.type -eq 'hf_papers') {
                    $arr = $body | ConvertFrom-Json
                    $cnt = 0
                    foreach ($entry in @($arr)) {
                        if ($cnt -ge 8) { break }
                        $paper = if ($entry.paper) { $entry.paper } else { $entry }
                        $title = Clean-Html ([string]$paper.title) 140
                        if (-not $title) { continue }
                        $paperId = [string]$paper.id
                        $url = if ($paperId) { 'https://huggingface.co/papers/' + $paperId } else { '' }
                        $rawSum = if ($paper.ai_summary) { [string]$paper.ai_summary } elseif ($entry.summary) { [string]$entry.summary } else { [string]$paper.summary }
                        $up = if ($null -ne $paper.upvotes) { [int]$paper.upvotes } else { 0 }
                        [void]$fetched.Add(@{
                            id = [guid]::NewGuid().ToString('N'); title = $title; summary = (Clean-Html $rawSum 110)
                            url = $url; source = $src.name; category = $src.category
                            publishedAt = $(if ($up -gt 0) { "▲ $up" } else { '' }); sortTicks = (Get-Date).Ticks + ($up * 10000000L)
                            requireKeyword = $src.requireKeyword; starred = $false; origin = 'rss'
                        })
                        $cnt++
                    }
                } else {
                    $cleanXml = [regex]::Replace($body, '[\x00-\x08\x0B\x0C\x0E-\x1F]', '')
                    [xml]$doc = $cleanXml
                    $nodes = @($doc.SelectNodes('//*[local-name()="item"]'))
                    if (-not $nodes.Count) { $nodes = @($doc.SelectNodes('//*[local-name()="entry"]')) }
                    $cnt = 0
                    foreach ($n in $nodes) {
                        if ($cnt -ge 20) { break }
                        $tNode = $n.SelectSingleNode('*[local-name()="title"]')
                        $title = if ($tNode) { Clean-Html $tNode.InnerText 140 } else { '' }
                        if (-not $title) { continue }
                        $link = ''
                        foreach ($ln in @($n.SelectNodes('*[local-name()="link"]'))) {
                            $href = $ln.GetAttribute('href')
                            if ($href) { $link = $href.Trim(); break }
                            if ($ln.InnerText -and $ln.InnerText.Trim()) { $link = $ln.InnerText.Trim(); break }
                        }
                        $dNode = $n.SelectSingleNode('*[local-name()="description"]')
                        if (-not $dNode) { $dNode = $n.SelectSingleNode('*[local-name()="summary"]') }
                        if (-not $dNode) { $dNode = $n.SelectSingleNode('*[local-name()="content"]') }
                        $sum = if ($dNode) { Clean-Html $dNode.InnerText 110 } else { '' }
                        if ($sum -eq $title) { $sum = '' }
                        $pNode = $n.SelectSingleNode('*[local-name()="pubDate"]')
                        if (-not $pNode) { $pNode = $n.SelectSingleNode('*[local-name()="published"]') }
                        if (-not $pNode) { $pNode = $n.SelectSingleNode('*[local-name()="updated"]') }
                        $pubText = ''; $ticks = 0L
                        if ($pNode -and $pNode.InnerText) {
                            $dt = [datetime]::MinValue
                            if ([datetime]::TryParse($pNode.InnerText.Trim(), [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$dt)) {
                                $loc = $dt.ToLocalTime(); $pubText = $loc.ToString('MM-dd HH:mm'); $ticks = $loc.Ticks
                            }
                        }
                        [void]$fetched.Add(@{
                            id = [guid]::NewGuid().ToString('N'); title = $title; summary = $sum
                            url = $link; source = $src.name; category = $src.category
                            publishedAt = $pubText; sortTicks = $ticks
                            requireKeyword = $src.requireKeyword; starred = $false; origin = 'rss'
                        })
                        $cnt++
                    }
                }
            } catch {
                [void]$errors.Add($src.name)
            }
        }

        # Filter, score & deduplicate
        $seen = New-Object 'Collections.Generic.HashSet[string]'
        $scored = New-Object Collections.ArrayList
        foreach ($it in $fetched) {
            $dedup = if ($it.url) { $it.url.ToLowerInvariant() } else { $it.title.ToLowerInvariant() }
            if (-not $seen.Add($dedup)) { continue }
            $hay = $it.title + ' ' + $it.summary
            $hits = 0
            foreach ($kw in $keywords) {
                if ($hay.IndexOf($kw, [StringComparison]::OrdinalIgnoreCase) -ge 0) { $hits++ }
            }
            if ($it.requireKeyword -and $keywords.Count -gt 0 -and $hits -eq 0) { continue }
            $it.score = ($hits * 100) + $(if ($it.sortTicks -gt 0) { [int]([Math]::Max(0, 60 - ((Get-Date) - [datetime]::new($it.sortTicks)).TotalHours)) } else { 10 })
            [void]$scored.Add($it)
        }

        # Balanced selection across sources/categories so one noisy feed doesn't dominate
        $selected = New-Object Collections.ArrayList
        $perSource = @{}
        $ordered = @($scored | Sort-Object @{ Expression = { $_.score }; Descending = $true }, @{ Expression = { $_.sortTicks }; Descending = $true })
        foreach ($it in $ordered) {
            if ($selected.Count -ge $maxItems) { break }
            $sn = [string]$it.source
            $curCnt = if ($perSource.ContainsKey($sn)) { $perSource[$sn] } else { 0 }
            if ($curCnt -ge 3) { continue }
            $perSource[$sn] = $curCnt + 1
            [void]$selected.Add($it)
        }
        if ($selected.Count -lt $maxItems) {
            foreach ($it in $ordered) {
                if ($selected.Count -ge $maxItems) { break }
                if ($selected -contains $it) { continue }
                [void]$selected.Add($it)
            }
        }

        $overview = @()
        $aiNote = ''
        # Optional OpenAI-compatible AI Chinese digest & overview
        if ($selected.Count -gt 0 -and $apiBase -and $apiModel -and $apiKey) {
            try {
                $endpoint = $apiBase.TrimEnd('/')
                if ($endpoint -notmatch '/chat/completions$') { $endpoint += '/chat/completions' }
                $promptLines = @()
                for ($i = 0; $i -lt $selected.Count; $i++) {
                    $it = $selected[$i]
                    $promptLines += "[$i] ($($it.category)/$($it.source)) $($it.title) | $($it.summary)"
                }
                $sysPrompt = '你是极简科技与科研日报编辑。请将给定资讯整理成简洁中文：1) 提炼最多3条「今日速览」短句（每句不超过32字）；2) 为每条资讯提供自然简洁的中文标题(title_zh)和一句话亮点摘要(summary_zh，不超过48字，突出新模型/工具/核心结论)。严格只返回纯 JSON，格式：{"overview":["..."],"items":[{"index":0,"title_zh":"...","summary_zh":"..."}]}'
                $payload = @{
                    model = $apiModel
                    temperature = 0.2
                    messages = @(
                        @{ role = 'system'; content = $sysPrompt },
                        @{ role = 'user'; content = ($promptLines -join "`n") }
                    )
                } | ConvertTo-Json -Depth 6
                $req = [Net.HttpWebRequest]::Create($endpoint)
                $req.Method = 'POST'; $req.ContentType = 'application/json; charset=utf-8'
                $req.Timeout = 30000; $req.ReadWriteTimeout = 30000
                $req.Headers.Add('Authorization', 'Bearer ' + $apiKey)
                $bytes = [Text.Encoding]::UTF8.GetBytes($payload)
                $req.ContentLength = $bytes.Length
                $rs = $req.GetRequestStream(); try { $rs.Write($bytes, 0, $bytes.Length) } finally { $rs.Dispose() }
                $resp = $req.GetResponse()
                $sr = New-Object IO.StreamReader($resp.GetResponseStream(), [Text.Encoding]::UTF8)
                $respText = $sr.ReadToEnd(); $sr.Dispose(); $resp.Dispose()
                $respObj = $respText | ConvertFrom-Json
                $content = [string]$respObj.choices[0].message.content
                if ($content -match '(?s)```(?:json)?\s*(\{.*\})\s*```') { $content = $matches[1] }
                $aiObj = $content.Trim() | ConvertFrom-Json
                if ($aiObj.overview) {
                    $overview = @($aiObj.overview | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ } | Select-Object -First 3)
                }
                if ($aiObj.items) {
                    foreach ($aiIt in @($aiObj.items)) {
                        $idx = [int]$aiIt.index
                        if ($idx -ge 0 -and $idx -lt $selected.Count) {
                            if ($aiIt.title_zh -and ([string]$aiIt.title_zh).Trim()) { $selected[$idx].title = ([string]$aiIt.title_zh).Trim() }
                            if ($aiIt.summary_zh -and ([string]$aiIt.summary_zh).Trim()) { $selected[$idx].summary = ([string]$aiIt.summary_zh).Trim() }
                        }
                    }
                }
                $aiNote = 'AI 已总结'
            } catch {
                $aiNote = 'AI 摘要暂不可用，已展示原文精简版'
            }
        }

        $noteParts = @()
        if ($aiNote) { $noteParts += $aiNote }
        if ($errors.Count -gt 0) { $noteParts += ('部分源暂不可达：' + ($errors -join '、')) }
        return @{
            items    = @($selected)
            overview = @($overview)
            note     = ($noteParts -join ' · ')
        }
    }

    $ps = [PowerShell]::Create()
    [void]$ps.AddScript($worker).AddArgument($sourcesSnap).AddArgument($kwList).AddArgument($maxItems).AddArgument($apiBase).AddArgument($apiModel).AddArgument($apiKey)
    $handle = $ps.BeginInvoke()
    $script:digestAsync = @{ ps = $ps; handle = $handle; dateKey = $todayKey }

    if (-not $script:digestPollTimer) {
        $script:digestPollTimer = New-Object Windows.Threading.DispatcherTimer
        $script:digestPollTimer.Interval = [TimeSpan]::FromMilliseconds(180)
        $script:digestPollTimer.Add_Tick({ Complete-DailyDigestRefresh })
    }
    $script:digestPollTimer.Start()
}
function Complete-DailyDigestRefresh {
    if (-not $script:digestAsync -or -not $script:digestAsync.handle.IsCompleted) { return }
    $script:digestPollTimer.Stop()
    $ctx = $script:digestAsync
    $script:digestAsync = $null
    $script:digestBusy = $false
    if ($script:RefreshDigest) { $script:RefreshDigest.IsEnabled = $true; $script:RefreshDigest.Content = '刷新' }
    try {
        $res = @($ctx.ps.EndInvoke($ctx.handle)) | Select-Object -Last 1
        $dateKey = $ctx.dateKey
        $existing = Load-DailyDigest $dateKey
        $merged = New-Object Collections.ArrayList
        $seen = New-Object 'Collections.Generic.HashSet[string]'
        # Preserve externally injected items & starred items first
        if ($existing) {
            foreach ($old in @($existing.items)) {
                if ($old.origin -eq 'external' -or $old.starred) {
                    $k = if ($old.url) { $old.url.ToLowerInvariant() } else { $old.title.ToLowerInvariant() }
                    if ($seen.Add($k)) { [void]$merged.Add($old) }
                }
            }
        }
        if ($res -and $res.items) {
            foreach ($newIt in @($res.items)) {
                $k = if ($newIt.url) { $newIt.url.ToLowerInvariant() } else { $newIt.title.ToLowerInvariant() }
                if ($seen.Add($k)) { [void]$merged.Add($newIt) }
            }
        }
        $overview = if ($res -and @($res.overview).Count) { @($res.overview) } elseif ($existing) { @($existing.overview) } else { @() }
        if ($merged.Count -gt 0 -or $overview.Count -gt 0) {
            Save-DailyDigest $dateKey @{
                date      = $dateKey
                updatedAt = (Get-Date -Format 'yyyy-MM-dd HH:mm')
                overview  = @($overview)
                items     = @($merged)
                note      = if ($res) { [string]$res.note } else { '' }
            } | Out-Null
            if ($script:status) { $script:status.Text = "今日日报已更新 · 共 $($merged.Count) 条" }
        } else {
            if ($script:status) { $script:status.Text = '未能获取到新条目，请检查网络或订阅源设置。' }
        }
    } catch {
        if ($script:status) { $script:status.Text = '日报更新失败：' + $_.Exception.Message }
    } finally {
        try { $ctx.ps.Dispose() } catch { }
    }
    Draw-DailyDigest $script:day
}
function Invoke-AutoDigestIfNeeded {
    if ($SelfTest) { return }
    $cfg = Get-DigestSettings
    if (-not $cfg.enabled -or -not $cfg.autoFetchDaily) { return }
    $todayKey = (Get-Date).ToString('yyyy-MM-dd')
    if ($script:digestAutoTriggeredDate -eq $todayKey) { return }
    $script:digestAutoTriggeredDate = $todayKey
    if (-not (Load-DailyDigest $todayKey)) { Start-DailyDigestRefresh }
}
function Test-DigestApiConnection([string]$baseUrl, [string]$model, [string]$apiKey) {
    if (-not $baseUrl.Trim() -or -not $model.Trim() -or -not $apiKey.Trim()) {
        throw '请完整填写 Base URL、模型名称和 API Key。'
    }
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $endpoint = $baseUrl.Trim().TrimEnd('/')
    if ($endpoint -notmatch '/chat/completions$') { $endpoint += '/chat/completions' }
    $payload = @{
        model = $model.Trim()
        max_tokens = 12
        messages = @(@{ role = 'user'; content = '回复 OK' })
    } | ConvertTo-Json -Depth 5
    $req = [Net.HttpWebRequest]::Create($endpoint)
    $req.Method = 'POST'; $req.ContentType = 'application/json; charset=utf-8'
    $req.Timeout = 12000; $req.ReadWriteTimeout = 12000
    $req.Headers.Add('Authorization', 'Bearer ' + $apiKey.Trim())
    $bytes = [Text.Encoding]::UTF8.GetBytes($payload)
    $req.ContentLength = $bytes.Length
    $rs = $req.GetRequestStream(); try { $rs.Write($bytes, 0, $bytes.Length) } finally { $rs.Dispose() }
    $resp = $req.GetResponse()
    $sr = New-Object IO.StreamReader($resp.GetResponseStream(), [Text.Encoding]::UTF8)
    $txt = $sr.ReadToEnd(); $sr.Dispose(); $resp.Dispose()
    $obj = $txt | ConvertFrom-Json
    return ([string]$obj.choices[0].message.content).Trim()
}
function Show-DigestSettings {
    Flush-PendingSave
    $cfg = Get-DigestSettings
    [xml]$markup = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Title="日报设置" Width="540" Height="650" MinWidth="430" MinHeight="460" WindowStartupLocation="CenterOwner" Background="#F5F5F7" Foreground="#303C36" FontFamily="Segoe UI, Microsoft YaHei UI">
 <Grid Margin="20">
  <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
  <StackPanel Margin="0,0,0,10">
   <TextBlock Text="日报设置与外部导入" FontSize="19" FontWeight="SemiBold"/>
   <TextBlock Text="配置公开 RSS 源、可选 AI 中文摘要接口，或导入外部生成的日报 JSON" FontSize="11" Foreground="#86868B" Margin="0,4,0,0"/>
  </StackPanel>
  <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
   <StackPanel Margin="0,0,4,0">
    <Border Background="#FFFFFF" BorderBrush="#E5E7EB" BorderThickness="1" CornerRadius="12" Padding="12" Margin="0,0,0,10">
     <StackPanel>
      <TextBlock Text="常规显示" FontSize="12" FontWeight="SemiBold" Foreground="#2F5B43" Margin="0,0,0,8"/>
      <WrapPanel>
       <CheckBox x:Name="DlgEnabled" Content="在顶部显示「日报」栏目" FontSize="11.5" Margin="0,0,18,6"/>
       <CheckBox x:Name="DlgAutoFetch" Content="每日首次打开自动更新今日日报" FontSize="11.5" Margin="0,0,0,6"/>
      </WrapPanel>
      <StackPanel Orientation="Horizontal" Margin="0,4,0,0">
       <TextBlock Text="每日精选上限" FontSize="11" Foreground="#6F8275" VerticalAlignment="Center" Margin="0,0,8,0"/>
       <ComboBox x:Name="DlgMaxItems" Width="76" Height="28" FontSize="11"/>
       <TextBlock Text="条（保持清爽不过载）" FontSize="10.5" Foreground="#86868B" VerticalAlignment="Center" Margin="8,0,0,0"/>
      </StackPanel>
     </StackPanel>
    </Border>

    <Border Background="#FFFFFF" BorderBrush="#E5E7EB" BorderThickness="1" CornerRadius="12" Padding="12" Margin="0,0,0,10">
     <StackPanel>
      <DockPanel Margin="0,0,0,8">
       <Button x:Name="TestApiBtn" Content="测试连接" DockPanel.Dock="Right" FontSize="10.5" Padding="9,4" Background="#E4EFE7" Foreground="#2F5B43"/>
       <TextBlock Text="AI 中文摘要（可选 · OpenAI 兼容接口）" FontSize="12" FontWeight="SemiBold" Foreground="#2F5B43" VerticalAlignment="Center"/>
      </DockPanel>
      <WrapPanel Margin="0,0,0,8">
       <TextBlock Text="快捷填充：" FontSize="10.5" Foreground="#7E8C83" VerticalAlignment="Center" Margin="0,0,4,4"/>
       <Button x:Name="PresetDeepSeek" Content="DeepSeek" FontSize="10" Padding="7,3" Margin="0,0,5,4"/>
       <Button x:Name="PresetOpenAI" Content="OpenAI" FontSize="10" Padding="7,3" Margin="0,0,5,4"/>
       <Button x:Name="PresetSilicon" Content="硅基流动" FontSize="10" Padding="7,3" Margin="0,0,5,4"/>
       <Button x:Name="PresetClearApi" Content="清空" FontSize="10" Padding="7,3" Background="Transparent" Foreground="#8A988E" Margin="0,0,0,4"/>
      </WrapPanel>
      <TextBlock Text="Base URL" FontSize="10.5" Foreground="#6F8275" Margin="0,0,0,3"/>
      <TextBox x:Name="DlgApiBase" Height="32" Padding="9,4" FontSize="12" Margin="0,0,0,7" ToolTip="例如：https://api.deepseek.com/v1"/>
      <Grid Margin="0,0,0,7">
       <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="10"/><ColumnDefinition/></Grid.ColumnDefinitions>
       <StackPanel Grid.Column="0">
        <TextBlock Text="模型名称（Model）" FontSize="10.5" Foreground="#6F8275" Margin="0,0,0,3"/>
        <TextBox x:Name="DlgApiModel" Height="32" Padding="9,4" FontSize="12" ToolTip="例如：deepseek-chat / gpt-4o-mini"/>
       </StackPanel>
       <StackPanel Grid.Column="2">
        <TextBlock Text="API Key（仅存本机设置）" FontSize="10.5" Foreground="#6F8275" Margin="0,0,0,3"/>
        <PasswordBox x:Name="DlgApiKey" Height="32" Padding="9,5" FontSize="12" Background="#FFFFFF" BorderBrush="#DCE6DC" BorderThickness="1" VerticalContentAlignment="Center"/>
       </StackPanel>
      </Grid>
      <TextBlock x:Name="ApiHint" Text="留空亦可免费使用（展示筛选后的原文摘要）；密钥仅保存在本机「设置.json」中，绝不上传。" FontSize="10" Foreground="#86868B" TextWrapping="Wrap"/>
     </StackPanel>
    </Border>

    <Border Background="#FFFFFF" BorderBrush="#E5E7EB" BorderThickness="1" CornerRadius="12" Padding="12" Margin="0,0,0,10">
     <StackPanel>
      <TextBlock Text="订阅源与关键词过滤" FontSize="12" FontWeight="SemiBold" Foreground="#2F5B43" Margin="0,0,0,6"/>
      <StackPanel x:Name="SourceRows" Margin="0,0,0,8"/>
      <DockPanel Margin="0,2,0,8">
       <Button x:Name="AddSrcBtn" Content="＋ 添加源" DockPanel.Dock="Right" FontSize="10" Padding="8,4" Margin="6,0,0,0" Background="#E4EFE7" Foreground="#2F5B43"/>
       <ComboBox x:Name="NewSrcCat" Width="84" Height="30" FontSize="10.5" DockPanel.Dock="Right" Margin="6,0,0,0"/>
       <Grid>
        <Grid.ColumnDefinitions><ColumnDefinition Width="92"/><ColumnDefinition Width="6"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
        <TextBox x:Name="NewSrcName" Height="30" Padding="7,4" FontSize="11.5" ToolTip="源名称，例如：我的 LINUX DO 源"/>
        <TextBox x:Name="NewSrcUrl" Grid.Column="2" Height="30" Padding="7,4" FontSize="11.5" ToolTip="公开 RSS / Atom 地址"/>
       </Grid>
      </DockPanel>
      <TextBlock Text="关注关键词（逗号分隔，用于筛选新闻与社区帖子）" FontSize="10.5" Foreground="#6F8275" Margin="0,2,0,4"/>
      <TextBox x:Name="DlgKeywords" MinHeight="48" MaxHeight="90" TextWrapping="Wrap" AcceptsReturn="False" Padding="8,6" FontSize="11.5"/>
      <TextBlock Text="提示：LINUX DO 等带 Cloudflare 验证的站点若直连受限，可填入个人 RSS 转发地址，或使用下方外部导入。" FontSize="10" Foreground="#86868B" TextWrapping="Wrap" Margin="0,6,0,0"/>
     </StackPanel>
    </Border>

    <Border Background="#FFFFFF" BorderBrush="#E5E7EB" BorderThickness="1" CornerRadius="12" Padding="12">
     <DockPanel>
      <StackPanel Orientation="Horizontal" DockPanel.Dock="Right" VerticalAlignment="Center">
       <Button x:Name="ImportClipBtn" Content="从剪贴板导入" FontSize="10.5" Padding="9,5" Margin="0,0,6,0" Background="#4E8B6C" Foreground="White" ToolTip="支持导入标准日报 JSON 或 Markdown 链接列表"/>
       <Button x:Name="OpenDigestDirBtn" Content="打开日报目录 ↗" FontSize="10.5" Padding="9,5"/>
      </StackPanel>
      <StackPanel VerticalAlignment="Center">
       <TextBlock Text="外部投喂 / JSON 导入" FontSize="12" FontWeight="SemiBold" Foreground="#2F5B43"/>
       <TextBlock Text="外部定时任务写入 每日日报/YYYY-MM-DD.json 即可自动显示" FontSize="10" Foreground="#86868B" Margin="0,3,0,0"/>
      </StackPanel>
     </DockPanel>
    </Border>
   </StackPanel>
  </ScrollViewer>
  <DockPanel Grid.Row="2" Margin="0,12,0,0">
   <StackPanel Orientation="Horizontal" DockPanel.Dock="Right">
    <Button x:Name="CancelBtn" Content="取消" Background="Transparent" Padding="12,7" Margin="0,0,6,0"/>
    <Button x:Name="SaveBtn" Content="保存设置" Background="#4E8B6C" Foreground="White" Padding="16,7"/>
   </StackPanel>
   <TextBlock x:Name="DlgStatus" Text="" FontSize="11" Foreground="#365D4C" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
  </DockPanel>
 </Grid>
</Window>
'@
    $dialog = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $markup))
    $dialog.Owner = $script:window
    $dialog.Resources.MergedDictionaries.Add($script:window.Resources)
    Fit-DialogToWorkArea $dialog

    $chkEnabled = $dialog.FindName('DlgEnabled'); $chkAuto = $dialog.FindName('DlgAutoFetch'); $cmbMax = $dialog.FindName('DlgMaxItems')
    $txtBase = $dialog.FindName('DlgApiBase'); $txtModel = $dialog.FindName('DlgApiModel'); $pwdKey = $dialog.FindName('DlgApiKey')
    $txtKeywords = $dialog.FindName('DlgKeywords'); $srcRows = $dialog.FindName('SourceRows'); $dlgStatus = $dialog.FindName('DlgStatus')
    $newSrcName = $dialog.FindName('NewSrcName'); $newSrcUrl = $dialog.FindName('NewSrcUrl'); $newSrcCat = $dialog.FindName('NewSrcCat')
    $newSrcCat.ItemsSource = @('AI 要闻','LINUX DO','科研'); $newSrcCat.SelectedIndex = 1
    $cmbMax.ItemsSource = @(6, 8, 10, 12, 15); $cmbMax.SelectedItem = [int]$cfg.maxItems
    if ($null -eq $cmbMax.SelectedItem) { $cmbMax.SelectedItem = 10 }
    $chkEnabled.IsChecked = [bool]$cfg.enabled
    $chkAuto.IsChecked = [bool]$cfg.autoFetchDaily
    $txtBase.Text = [string]$cfg.apiBaseUrl
    $txtModel.Text = [string]$cfg.apiModel
    $pwdKey.Password = [string]$cfg.apiKey
    $txtKeywords.Text = [string]$cfg.keywords

    $workingSources = New-Object Collections.ArrayList
    foreach ($s in @($cfg.sources)) {
        [void]$workingSources.Add(@{
            name = [string]$s.name; url = [string]$s.url; category = [string]$s.category
            type = if ($s.type) { [string]$s.type } else { 'rss' }
            enabled = [bool]$s.enabled; requireKeyword = [bool]$s.requireKeyword
        })
    }

    $brush = [Windows.Media.BrushConverter]::new()
    $drawSources = $null
    $drawSources = {
        $srcRows.Children.Clear()
        foreach ($sItem in @($workingSources)) {
            $s = $sItem
            $row = New-Object Windows.Controls.DockPanel; $row.Margin = '0,0,0,5'
            $delBtn = New-Object Windows.Controls.Button
            $delBtn.Content = '×'; $delBtn.FontSize = 11; $delBtn.Padding = '5,2'; $delBtn.Background = [Windows.Media.Brushes]::Transparent; $delBtn.Foreground = $brush.ConvertFromString('#9AA59D')
            [Windows.Controls.DockPanel]::SetDock($delBtn, 'Right')
            $delBtn.Add_Click({ [void]$workingSources.Remove($s); & $drawSources }.GetNewClosure())
            $row.Children.Add($delBtn) | Out-Null

            $chk = New-Object Windows.Controls.CheckBox
            $chk.IsChecked = [bool]$s.enabled; $chk.Content = $s.name + ' [' + $s.category + ']'; $chk.FontSize = 11; $chk.Width = 175; $chk.VerticalAlignment = 'Center'
            $chk.Add_Click({ $s.enabled = [bool]$chk.IsChecked }.GetNewClosure())
            [Windows.Controls.DockPanel]::SetDock($chk, 'Left')
            $row.Children.Add($chk) | Out-Null

            $urlBox = New-Object Windows.Controls.TextBox
            $urlBox.Text = $s.url; $urlBox.Height = 26; $urlBox.FontSize = 10.5; $urlBox.Padding = '6,2'
            $urlBox.Add_TextChanged({ $s.url = $urlBox.Text.Trim() }.GetNewClosure())
            $row.Children.Add($urlBox) | Out-Null
            $srcRows.Children.Add($row) | Out-Null
        }
    }.GetNewClosure()
    & $drawSources

    $dialog.FindName('PresetDeepSeek').Add_Click({ $txtBase.Text = 'https://api.deepseek.com/v1'; $txtModel.Text = 'deepseek-chat'; $dlgStatus.Text = '已填入 DeepSeek 接口地址，请补充 API Key' }.GetNewClosure())
    $dialog.FindName('PresetOpenAI').Add_Click({ $txtBase.Text = 'https://api.openai.com/v1'; $txtModel.Text = 'gpt-4o-mini'; $dlgStatus.Text = '已填入 OpenAI 接口地址，请补充 API Key' }.GetNewClosure())
    $dialog.FindName('PresetSilicon').Add_Click({ $txtBase.Text = 'https://api.siliconflow.cn/v1'; $txtModel.Text = 'Qwen/Qwen2.5-7B-Instruct'; $dlgStatus.Text = '已填入硅基流动接口地址，请补充 API Key' }.GetNewClosure())
    $dialog.FindName('PresetClearApi').Add_Click({ $txtBase.Clear(); $txtModel.Clear(); $pwdKey.Clear(); $dlgStatus.Text = '已清空 API 配置（将使用本地免费摘要）' }.GetNewClosure())

    $dialog.FindName('TestApiBtn').Add_Click({
        try {
            $dlgStatus.Text = '正在测试 API 连接…'
            $reply = Test-DigestApiConnection $txtBase.Text $txtModel.Text $pwdKey.Password
            $dlgStatus.Text = '✓ 连接成功（返回：' + $reply + '）'
        } catch {
            $dlgStatus.Text = '连接失败：' + $_.Exception.Message
        }
    }.GetNewClosure())

    $dialog.FindName('AddSrcBtn').Add_Click({
        $nm = $newSrcName.Text.Trim(); $ur = $newSrcUrl.Text.Trim()
        if (-not $nm -or $ur -notmatch '^https?://') { $dlgStatus.Text = '请输入源名称与有效 http(s):// RSS 地址。'; return }
        [void]$workingSources.Add(@{ name = $nm; url = $ur; category = [string]$newSrcCat.SelectedItem; type = 'rss'; enabled = $true; requireKeyword = $false })
        $newSrcName.Clear(); $newSrcUrl.Clear(); $dlgStatus.Text = "已添加源：$nm"
        & $drawSources
    }.GetNewClosure())

    $curDay = $script:day; $rootRef = $script:root
    $dialog.FindName('ImportClipBtn').Add_Click({
        try {
            $clip = [Windows.Clipboard]::GetText()
            $res = Import-DigestFromText $clip $curDay
            Draw-DailyDigest $curDay
            $dlgStatus.Text = "✓ 已从剪贴板导入 $($res.Added) 条日报到 $curDay"
        } catch {
            $dlgStatus.Text = '导入失败：' + $_.Exception.Message
        }
    }.GetNewClosure())

    $dialog.FindName('OpenDigestDirBtn').Add_Click({
        $dir = Join-Path $rootRef '每日日报'
        [IO.Directory]::CreateDirectory($dir) | Out-Null
        Start-Process explorer.exe -ArgumentList ('"' + $dir + '"')
    }.GetNewClosure())

    $cfgRef = $cfg
    $dialog.FindName('CancelBtn').Add_Click({ $dialog.Close() }.GetNewClosure())
    $dialog.FindName('SaveBtn').Add_Click({
        $cfgRef.enabled = [bool]$chkEnabled.IsChecked
        $cfgRef.autoFetchDaily = [bool]$chkAuto.IsChecked
        $cfgRef.maxItems = [int]$cmbMax.SelectedItem
        $cfgRef.apiBaseUrl = $txtBase.Text.Trim()
        $cfgRef.apiModel = $txtModel.Text.Trim()
        $cfgRef.apiKey = $pwdKey.Password.Trim()
        $cfgRef.keywords = $txtKeywords.Text.Trim()
        $cfgRef.sources = @($workingSources | Where-Object { $_.url })
        Save-PlannerSettings
        Apply-DigestTabVisibility
        Draw-DailyDigest $curDay
        $dialog.Close()
    }.GetNewClosure())
    $dialog.ShowDialog() | Out-Null
}
