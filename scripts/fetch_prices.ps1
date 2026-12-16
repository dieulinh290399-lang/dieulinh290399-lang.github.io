# Giá gần nhất của mọi cổ phiếu + ETF trên HOSE, HNX, UPCOM -> data/gia-cp.json (cho mục Danh mục)
# Nguồn: API chính thức SSI FastConnect (data/securitiesByBoard + data/securitiesSummary).
# Trong phiên: tối đa 25 phút chạy 1 lần. Sau 15h05 khi đã có giá đóng cửa hôm nay thì nghỉ tới phiên sau.
# Khoá: biến môi trường SSI_API_KEY / SSI_API_SECRET (GitHub Secrets), hoặc file secrets/ssi-fastconnect.json trên máy.
param([switch]$Force)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$outFile = Join-Path $root 'data/gia-cp.json'
$base = 'https://api.ssi.com.vn/api/v3'

$vn = [DateTimeOffset]::UtcNow.ToOffset([TimeSpan]::FromHours(7))
$today = $vn.ToString('yyyy-MM-dd')
$mins = $vn.Hour * 60 + $vn.Minute
$old = $null
if (Test-Path $outFile) { $old = [System.IO.File]::ReadAllText($outFile, [System.Text.Encoding]::UTF8) | ConvertFrom-Json }
if (-not $Force -and $old) {
  $upd = if ($old.updated -is [datetime]) { [DateTimeOffset]$old.updated.ToUniversalTime() } else { [DateTimeOffset]::Parse([string]$old.updated) }
  $age = ([DateTimeOffset]::UtcNow - $upd).TotalMinutes
  $closedToday = ([string]$old.closeDay -eq $today)
  if ($age -lt 25) { Write-Host 'Giá cổ phiếu vừa cập nhật, bỏ qua.'; exit 0 }
  if ($closedToday) { Write-Host 'Đã có giá đóng cửa hôm nay, bỏ qua.'; exit 0 }
  if ($vn.DayOfWeek -in 'Saturday', 'Sunday' -and $old.closeDay) { Write-Host 'Cuối tuần, bỏ qua.'; exit 0 }
  if ($mins -lt 9 * 60 -and $old.closeDay) { Write-Host 'Chưa vào phiên, bỏ qua.'; exit 0 }
}

$apiKey = $env:SSI_API_KEY; $apiSecret = $env:SSI_API_SECRET
if (-not $apiKey -or -not $apiSecret) {
  $f = Join-Path $root 'secrets/ssi-fastconnect.json'
  if (-not (Test-Path $f)) { Write-Host 'Chưa có khoá SSI, bỏ qua.'; exit 0 }
  $k = [System.IO.File]::ReadAllText($f) | ConvertFrom-Json
  $apiKey = $k.apiKey; $apiSecret = $k.apiSecret
}
$tok = (Invoke-RestMethod -Uri "$base/auth/token" -Method Post -ContentType 'application/json' -Body (@{ apiKey = $apiKey; apiSecret = $apiSecret } | ConvertTo-Json)).accessToken
$headers = @{ Authorization = "Bearer $tok" }
function Invoke-Ssi([string]$path) {
  for ($try = 1; $try -le 3; $try++) {
    try {
      Start-Sleep -Milliseconds 55   # giới hạn của SSI: khoảng 20 lệnh gọi mỗi giây
      $r = Invoke-WebRequest -Uri "$base/$path" -Headers $headers -UseBasicParsing -TimeoutSec 40
      $parsed = ([System.Text.Encoding]::UTF8.GetString($r.RawContentStream.ToArray()) | ConvertFrom-Json)
      return $parsed
    } catch { if ($try -eq 3) { throw }; Start-Sleep -Seconds (2 * $try) }
  }
}
function N($v) { $d = 0.0; if ([double]::TryParse([string]$v, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { return $d } return 0.0 }

$list = New-Object System.Collections.Generic.List[object]
foreach ($b in 'HOSE', 'HNX', 'UPCOM') {
  $rows = Invoke-Ssi "data/securitiesByBoard?board=$b"
  foreach ($s in $rows) { if ($s.stockType -eq 'Stock' -or $s.stockType -match 'ETF') { $list.Add([pscustomobject]@{ sym = [string]$s.symbol; board = $b; name = [string]$s.symbolNameVi }) } }
}
Write-Host "Lấy giá $($list.Count) mã..."

$from = $vn.AddDays(-10).ToString('yyyy/MM/dd'); $to = $vn.ToString('yyyy/MM/dd')
$prices = [ordered]@{}; $names = [ordered]@{}
$oldP = @{}; if ($old -and $old.p) { foreach ($pp in $old.p.PSObject.Properties) { $oldP[$pp.Name] = $pp.Value } }
$fail = 0; $lastDate = ''
foreach ($s in $list) {
  try {
    $res = Invoke-Ssi ("data/securitiesSummary?symbol=$($s.sym)&from=$from&to=$to&pageSize=20")
    $rec = @($res.data | Where-Object { (N $_.close) -gt 0 } | Sort-Object { $_.tradingDate })
    if (-not $rec.Count) { if ($oldP.ContainsKey($s.sym)) { $prices[$s.sym] = $oldP[$s.sym] }; continue }
    $l = $rec[-1]; $d = ([string]$l.tradingDate).Replace('/', '-')
    if ($d -gt $lastDate) { $lastDate = $d }
    # [giá (nghìn đồng), % thay đổi, ngày, sàn]
    $prices[$s.sym] = @([Math]::Round((N $l.close) / 1000, 3), [Math]::Round((N $l.priceChangePercentage), 2), $d, $s.board)
  } catch { $fail++; if ($oldP.ContainsKey($s.sym)) { $prices[$s.sym] = $oldP[$s.sym] } }
  $names[$s.sym] = $s.name
}
if ($prices.Count -lt 300) { throw "Chỉ lấy được giá $($prices.Count) mã, giữ nguyên dữ liệu cũ" }

$out = [ordered]@{
  updated = [DateTimeOffset]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
  source = 'SSI FastConnect'
  lastDate = $lastDate
  closeDay = $(if ($lastDate -eq $today -and $mins -ge 15 * 60 + 5) { $today } elseif ($lastDate -ne $today -and ($mins -ge 15 * 60 + 5 -or $vn.DayOfWeek -in 'Saturday', 'Sunday')) { $today } else { '' })
  intraday = ($lastDate -eq $today -and $mins -lt 15 * 60 + 5)
  fields = @('gia_nghin_dong', 'pct', 'ngay', 'san')
  p = $prices
  n = $names
}
[System.IO.File]::WriteAllText($outFile, ($out | ConvertTo-Json -Depth 5 -Compress), (New-Object System.Text.UTF8Encoding $false))
Write-Host "Đã ghi giá $($prices.Count) mã (lỗi $fail), phiên $lastDate"
