# Lấy số liệu vĩ mô Việt Nam từ các trang công khai của dulieukinhte.com, ghi ra data/vi-mo.json
# Số liệu phát hành theo giấy phép CC BY 4.0: trang web luôn ghi nguồn "Dữ Liệu Kinh Tế" kèm link về trang gốc.
# Lịch sự với trang nguồn: mỗi ngày chạy 1 lần, mỗi trang chỉ tải 1 lần, nghỉ 2 giây giữa các trang.
# Danh sách chỉ tiêu: data/vi-mo-nguon.json. Chạy lại trong ngày: -Force
param([switch]$Force)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$cfgFile = Join-Path $root 'data/vi-mo-nguon.json'
$outFile = Join-Path $root 'data/vi-mo.json'
$site = 'https://dulieukinhte.com/du-lieu/'
$defaultPoints = 12

$vnToday = [DateTimeOffset]::UtcNow.ToOffset([TimeSpan]::FromHours(7)).ToString('yyyy-MM-dd')
if (-not $Force -and (Test-Path $outFile)) {
  $old = [System.IO.File]::ReadAllText($outFile, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
  $oldDay = if ($old.updated) { ([DateTimeOffset]::Parse([string]$old.updated)).ToOffset([TimeSpan]::FromHours(7)).ToString('yyyy-MM-dd') } else { '' }
  if (-not $old.sample -and $oldDay -eq $vnToday) { Write-Host 'Hôm nay đã lấy số liệu vĩ mô, bỏ qua.'; exit 0 }
}

$cfg = [System.IO.File]::ReadAllText($cfgFile, [System.Text.Encoding]::UTF8) | ConvertFrom-Json

function ConvertTo-Num([string]$s) {
  $s = $s.Trim()
  if (-not $s -or $s -eq '-' -or $s -eq '—') { return $null }
  if ($s.Contains(',')) { $s = $s.Replace('.', '').Replace(',', '.') }
  elseif ($s -match '^-?\d{1,3}(\.\d{3})+$') { $s = $s.Replace('.', '') }
  $v = 0.0
  if ([double]::TryParse($s, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$v)) { return $v }
  return $null
}
function Get-CellText([string]$html) {
  $t = [regex]::Replace($html, '<sup.*?</sup>', '', 'Singleline')
  $t = [regex]::Replace($t, '<[^>]+>', '')
  return ([System.Net.WebUtility]::HtmlDecode($t) -replace '\s+', ' ').Trim()
}
# Tên dòng có số đếm dính ở cuối (vd "CPI11", "Tổng số7"): bỏ đi
function Get-RowName([string]$s) { return ($s -replace '(?<=[^\s\d])\d+$', '').Trim() }
# Nhãn kỳ: 11-2026 -> T11/26, Q3-2026 -> Q3/26, 15-12-2026 -> 15/12
function Get-Label([string]$p) {
  if ($p -match '^(\d{1,2})-(\d{4})$') { return 'T' + [int]$Matches[1] + '/' + $Matches[2].Substring(2) }
  if ($p -match '^Q(\d)-(\d{4})$') { return 'Q' + $Matches[1] + '/' + $Matches[2].Substring(2) }
  if ($p -match '^(\d{1,2})-(\d{1,2})-(\d{4})$') { return $Matches[1] + '/' + $Matches[2] }
  return $p
}
# Kỳ cùng kỳ năm trước
function Get-PrevYear([string]$p) {
  if ($p -match '^(\d{1,2})-(\d{4})$') { return $Matches[1] + '-' + ([int]$Matches[2] - 1) }
  if ($p -match '^Q(\d)-(\d{4})$') { return 'Q' + $Matches[1] + '-' + ([int]$Matches[2] - 1) }
  return $null
}

# Tải và đọc bảng của từng trang (mỗi trang 1 lần)
$tables = @{}
$pages = @((@($cfg.items | ForEach-Object { $_.page }) + @($cfg.detail | ForEach-Object { $_.pages })) | Select-Object -Unique)
foreach ($p in $pages) {
  Start-Sleep -Seconds 2
  try {
    $resp = Invoke-WebRequest -Uri ($site + $p) -UseBasicParsing -TimeoutSec 40 -UserAgent 'Mozilla/5.0 (DieuLinhTaiChinh macro digest; once-daily)'
    $h = [System.Text.Encoding]::UTF8.GetString($resp.RawContentStream.ToArray())
    $i = $h.IndexOf('<table'); $e = $h.IndexOf('</table>', [Math]::Max($i, 0))
    if ($i -lt 0 -or $e -lt 0) { Write-Warning "Không thấy bảng ở $p"; continue }
    $rows = [regex]::Matches($h.Substring($i, $e - $i), '<tr[^>]*>(.*?)</tr>', 'Singleline')
    # Dùng List để bảng chỉ có 1 dòng không bị PowerShell "duỗi" mảng con ra thành từng ô
    $parsed = New-Object System.Collections.Generic.List[object]
    foreach ($r in $rows) {
      $cells = [string[]]@([regex]::Matches($r.Groups[1].Value, '<t[hd][^>]*>(.*?)</t[hd]>', 'Singleline') | ForEach-Object { Get-CellText $_.Groups[1].Value })
      $parsed.Add($cells)
    }
    $header = $parsed[0]
    $nameIdx = [Array]::IndexOf($header, 'Chỉ tiêu'); if ($nameIdx -lt 0) { $nameIdx = 1 }
    $bodyRows = New-Object System.Collections.Generic.List[object]
    for ($k = 1; $k -lt $parsed.Count; $k++) { $bodyRows.Add($parsed[$k]) }
    $title =[System.Net.WebUtility]::HtmlDecode(([regex]::Match($h, '"@type":"Dataset"[^{]*?"name":"([^"]*)"')).Groups[1].Value)
    $unit = [System.Net.WebUtility]::HtmlDecode(([regex]::Match($h, '"variableMeasured":\{[^}]*"unitText":"([^"]*)"')).Groups[1].Value)
    $tables[$p] = [pscustomobject]@{ header = $header; nameIdx = $nameIdx; rows = $bodyRows; title = $title; unit = $unit }
    Write-Host "OK  $p ($($bodyRows.Count) dòng)"
  } catch { Write-Warning "LỖI $p : $($_.Exception.Message)" }
}

$items = foreach ($it in $cfg.items) {
  $t = $tables[$it.page]
  if (-not $t) { continue }
  $row = $null; foreach ($cand in $t.rows) { if ($cand.Count -gt $t.nameIdx -and (Get-RowName $cand[$t.nameIdx]) -eq $it.row) { $row = $cand; break } }
  if (-not $row) { Write-Warning "Không thấy dòng '$($it.row)' ở $($it.page)"; continue }
  # Ghép kỳ -> giá trị
  $byPeriod = [ordered]@{}
  for ($c = $t.nameIdx + 1; $c -lt $t.header.Count -and $c -lt $row.Count; $c++) {
    $v = ConvertTo-Num $row[$c]
    if ($v -ne $null) { $byPeriod[$t.header[$c]] = $v }
  }
  $scale = if ($it.scale) { [double]$it.scale } else { 1.0 }
  $points = New-Object System.Collections.Generic.List[object]
  foreach ($period in $byPeriod.Keys) {   # mới nhất trước
    # Bỏ quý chưa kết thúc (số liệu mới có một phần, dễ gây hiểu nhầm)
    if ($period -match '^Q(\d)-(\d{4})$') {
      $qEnd = (Get-Date -Year ([int]$Matches[2]) -Month ([int]$Matches[1] * 3) -Day 1).AddMonths(1).AddDays(-1).Date
      if ($qEnd -gt (Get-Date).Date) { continue }
    }
    $v = $byPeriod[$period]
    if ($it.transform -eq 'yoy') {
      $py = Get-PrevYear $period
      if (-not $py -or -not $byPeriod.Contains($py) -or $byPeriod[$py] -eq 0) { continue }
      $v = ($v / $byPeriod[$py] - 1) * 100
    } else { $v = $v / $scale }
    $points.Add([ordered]@{ t = (Get-Label $period); v = [Math]::Round($v, 4) })
    $max = if ($it.points) { [int]$it.points } else { $defaultPoints }
    if ($points.Count -ge $max) { break }
  }
  if (-not $points.Count) { Write-Warning "Chưa có số cho $($it.id)"; continue }
  $hist = @($points.ToArray()); [Array]::Reverse($hist)
  [ordered]@{
    id = $it.id; group = $it.group; key = [bool]$it.key; name = $it.name; unit = $it.unit
    decimals = [int]$it.decimals; changeType = $it.changeType
    source = 'Dữ Liệu Kinh Tế'; sourceUrl = ($site + $it.page)
    history = $hist
  }
}
$items = @($items)
if ($items.Count -lt 5) { throw "Chỉ lấy được $($items.Count) chỉ tiêu, giữ nguyên dữ liệu cũ" }

$out = [ordered]@{
  sample = $false
  updated = [DateTimeOffset]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
  note = 'Số liệu kinh tế vĩ mô Việt Nam.'
  source = 'Dữ Liệu Kinh Tế'; sourceUrl = 'https://dulieukinhte.com'; license = 'CC BY 4.0'
  groups = @($cfg.groups)
  items = $items
}
[System.IO.File]::WriteAllText($outFile, ($out | ConvertTo-Json -Depth 8), (New-Object System.Text.UTF8Encoding $false))
Write-Host "Đã ghi $($items.Count)/$(@($cfg.items).Count) chỉ tiêu vào data/vi-mo.json"

# ---------- Chi tiết: toàn bộ dòng của từng trang, chia theo nhóm (cho thanh tìm kiếm) ----------
$detailDir = Join-Path $root 'data/vi-mo'
New-Item -ItemType Directory -Force $detailDir | Out-Null
$maxRows = 400
$index = New-Object System.Collections.Generic.List[object]
$groupList = New-Object System.Collections.Generic.List[object]
foreach ($g in $cfg.detail) {
  $pagesOut = New-Object System.Collections.Generic.List[object]
  foreach ($p in $g.pages) {
    $t = $tables[$p]
    if (-not $t) { continue }
    $isDaily = ($t.header | Where-Object { $_ -match '^\d{1,2}-\d{1,2}-\d{4}$' } | Select-Object -First 1) -ne $null
    $nPoints = if ($isDaily) { 30 } else { 24 }
    $stack = New-Object System.Collections.Generic.List[object]   # cha đang mở: @{ name; left }
    $series = New-Object System.Collections.Generic.List[object]
    for ($ri = 0; $ri -lt [Math]::Min($t.rows.Count, $maxRows); $ri++) {
      $row = $t.rows[$ri]
      if ($row.Count -le $t.nameIdx) { continue }
      $raw = $row[$t.nameIdx]
      $name = Get-RowName $raw
      if (-not $name) { continue }
      $childCount = 0
      $mCount = [regex]::Match($raw, '(?<=[^\s\d])(\d+)$')
      if ($mCount.Success) { $childCount = [int]$mCount.Groups[1].Value }
      $path = @($stack | ForEach-Object { $_.name })
      $pts = New-Object System.Collections.Generic.List[object]
      for ($c = $t.nameIdx + 1; $c -lt $t.header.Count -and $c -lt $row.Count; $c++) {
        $period = $t.header[$c]
        if ($period -match '^Q(\d)-(\d{4})$') {
          $qEnd = (Get-Date -Year ([int]$Matches[2]) -Month ([int]$Matches[1] * 3) -Day 1).AddMonths(1).AddDays(-1).Date
          if ($qEnd -gt (Get-Date).Date) { continue }
        }
        $v = ConvertTo-Num $row[$c]
        if ($v -eq $null) { continue }
        $pts.Add([ordered]@{ t = (Get-Label $period); v = $v })
        if ($pts.Count -ge $nPoints) { break }
      }
      $hist = @($pts.ToArray()); [Array]::Reverse($hist)
      $series.Add([ordered]@{ n = $name; lv = $stack.Count; path = ($path -join ' › '); h = $hist })
      if ($hist.Count) { $index.Add(@($g.slug, $p, $name, ($path -join ' › '))) }
      # cập nhật cây cha - con
      if ($stack.Count) { $stack[$stack.Count - 1].left-- }
      while ($stack.Count -and $stack[$stack.Count - 1].left -le 0) { $stack.RemoveAt($stack.Count - 1) }
      if ($childCount -gt 0) { $stack.Add([pscustomobject]@{ name = $name; left = $childCount }) }
    }
    $pagesOut.Add([ordered]@{ page = $p; title = $t.title; unit = $t.unit; url = ($site + $p); series = $series.ToArray() })
  }
  $gOut = [ordered]@{ group = $g.group; slug = $g.slug; updated = $out.updated; source = 'Dữ Liệu Kinh Tế'; license = 'CC BY 4.0'; pages = $pagesOut.ToArray() }
  [System.IO.File]::WriteAllText((Join-Path $detailDir ($g.slug + '.json')), ($gOut | ConvertTo-Json -Depth 8 -Compress), (New-Object System.Text.UTF8Encoding $false))
  $cnt = ($pagesOut | ForEach-Object { @($_.series | Where-Object { $_.h.Count }).Count } | Measure-Object -Sum).Sum
  $groupList.Add([ordered]@{ group = $g.group; slug = $g.slug; pages = $pagesOut.Count; series = $cnt })
}
$pageTitles = [ordered]@{}; foreach ($pp in $tables.Keys) { $pageTitles[$pp] = $tables[$pp].title }
$idx = [ordered]@{ updated = $out.updated; groups = $groupList.ToArray(); pages = $pageTitles; fields = @('nhom', 'trang', 'ten', 'cap cha'); series = $index.ToArray() }
[System.IO.File]::WriteAllText((Join-Path $detailDir 'index.json'), ($idx | ConvertTo-Json -Depth 5 -Compress), (New-Object System.Text.UTF8Encoding $false))
$total = 0; foreach ($gl in $groupList) { $total += [int]$gl.series }
Write-Host ("Chi tiết: {0} chỉ tiêu có số liệu trong {1} nhóm" -f $total, $groupList.Count)
