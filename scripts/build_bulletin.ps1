# Tự soạn "Điểm tin sáng" từ data/news.json, ghi vào data/diem-tin.json
# Khung giờ của ngày D: 7h sáng ngày D-1 đến 7h sáng ngày D (giờ Việt Nam).
# Chạy sau mỗi lần lấy tin: trước 7h là bản nháp (draft), lần chạy đầu tiên sau 7h chốt bản chính thức và không sửa nữa.
# Soạn lại một ngày cụ thể: -Date 2026-12-14
param([string]$Date)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$newsFile = Join-Path $root 'data/news.json'
$outFile = Join-Path $root 'data/diem-tin.json'
$keepEntries = 120

$groups = @(
  @{ key = 'the-gioi';     icon = '🌍';   title = 'Thế giới';                cats = @('the-gioi');               max = 7 },
  @{ key = 'trong-nuoc';   icon = '🇻🇳'; title = 'Trong nước';              cats = @('trong-nuoc', 'vi-mo', 'thi-truong'); max = 10 },
  @{ key = 'doanh-nghiep'; icon = '⭐';   title = 'Doanh nghiệp';            cats = @('doanh-nghiep');           max = 8 }
)

function Read-Json($path) { [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8) | ConvertFrom-Json }
function Get-Utc($v) {
  if ($v -is [datetime]) { return [DateTimeOffset]$v.ToUniversalTime() }
  return [DateTimeOffset]::Parse([string]$v, [Globalization.CultureInfo]::InvariantCulture)
}
function Get-Ymd($v) { if ($v -is [datetime]) { return $v.ToString('yyyy-MM-dd') } return [string]$v }

$news = Read-Json $newsFile
$entries = @()
if (Test-Path $outFile) {
  $old = Read-Json $outFile
  foreach ($e in $old.items) {
    $e.date = Get-Ymd $e.date
    # Bỏ bản mẫu cũ dạng chữ (không có link)
    if ($e.sections -and $e.sections[0].items -and $e.sections[0].items[0] -is [string]) { continue }
    $entries += $e
  }
}

$nowUtc = [DateTimeOffset]::UtcNow
$vnToday = $nowUtc.ToOffset([TimeSpan]::FromHours(7)).ToString('yyyy-MM-dd')
if ($Date) { $targets = @($Date) }
else { $targets = @($vnToday, ([datetime]::ParseExact($vnToday, 'yyyy-MM-dd', $null).AddDays(1).ToString('yyyy-MM-dd'))) }

foreach ($ymd in $targets) {
  $d = [datetime]::ParseExact($ymd, 'yyyy-MM-dd', $null)
  $end = [DateTimeOffset]::new($d.Year, $d.Month, $d.Day, 0, 0, 0, [TimeSpan]::Zero)   # 7h giờ VN = 0h UTC
  $start = $end.AddDays(-1)
  if ($start -gt $nowUtc) { continue }
  $existing = $entries | Where-Object { $_.date -eq $ymd } | Select-Object -First 1
  if ($existing -and -not $existing.draft -and -not $Date) { continue }   # đã chốt

  $pool = @($news.items | Where-Object {
      $t = Get-Utc $_.date
      $_.important -and $t -ge $start -and $t -lt $end
    })
  $sections = foreach ($g in $groups) {
    $cands = @($pool | Where-Object { $g.cats -contains $_.category } | Sort-Object @{ e = { [double]$_.score }; Descending = $true }, @{ e = { (Get-Utc $_.date).ToUnixTimeSeconds() }; Descending = $true })
    # Trong nước: lấy xen kẽ chứng khoán chung, kinh tế tài chính, chính trị; không để một chủ đề lặp quá nhiều
    if ($g.key -eq 'trong-nuoc') {
      $cands = @($cands | Where-Object { $_.topic })
      $byTopic = @{}; $nFlow = 0; $nGold = 0; $nSession = 0; $nPm = 0; $nVice = 0; $nTbt = 0; $nMove = 0
      foreach ($tp in 'chung-khoan', 'kinh-te', 'chinh-tri') { $byTopic[$tp] = New-Object System.Collections.Generic.Queue[object] }
      foreach ($n in $cands) {
        $x = ([string]$n.title).ToLowerInvariant()
        if ($x -match 'khối ngoại|tự doanh') { $nFlow++; if ($nFlow -gt 1) { continue } }
        elseif ($x -match 'tổng bí thư') { $nTbt++; if ($nTbt -gt 2) { continue } }
        elseif ($x -match 'phó thủ tướng') { $nVice++; if ($nVice -gt 1) { continue } }
        elseif ($x -match '(?<!phó )thủ tướng') { $nPm++; if ($nPm -gt 2) { continue } }
        elseif ($x -match '(vn-index|chứng khoán).*(\d+ điểm|thấp nhất|cao nhất|thủng|lao dốc)' -and $x -notmatch 'dự báo|kịch bản') { $nMove++; if ($nMove -gt 2) { continue } }
        elseif ($x -match 'giá vàng|vàng miếng') { $nGold++; if ($nGold -gt 1) { continue } }
        elseif ($x -match 'nhịp đập|phái sinh|chứng quyền') { $nSession++; if ($nSession -gt 1) { continue } }
        $byTopic[[string]$n.topic].Enqueue($n)
      }
      $mix = @()
      while ($mix.Count -lt $cands.Count) {
        $before = $mix.Count
        foreach ($tp in 'chung-khoan', 'kinh-te', 'chinh-tri') { if ($byTopic[$tp].Count) { $mix += $byTopic[$tp].Dequeue() } }
        if ($mix.Count -eq $before) { break }
      }
      $cands = $mix
    }
    # Thế giới: không để một câu chuyện chiếm hết chỗ
    if ($g.key -eq 'the-gioi') {
      $cnt = @{}; $keep = @()
      foreach ($n in $cands) {
        $x = ([string]$n.title).ToLowerInvariant()
        $story = if ($x -match 'cuba|havana' -and $x -notmatch 'đô la|usd|cổ phiếu|chứng khoán|yên|yen|giá ') { 'cuba' } elseif ($x -match 'ukraine|kyiv') { 'ukraine' } elseif ($x -match 'iran|israel|trung đông|gaza|hezbollah|hormuz') { 'trung-dong' } elseif ($x -match 'giá vàng') { 'vang' } elseif ($x -match '(?<![\p{L}])fed(?![\p{L}])') { 'fed' } elseif ($x -match 'giá dầu|dầu brent') { 'dau' } else { '' }
        if ($story) { $cnt[$story] = 1 + [int]$cnt[$story]; $lim = if ($story -eq 'cuba') { 3 } elseif ($story -in 'vang','dau','fed') { 1 } else { 2 }; if ($cnt[$story] -gt $lim) { continue } }
        $keep += $n
      }
      $cands = $keep
    }
    $seenTk = @{}
    $picked = New-Object System.Collections.Generic.List[object]
    foreach ($n in $cands) {
      $tk = @($n.tickers | Where-Object { $_ })[0]
      if ($tk -and $seenTk.ContainsKey($tk)) { continue }
      if ($tk) { $seenTk[$tk] = $true }
      $title = [string]$n.title
      $text = if ($g.key -eq 'doanh-nghiep' -and $tk) { "${tk}: $title" } else { $title }
      $picked.Add([ordered]@{ text = $text; title = $title; ticker = [string]$tk; link = [string]$n.link; source = [string]$n.source; summary = [string]$n.summary; score = $n.score })
      if ($picked.Count -ge $g.max) { break }
    }
    $sec = [ordered]@{}
    $sec['key'] = $g.key; $sec['icon'] = $g.icon; $sec['title'] = $g.title
    $sec['items'] = [object[]]$picked.ToArray()
    $sec
  }

  # Bản nháp ngày mai còn quá ít tin thì chưa đưa lên, để bản đã chốt sáng nay vẫn đứng đầu trang
  if ($end -gt $nowUtc -and @($sections | Where-Object { $_.items.Count -lt 3 }).Count) {
    $entries = @($entries | Where-Object { $_.date -ne $ymd })
    Write-Host "$ymd (nháp): chưa đủ tin, chưa đưa lên"; continue
  }
  $entry = [ordered]@{
    date     = $ymd
    title    = 'TIN TỨC TRƯỚC GIỜ GIAO DỊCH ' + $d.ToString('dd/MM')
    draft    = ($end -gt $nowUtc)
    updated  = $nowUtc.ToString('yyyy-MM-ddTHH:mm:ssZ')
    sections = @($sections)
  }
  $entries = @($entries | Where-Object { $_.date -ne $ymd }) + $entry
  $n = ($sections | ForEach-Object { $_.items.Count } | Measure-Object -Sum).Sum
  Write-Host ("{0} {1}: {2} tin" -f $ymd, $(if ($entry.draft) { '(nháp)' } else { '(chốt)' }), $n)
}

$entries = @($entries | Sort-Object { $_.date } -Descending | Select-Object -First $keepEntries)
$json = [ordered]@{ items = $entries } | ConvertTo-Json -Depth 8
[System.IO.File]::WriteAllText($outFile, $json, (New-Object System.Text.UTF8Encoding $false))
