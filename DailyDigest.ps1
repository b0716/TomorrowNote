# Daily Digest (AI / Tech News & LINUX DO / Research) — decoupled, async, zero-bloat module.
$script:digestFilter = 'all'
$script:digestBusy = $false
$script:digestAsync = $null
$script:digestPollTimer = $null
$script:digestAutoTriggeredDate = ''
$script:digestLoadedKey = ''
$script:digestLoadedMtimeUtc = [datetime]::MinValue

function Get-DefaultDigestSources {
    return @(
        @{ name = '量子位'; url = 'https://www.qbitai.com/feed'; category = 'AI 要闻'; type = 'rss'; enabled = $true; requireKeyword = $false },
        @{ name = 'InfoQ中文'; url = 'https://www.infoq.cn/feed'; category = 'AI 要闻'; type = 'rss'; enabled = $true; requireKeyword = $true },
        @{ name = '极客公园'; url = 'https://www.geekpark.net/rss'; category = 'AI 要闻'; type = 'rss'; enabled = $true; requireKeyword = $true },
        @{ name = 'Solidot'; url = 'https://www.solidot.org/index.rss'; category = 'AI 要闻'; type = 'rss'; enabled = $true; requireKeyword = $true },
        @{ name = 'OpenAI'; url = 'https://openai.com/news/rss.xml'; category = 'AI 要闻'; type = 'rss'; enabled = $true; requireKeyword = $false },
        @{ name = 'DeepMind'; url = 'https://deepmind.google/blog/rss.xml'; category = 'AI 要闻'; type = 'rss'; enabled = $true; requireKeyword = $false },
        @{ name = 'MIT Tech Review'; url = 'https://www.technologyreview.com/feed/'; category = '科研'; type = 'rss'; enabled = $true; requireKeyword = $true },
        @{ name = 'Nature News'; url = 'https://www.nature.com/nature.rss'; category = '科研'; type = 'rss'; enabled = $true; requireKeyword = $true },
        @{ name = 'Science News'; url = 'https://www.science.org/rss/news_current.xml'; category = '科研'; type = 'rss'; enabled = $true; requireKeyword = $true },
        @{ name = 'IEEE Spectrum'; url = 'https://spectrum.ieee.org/feeds/feed.rss'; category = '科研'; type = 'rss'; enabled = $true; requireKeyword = $true },
        @{ name = 'TechCrunch AI'; url = 'https://techcrunch.com/category/artificial-intelligence/feed/'; category = 'AI 要闻'; type = 'rss'; enabled = $true; requireKeyword = $false },
        @{ name = 'The Verge AI'; url = 'https://www.theverge.com/rss/ai-artificial-intelligence/index.xml'; category = 'AI 要闻'; type = 'rss'; enabled = $true; requireKeyword = $false },
        @{ name = 'HuggingFace'; url = 'https://huggingface.co/blog/feed.xml'; category = 'AI 要闻'; type = 'rss'; enabled = $true; requireKeyword = $false },
        @{ name = 'HF Daily Papers'; url = 'https://huggingface.co/api/daily_papers'; category = '科研'; type = 'hf_papers'; enabled = $true; requireKeyword = $false },
        @{ name = 'LINUX DO'; url = 'https://linux.do/latest.rss'; category = 'LINUX DO'; type = 'rss'; enabled = $false; requireKeyword = $true }
    )
}
function Get-DefaultDigestExcludeKeywords {
    return '孩子,丈夫,妻子,老公,老婆,结婚,离婚,婚礼,合照,生子,抱仨,怀孕,孕期,育儿,家庭,私生活,八卦,绯闻,恋情,出轨,首富,豪宅,游艇,晒出,穿搭,促销,特价,国补,薅羊毛,立减,优惠券,首发价,秒杀,拼多多,开箱,抽奖,明星,艺人,综艺,票房,手游,皮肤,车展,试驾,股价异动,花边,怒怼,family,baby,child,children,husband,wife,wedding,married,divorce,instagram,selfie,gossip,personal life,deal,discount,coupon,sale'
}
function Get-DefaultDigestSettings {
    return @{
        schemaVersion   = 3
        enabled         = $true
        autoFetchDaily  = $false
        forceChinese    = $true
        maxItems        = 10
        keywords        = 'AI,大模型,LLM,Agent,模型,开源,科研,论文,政策,高校,扩招,基金委,博士,DeepSeek,Claude,Gemini,GPT,OpenAI,Anthropic,机器人,芯片,半导体,新材料,生物医学,编程,MCP,LINUX DO'
        excludeKeywords = (Get-DefaultDigestExcludeKeywords)
        focusTopic      = ''
        apiBaseUrl      = ''
        apiModel        = ''
        apiKey          = ''
        sources         = @(Get-DefaultDigestSources)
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
    if ($null -eq $d.forceChinese) { $d.forceChinese = $true }
    if (-not $d.maxItems -or [int]$d.maxItems -lt 4) { $d.maxItems = 10 }
    if ($null -eq $d.keywords) { $d.keywords = $def.keywords }
    if ($null -eq $d.excludeKeywords) { $d.excludeKeywords = $def.excludeKeywords }
    if ($null -eq $d.focusTopic) { $d.focusTopic = '' }
    if ($null -eq $d.apiBaseUrl) { $d.apiBaseUrl = '' }
    if ($null -eq $d.apiModel) { $d.apiModel = '' }
    if ($null -eq $d.apiKey) { $d.apiKey = '' }
    if (-not $d.sources -or @($d.sources).Count -eq 0) { $d.sources = @(Get-DefaultDigestSources) }

    # Seamless v1/v2 -> v3 upgrade: drop noisy IT之家 default, add authoritative policy/science feeds
    if (-not $d.schemaVersion -or [int]$d.schemaVersion -lt 3) {
        $d.schemaVersion = 3
        if (-not $d.excludeKeywords) { $d.excludeKeywords = $def.excludeKeywords }
        $d.forceChinese = $true
        $existingUrls = New-Object 'Collections.Generic.HashSet[string]'
        $upgraded = New-Object Collections.ArrayList
        foreach ($s in @($d.sources)) {
            if (-not $s -or -not $s.url) { continue }
            if ($s.url -match 'ithome\.com/rss' -or $s.url -match 'hnrss\.org/frontpage') { continue }
            if ($existingUrls.Add($s.url.ToLowerInvariant())) { [void]$upgraded.Add($s) }
        }
        foreach ($ds in @(Get-DefaultDigestSources)) {
            if ($existingUrls.Add($ds.url.ToLowerInvariant())) { [void]$upgraded.Add($ds) }
        }
        $d.sources = @($upgraded)
        if (-not $SelfTest) { try { Save-PlannerSettings } catch { } }
    }
    return $d
}
function Test-HasChinese([string]$text, [int]$minChars = 3) {
    if (-not $text) { return $false }
    return ([regex]::Matches($text, '[\u4e00-\u9fff]').Count -ge $minChars)
}
function Test-DigestItemExcluded([string]$title, [string]$summary, [string[]]$excludeList) {
    if (-not $excludeList -or $excludeList.Count -eq 0) { return $false }
    $hay = ([string]$title) + ' ' + ([string]$summary)
    foreach ($ex in $excludeList) {
        $term = ([string]$ex).Trim()
        if (-not $term) { continue }
        if ($hay.IndexOf($term, [StringComparison]::OrdinalIgnoreCase) -ge 0) { return $true }
    }
    return $false
}
function Get-ExternalDigestPrompt([string]$targetDir = '', [string]$focusTopic = '') {
    $dir = if ($targetDir) { $targetDir } else { Join-Path $script:root '每日日报' }
    $cfg = Get-DigestSettings
    $limit = [int]$cfg.maxItems
    $focus = if ($focusTopic) { $focusTopic.Trim() } else { ([string]$cfg.focusTopic).Trim() }
    $focusBlock = if ($focus) {
        "【读者关注方向与定制偏重】`n$focus`n请优先围绕上述方向挑选最有价值的高信号新闻与讨论。`n`n"
    } else {
        "【默认品类配比参考（总计严格 $limit 条，宁缺毋滥）】`n- 政策动态（3 条）：国内外科技产业政策、AI/芯片监管、高校科研与硕博/人才/基金政策等。`n- AI 要闻（3 条）：主流大模型重大发布、开源突破与高实用 AI 科研/编程效率工具（过滤小模型刷榜与口水战）。`n- 科研（2 条）：跨学科硬科技与科学突破（芯片、机器人、生物医学、新材料、能源、航空航天等）。`n- LINUX DO（2 条）：公开可检索的社区高赞开源工具、技术实战与效率工作流。`n`n"
    }
    $tpl = @'
你是一位严谨、视野开阔的高级科技与科研日报主编。
今天请你主动联网搜索并筛选过去 24~48 小时内最具价值的国内外权威资讯，整理生成一份 100% 简体中文的今日日报，严格控制在 {MAX_ITEMS} 条，并写入本地 JSON 文件供「明日便签」自动显示。

【输出文件路径】
{DIGEST_DIR}\<今天日期YYYY-MM-DD>.json
（请按本机当前日期命名，使用 UTF-8 编码保存；若目录不存在请先创建）

{FOCUS_BLOCK}【优先检索的权威大站与高质量来源（国内外兼顾）】
1. 科技与高校科研政策：教育部/科技部/基金委等官方通报、青塔、软科、科学网、澎湃/财新科技政策、36氪、MIT Technology Review、Reuters / Bloomberg 科技政策报道。
2. 国际权威科技与科研媒体：OpenAI Blog、Anthropic News、Google DeepMind、Hugging Face Blog、Nature / Science News、IEEE Spectrum、TechCrunch AI、The Verge AI、Ars Technica。
3. 国内权威科技媒体：机器之心、量子位、InfoQ 中文、极客公园、少数派。
4. 极客社区：通过公开网络检索发现 LINUX DO 社区近 1~2 天与 AI 工具、开源项目、科研/编程效率相关的高赞技术贴（切勿绕过 Cloudflare 或验证码）。

【严格质量筛选红线（宁缺毋滥）】
- 坚决剔除以下低质内容：高管私生活与家庭八卦（生子、结婚、合照、花边等）、纯情绪炒作/标题党、消费电子促销优惠/国补开箱、泛娱乐游戏、无实质进展的公关软文或股市短线波动。

【全中文、数量与精简要求】
- 所有字段（overview、title、summary）必须为自然、凝练的「简体中文」；允许保留官方模型名/专有名词缩写（如 DeepSeek、Gemini、Claude、Transformer、MCP），禁止残留整句英文。
- 严格输出恰好 {MAX_ITEMS} 条（绝不超过 {MAX_ITEMS} 条），按价值降序排列；若某类当日确无高价值条目，由其他高价值品类补足，绝不硬凑水文。
- overview：提炼 3 句「今日速览」，每句 ≤ 34 字，直击今天最值得知道的变化。
- 每条 title ≤ 34 字（清晰点出主体+核心进展），summary ≤ 58 字（讲清政策要点、技术亮点或实际影响）。

【严格 JSON 格式要求】
只写入合法 JSON，字段结构如下：
{
  "date": "YYYY-MM-DD",
  "updatedAt": "YYYY-MM-DD HH:mm",
  "note": "AI 精选 · 国内外权威信源",
  "overview": [
    "第一句今日核心速览（≤34字）",
    "第二句今日核心速览（≤34字）",
    "第三句今日核心速览（≤34字）"
  ],
  "items": [
    {
      "id": "唯一短ID",
      "title": "简体中文精炼标题",
      "summary": "简体中文一句话亮点摘要（讲清核心价值）",
      "url": "https://原文真实可访问链接",
      "source": "来源媒体名（如 科技部 / 青塔 / OpenAI / Nature / MIT Tech Review / 量子位 / LINUX DO）",
      "category": "政策动态",
      "publishedAt": "MM-DD HH:mm",
      "starred": false,
      "origin": "external"
    }
  ]
}
注意：category 只能取 "政策动态"、"AI 要闻"、"科研"、"LINUX DO" 四者之一；url 必须是检索到的真实原文链接，禁止编造链接或新闻；若当日已有旧文件，先保留其中 starred=true 的收藏条目再合并去重并严格控制在 {MAX_ITEMS} 条以内。
'@
    return $tpl.Replace('{DIGEST_DIR}', $dir).Replace('{MAX_ITEMS}', [string]$limit).Replace('{FOCUS_BLOCK}', $focusBlock)
}
function Sync-DailyDigestIfChanged {
    if ($SelfTest -or $script:digestBusy -or -not $script:DigestList) { return }
    $path = Get-DigestFilePath $script:day
    $curMtime = [datetime]::MinValue
    if (Test-Path -LiteralPath $path -PathType Leaf) {
        try { $curMtime = (Get-Item -LiteralPath $path).LastWriteTimeUtc } catch { }
    }
    if ($script:digestLoadedKey -ne $script:day -or $script:digestLoadedMtimeUtc -ne $curMtime) {
        Draw-DailyDigest $script:day
        if ($curMtime -gt [datetime]::MinValue -and $script:status) {
            $script:status.Text = '已同步最新日报 · ' + (Get-Date -Format 'HH:mm')
        }
    }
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
            if ($cat -notin @('政策动态','AI 要闻','LINUX DO','科研')) { $cat = 'AI 要闻' }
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
    if ($s -match '^(点击查看原文|阅读原文|查看原文|Read more)[\s>»→]*$') { return '' }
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
            elseif ($title -match '政策|扩招|安家费|基金委|教育部|科技部|法案|监管|人才计划') { $cat = '政策动态'; $src = '政策动态' }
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
    $maxCap = [int](Get-DigestSettings).maxItems
    if ($existing) {
        foreach ($it in @($existing.items)) {
            if ($it.starred) {
                $k = if ($it.url) { $it.url.ToLowerInvariant() } else { $it.title.ToLowerInvariant() }
                if ($seenKeys.Add($k)) { [void]$mergedItems.Add($it) }
            }
        }
    }
    foreach ($it in $newItems) {
        if ($mergedItems.Count -ge $maxCap) { break }
        $k = if ($it.url) { $it.url.ToLowerInvariant() } else { $it.title.ToLowerInvariant() }
        if ($seenKeys.Add($k)) { [void]$mergedItems.Add($it) }
    }
    if ($existing -and $mergedItems.Count -lt $maxCap) {
        foreach ($it in @($existing.items)) {
            if ($mergedItems.Count -ge $maxCap) { break }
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
        '政策动态' { return @('#E6F4F5','#2E747B') }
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
        @{ key = '政策动态';  label = '政策动态';  bg = '#E6F4F5'; fg = '#2E747B' },
        @{ key = 'AI 要闻';   label = 'AI 要闻';   bg = '#E8F1FC'; fg = '#386E9F' },
        @{ key = '科研';      label = '科研';      bg = '#FCF1DC'; fg = '#946C25' },
        @{ key = 'LINUX DO'; label = 'LINUX DO'; bg = '#F0EAF8'; fg = '#70549B' },
        @{ key = 'starred';  label = '已收藏';    bg = '#FDECE8'; fg = '#B25545' }
    )
    foreach ($p in $pills) {
        $pill = $p
        $btn = New-Object Windows.Controls.Button
        $btn.Content = $pill.label; $btn.FontSize = 10.5; $btn.Padding = '8,4'; $btn.Margin = '0,0,5,5'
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
    $digPath = Get-DigestFilePath $dateKey
    $script:digestLoadedKey = $dateKey
    $script:digestLoadedMtimeUtc = if (Test-Path -LiteralPath $digPath -PathType Leaf) { try { (Get-Item -LiteralPath $digPath).LastWriteTimeUtc } catch { [datetime]::MinValue } } else { [datetime]::MinValue }
    $dig = Load-DailyDigest $dateKey
    $displayCap = [int](Get-DigestSettings).maxItems
    $visibleAll = if ($dig) { @($dig.items | Select-Object -First $displayCap) } else { @() }

    if ($script:DigestSubtitle) {
        if ($script:digestBusy -and $isToday) {
            $script:DigestSubtitle.Text = '正在后台拉取最新科技与社区动态…'
        } elseif ($dig) {
            $tStr = if ($dig.updatedAt) { "更新于 $($dig.updatedAt.Split(' ')[-1])" } else { '已缓存' }
            $extra = if ($dig.note) { ' · ' + $dig.note } else { '' }
            $script:DigestSubtitle.Text = "$tStr · 共 $($visibleAll.Count) 条$extra"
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

    $items = if ($script:digestFilter -eq 'starred') {
        @($dig.items | Where-Object { [bool]$_.starred })
    } elseif ($script:digestFilter -eq 'all') {
        @($visibleAll)
    } else {
        @($visibleAll | Where-Object { $_.category -eq $script:digestFilter })
    }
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
function Start-DailyDigestRefresh([switch]$ForceOverwrite) {
    if ($SelfTest -or $script:digestBusy) { return }
    $cfg = Get-DigestSettings
    $todayKey = (Get-Date).ToString('yyyy-MM-dd')
    # First check if an external AI curator (e.g. scheduled task) already wrote a fresh file on disk
    Sync-DailyDigestIfChanged
    if (-not $ForceOverwrite) {
        $curDig = Load-DailyDigest $todayKey
        $extItems = if ($curDig) { @($curDig.items | Where-Object { $_.origin -eq 'external' }) } else { @() }
        if ($extItems.Count -gt 0 -and $script:window -and $script:window.IsVisible) {
            $ans = [Windows.MessageBox]::Show("今日已有外部 AI 精选日报（$($extItems.Count) 条，如定时任务或外部导入生成）。`n`n点「否」保留当前精选并仅刷新显示；`n点「是」改用内置 RSS 源重新抓取覆盖。", '明日便签 · 刷新确认', 'YesNo', 'Question', 'No')
            if ($ans -ne 'Yes') {
                Draw-DailyDigest $script:day
                if ($script:status) { $script:status.Text = '已重新加载本地今日精选日报 · ' + (Get-Date -Format 'HH:mm') }
                return
            }
        }
    }
    $script:digestBusy = $true
    if ($script:RefreshDigest) { $script:RefreshDigest.IsEnabled = $false; $script:RefreshDigest.Content = '拉取中…' }
    if ($script:day -eq $todayKey) { Draw-DailyDigest $todayKey }

    $sourcesSnap = @($cfg.sources | Where-Object { [bool]$_.enabled } | ForEach-Object {
        @{ name = [string]$_.name; url = [string]$_.url; category = [string]$_.category; type = [string]$_.type; requireKeyword = [bool]$_.requireKeyword }
    })
    $kwList = @(([string]$cfg.keywords) -split '[,，\r\n]+' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    $exList = @(([string]$cfg.excludeKeywords) -split '[,，\r\n]+' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    $focusTopic = ([string]$cfg.focusTopic).Trim()
    $forceZh = [bool]$cfg.forceChinese
    $maxItems = [int]$cfg.maxItems
    $apiBase = ([string]$cfg.apiBaseUrl).Trim()
    $apiModel = ([string]$cfg.apiModel).Trim()
    $apiKey = ([string]$cfg.apiKey).Trim()

    $worker = {
        param($sources, $keywords, $excludeList, $focusTopic, $forceZh, $maxItems, $apiBase, $apiModel, $apiKey)
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        function Clean-Html([string]$raw, [int]$lim = 110) {
            if (-not $raw) { return '' }
            $s = [Net.WebUtility]::HtmlDecode($raw)
            $s = [regex]::Replace($s, '<script[\s\S]*?</script>|<style[\s\S]*?</style>', ' ', 'IgnoreCase')
            $s = [regex]::Replace($s, '<[^>]+>', ' ')
            $s = ($s -replace '\s+', ' ').Trim()
            if ($s -match '^(点击查看原文|阅读原文|查看原文|Read more)[\s>»→]*$') { return '' }
            if ($s.Length -gt $lim) { $s = $s.Substring(0, $lim).TrimEnd() + '…' }
            return $s
        }
        function Has-Zh([string]$s, [int]$minC = 3) {
            if (-not $s) { return $false }
            return ([regex]::Matches($s, '[\u4e00-\u9fff]').Count -ge $minC)
        }
        function Translate-ToZh([string]$text) {
            if (-not $text -or (Has-Zh $text 3)) { return $text }
            $q = [Uri]::EscapeDataString($text)
            # 1) Try Google GTX public endpoint (fast & clean)
            try {
                $reqT = [Net.HttpWebRequest]::Create("https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl=zh-CN&dt=t&q=$q")
                $reqT.Timeout = 3500; $reqT.ReadWriteTimeout = 3500; $reqT.UserAgent = 'Mozilla/5.0'
                $reqT.AutomaticDecompression = [Net.DecompressionMethods]::GZip -bor [Net.DecompressionMethods]::Deflate
                $respT = $reqT.GetResponse()
                $srT = New-Object IO.StreamReader($respT.GetResponseStream(), [Text.Encoding]::UTF8)
                $rawT = $srT.ReadToEnd(); $srT.Dispose(); $respT.Dispose()
                $arrT = $rawT | ConvertFrom-Json
                $sb = New-Object Text.StringBuilder
                foreach ($seg in @($arrT[0])) {
                    if ($seg -and $seg[0]) { [void]$sb.Append([string]$seg[0]) }
                }
                $zh = $sb.ToString().Trim()
                if (Has-Zh $zh 2) { return $zh }
            } catch { }
            # 2) Fallback to MyMemory free endpoint
            try {
                $reqM = [Net.HttpWebRequest]::Create("https://api.mymemory.translated.net/get?q=$q&langpair=en|zh-CN")
                $reqM.Timeout = 4000; $reqM.ReadWriteTimeout = 4000; $reqM.UserAgent = 'TomorrowNote/1.2'
                $reqM.AutomaticDecompression = [Net.DecompressionMethods]::GZip -bor [Net.DecompressionMethods]::Deflate
                $respM = $reqM.GetResponse()
                $srM = New-Object IO.StreamReader($respM.GetResponseStream(), [Text.Encoding]::UTF8)
                $rawM = $srM.ReadToEnd(); $srM.Dispose(); $respM.Dispose()
                $objM = $rawM | ConvertFrom-Json
                $zh2 = ([string]$objM.responseData.translatedText).Trim()
                if (Has-Zh $zh2 2) { return $zh2 }
            } catch { }
            return $text
        }
        $fetched = New-Object Collections.ArrayList
        $errors = New-Object Collections.ArrayList
        foreach ($src in $sources) {
            try {
                $req = [Net.HttpWebRequest]::Create($src.url)
                $req.Timeout = 7000; $req.ReadWriteTimeout = 7000
                $req.AutomaticDecompression = [Net.DecompressionMethods]::GZip -bor [Net.DecompressionMethods]::Deflate
                $req.UserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) TomorrowNote/1.2'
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
                        if (-not $pNode) { $pNode = $n.SelectSingleNode('*[local-name()="date"]') }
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

        # Filter (hard noise blacklist + keywords), score & deduplicate
        $seen = New-Object 'Collections.Generic.HashSet[string]'
        $scored = New-Object Collections.ArrayList
        foreach ($it in $fetched) {
            $dedup = if ($it.url) { $it.url.ToLowerInvariant() } else { $it.title.ToLowerInvariant() }
            if (-not $seen.Add($dedup)) { continue }
            $hay = $it.title + ' ' + $it.summary
            $isNoise = $false
            foreach ($ex in $excludeList) {
                if ($ex -and $hay.IndexOf($ex, [StringComparison]::OrdinalIgnoreCase) -ge 0) { $isNoise = $true; break }
            }
            if ($isNoise) { continue }
            if ($it.category -ne 'LINUX DO' -and $hay -match '政策|法案|监管|教育部|科技部|基金委|国自然|扩招|安家费|青椒|高校|人才计划|出口管制|禁令|制裁|补贴|合规|立法|白皮书|\bAct\b|\bregulation\b|\bpolicy\b|\bfunding\b|\bgrant\b|\btariff\b|\bNSF\b|\bNIH\b') {
                $it.category = '政策动态'
            }
            $hits = 0
            foreach ($kw in $keywords) {
                if ($hay.IndexOf($kw, [StringComparison]::OrdinalIgnoreCase) -ge 0) { $hits++ }
            }
            if ($it.requireKeyword -and $keywords.Count -gt 0 -and $hits -eq 0 -and $it.category -ne '政策动态') { continue }
            $it.score = ($hits * 100) + $(if ($it.sortTicks -gt 0) { [int]([Math]::Max(0, 60 - ((Get-Date) - [datetime]::new($it.sortTicks)).TotalHours)) } else { 10 })
            [void]$scored.Add($it)
        }

        # Balanced candidate pool (reserve dedicated slots for Policy & Research so AI news doesn't crowd them out)
        $hasApi = [bool]($apiBase -and $apiModel -and $apiKey)
        $poolCap = if ($hasApi) { [Math]::Min(20, $maxItems * 2) } else { $maxItems + 4 }
        $selected = New-Object Collections.ArrayList
        $perSource = @{}
        $ordered = @($scored | Sort-Object @{ Expression = { $_.score }; Descending = $true }, @{ Expression = { $_.sortTicks }; Descending = $true })
        $policyReserved = [Math]::Min(3, [Math]::Max(2, [int][Math]::Floor($maxItems / 3)))
        foreach ($it in @($ordered | Where-Object { $_.category -eq '政策动态' })) {
            if (@($selected | Where-Object { $_.category -eq '政策动态' }).Count -ge $policyReserved) { break }
            $sn = [string]$it.source
            $perSource[$sn] = $(if ($perSource.ContainsKey($sn)) { $perSource[$sn] + 1 } else { 1 })
            [void]$selected.Add($it)
        }
        $researchReserved = [Math]::Min(3, [Math]::Max(2, [int][Math]::Floor($maxItems / 4)))
        foreach ($it in @($ordered | Where-Object { $_.category -eq '科研' })) {
            if (@($selected | Where-Object { $_.category -eq '科研' }).Count -ge $researchReserved) { break }
            if ($selected -contains $it) { continue }
            $sn = [string]$it.source
            $perSource[$sn] = $(if ($perSource.ContainsKey($sn)) { $perSource[$sn] + 1 } else { 1 })
            [void]$selected.Add($it)
        }
        foreach ($it in $ordered) {
            if ($selected.Count -ge $poolCap) { break }
            if ($selected -contains $it) { continue }
            $sn = [string]$it.source
            $curCnt = if ($perSource.ContainsKey($sn)) { $perSource[$sn] } else { 0 }
            if ($curCnt -ge 3) { continue }
            $perSource[$sn] = $curCnt + 1
            [void]$selected.Add($it)
        }
        if ($selected.Count -lt $poolCap) {
            foreach ($it in $ordered) {
                if ($selected.Count -ge $poolCap) { break }
                if ($selected -contains $it) { continue }
                [void]$selected.Add($it)
            }
        }

        $overview = @()
        $aiNote = ''
        $aiUsed = $false
        # Optional OpenAI-compatible AI curation, noise rejection & 100% Chinese rewriting
        if ($selected.Count -gt 0 -and $hasApi) {
            try {
                $endpoint = $apiBase.TrimEnd('/')
                if ($endpoint -notmatch '/chat/completions$') { $endpoint += '/chat/completions' }
                $promptLines = @()
                for ($i = 0; $i -lt $selected.Count; $i++) {
                    $it = $selected[$i]
                    $promptLines += "[$i] ($($it.category)/$($it.source)) $($it.title) | $($it.summary)"
                }
                $focusHint = if ($focusTopic) { "`n5) 读者自定义关注偏好：$focusTopic，请优先挑选契合该偏好的高价值条目并合理归类。" } else { '' }
                $sysPrompt = "你是严谨的科技与科研日报主编。请对候选条目执行【严格去噪筛选 + 100% 简体中文编译】：`n1) 坚决剔除（keep=false）：高管家庭/私生活八卦（如生子、结婚、合照等）、明星娱乐、消费促销/国补/开箱、无实质进展的公关水文或标题党。`n2) 仅保留有真实价值的条目，严格最多保留 $maxItems 条并按价值降序排列，分类只能取「政策动态」「AI 要闻」「科研」「LINUX DO」之一。`n3) 所有输出（overview、title_zh、summary_zh）必须为自然精炼的简体中文（可保留模型或术语专有名词如 DeepSeek、Gemini、Transformer，禁止整句英文）。`n4) overview 提炼最多 3 句「今日速览」（每句不超过 34 字）；title_zh 不超过 34 字；summary_zh 不超过 56 字。$focusHint`n严格只返回纯 JSON：{""overview"":[""...""],""items"":[{""index"":0,""keep"":true,""category"":""政策动态"",""title_zh"":""..."",""summary_zh"":""...""}]}"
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
                $req.Timeout = 35000; $req.ReadWriteTimeout = 35000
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
                    $curated = New-Object Collections.ArrayList
                    foreach ($aiIt in @($aiObj.items)) {
                        if ($null -ne $aiIt.keep -and -not [bool]$aiIt.keep) { continue }
                        $idx = [int]$aiIt.index
                        if ($idx -ge 0 -and $idx -lt $selected.Count) {
                            $target = $selected[$idx]
                            if ($aiIt.title_zh -and ([string]$aiIt.title_zh).Trim()) { $target.title = ([string]$aiIt.title_zh).Trim() }
                            if ($aiIt.summary_zh -and ([string]$aiIt.summary_zh).Trim()) { $target.summary = ([string]$aiIt.summary_zh).Trim() }
                            if ($aiIt.category -in @('政策动态','AI 要闻','LINUX DO','科研')) { $target.category = [string]$aiIt.category }
                            [void]$curated.Add($target)
                            if ($curated.Count -ge $maxItems) { break }
                        }
                    }
                    if ($curated.Count -gt 0) { $selected = $curated }
                }
                $aiUsed = $true
                $aiNote = 'AI 已筛选并编译中文'
            } catch {
                $aiNote = 'AI 摘要暂不可用，已切换本地过滤与翻译'
            }
        }

        # Guarantee all-Chinese output when forceZh is enabled (translate or keep Chinese items)
        if ($forceZh) {
            $zhList = New-Object Collections.ArrayList
            foreach ($it in $selected) {
                if ($zhList.Count -ge $maxItems) { break }
                if (-not (Has-Zh $it.title 3)) {
                    $it.title = Translate-ToZh $it.title
                }
                if ($it.summary -and -not (Has-Zh $it.summary 3)) {
                    $it.summary = Translate-ToZh $it.summary
                }
                if (Has-Zh $it.title 2) {
                    [void]$zhList.Add($it)
                }
            }
            if ($zhList.Count -gt 0) { $selected = $zhList }
        } elseif ($selected.Count -gt $maxItems) {
            $selected = New-Object Collections.ArrayList (, @($selected | Select-Object -First $maxItems))
        }

        $noteParts = @()
        if ($aiNote) { $noteParts += $aiNote }
        elseif ($forceZh) { $noteParts += '已过滤八卦并全中文展示' }
        if ($errors.Count -gt 0) { $noteParts += ('部分源暂不可达：' + ($errors -join '、')) }
        return @{
            items    = @($selected)
            overview = @($overview)
            note     = ($noteParts -join ' · ')
        }
    }

    $ps = [PowerShell]::Create()
    [void]$ps.AddScript($worker).AddArgument($sourcesSnap).AddArgument($kwList).AddArgument($exList).AddArgument($focusTopic).AddArgument($forceZh).AddArgument($maxItems).AddArgument($apiBase).AddArgument($apiModel).AddArgument($apiKey)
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
        $maxCap = [int](Get-DigestSettings).maxItems
        $merged = New-Object Collections.ArrayList
        $seen = New-Object 'Collections.Generic.HashSet[string]'
        # Preserve starred items first, then fill up to strict maxItems cap (never pile beyond maxItems)
        if ($existing) {
            foreach ($old in @($existing.items)) {
                if ($old.starred) {
                    $k = if ($old.url) { $old.url.ToLowerInvariant() } else { $old.title.ToLowerInvariant() }
                    if ($seen.Add($k)) { [void]$merged.Add($old) }
                }
            }
        }
        if ($res -and $res.items) {
            foreach ($newIt in @($res.items)) {
                if ($merged.Count -ge $maxCap) { break }
                $k = if ($newIt.url) { $newIt.url.ToLowerInvariant() } else { $newIt.title.ToLowerInvariant() }
                if ($seen.Add($k)) { [void]$merged.Add($newIt) }
            }
        }
        $overview = if ($res -and @($res.overview).Count) { @($res.overview) } elseif ($existing -and $merged.Count -gt 0 -and -not ($res -and $res.items.Count)) { @($existing.overview) } else { @() }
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
       <CheckBox x:Name="DlgAutoFetch" Content="每日首次打开自动更新今日日报" FontSize="11.5" Margin="0,0,18,6"/>
       <CheckBox x:Name="DlgForceZh" Content="全部中文显示（英文自动翻译，过滤八卦水文）" FontSize="11.5" Margin="0,0,0,6"/>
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
      <DockPanel Margin="0,0,0,6">
       <Button x:Name="ResetSrcBtn" Content="恢复权威精选源" DockPanel.Dock="Right" FontSize="10" Padding="8,3" Background="#EEF3EE" Foreground="#365D4C"/>
       <TextBlock Text="订阅源与质量过滤" FontSize="12" FontWeight="SemiBold" Foreground="#2F5B43" VerticalAlignment="Center"/>
      </DockPanel>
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
      <TextBox x:Name="DlgKeywords" MinHeight="44" MaxHeight="84" TextWrapping="Wrap" AcceptsReturn="False" Padding="8,6" FontSize="11.5" Margin="0,0,0,8"/>
      <TextBlock Text="屏蔽词（命中即过滤，剔除家庭八卦、促销广告与低质水文）" FontSize="10.5" Foreground="#6F8275" Margin="0,0,0,4"/>
      <TextBox x:Name="DlgExclude" MinHeight="44" MaxHeight="84" TextWrapping="Wrap" AcceptsReturn="False" Padding="8,6" FontSize="11.5" Margin="0,0,0,8"/>
      <TextBlock Text="我的关注方向 / 品类偏重（可选，自动融入 AI 摘要与外部日报提示词）" FontSize="10.5" Foreground="#6F8275" Margin="0,0,0,4"/>
      <TextBox x:Name="DlgFocusTopic" MinHeight="34" MaxHeight="72" TextWrapping="Wrap" AcceptsReturn="False" Padding="8,6" FontSize="11.5" ToolTip="留空为通用科技与科研；可填例如：高校科研与科技政策 3 条、AI 3 条、硬科技 2 条、LINUX DO 2 条"/>
      <TextBlock Text="提示：LINUX DO 等带 Cloudflare 验证的站点若直连受限，可填入个人 RSS 转发地址，或使用下方 AI 定时投喂。" FontSize="10" Foreground="#86868B" TextWrapping="Wrap" Margin="0,6,0,0"/>
     </StackPanel>
    </Border>

    <Border Background="#FFFFFF" BorderBrush="#E5E7EB" BorderThickness="1" CornerRadius="12" Padding="12">
     <StackPanel>
      <TextBlock Text="外部 AI 定时投喂 / JSON 导入（支持 Kettu / Claude / 任意定时 Agent）" FontSize="12" FontWeight="SemiBold" Foreground="#2F5B43"/>
      <TextBlock Text="外部 AI 每日将筛选好的中文 JSON 写入「每日日报/YYYY-MM-DD.json」，便签会自动检测并显示。" FontSize="10" Foreground="#86868B" TextWrapping="Wrap" Margin="0,3,0,8"/>
      <WrapPanel>
       <Button x:Name="CopyPromptBtn" Content="复制 AI 日报提示词" FontSize="10.5" Padding="9,5" Margin="0,0,6,4" Background="#4E8B6C" Foreground="White" ToolTip="已自动填入你当前电脑的日报输出路径，可直接粘贴到任意 AI 定时任务"/>
       <Button x:Name="ImportClipBtn" Content="从剪贴板导入" FontSize="10.5" Padding="9,5" Margin="0,0,6,4" Background="#E4EFE7" Foreground="#2F5B43" ToolTip="支持导入标准日报 JSON 或 Markdown 链接列表"/>
       <Button x:Name="OpenDigestDirBtn" Content="打开日报目录 ↗" FontSize="10.5" Padding="9,5" Margin="0,0,0,4"/>
      </WrapPanel>
     </StackPanel>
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

    $chkEnabled = $dialog.FindName('DlgEnabled'); $chkAuto = $dialog.FindName('DlgAutoFetch'); $chkForceZh = $dialog.FindName('DlgForceZh'); $cmbMax = $dialog.FindName('DlgMaxItems')
    $txtBase = $dialog.FindName('DlgApiBase'); $txtModel = $dialog.FindName('DlgApiModel'); $pwdKey = $dialog.FindName('DlgApiKey')
    $txtKeywords = $dialog.FindName('DlgKeywords'); $txtExclude = $dialog.FindName('DlgExclude'); $txtFocus = $dialog.FindName('DlgFocusTopic'); $srcRows = $dialog.FindName('SourceRows'); $dlgStatus = $dialog.FindName('DlgStatus')
    $newSrcName = $dialog.FindName('NewSrcName'); $newSrcUrl = $dialog.FindName('NewSrcUrl'); $newSrcCat = $dialog.FindName('NewSrcCat')
    $newSrcCat.ItemsSource = @('政策动态','AI 要闻','科研','LINUX DO'); $newSrcCat.SelectedIndex = 3
    $cmbMax.ItemsSource = @(6, 8, 10, 12, 15); $cmbMax.SelectedItem = [int]$cfg.maxItems
    if ($null -eq $cmbMax.SelectedItem) { $cmbMax.SelectedItem = 10 }
    $chkEnabled.IsChecked = [bool]$cfg.enabled
    $chkAuto.IsChecked = [bool]$cfg.autoFetchDaily
    $chkForceZh.IsChecked = [bool]$cfg.forceChinese
    $txtBase.Text = [string]$cfg.apiBaseUrl
    $txtModel.Text = [string]$cfg.apiModel
    $pwdKey.Password = [string]$cfg.apiKey
    $txtKeywords.Text = [string]$cfg.keywords
    $txtExclude.Text = [string]$cfg.excludeKeywords
    $txtFocus.Text = [string]$cfg.focusTopic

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

    $dialog.FindName('ResetSrcBtn').Add_Click({
        $workingSources.Clear()
        foreach ($ds in @(Get-DefaultDigestSources)) { [void]$workingSources.Add($ds) }
        $txtExclude.Text = Get-DefaultDigestExcludeKeywords
        $dlgStatus.Text = '已恢复国内外权威精选源与默认屏蔽词（点击保存生效）'
        & $drawSources
    }.GetNewClosure())

    $curDay = $script:day; $rootRef = $script:root
    $dialog.FindName('CopyPromptBtn').Add_Click({
        try {
            $promptText = Get-ExternalDigestPrompt (Join-Path $rootRef '每日日报') $txtFocus.Text
            [Windows.Clipboard]::SetText($promptText)
            $dlgStatus.Text = '✓ 已复制 AI 日报提示词（已自动填入本机日报输出路径）'
        } catch {
            $dlgStatus.Text = '复制失败：' + $_.Exception.Message
        }
    }.GetNewClosure())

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
        $cfgRef.schemaVersion = 3
        $cfgRef.enabled = [bool]$chkEnabled.IsChecked
        $cfgRef.autoFetchDaily = [bool]$chkAuto.IsChecked
        $cfgRef.forceChinese = [bool]$chkForceZh.IsChecked
        $cfgRef.maxItems = [int]$cmbMax.SelectedItem
        $cfgRef.apiBaseUrl = $txtBase.Text.Trim()
        $cfgRef.apiModel = $txtModel.Text.Trim()
        $cfgRef.apiKey = $pwdKey.Password.Trim()
        $cfgRef.keywords = $txtKeywords.Text.Trim()
        $cfgRef.excludeKeywords = $txtExclude.Text.Trim()
        $cfgRef.focusTopic = $txtFocus.Text.Trim()
        $cfgRef.sources = @($workingSources | Where-Object { $_.url })
        Save-PlannerSettings
        Apply-DigestTabVisibility
        Draw-DailyDigest $curDay
        $dialog.Close()
    }.GetNewClosure())
    $dialog.ShowDialog() | Out-Null
}
