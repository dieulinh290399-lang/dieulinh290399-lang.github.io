# Số gốc để tính "% từ đầu năm" và "% cùng kỳ" cho bảng hàng hóa -> data/hang-hoa-goc.json
# - World Bank Commodity Price Data (Pink Sheet), giá bình quân tháng, giấy phép CC BY 4.0.
# - FRED (Fed St. Louis), giá giao ngay hằng ngày của EIA cho dầu WTI, Brent, khí Henry Hub (số liệu công).
# Mỗi ngày chạy 1 lần. Cột/mã chuỗi khai báo trong data/hang-hoa-nguon.json (wb, wbMult, fred).
param([switch]$Force)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$cfg = [System.IO.File]::ReadAllText((Join-Path $root 'data/hang-hoa-nguon.json'), [System.Text.Encoding]::UTF8) | ConvertFrom-Json
$outFile = Join-Path $root 'data/hang-hoa-goc.json'
$ua = 'Mozilla/5.0 (DieuLinhTaiChinh commodity digest; once-daily)'
$vnToday = [DateTimeOffset]::UtcNow.ToOffset([TimeSpan]::FromHours(7)).ToString('yyyy-MM-dd')

$old = $null
if (Test-Path $outFile) { $old = [System.IO.File]::ReadAllText($outFile, [System.Text.Encoding]::UTF8) | ConvertFrom-Json }
if (-not $Force -and $old -and [string]$old.day -eq $vnToday) { Write-Host 'Hôm nay đã lấy số gốc hàng hóa, bỏ qua.'; exit 0 }

$out = [ordered]@{ updated = [DateTimeOffset]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ'); day = $vnToday; wb = [ordered]@{}; fred = [ordered]@{} }

# ---------- World Bank: file Excel giá tháng ----------
try {
  $page = Invoke-WebRequest 'https://www.worldbank.org/en/research/commodity-markets' -UseBasicParsing -TimeoutSec 60 -UserAgent $ua
  $url = ([regex]::Match($page.Content, 'https?://[^"''\s]*CMO-Historical-Data-Monthly[^"''\s]*\.xlsx')).Value
  if (-not $url -and $old -and $old.wb.url) { $url = [string]$old.wb.url }
  if (-not $url) { throw 'Không thấy link file giá tháng của World Bank' }
  $tmp = Join-Path ([IO.Path]::GetTempPath()) ('cmo-' + [guid]::NewGuid().ToString('N') + '.xlsx')
  Invoke-WebRequest $url -UseBasicParsing -TimeoutSec 120 -UserAgent $ua -OutFile $tmp
  Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
  $z = [IO.Compression.ZipFile]::OpenRead($tmp)
  function Read-Entry($name) { $e = $z.GetEntry($name); $s = New-Object IO.StreamReader($e.Open(), [Text.Encoding]::UTF8); $t = $s.ReadToEnd(); $s.Close(); return $t }
  try {
    $wbXml = Read-Entry 'xl/workbook.xml'; $rels = Read-Entry 'xl/_rels/workbook.xml.rels'
    $rid = ([regex]::Match($wbXml, '<sheet [^>]*name="Monthly Prices"[^>]*r:id="([^"]+)"')).Groups[1].Value
    $target = ([regex]::Match($rels, '<Relationship [^>]*Id="' + $rid + '"[^>]*Target="([^"]+)"')).Groups[1].Value
    if (-not $target) { $target = ([regex]::Match($rels, 'Target="([^"]+)"[^>]*Id="' + $rid + '"')).Groups[1].Value }
    $ss = Read-Entry 'xl/sharedStrings.xml'
    $strings = @([regex]::Matches($ss, '<si>(.*?)</si>', 'Singleline') | ForEach-Object { [Net.WebUtility]::HtmlDecode(([regex]::Replace($_.Groups[1].Value, '<[^>]+>', ''))) })
    $sheet = Read-Entry ('xl/' + $target.TrimStart('/').Replace('xl/', ''))
  } finally { $z.Dispose(); Remove-Item $tmp -ErrorAction SilentlyContinue }

  $colOf = @{}; $months = New-Object System.Collections.Generic.List[object]
  foreach ($r in [regex]::Matches($sheet, '<row [^>]*>(.*?)</row>', 'Singleline')) {
    $cells = @{}
    foreach ($c in [regex]::Matches($r.Groups[1].Value, '<c r="([A-Z]+)\d+"([^>]*?)(?:/>|>(.*?)</c>)', 'Singleline')) {
      $v = [regex]::Match($c.Groups[3].Value, '<v>(.*?)</v>').Groups[1].Value
      if ($c.Groups[2].Value -match 't="s"' -and $v -ne '') { $v = $strings[[int]$v] }
      $cells[$c.Groups[1].Value] = $v
    }
    if (-not $colOf.Count -and $cells['B'] -match 'Crude oil') { foreach ($k in $cells.Keys) { $colOf[([string]$cells[$k]).Trim()] = $k }; continue }
    if ($cells['A'] -match '^(\d{4})M(\d{2})$') { $months.Add([pscustomobject]@{ m = "$($Matches[1])-$($Matches[2])"; cells = $cells }) }
  }
  $updatedText = ([regex]::Match($sheet, 'Updated on ([A-Za-z]+ \d{1,2}, \d{4})')).Groups[1].Value
  if (-not $updatedText) { $updatedText = ($strings | Where-Object { $_ -match '^Updated on' } | Select-Object -First 1) }
  $recent = @($months | Select-Object -Last 30)
  $series = [ordered]@{}
  foreach ($it in ($cfg.items | Where-Object { $_.wb })) {
    $col = $colOf[[string]$it.wb]
    if (-not $col) { Write-Warning "World Bank: không thấy cột '$($it.wb)'"; continue }
    $mult = if ($it.wbMult) { [double]$it.wbMult } else { 1.0 }
    $pts = foreach ($mo in $recent) {
      $v = 0.0
      if ([double]::TryParse([string]$mo.cells[$col], [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$v)) { [ordered]@{ m = $mo.m; v = [Math]::Round($v * $mult, 4) } }
    }
    $series[$it.id] = @($pts)
  }
  $out.wb = [ordered]@{ url = $url; updatedText = [string]$updatedText; lastMonth = $recent[-1].m; series = $series }
  Write-Host "OK  World Bank: $($series.Count) mặt hàng, tới tháng $($recent[-1].m)"
} catch {
  Write-Warning "World Bank: $($_.Exception.Message)"
  if ($old -and $old.wb) { $out.wb = $old.wb }
}

# ---------- FRED: giá giao ngay hằng ngày (2 năm gần nhất) ----------
$from = (Get-Date).AddDays(-760).ToString('yyyy-MM-dd')
foreach ($it in ($cfg.items | Where-Object { $_.fred })) {
  try {
    Start-Sleep -Seconds 2
    $r = Invoke-WebRequest ("https://fred.stlouisfed.org/graph/fredgraph.csv?id=$($it.fred)&cosd=$from") -UseBasicParsing -TimeoutSec 45 -UserAgent $ua
    $pts = foreach ($line in ($r.Content -split "`n" | Select-Object -Skip 1)) {
      $p = $line.Trim().Split(','); $v = 0.0
      if ($p.Count -eq 2 -and [double]::TryParse($p[1], [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$v)) { [ordered]@{ d = $p[0]; v = $v } }
    }
    $out.fred[$it.id] = @($pts)
    Write-Host "OK  FRED $($it.fred): $(@($pts).Count) ngày"
  } catch {
    Write-Warning "FRED $($it.fred): $($_.Exception.Message)"
    if ($old -and $old.fred -and $old.fred.($it.id)) { $out.fred[$it.id] = $old.fred.($it.id) }
  }
}

[System.IO.File]::WriteAllText($outFile, ($out | ConvertTo-Json -Depth 6 -Compress), (New-Object System.Text.UTF8Encoding $false))
Write-Host 'Đã ghi data/hang-hoa-goc.json'
