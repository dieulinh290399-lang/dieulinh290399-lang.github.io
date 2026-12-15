# Lấy số liệu thị trường từ API chính thức SSI FastConnect, ghi ra data/thi-truong.json
# - Thanh khoản HOSE (tổng, khớp lệnh, thỏa thuận), số mã tăng/giảm, khối ngoại, tự doanh: data/indexSummary (VNINDEX)
# - Top mua/bán ròng khối ngoại, độ rộng MA20/50/200, biến động ngành (theo ICB), mã kéo/đè chỉ số: tính từ
#   dữ liệu từng mã HOSE (data/securitiesByBoard + data/securitiesSummary)
# Khoá: biến môi trường SSI_API_KEY / SSI_API_SECRET (GitHub Secrets), hoặc file secrets/ssi-fastconnect.json trên máy.
param([switch]$Force)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$outFile = Join-Path $root 'data/thi-truong.json'
$base = 'https://api.ssi.com.vn/api/v3'
$bil = 1e9

# ---------- khoá và token ----------
$apiKey = $env:SSI_API_KEY; $apiSecret = $env:SSI_API_SECRET
if (-not $apiKey -or -not $apiSecret) {
  $f = Join-Path $root 'secrets/ssi-fastconnect.json'
  if (-not (Test-Path $f)) { Write-Host 'Chưa có khoá SSI, bỏ qua.'; exit 0 }
  $k = [System.IO.File]::ReadAllText($f) | ConvertFrom-Json
  $apiKey = $k.apiKey; $apiSecret = $k.apiSecret
}
$tok = (Invoke-RestMethod -Uri "$base/auth/token" -Method Post -ContentType 'application/json' -Body (@{ apiKey = $apiKey; apiSecret = $apiSecret } | ConvertTo-Json)).accessToken
$headers = @{ Authorization = "Bearer $tok"; 'Content-Type' = 'application/json' }

function Invoke-Ssi([string]$path) {
  for ($try = 1; $try -le 4; $try++) {
    try {
      Start-Sleep -Milliseconds 60   # giới hạn của SSI: khoảng 20 lệnh gọi mỗi giây
      $r = Invoke-WebRequest -Uri "$base/$path" -Headers $headers -UseBasicParsing -TimeoutSec 60
      # Gán vào biến trước: Windows PowerShell 5.1 trả mảng JSON thành một khối, gán rồi trả về mới tách từng phần tử
      $parsed = ([System.Text.Encoding]::UTF8.GetString($r.RawContentStream.ToArray()) | ConvertFrom-Json)
      return $parsed
    } catch {
      if ($try -eq 4) { throw }
      Start-Sleep -Seconds (2 * $try)
    }
  }
}
function N($v) { $d = 0.0; if ([double]::TryParse([string]$v, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { return $d } return 0.0 }
function Get-Ymd([string]$ssiDate) { return $ssiDate.Replace('/', '-') }
function Get-T([string]$ymd) { return $ymd.Substring(8, 2) + '/' + $ymd.Substring(5, 2) }

# ---------- tổng hợp phiên gần nhất ----------
$sum = @(Invoke-Ssi 'data/indexSummary?index=VNINDEX')[0]
$date = Get-Ymd $sum.tradingDate
$vnNow = [DateTimeOffset]::UtcNow.ToOffset([TimeSpan]::FromHours(7))
$sessionDone = ($date -ne $vnNow.ToString('yyyy-MM-dd')) -or ($vnNow.Hour * 60 + $vnNow.Minute -ge 15 * 60 + 5)

$old = $null
if (Test-Path $outFile) { $old = [System.IO.File]::ReadAllText($outFile, [System.Text.Encoding]::UTF8) | ConvertFrom-Json }
$oldDate = if ($old -and $old.date -is [datetime]) { $old.date.ToString('yyyy-MM-dd') } elseif ($old) { [string]$old.date } else { '' }
$oldPropDate = if ($old -and $old.prop -and $old.prop.date) { if ($old.prop.date -is [datetime]) { $old.prop.date.ToString('yyyy-MM-dd') } else { [string]$old.prop.date } } else { '' }
$propOnly = $false
if (-not $Force -and $old -and $old.source -eq 'SSI FastConnect' -and $oldDate -eq $date -and $old.complete) {
  if ($oldPropDate -eq $date) { Write-Host "Phiên $date đã có đủ số liệu SSI, bỏ qua."; exit 0 }
  $propOnly = $true   # chỉ còn thiếu số tự doanh của phiên: không tải lại từng mã
}

# ---------- 10 phiên gần nhất: thanh khoản, khối ngoại, tự doanh ----------
$hist = New-Object System.Collections.Generic.List[object]
$d = [datetime]::ParseExact($date, 'yyyy-MM-dd', $null)
for ($i = 0; $i -lt 20 -and $hist.Count -lt 10; $i++) {
  $day = $d.AddDays(-$i)
  if ($day.DayOfWeek -eq 'Saturday' -or $day.DayOfWeek -eq 'Sunday') { continue }
  $x = @(Invoke-Ssi ('data/indexSummary?index=VNINDEX&tradingDate=' + $day.ToString('yyyy/MM/dd')))
  if (-not $x.Count -or -not $x[0].tradingDate -or (Get-Ymd $x[0].tradingDate) -ne $day.ToString('yyyy-MM-dd')) { continue }
  $hist.Add($x[0])
}
$histAsc = @($hist | Sort-Object { $_.tradingDate })
function Get-Hist([scriptblock]$valueFn) {
  return ,@($histAsc | ForEach-Object { $y = Get-Ymd $_.tradingDate; [ordered]@{ date = $y; t = (Get-T $y); v = [Math]::Round((& $valueFn $_), 1) } })
}
$liqHist = Get-Hist { param($s) (N $s.totalTradeValue) / $bil }
$kn = { param($s) (N $s.netPurchasesForeignValue) / $bil }
$td = { param($s) ((N $s.totalPropBuyValue) - (N $s.totalPropSellValue)) / $bil }
$knHist = Get-Hist $kn
$tdHist = Get-Hist $td
# Tự doanh: SSI thường công bố sau phiên (có khi sang ngày hôm sau). Lấy đúng bản ghi của phiên;
# nếu phiên này chưa có thì dùng phiên gần nhất đã có và ghi rõ ngày.
$propSrc = $null
foreach ($h in @($histAsc)[($histAsc.Count - 1)..0]) {
  if ((N $h.totalPropBuyValue) -gt 0 -or (N $h.totalPropSellValue) -gt 0) { $propSrc = $h; break }
}
if (-not $propSrc) { $propSrc = $sum }
$propDate = Get-Ymd $propSrc.tradingDate
$liq = (N $sum.totalTradeValue) / $bil
$prevLiq = if ($histAsc.Count -ge 2) { (N $histAsc[-2].totalTradeValue) / $bil } else { $null }

$out = [ordered]@{
  source   = 'SSI FastConnect'
  updated  = [DateTimeOffset]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
  date     = $date
  complete = $false
  intraday = (-not $sessionDone)
  liquidity = [ordered]@{
    value = [Math]::Round($liq, 0)
    match = [Math]::Round((N $sum.totalMatchValue) / $bil, 0)
    putThrough = [Math]::Round((N $sum.totalDealValue) / $bil, 0)
    putThroughExchange = 'HSX'
    vsPrev = $(if ($prevLiq) { [Math]::Round(($liq / $prevLiq - 1) * 100, 1) } else { $null })
    history = $liqHist
  }
  breadth = [ordered]@{
    up = [int](N $sum.totalAdvanceStock); down = [int](N $sum.totalDeclineStock); flat = [int](N $sum.totalNoChangeStock)
    ceiling = [int](N $sum.totalCeilingStock); floor = [int](N $sum.totalFloorStock)
  }
  ma = @()
  contributors = [ordered]@{ up = @(); down = @(); estimated = $true }
  foreign = [ordered]@{ net = [Math]::Round((& $kn $sum), 1); topBuy = @(); topSell = @(); history = $knHist }
  prop    = [ordered]@{ date = $propDate; net = [Math]::Round((& $td $propSrc), 1); buy = [Math]::Round((N $propSrc.totalPropBuyValue) / $bil, 1); sell = [Math]::Round((N $propSrc.totalPropSellValue) / $bil, 1); topBuy = @(); topSell = @(); history = @($tdHist | Where-Object { $_.date -le $propDate }) }
  sectorsUp = @()
  sectorsDown = @()
  sectorsAll = @()
  sectorScheme = 'SSStock'
}

if ($propOnly) {
  if ($propDate -ne $date) { Write-Host "SSI chưa công bố tự doanh phiên $date, tạm dùng phiên $propDate." }
  if ($old.PSObject.Properties['prop']) { $old.prop = $out.prop } else { $old | Add-Member prop $out.prop }
  $old.updated = $out.updated
  [System.IO.File]::WriteAllText($outFile, ($old | ConvertTo-Json -Depth 8), (New-Object System.Text.UTF8Encoding $false))
  Write-Host "Phiên ${date}: đã cập nhật tự doanh $($out.prop.net) tỷ"; exit 0
}

# ---------- dữ liệu từng mã (chỉ chạy khi phiên đã đóng cửa) ----------
if ($sessionDone) {
  $list = @(Invoke-Ssi 'data/securitiesByBoard?board=HOSE' | Where-Object { $_.stockType -eq 'Stock' })
  $from = $d.AddDays(-320).ToString('yyyy/MM/dd'); $to = $d.ToString('yyyy/MM/dd')
  $rows = New-Object System.Collections.Generic.List[object]
  foreach ($s in $list) {
    try {
      $res = Invoke-Ssi ("data/securitiesSummary?symbol=$($s.symbol)&from=$from&to=$to&pageSize=300")
      $series = @($res.data | Where-Object { (N $_.close) -gt 0 } | Sort-Object { $_.tradingDate })
      if (-not $series.Count) { continue }
      $last = $series[-1]
      if ((Get-Ymd $last.tradingDate) -ne $date) { continue }   # không giao dịch phiên này
      $closes = @($series | ForEach-Object { N $_.close })
      $c = $closes[-1]; $chg = N $last.priceChange; $shares = N $s.listedShare
      $rows.Add([pscustomobject]@{
        symbol = $s.symbol; icb = [string]$s.icbName; close = $c; prev = ($c - $chg); shares = $shares
        value = ((N $last.totalMatchValue) + (N $last.totalDealValue)) / $bil
        fNet = ((N $last.totalForeignBuyValue) - (N $last.totalForeignSellValue)) / $bil
        closes = $closes
      })
    } catch { Write-Warning "Bỏ qua $($s.symbol): $($_.Exception.Message)" }
  }
  Write-Host "Đã lấy dữ liệu $($rows.Count)/$($list.Count) mã HOSE"

  # Top mua / bán ròng khối ngoại: cổ phiếu + chứng chỉ quỹ ETF (ETF chỉ dùng cho mục này, không tính vào chỉ số/ngành)
  $flowRows = New-Object System.Collections.Generic.List[object]
  foreach ($r in $rows) { $flowRows.Add([pscustomobject]@{ symbol = $r.symbol; fNet = $r.fNet }) }
  $etfList = @(Invoke-Ssi 'data/securitiesByBoard?board=HOSE' | Where-Object { $_.stockType -match 'ETF' })
  foreach ($s in $etfList) {
    try {
      $res = Invoke-Ssi ("data/securitiesSummary?symbol=$($s.symbol)&from=$to&to=$to&pageSize=5")
      $last = @($res.data | Where-Object { (Get-Ymd $_.tradingDate) -eq $date })[0]
      if ($last) { $flowRows.Add([pscustomobject]@{ symbol = $s.symbol; fNet = ((N $last.totalForeignBuyValue) - (N $last.totalForeignSellValue)) / $bil }) }
    } catch { Write-Warning "Bỏ qua ETF $($s.symbol): $($_.Exception.Message)" }
  }
  $out.foreign.topBuy = @($flowRows | Where-Object { $_.fNet -gt 0 } | Sort-Object fNet -Descending | Select-Object -First 3 | ForEach-Object { [ordered]@{ code = $_.symbol; v = [Math]::Round($_.fNet, 1) } })
  $out.foreign.topSell = @($flowRows | Where-Object { $_.fNet -lt 0 } | Sort-Object fNet | Select-Object -First 3 | ForEach-Object { [ordered]@{ code = $_.symbol; v = [Math]::Round($_.fNet, 1) } })

  # Độ rộng: % mã có giá đóng cửa trên đường trung bình
  $ma = foreach ($p in 20, 50, 200) {
    $ok = @($rows | Where-Object { $_.closes.Count -ge $p })
    $above = @($ok | Where-Object { $avg = ($_.closes[-$p..-1] | Measure-Object -Average).Average; $_.close -gt $avg })
    if ($ok.Count) { [ordered]@{ name = "MA$p"; pct = [Math]::Round($above.Count / $ok.Count * 100, 0); count = $ok.Count } }
  }
  $out.ma = @($ma)

  # Mã kéo / đè chỉ số, quy ra điểm VN-Index (ước tính):
  # điểm đóng góp = thay đổi vốn hóa của mã / tổng vốn hóa phiên trước x VN-Index phiên trước
  $capPrev = ($rows | ForEach-Object { $_.prev * $_.shares } | Measure-Object -Sum).Sum
  $idxPrev = (N $sum.indexValue) - (N $sum.indexChange)
  $ptsPer = if ($capPrev -gt 0 -and $idxPrev -gt 0) { $idxPrev / $capPrev } else { 0 }
  $impact = @($rows | ForEach-Object { [pscustomobject]@{ code = $_.symbol; v = ($_.close - $_.prev) * $_.shares * $ptsPer } })
  $topUp = @($impact | Where-Object { $_.v -gt 0 } | Sort-Object v -Descending | Select-Object -First 3)
  $topDown = @($impact | Where-Object { $_.v -lt 0 } | Sort-Object v | Select-Object -First 3)
  $out.contributors.up = @($topUp | ForEach-Object { $_.code })
  $out.contributors.down = @($topDown | ForEach-Object { $_.code })
  $out.contributors.upPts = @($topUp | ForEach-Object { [ordered]@{ code = $_.code; v = [Math]::Round($_.v, 2) } })
  $out.contributors.downPts = @($topDown | ForEach-Object { [ordered]@{ code = $_.code; v = [Math]::Round($_.v, 2) } })
  $out.contributors.indexChange = [Math]::Round((N $sum.indexChange), 2)

  # Biến động nhóm ngành kiểu SSStock (bảng ghép trong data/nhom-nganh.json):
  # % thay đổi vốn hóa của cả nhóm, thanh khoản = tổng giá trị giao dịch các mã trong nhóm
  $map = [System.IO.File]::ReadAllText((Join-Path $root 'data/nhom-nganh.json'), [System.Text.Encoding]::UTF8) | ConvertFrom-Json
  $byTicker = @{}; $byIcb = @{}; $overlays = @()
  foreach ($g in $map.groups) {
    if ($g.overlay) {
      $members = @()
      if ($g.index) { $idx = Invoke-Ssi ("data/securitiesByBoard?index=$($g.index)"); $members = @($idx | ForEach-Object { $_.symbol }) }
      if ($g.tickers) { $members += @($g.tickers) }
      $overlays += [pscustomobject]@{ name = $g.name; members = $members }
      continue
    }
    foreach ($t in @($g.tickers)) { if ($t -and -not $byTicker.ContainsKey($t)) { $byTicker[$t] = $g.name } }
    foreach ($i in @($g.icb)) { if ($i -and -not $byIcb.ContainsKey($i)) { $byIcb[$i] = $g.name } }
  }
  foreach ($r in $rows) {
    $grp = if ($byTicker.ContainsKey($r.symbol)) { $byTicker[$r.symbol] } elseif ($byIcb.ContainsKey($r.icb)) { $byIcb[$r.icb] } else { $null }
    $r | Add-Member -NotePropertyName grp -NotePropertyValue $grp -Force
  }
  $unmapped = @($rows | Where-Object { -not $_.grp } | ForEach-Object { "$($_.symbol)($($_.icb))" })
  if ($unmapped.Count) { Write-Warning ("Mã chưa có nhóm ngành: " + ($unmapped -join ', ')) }
  function Get-GroupStat([string]$name, $members) {
    $capNow = ($members | ForEach-Object { $_.close * $_.shares } | Measure-Object -Sum).Sum
    $capPrev = ($members | ForEach-Object { $_.prev * $_.shares } | Measure-Object -Sum).Sum
    if (-not $capPrev -or $capPrev -le 0) { return $null }
    # Điểm đóng góp vào VN-Index của cả nhóm và các mã dẫn dắt mỗi chiều
    $imp = @($members | ForEach-Object { [pscustomobject]@{ code = $_.symbol; v = ($_.close - $_.prev) * $_.shares * $ptsPer } })
    $upC = @($imp | Where-Object { $_.v -gt 0 } | Sort-Object v -Descending | Select-Object -First 3 | ForEach-Object { $_.code })
    $dnC = @($imp | Where-Object { $_.v -lt 0 } | Sort-Object v | Select-Object -First 3 | ForEach-Object { $_.code })
    return [ordered]@{ name = $name; pct = [Math]::Round(($capNow / $capPrev - 1) * 100, 2); value = [Math]::Round(($members | Measure-Object value -Sum).Sum, 1); stocks = @($members).Count
      pts = [Math]::Round(($capNow - $capPrev) * $ptsPer, 2); upCodes = $upC; downCodes = $dnC }
  }
  $sectors = foreach ($g in ($rows | Where-Object { $_.grp } | Group-Object grp)) { Get-GroupStat $g.Name $g.Group }
  # Ngành nâng đỡ / gây áp lực theo điểm đóng góp (chỉ nhóm ngành chính, không tính nhóm ghép như VN30)
  $main = @($sectors | Where-Object { $_ })
  $out.sectorImpact = [ordered]@{
    up = @($main | Where-Object { $_.pts -gt 0 } | Sort-Object { $_.pts } -Descending | Select-Object -First 3 | ForEach-Object { [ordered]@{ name = $_.name; pts = $_.pts; codes = $_.upCodes } })
    down = @($main | Where-Object { $_.pts -lt 0 } | Sort-Object { $_.pts } | Select-Object -First 3 | ForEach-Object { [ordered]@{ name = $_.name; pts = $_.pts; codes = $_.downCodes } })
  }
  foreach ($o in $overlays) {
    $m = @($rows | Where-Object { $o.members -contains $_.symbol })
    if ($m.Count) { Get-GroupStat $o.name $m }
  }
  $sectors = @($sectors | Where-Object { $_ })
  $out.sectorsAll = @($sectors | Sort-Object { $_.pct } -Descending)
  # Bỏ ngành gần như không có giao dịch (dưới 1 tỷ) để bảng không bị nhiễu
  $sectors = @($sectors | Where-Object { $_.value -ge 1 })
  $out.sectorsUp = @($sectors | Where-Object { $_.pct -gt 0 } | Sort-Object { $_.pct } -Descending | Select-Object -First 10)
  $out.sectorsDown = @($sectors | Where-Object { $_.pct -lt 0 } | Sort-Object { $_.pct } | Select-Object -First 10)
  $out.complete = ($rows.Count -ge 300)
} elseif ($old -and $old.source -eq 'SSI FastConnect') {
  # Trong phiên: giữ phần tính từ từng mã của phiên trước, chỉ cập nhật số tổng hợp
  foreach ($key in 'ma', 'sectorsUp', 'sectorsDown', 'sectorsAll', 'sectorImpact') { $out[$key] = $old.$key }
}

[System.IO.File]::WriteAllText($outFile, ($out | ConvertTo-Json -Depth 8), (New-Object System.Text.UTF8Encoding $false))
Write-Host ("Phiên {0}: thanh khoản {1} tỷ (thỏa thuận {2}), khối ngoại {3} tỷ, tự doanh {4} tỷ, đủ dữ liệu: {5}" -f $date, $out.liquidity.value, $out.liquidity.putThrough, $out.foreign.net, $out.prop.net, $out.complete)
