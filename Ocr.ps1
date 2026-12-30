# Offline schedule OCR and review dialog for Tomorrow Note.
# Uses the Windows.Media.Ocr language model installed on the computer.

Add-Type -AssemblyName System.Runtime.WindowsRuntime

function U([int[]]$codes) { return -join ($codes | ForEach-Object { [char]$_ }) }

$script:ocrText = @{
    title = U 0x4ECE,0x56FE,0x7247,0x52A0,0x5165,0x8BA1,0x5212
    subtitle = U 0x8BF7,0x786E,0x8BA4,0x8BC6,0x522B,0x7ED3,0x679C,0xFF0C,0x4FDD,0x5B58,0x524D,0x53EF,0x4EE5,0x4FEE,0x6539
    source = U 0x56FE,0x7247,0x6765,0x6E90
    item = U 0x4E8B,0x9879
    start = U 0x5F00,0x59CB
    end = U 0x622A,0x6B62
    priority = U 0x91CD,0x8981
    add = U 0x52A0,0x5165
    remove = U 0x79FB,0x9664
    cancel = U 0x53D6,0x6D88
    confirm = U 0x786E,0x8BA4,0x52A0,0x5165
    selected = U 0x5DF2,0x9009,0x62E9
    high = U 0x9AD8
    normal = U 0x666E,0x901A
    low = U 0x4F4E
    clipboard = U 0x526A,0x8D34,0x677F,0x622A,0x56FE
    recognizing = U 0x6B63,0x5728,0x8BC6,0x522B,0x56FE,0x7247,0x2026
    noClipboard = U 0x526A,0x8D34,0x677F,0x4E2D,0x6CA1,0x6709,0x56FE,0x7247,0xFF0C,0x8BF7,0x5148,0x4F7F,0x7528,0x622A,0x56FE,0x5DE5,0x5177,0x590D,0x5236,0x56FE,0x7247,0x3002
    noResult = U 0x6CA1,0x6709,0x8BC6,0x522B,0x5230,0x53EF,0x52A0,0x5165,0x7684,0x65E5,0x7A0B,0x3002,0x5EFA,0x8BAE,0x4F7F,0x7528,0x6E05,0x6670,0x7684,0x65E5,0x7A0B,0x622A,0x56FE,0x3002
    noModel = U 0x7535,0x8111,0x6CA1,0x6709,0x53EF,0x7528,0x7684,0x672C,0x5730,0x4E2D,0x6587,0x20,0x4F,0x43,0x52,0x20,0x7EC4,0x4EF6,0xFF0C,0x8BF7,0x5728,0x57,0x69,0x6E,0x64,0x6F,0x77,0x73,0x20,0x8BBE,0x7F6E,0x4E2D,0x5B89,0x88C5,0x4E2D,0x6587,0x8BED,0x8A00,0x5305,0x540E,0x91CD,0x8BD5,0x3002
    added = U 0x5DF2,0x4ECE,0x56FE,0x7247,0x52A0,0x5165,0x8BA1,0x5212
    duplicate = U 0x5DF2,0x8DF3,0x8FC7,0x91CD,0x590D,0x8BA1,0x5212
    selectImage = U 0x9009,0x62E9,0x65E5,0x7A0B,0x56FE,0x7247
    imageFilter = U 0x65E5,0x7A0B,0x56FE,0x7247
}

$script:ocrAsTaskMethod = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.IsGenericMethodDefinition -and $_.GetGenericArguments().Count -eq 1 -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
} | Select-Object -First 1

function Wait-WinRtOperation([object]$operation, [Type]$resultType) {
    if ($null -eq $operation) { throw 'The Windows OCR operation returned no result.' }
    $method = $script:ocrAsTaskMethod.MakeGenericMethod($resultType)
    $task = $method.Invoke($null, @($operation))
    $task.Wait()
    return $task.Result
}

function Get-WinRtType([string]$name) {
    $type = [Type]::GetType($name)
    if ($null -eq $type) { throw ('Windows component unavailable: ' + $name) }
    return $type
}

function Invoke-WinRtStaticAsync([Type]$type, [string]$name, [object[]]$arguments) {
    $method = @($type.GetMethods() | Where-Object { $_.Name -eq $name -and $_.GetParameters().Count -eq @($arguments).Count }) | Select-Object -First 1
    if ($null -eq $method) { throw ('Windows method unavailable: ' + $name) }
    $operation = $method.Invoke($null, $arguments)
    return Wait-WinRtOperation $operation $method.ReturnType.GetGenericArguments()[0]
}

function Invoke-WinRtInstanceAsync([Type]$type, [object]$instance, [string]$name, [object[]]$arguments) {
    $method = @($type.GetMethods() | Where-Object { $_.Name -eq $name -and $_.GetParameters().Count -eq @($arguments).Count }) | Select-Object -First 1
    if ($null -eq $method) { throw ('Windows method unavailable: ' + $name) }
    $operation = $method.Invoke($instance, $arguments)
    return Wait-WinRtOperation $operation $method.ReturnType.GetGenericArguments()[0]
}

function Dispose-WinRt([object]$value) {
    if ($null -eq $value) { return }
    try { $value.Dispose() } catch { }
}

function Get-OcrEngine {
    $type = Get-WinRtType 'Windows.Media.Ocr.OcrEngine, Windows, ContentType=WindowsRuntime'
    $method = @($type.GetMethods() | Where-Object { $_.Name -eq 'TryCreateFromUserProfileLanguages' -and $_.GetParameters().Count -eq 0 }) | Select-Object -First 1
    $engine = $method.Invoke($null, @())
    if ($null -eq $engine) { throw $script:ocrText.noModel }
    return @{ Type = $type; Engine = $engine }
}

function Get-OcrTextFromImage([string]$path) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw 'Image file not found.' }
    $storageType = Get-WinRtType 'Windows.Storage.StorageFile, Windows, ContentType=WindowsRuntime'
    $file = Invoke-WinRtStaticAsync $storageType 'GetFileFromPathAsync' @($path)
    $accessType = Get-WinRtType 'Windows.Storage.FileAccessMode, Windows, ContentType=WindowsRuntime'
    $readMode = [Enum]::Parse($accessType, 'Read')
    $stream = $null; $decoder = $null; $bitmap = $null
    try {
        $stream = Invoke-WinRtInstanceAsync $storageType $file 'OpenAsync' @($readMode)
        $decoderType = Get-WinRtType 'Windows.Graphics.Imaging.BitmapDecoder, Windows, ContentType=WindowsRuntime'
        $decoder = Invoke-WinRtStaticAsync $decoderType 'CreateAsync' @($stream)
        $bitmap = Invoke-WinRtInstanceAsync $decoderType $decoder 'GetSoftwareBitmapAsync' @()
        $ocr = Get-OcrEngine
        $softwareType = Get-WinRtType 'Windows.Graphics.Imaging.SoftwareBitmap, Windows, ContentType=WindowsRuntime'
        $recognize = @($ocr.Type.GetMethods() | Where-Object { $_.Name -eq 'RecognizeAsync' -and $_.GetParameters().Count -eq 1 }) | Select-Object -First 1
        $result = Wait-WinRtOperation ($recognize.Invoke($ocr.Engine, @($bitmap))) $recognize.ReturnType.GetGenericArguments()[0]
        $layoutWords = New-Object Collections.ArrayList
        $layoutLines = New-Object Collections.ArrayList
        foreach ($ocrLine in @($result.Lines)) {
            $words = @($ocrLine.Words)
            if (-not $words.Count) { continue }
            $left = ($words | ForEach-Object { [double]$_.BoundingRect.X } | Measure-Object -Minimum).Minimum
            $top = ($words | ForEach-Object { [double]$_.BoundingRect.Y } | Measure-Object -Minimum).Minimum
            $right = ($words | ForEach-Object { [double]$_.BoundingRect.X + [double]$_.BoundingRect.Width } | Measure-Object -Maximum).Maximum
            $bottom = ($words | ForEach-Object { [double]$_.BoundingRect.Y + [double]$_.BoundingRect.Height } | Measure-Object -Maximum).Maximum
            $lineText = Normalize-ScheduleLine ([string]$ocrLine.Text)
            [void]$layoutLines.Add([pscustomobject]@{ Text = $lineText; X = $left; Y = $top; Width = $right - $left; Height = $bottom - $top })
            foreach ($word in $words) {
                $rect = $word.BoundingRect
                [void]$layoutWords.Add([pscustomobject]@{ Text = Normalize-ScheduleLine ([string]$word.Text); X = [double]$rect.X; Y = [double]$rect.Y; Width = [double]$rect.Width; Height = [double]$rect.Height })
            }
        }
        $script:lastOcrLayout = [pscustomobject]@{ Width = [double]$bitmap.PixelWidth; Height = [double]$bitmap.PixelHeight; Words = @($layoutWords); Lines = @($layoutLines) }
        $lines = @($result.Lines | ForEach-Object {
            $line = [string]$_.Text
            $line = $line -replace '\s*([:\uFF1A,\uFF0C.\u3002;\uFF1B\u3001])\s*', '$1'
            $line = $line -replace '\uFF1A', ':'
            $line = $line -replace '(?<=\d)\s+(?=\d)', ''
            $line = $line -replace '(?<=[\u4E00-\u9FFF])\s+(?=[\u4E00-\u9FFF])', ''
            $line.Trim()
        } | Where-Object { $_ -and $_.Trim() })
        if (-not $lines.Count -and $result.Text) { $lines = @([string]$result.Text) }
        return ($lines -join "`r`n")
    } finally {
        Dispose-WinRt $bitmap
        Dispose-WinRt $decoder
        Dispose-WinRt $stream
    }
}

function Save-ClipboardImageToTemp {
    if (-not [Windows.Clipboard]::ContainsImage()) { throw $script:ocrText.noClipboard }
    $bitmap = [Windows.Clipboard]::GetImage()
    if ($null -eq $bitmap) { throw $script:ocrText.noClipboard }
    $path = Join-Path ([IO.Path]::GetTempPath()) ('TomorrowNote-Ocr-' + [guid]::NewGuid().ToString('N') + '.png')
    $encoder = New-Object Windows.Media.Imaging.PngBitmapEncoder
    $encoder.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bitmap))
    $stream = [IO.File]::Create($path)
    try { $encoder.Save($stream) } finally { $stream.Dispose() }
    return $path
}

function Convert-ScheduleDateToken([string]$token, [datetime]$base, [int]$yearHint = 0) {
    $value = $token.Trim()
    if ($value -match '\u4ECA\u5929') { return $base.Date }
    if ($value -match '\u660E\u5929') { return $base.Date.AddDays(1) }
    if ($value -match '\u540E\u5929') { return $base.Date.AddDays(2) }
    if ($value -match '(?:\u5468|\u661F\u671F)\s*(?<w>[1-7]|\u4E00|\u4E8C|\u4E09|\u56DB|\u4E94|\u516D|\u65E5|\u5929)') {
        $w = $matches.w
        $map = @{'1'=1; '2'=2; '3'=3; '4'=4; '5'=5; '6'=6; '7'=7; (U 0x4E00)=1; (U 0x4E8C)=2; (U 0x4E09)=3; (U 0x56DB)=4; (U 0x4E94)=5; (U 0x516D)=6; (U 0x65E5)=7; (U 0x5929)=7}
        $target = [int]$map[$w]
        $current = [int]$base.DayOfWeek; if ($current -eq 0) { $current = 7 }
        $delta = ($target - $current + 7) % 7
        return $base.Date.AddDays($delta)
    }
    if ($value -match '(?<y>20\d{2})\s*(?:[-/.,\uFF0C\uFF0E\u00B7]|\u5E74)\s*(?<m>\d{1,2})\s*(?:[-/.,\uFF0C\uFF0E\u00B7]|\u6708)\s*(?<d>\d{1,2})\s*(?:\u65E5|\u53F7)?') {
        try { return [datetime]::new([int]$matches.y, [int]$matches.m, [int]$matches.d) } catch { return $null }
    }
    if ($value -match '(?<m>\d{1,2})\s*(?:\u6708|[/.,\uFF0C\uFF0E\u00B7])\s*(?<d>\d{1,2})\s*(?:\u65E5|\u53F7)?') {
        try { $date = [datetime]::new($(if ($yearHint -gt 0) { $yearHint } else { $base.Year }), [int]$matches.m, [int]$matches.d) } catch { return $null }
        if ($yearHint -le 0 -and $date.Date -lt $base.Date) { $date = $date.AddYears(1) }
        return $date
    }
    return $null
}

function Normalize-ScheduleLine([string]$line) {
    $value = ($line -replace '\s+', ' ').Trim()
    $value = $value -replace '\s*([:\uFF1A,\uFF0C.\u3002;\uFF1B\u3001])\s*', '$1'
    $value = $value -replace '\uFF1A', ':'
    $colon = $value.IndexOf(':')
    if ($colon -ge 0) {
        $value = $value.Substring(0, $colon + 1) + ($value.Substring($colon + 1) -replace '[,\uFF0C](?=\d{2})', ':')
    }
    $value = $value -replace '(?<=\d)\s+(?=\d)', ''
    $value = $value -replace '(?<=[\u4E00-\u9FFF])\s+(?=[\u4E00-\u9FFF])', ''
    return $value.Trim()
}

function Test-ScheduleActivityLine([string]$line) {
    if (-not $line -or $line.Length -lt 2) { return $false }
    if ($line -match '^[\s\d]+$') { return $false }
    if ($line -match '^[\s\u3001,\uFF0C]') { return $false }
    if ($line -match '[\u3010\u3011\u3014\u3015\u3016\u3017\u3008\u3009]') { return $false }
    if ($line -match '^\s*(?:\u5E8F\u53F7|\u6D3B\u52A8\u540D\u79F0|\u65F6\u95F4|\u4E3B\u8BB2\u4EBA|\u53C2\u4E0E\u5BF9\u8C61|\u4E3B\u8981\u5185\u5BB9)\s*$') { return $false }
    if ($line -match '^\s*\u7B2C\s*\d+\s*\u5468\s*$' -or $line -match '\u6B63\u5F0F\u4E0A\u8BFE') { return $false }
    if ($line -match '^\s*20\d{2}\s*[-/.,\uFF0C\uFF0E\u00B7]\s*\d{1,2}\s*[-/.,\uFF0C\uFF0E\u00B7]\s*\d{1,2}\s*$') { return $false }
    if ($line -match '^\s*20\d{2}.*20\d{2}') { return $false }
    if ($line -match '^\s*\d{1,2}\s*[-/.\uFF0E\u00B7]\s*\d{1,2}\s*(?:\u5468|\u661F\u671F).*$' -and $line -notmatch '\uFF1A|:') { return $false }
    if ($line -match '\u4E00\u89C8\u8868') { return $false }
    return $true
}

function Get-ScheduleYearHint([string]$text) {
    $match = [regex]::Match($text, '20(?<y>\d{2})\s*(?:[-/.,\uFF0C\uFF0E\u00B7]|\u5E74)\s*\d{1,2}')
    if ($match.Success) { return [int]('20' + $match.Groups['y'].Value) }
    return 0
}

function Normalize-ScheduleTimeToken([string]$value) {
    $value = $value -replace '\s+', ''
    if ($value -match '^(\d{1,2})[\u00B7\uFF0E](\d{2})[-\u2014\u00B7\uFF0E](\d{1,2}):(\d{2})$') {
        return ($matches[1] + ':' + $matches[2] + '-' + $matches[3] + ':' + $matches[4])
    }
    if ($value -match '^(\d{1,2}):(\d{2})[-\u2014\u00B7\uFF0E](\d{1,2})[\u00B7\uFF0E](\d{2})$') {
        return ($matches[1] + ':' + $matches[2] + '-' + $matches[3] + ':' + $matches[4])
    }
    if ($value -match '^(\d{1,2})[\u00B7\uFF0E](\d{2})$') {
        return ($matches[1] + ':' + $matches[2])
    }
    return ($value -replace '[\u2014\u00B7.\uFF0E]', '-')
}

function Get-NextWeekdayDate([datetime]$baseDate, [int]$weekday) {
    $current = [int]$baseDate.DayOfWeek; if ($current -eq 0) { $current = 7 }
    return $baseDate.Date.AddDays(($weekday - $current + 7) % 7)
}

function Get-TimetableScheduleItems($layout, [datetime]$baseDate) {
    if ($null -eq $layout -or -not @($layout.Words).Count) { return @() }
    $weekdayMap = @{'一'=1;'二'=2;'三'=3;'四'=4;'五'=5;'六'=6;'日'=7;'天'=7;'1'=1;'2'=2;'3'=3;'4'=4;'5'=5;'6'=6;'7'=7}
    $headers = New-Object Collections.ArrayList
    foreach ($word in @($layout.Words)) {
        $value = ([string]$word.Text) -replace '\s+', ''
        if ($value -match '^(?:星期|周)(?<day>[一二三四五六日天1-7])$') {
            [void]$headers.Add([pscustomobject]@{ Day = [int]$weekdayMap[$matches.day]; X = [double]$word.X + ([double]$word.Width / 2) })
        }
    }
    $headers = @($headers | Sort-Object X -Unique)
    if ($headers.Count -lt 2) {
        $headers = @()
        $courseLeft = [double]$layout.Width * 0.16
        $columnWidth = ([double]$layout.Width - $courseLeft) / 5
        for ($day = 1; $day -le 5; $day++) { $headers += [pscustomobject]@{ Day = $day; X = $courseLeft + (($day - 0.5) * $columnWidth) } }
    }

    $slots = New-Object Collections.ArrayList
    foreach ($line in @($layout.Lines)) {
        $timeLine = ([string]$line.Text) -replace '\s+', ''
        $timeLine = $timeLine -replace '[\u4E00\u2014~\u81F3]', '-'
        $timeLine = $timeLine -replace '(?<=\d)[\u4F4F\u4F4D](?=\d)', ':'
        $match = [regex]::Match($timeLine, '(?<start>\d{1,2}[:\uFF1A]\d{2})-(?<end>\d{1,2}[:\uFF1A]\d{2})')
        if (-not $match.Success) { continue }
        $start = Normalize-ScheduleTimeToken $match.Groups['start'].Value
        $end = Normalize-ScheduleTimeToken $match.Groups['end'].Value
        if ($start -notmatch '^\d{1,2}:\d{2}$' -or $end -notmatch '^\d{1,2}:\d{2}$') { continue }
        $startValue = Normalize-TimeText $start; $endValue = Normalize-TimeText $end
        if ($startValue -and $endValue -and [TimeSpan]::Parse($endValue) -le [TimeSpan]::Parse($startValue)) { $endValue = ([datetime]::Today.Add([TimeSpan]::Parse($startValue)).AddMinutes(45)).ToString('HH:mm') }
        [void]$slots.Add([pscustomobject]@{ Y = [double]$line.Y + ([double]$line.Height / 2); Start = $startValue; End = $endValue })
    }
    $slots = @($slots | Sort-Object Y)
    if ($slots.Count -lt 2) { return @() }

    $records = New-Object Collections.ArrayList
    $verticalWindow = [Math]::Max(45, [double]$layout.Height * 0.055)
    foreach ($anchor in @($layout.Lines | Where-Object { ([string]$_.Text) -match '\u6BCF\s*\u5468' })) {
        $anchorX = [double]$anchor.X + ([double]$anchor.Width / 2)
        $anchorY = [double]$anchor.Y + ([double]$anchor.Height / 2)
        $header = $headers | Sort-Object { [Math]::Abs([double]$_.X - $anchorX) } | Select-Object -First 1
        if ($null -eq $header) { continue }
        $slotIndex = 0; $slotDistance = [double]::MaxValue
        for ($i = 0; $i -lt $slots.Count; $i++) {
            $distance = [Math]::Abs([double]$slots[$i].Y - $anchorY)
            if ($distance -lt $slotDistance) { $slotDistance = $distance; $slotIndex = $i }
        }
        $titleCandidates = @($layout.Words | Where-Object {
            $wordX = [double]$_.X + ([double]$_.Width / 2)
            $nearest = $headers | Sort-Object { [Math]::Abs([double]$_.X - $wordX) } | Select-Object -First 1
            $deltaY = [double]$anchor.Y - ([double]$_.Y + [double]$_.Height)
            $nearest.Day -eq $header.Day -and $deltaY -ge -2 -and $deltaY -le $verticalWindow -and ([string]$_.Text) -notmatch '\u6BCF\s*\u5468'
        })
        if (-not $titleCandidates.Count) { continue }
        $titleY = ($titleCandidates | Sort-Object Y -Descending | Select-Object -First 1).Y
        $lineTolerance = [Math]::Max(7, [double]$layout.Height * 0.007)
        $rawTitle = (($titleCandidates | Where-Object { [Math]::Abs([double]$_.Y - [double]$titleY) -le $lineTolerance } | Sort-Object X | ForEach-Object { [string]$_.Text }) -join ' ').Trim()
        $rawTitle = ($rawTitle -replace '\s+\d\s*$', '').Trim()
        $title = Normalize-ScheduleLine $rawTitle
        if (-not $title -or $title -match '^(?:秋|春|星期|周)') { continue }
        $normalizedTitle = ($title -replace '\s+', '').ToLowerInvariant()
        [void]$records.Add([pscustomobject]@{ Day = [int]$header.Day; Title = $title; Key = ([int]$header.Day).ToString() + '|' + $normalizedTitle; Slot = $slotIndex })
    }
    if (-not $records.Count) { return @() }

    $items = New-Object Collections.ArrayList
    foreach ($group in @($records | Group-Object Key)) {
        $sample = $group.Group[0]
        $indices = @($group.Group | ForEach-Object { [int]$_.Slot } | Sort-Object -Unique)
        if (-not $indices.Count) { continue }
        $runs = New-Object Collections.ArrayList; $runStart = $indices[0]; $runEnd = $indices[0]
        for ($i = 1; $i -lt $indices.Count; $i++) {
            if ($indices[$i] -eq $runEnd + 1) { $runEnd = $indices[$i] }
            else { [void]$runs.Add(@($runStart,$runEnd)); $runStart = $indices[$i]; $runEnd = $indices[$i] }
        }
        [void]$runs.Add(@($runStart,$runEnd))
        foreach ($run in $runs) {
            $firstDate = Get-NextWeekdayDate $baseDate ([int]$sample.Day)
            $lastDate = $baseDate.Date.AddDays(126)
            if ($lastDate -lt $firstDate) { $lastDate = $firstDate }
            [void]$items.Add([pscustomobject]@{ Include = $true; Text = [string]$sample.Title; StartDate = $firstDate.ToString('yyyy-MM-dd'); EndDate = $lastDate.ToString('yyyy-MM-dd'); StartTime = [string]$slots[[int]$run[0]].Start; EndTime = [string]$slots[[int]$run[1]].End; Priority = $script:ocrText.normal; RepeatWeekly = $true; RepeatDays = @([int]$sample.Day); SourceLine = 'timetable' })
        }
    }
    return @($items)
}

function Get-TableScheduleItems([string]$text, [datetime]$baseDate) {
    $dateToken = '(?<![\d:])(?:20\d{2}\s*(?:[-/.,\uFF0C\uFF0E\u00B7]|\u5E74)\s*\d{1,2}\s*(?:[-/.,\uFF0C\uFF0E\u00B7]|\u6708)\s*\d{1,2}\s*(?:\u65E5|\u53F7)?|\d{1,2}\s*(?:\u6708|[/.,\uFF0C\uFF0E\u00B7])\s*\d{1,2}\s*(?:\u65E5|\u53F7)?|\u4ECA\u5929|\u660E\u5929|\u540E\u5929|(?:\u5468|\u661F\u671F)\s*(?:[1-7]|\u4E00|\u4E8C|\u4E09|\u56DB|\u4E94|\u516D|\u65E5|\u5929))'
    $timePattern = '\d{1,2}\s*[:\uFF1A]\s*\d{2}'
    $yearHint = Get-ScheduleYearHint $text
    $lines = @($text -split "`r?`n" | ForEach-Object { Normalize-ScheduleLine $_ } | Where-Object { $_ })
    $firstSlot = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match $timePattern -or ($lines[$i] -match $dateToken -and $lines[$i] -match '\u53E6\u884C\u901A\u77E5')) { $firstSlot = $i; break }
    }
    if ($firstSlot -lt 2) { return @() }
    $activities = @($lines[0..($firstSlot - 1)] | Where-Object { Test-ScheduleActivityLine $_ })
    if ($activities.Count -lt 2) { return @() }
    $slots = New-Object Collections.ArrayList
    for ($i = $firstSlot; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        $hasTime = $line -match $timePattern
        $hasDate = $line -match $dateToken
        $isNotice = $line -match '\u53E6\u884C\u901A\u77E5'
        $hasDate = $false
        foreach ($candidate in [regex]::Matches($line, $dateToken)) {
            if (Convert-ScheduleDateToken $candidate.Value $baseDate $yearHint) { $hasDate = $true; break }
        }
        if ($hasTime -or ($hasDate -and $isNotice) -or $isNotice) {
            if ($hasTime -and -not $hasDate -and $slots.Count) {
                $slots[$slots.Count - 1] = ([string]$slots[$slots.Count - 1] + ' ' + $line)
            } else { [void]$slots.Add($line) }
        }
    }
    if ($slots.Count -lt 2 -or $activities.Count -lt $slots.Count) { return @() }
    $items = New-Object Collections.ArrayList
    $currentDate = $baseDate.Date
    for ($i = 0; $i -lt $slots.Count; $i++) {
        $slot = [string]$slots[$i]
        $match = [regex]::Match($slot, $dateToken)
        if ($match.Success) {
            $parsed = Convert-ScheduleDateToken $match.Value $baseDate $yearHint
            if ($parsed) { $currentDate = $parsed.Date }
        }
        # Only remove the leading calendar date. A later "14·40" is a clock time,
        # not another date, even though both use a middle dot in OCR output.
        $timeSource = [regex]::Replace($slot, '^\s*' + $dateToken + '\s*', '')
        $timeSource = $timeSource -replace '(?:\u5468|\u661F\u671F)\s*(?:[1-7]|\u4E00|\u4E8C|\u4E09|\u56DB|\u4E94|\u516D|\u65E5|\u5929)', ''
        $times = @([regex]::Matches($timeSource, '\d{1,2}\s*[:\uFF1A\u00B7\uFF0E]\s*\d{2}(?:\s*[-\u2014\u00B7\uFF0E.]\s*\d{1,2}\s*[:\uFF1A\u00B7\uFF0E]\s*\d{2})?') | ForEach-Object { Normalize-ScheduleTimeToken $_.Value })
        $slotLabel = if ($times.Count) { $times -join ' / ' } elseif ($slot -match '\u53E6\u884C\u901A\u77E5') { U 0x53E6,0x884C,0x901A,0x77E5 } else { '' }
        $activity = ([string]$activities[$i]).Trim()
        if ($slotLabel) { $activity += ' - ' + $slotLabel }
        [void]$items.Add([pscustomobject]@{ Include = $true; Text = $activity; StartDate = $currentDate.ToString('yyyy-MM-dd'); EndDate = $currentDate.ToString('yyyy-MM-dd'); StartTime = ''; EndTime = ''; Priority = $script:ocrText.normal; SourceLine = $slot })
    }
    return $items
}

function Get-ScheduleItemsFromText([string]$text, [datetime]$baseDate) {
    $tableItems = @(Get-TableScheduleItems $text $baseDate)
    if ($tableItems.Count -ge 2) { return $tableItems }
    $dateToken = '(?<![\d:])(?:20\d{2}\s*(?:[-/.,\uFF0C\uFF0E\u00B7]|\u5E74)\s*\d{1,2}\s*(?:[-/.,\uFF0C\uFF0E\u00B7]|\u6708)\s*\d{1,2}\s*(?:\u65E5|\u53F7)?|\d{1,2}\s*(?:\u6708|[/.,\uFF0C\uFF0E\u00B7])\s*\d{1,2}\s*(?:\u65E5|\u53F7)?|\u4ECA\u5929|\u660E\u5929|\u540E\u5929|(?:\u5468|\u661F\u671F)\s*(?:[1-7]|\u4E00|\u4E8C|\u4E09|\u56DB|\u4E94|\u516D|\u65E5|\u5929))'
    $rangePattern = '(?<left>' + $dateToken + ')\s*(?:\u5230|\u81F3|[-\u2014])\s*(?<right>' + $dateToken + ')'
    $singlePattern = $dateToken
    $yearHint = Get-ScheduleYearHint $text
    $currentDate = $baseDate.Date
    $items = New-Object Collections.ArrayList
    foreach ($raw in ($text -split "`r?`n")) {
        $line = Normalize-ScheduleLine $raw
        if (-not $line) { continue }
        $startDate = $currentDate; $endDate = $currentDate; $dateMatch = $null
        $range = [regex]::Match($line, $rangePattern)
        if ($range.Success) {
            $a = Convert-ScheduleDateToken $range.Groups['left'].Value $baseDate $yearHint
            $b = Convert-ScheduleDateToken $range.Groups['right'].Value $baseDate $yearHint
            if ($a -and $b) { $startDate = $a.Date; $endDate = $b.Date; if ($endDate -lt $startDate) { $endDate = $endDate.AddYears(1) }; $dateMatch = $range }
        } else {
            $match = [regex]::Match($line, $singlePattern)
            if ($match.Success) {
                $date = Convert-ScheduleDateToken $match.Value $baseDate $yearHint
                if ($date) { $startDate = $date.Date; $endDate = $date.Date; $dateMatch = $match }
            }
        }
        $taskText = $line
        if ($dateMatch) {
            $taskText = $taskText.Remove($dateMatch.Index, $dateMatch.Length).Trim()
            $currentDate = $startDate
        }
        $taskText = $taskText -replace '^[\s\u2022\u00B7\-*]+', ''
        $taskText = $taskText -replace '^\d+[.)\u3001]\s*', ''
        $taskText = $taskText.Trim([char]32, [char]58, [char]0xFF1A, [char]124)
        if (-not $taskText) { continue }
        if ($taskText -match '^(?:\d{1,2}\s*(?:[:\uFF1A]\s*\d{2}|\u70B9(?:\d{1,2}\u5206)?)\s*(?:[-\u2014]\s*\d{1,2}\s*(?:[:\uFF1A]\s*\d{2}|\u70B9(?:\d{1,2}\u5206)?))?)$') { continue }
        if ($taskText -match '^(?:\u65E5\u7A0B|\u65E5\u5386|\u5B89\u6392|\u8BA1\u5212|\u4ECA\u5929(?:\u8BA1\u5212)?|\u660E\u5929(?:\u8BA1\u5212)?)(?:\s*[:\uFF1A])?$') { continue }
        $priority = $script:ocrText.normal
        if ($taskText -match '\u91CD\u8981|\u7D27\u6025|\u9AD8\u4F18\u5148') { $priority = $script:ocrText.high }
        elseif ($taskText -match '\u53EF\u9009|\u4E0D\u91CD\u8981|\u4F4E\u4F18\u5148') { $priority = $script:ocrText.low }
        [void]$items.Add([pscustomobject]@{ Include = $true; Text = $taskText; StartDate = $startDate.ToString('yyyy-MM-dd'); EndDate = $endDate.ToString('yyyy-MM-dd'); StartTime = ''; EndTime = ''; Priority = $priority; SourceLine = $line })
    }
    if ($items.Count -eq 0) { throw $script:ocrText.noResult }
    return $items
}

function New-GridColumn([Windows.Controls.Grid]$grid, [double]$width, [bool]$star) {
    $column = New-Object Windows.Controls.ColumnDefinition
    $column.Width = if ($star) { New-Object Windows.GridLength($width, [Windows.GridUnitType]::Star) } else { New-Object Windows.GridLength($width) }
    $grid.ColumnDefinitions.Add($column)
}

function Set-GridColumn([Windows.UIElement]$element, [int]$column) { [Windows.Controls.Grid]::SetColumn($element, $column) }

function Show-SchedulePreview($items, [string]$sourceName) {
    [xml]$markup = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Title="$($script:ocrText.title)" Width="780" Height="570" MinWidth="650" MinHeight="450" WindowStartupLocation="CenterOwner" Background="#F5F5F7" Foreground="#303C36" FontFamily="Segoe UI, Microsoft YaHei UI" ResizeMode="CanResize">
 <Window.Resources>
  <Style TargetType="Button"><Setter Property="Background" Value="#E1EFE7"/><Setter Property="Foreground" Value="#365D4C"/><Setter Property="Padding" Value="13,8"/><Setter Property="BorderThickness" Value="0"/><Setter Property="Cursor" Value="Hand"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button"><Border x:Name="B" Background="{TemplateBinding Background}" CornerRadius="10" Padding="{TemplateBinding Padding}"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border><ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Opacity" Value="0.78"/></Trigger><Trigger Property="IsPressed" Value="True"><Setter TargetName="B" Property="Opacity" Value="0.55"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
  <Style TargetType="TextBox"><Setter Property="BorderBrush" Value="#DDE6DC"/><Setter Property="BorderThickness" Value="1"/><Setter Property="Background" Value="#FFFFFF"/><Setter Property="Padding" Value="8,6"/></Style>
 </Window.Resources>
 <Border Margin="8" CornerRadius="22" Background="#F5F5F7" BorderBrush="#E2E3E7" BorderThickness="1"><Grid Margin="22">
  <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
  <StackPanel><TextBlock Text="$($script:ocrText.title)" FontSize="23" FontWeight="SemiBold"/><TextBlock Text="$($script:ocrText.subtitle)" FontSize="12" Foreground="#839286" Margin="0,7,0,0"/><Border Background="#E9EFE7" CornerRadius="9" Padding="10,7" Margin="0,13,0,0"><TextBlock x:Name="SourceInfo" FontSize="11" Foreground="#52705D" TextTrimming="CharacterEllipsis"/></Border></StackPanel>
  <Grid Grid.Row="1" Margin="4,18,4,8"><Grid.ColumnDefinitions><ColumnDefinition Width="28"/><ColumnDefinition Width="*"/><ColumnDefinition Width="118"/><ColumnDefinition Width="22"/><ColumnDefinition Width="118"/><ColumnDefinition Width="70"/><ColumnDefinition Width="38"/></Grid.ColumnDefinitions><TextBlock Grid.Column="0"/><TextBlock Grid.Column="1" Text="$($script:ocrText.item)" Foreground="#8B998D" FontSize="11"/><TextBlock Grid.Column="2" Text="$($script:ocrText.start) / 重复" Foreground="#8B998D" FontSize="11"/><TextBlock Grid.Column="4" Text="$($script:ocrText.end)" Foreground="#8B998D" FontSize="11"/><TextBlock Grid.Column="5" Text="$($script:ocrText.priority)" Foreground="#8B998D" FontSize="11"/></Grid>
  <Border Grid.Row="2" Background="#F0F1F3" CornerRadius="13" Padding="5"><ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel x:Name="Rows"/></ScrollViewer></Border>
  <Border Grid.Row="3" Background="#EAF0E8" CornerRadius="12" Padding="12,10" Margin="0,14,0,0"><DockPanel><TextBlock x:Name="Count" Foreground="#6F8273" VerticalAlignment="Center"/><StackPanel Orientation="Horizontal" DockPanel.Dock="Right"><Button x:Name="Cancel" Content="$($script:ocrText.cancel)" Background="Transparent" Margin="0,0,6,0"/><Button x:Name="Confirm" Content="$($script:ocrText.confirm)" Background="#4E8B6C" Foreground="White"/></StackPanel></DockPanel></Border>
 </Grid></Border>
</Window>
"@
    $dialog = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $markup)); $dialog.Owner = $script:window
    $dialog.Resources.MergedDictionaries.Add($script:window.Resources)
    if (Get-Command Fit-DialogToWorkArea -ErrorAction SilentlyContinue) { Fit-DialogToWorkArea $dialog }
    $rows = $dialog.FindName('Rows'); $countLabel = $dialog.FindName('Count'); $dialog.FindName('SourceInfo').Text = ($script:ocrText.source + ': ' + $sourceName)
    $working = New-Object Collections.ArrayList
    foreach ($item in $items) { [void]$working.Add($item) }
    $refreshCount = { $valid = @($working | Where-Object { $_.Include -and $_.Text.Trim() }); $countLabel.Text = ($script:ocrText.selected + ' ' + $valid.Count + ' / ' + $working.Count) }.GetNewClosure()
    foreach ($item in @($working)) {
        $card = New-Object Windows.Controls.Border; $card.Background = [Windows.Media.Brushes]::White; $card.CornerRadius = '10'; $card.Margin = '0,0,0,6'; $card.BorderBrush = [Windows.Media.BrushConverter]::new().ConvertFromString('#E0E8DF'); $card.BorderThickness = '1'
        $grid = New-Object Windows.Controls.Grid; $grid.Margin = '3,2,3,2'
        New-GridColumn $grid 28 $false; New-GridColumn $grid 1 $true; New-GridColumn $grid 118 $false; New-GridColumn $grid 22 $false; New-GridColumn $grid 118 $false; New-GridColumn $grid 70 $false; New-GridColumn $grid 38 $false
        $check = New-Object Windows.Controls.CheckBox; $check.IsChecked = $item.Include; $check.HorizontalAlignment = 'Center'; $check.VerticalAlignment = 'Center'; Set-GridColumn $check 0; $grid.Children.Add($check) | Out-Null
        $textBox = New-Object Windows.Controls.TextBox; $textBox.Text = $item.Text; $textBox.Margin = '2,4,8,4'; $textBox.VerticalContentAlignment = 'Center'; Set-GridColumn $textBox 1; $grid.Children.Add($textBox) | Out-Null
        $startHost = New-Object Windows.Controls.StackPanel; $startHost.Margin = '0,3,4,3'; Set-GridColumn $startHost 2; $grid.Children.Add($startHost) | Out-Null
        if ($item.RepeatWeekly) { $repeatLabel = New-Object Windows.Controls.TextBlock; $repeatLabel.Text = '每周' + (Get-RepeatLabel $item.RepeatDays); $repeatLabel.FontSize = 10; $repeatLabel.Foreground = [Windows.Media.BrushConverter]::new().ConvertFromString('#4E8B6C'); $repeatLabel.Margin = '3,0,0,2'; $startHost.Children.Add($repeatLabel) | Out-Null }
        $startPicker = New-Object Windows.Controls.DatePicker; $startPicker.SelectedDate = [datetime]::ParseExact($item.StartDate, 'yyyy-MM-dd', $null); $startPicker.FontSize = 11; $startHost.Children.Add($startPicker) | Out-Null
        $arrow = New-Object Windows.Controls.TextBlock; $arrow.Text = (U 0x2192); $arrow.Foreground = [Windows.Media.Brushes]::Gray; $arrow.HorizontalAlignment = 'Center'; $arrow.VerticalAlignment = 'Center'; Set-GridColumn $arrow 3; $grid.Children.Add($arrow) | Out-Null
        $endPicker = New-Object Windows.Controls.DatePicker; $endPicker.SelectedDate = [datetime]::ParseExact($item.EndDate, 'yyyy-MM-dd', $null); $endPicker.Margin = '0,4,4,4'; $endPicker.FontSize = 11; Set-GridColumn $endPicker 4; $grid.Children.Add($endPicker) | Out-Null
        $priority = New-Object Windows.Controls.ComboBox; $priority.ItemsSource = @($script:ocrText.high, $script:ocrText.normal, $script:ocrText.low); $priority.SelectedItem = $item.Priority; $priority.Margin = '0,4,4,4'; $priority.FontSize = 11; Set-GridColumn $priority 5; $grid.Children.Add($priority) | Out-Null
        $remove = New-Object Windows.Controls.Button; $remove.Content = (U 0x00D7); $remove.Padding = '5,2'; $remove.Background = [Windows.Media.Brushes]::Transparent; $remove.Foreground = [Windows.Media.Brushes]::IndianRed; $remove.ToolTip = $script:ocrText.remove; $remove.VerticalAlignment = 'Center'; Set-GridColumn $remove 6; $grid.Children.Add($remove) | Out-Null
        $card.Child = $grid; $rows.Children.Add($card) | Out-Null
        $check.Add_Click({ $item.Include = [bool]$check.IsChecked; & $refreshCount }.GetNewClosure())
        $textBox.Add_TextChanged({ $item.Text = $textBox.Text; & $refreshCount }.GetNewClosure())
        $startPicker.Add_SelectedDateChanged({ if ($startPicker.SelectedDate) { $item.StartDate = $startPicker.SelectedDate.ToString('yyyy-MM-dd') } }.GetNewClosure())
        $endPicker.Add_SelectedDateChanged({ if ($endPicker.SelectedDate) { $item.EndDate = $endPicker.SelectedDate.ToString('yyyy-MM-dd') } }.GetNewClosure())
        $priority.Add_SelectionChanged({ $item.Priority = [string]$priority.SelectedItem }.GetNewClosure())
        $remove.Add_Click({ [void]$working.Remove($item); [void]$rows.Children.Remove($card); & $refreshCount }.GetNewClosure())
    }
    & $refreshCount
    $dialog.FindName('Cancel').Add_Click({ $dialog.DialogResult = $false })
    $dialog.FindName('Confirm').Add_Click({
        $valid = @($working | Where-Object { $_.Include -and $_.Text.Trim() })
        foreach ($item in $valid) { if ((Parse-IsoDate $item.EndDate) -lt (Parse-IsoDate $item.StartDate)) { $script:status.Text = 'End date cannot be before start date.'; return } }
        $dialog.Tag = $valid; $dialog.DialogResult = $true
    }.GetNewClosure())
    if ($dialog.ShowDialog()) { return @($dialog.Tag) }
    return @()
}

function Add-ImportedScheduleItems($items) {
    $added = 0; $skipped = 0; $seen = New-Object 'Collections.Generic.HashSet[string]'
    foreach ($item in $items) {
        $text = $item.Text.Trim(); if (-not $text) { continue }
        $repeatWeekly = [bool]$item.RepeatWeekly
        $repeatDays = @($item.RepeatDays | ForEach-Object { [int]$_ })
        $repeatKey = if ($repeatWeekly) { 'weekly:' + (($repeatDays | Sort-Object) -join ',') } else { 'once' }
        $key = $text + '|' + $item.StartDate + '|' + $item.EndDate + '|' + $item.StartTime + '|' + $item.EndTime + '|' + $repeatKey
        if (-not $seen.Add($key)) { continue }
        $existing = @(Get-AllTasks | Where-Object { $_.task.text -eq $text -and $_.task.startDate -eq $item.StartDate -and $_.task.endDate -eq $item.EndDate -and $_.task.startTime -eq [string]$item.StartTime -and $_.task.endTime -eq [string]$item.EndTime -and [bool]$_.task.repeatWeekly -eq $repeatWeekly -and ((@($_.task.repeatDays) -join ',') -eq ($repeatDays -join ',')) })
        if ($existing.Count) { $skipped++; continue }
        $day = Get-Day $item.StartDate
        $day.tasks = @($day.tasks) + @{ id = [guid]::NewGuid().ToString(); text = $text; done = $false; startDate = $item.StartDate; endDate = $item.EndDate; startTime = [string]$item.StartTime; endTime = [string]$item.EndTime; priority = [string]$item.Priority; completedAt = ''; repeatWeekly = $repeatWeekly; repeatDays = @($repeatDays); completedDates = @(); notes = ''; subtasks = @() }
        $added++
    }
    if ($added -or $skipped) { Save-Data; Refresh-View }
    return @{ Added = $added; Skipped = $skipped }
}

function Start-ScheduleImport([switch]$FromClipboard) {
    $temp = $null; $imagePath = $null; $sourceName = $null
    try {
        if ($FromClipboard) { $temp = Save-ClipboardImageToTemp; $imagePath = $temp; $sourceName = $script:ocrText.clipboard }
        else {
            $dialog = New-Object Microsoft.Win32.OpenFileDialog
            $dialog.Title = $script:ocrText.selectImage; $dialog.Filter = ($script:ocrText.imageFilter + '|*.png;*.jpg;*.jpeg;*.bmp;*.gif;*.tif;*.tiff'); $dialog.Multiselect = $false
            if (-not $dialog.ShowDialog($script:window)) { return }
            $imagePath = $dialog.FileName; $sourceName = [IO.Path]::GetFileName($imagePath)
        }
        $script:status.Text = $script:ocrText.recognizing; $script:window.Cursor = [Windows.Input.Cursors]::Wait
        $text = Get-OcrTextFromImage $imagePath
        $baseDate = [datetime]::ParseExact($script:day, 'yyyy-MM-dd', $null)
        $items = @(Get-TimetableScheduleItems $script:lastOcrLayout $baseDate)
        if (-not $items.Count) { $items = @(Get-ScheduleItemsFromText $text $baseDate) }
        $confirmed = Show-SchedulePreview $items $sourceName
        if (@($confirmed).Count) {
            $result = Add-ImportedScheduleItems $confirmed
            $message = $script:ocrText.added + ' ' + $result.Added
            if ($result.Skipped) { $message += ' - ' + $script:ocrText.duplicate + ' ' + $result.Skipped }
            $script:status.Text = $message
        } else { $script:status.Text = 'No changes made.' }
    } catch {
        [Windows.MessageBox]::Show([string]$_.Exception.Message, $script:ocrText.title, 'OK', 'Information') | Out-Null
        $script:status.Text = 'Image recognition is ready to retry.'
    } finally {
        $script:window.Cursor = [Windows.Input.Cursors]::Arrow
        if ($temp -and (Test-Path -LiteralPath $temp)) { try { [IO.File]::Delete($temp) } catch { } }
    }
}
