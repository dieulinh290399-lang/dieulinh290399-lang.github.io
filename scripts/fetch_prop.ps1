# Tự doanh CTCK theo từng mã (HOSE), lấy từ bài "Tự doanh CTCK ..." CafeF đăng mỗi chiều.
# Tìm bài trong data/news.json (đã lấy từ RSS), đọc bài, lấy tổng mua/bán ròng và top mã mua/bán ròng.
# Ghi ra data/tu-doanh.json theo ngày phiên. Mỗi bài chỉ đọc một lần.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$newsFile = Join-Path $root 'data/news.json'
$outFile = Join-Path $root 'data/tu-doanh.json'
$utf8 = New-Object System.Text.UTF8Encoding $false

$store = [ordered]@{ source = 'CafeF'; updated = ''; sessions = [ordered]@{} }
if (Test-Path $outFile) {
  $old = [System.IO.File]::ReadAllText($outFile, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
  foreach ($p in $old.sessions.PSObject.Properties) { $store.sessions[$p.Name] = $p.Value }
}
$seen = @($store.sessions.Values | ForEach-Object { $_.link })

$news = [System.IO.File]::ReadAllText($newsFile, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
$cut = [DateTime]::UtcNow.AddDays(-4)
function Get-Utc($d) {
  if ($d -is [datetime]) { return $d.ToUniversalTime() }
  return [DateTime]::Parse([string]$d, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal)
}
$cands = @($news.items | Where-Object {
  $_.link -match 'cafef\.vn' -and $_.title -match '(?i)tự doanh' -and $seen -notcontains $_.link -and
  (-not $_.date -or (Get-Utc $_.date) -gt $cut)
} | Select-Object -First 4)

function N([string]$s) { return [double]::Parse(($s -replace '\.', '' -replace ',', '.' -replace '\+', ''), [Globalization.CultureInfo]::InvariantCulture) }

$added = 0
foreach ($it in $cands) {
  try {
    Start-Sleep -Seconds 2
    $r = Invoke-WebRequest $it.link -UseBasicParsing -UserAgent 'Mozilla/5.0 (compatible; DieuLinhTaiChinh/1.0)' -TimeoutSec 30
    $html = [System.Text.Encoding]::UTF8.GetString($r.RawContentStream.ToArray())
    $txt = $html -replace '(?s)<script.*?</script>', ' ' -replace '(?s)<style.*?</style>', ' ' -replace '<[^>]+>', ' '
    $txt = [System.Net.WebUtility]::HtmlDecode($txt) -replace '\s+', ' '

    # Ngày phiên và tổng ròng
    $m = [regex]::Match($txt, 'Top 10 mua ròng và bán ròng · HoSE (\d{2})/(\d{2})/(\d{4})')
    if (-not $m.Success) { Write-Host "Bỏ qua (không có bảng top 10): $($it.title)"; continue }
    $date = "$($m.Groups[3].Value)-$($m.Groups[2].Value)-$($m.Groups[1].Value)"
    $t = [regex]::Match($txt, 'Tự doanh (mua|bán) ròng ([\d\.,]+) tỷ đồng Top 10')
    $net = $null
    if ($t.Success) { $net = (N $t.Groups[2].Value) * $(if ($t.Groups[1].Value -eq 'bán') { -1 } else { 1 }) }

    # Từng mã, gồm cả chứng chỉ quỹ ETF (E1VFVN30, FUEVFVND...): "TCB TCB Ngân hàng Techcombank Mua ròng: +18,35 tỷ đồng"
    $buy = New-Object System.Collections.Generic.List[object]; $sell = New-Object System.Collections.Generic.List[object]
    foreach ($x in [regex]::Matches($txt, '\b([A-Z][A-Z0-9]{2,11}) \1 [^:]{0,80}? (Mua|Bán) ròng: ([+-]?[\d\.,]+) tỷ đồng')) {
      $v = [Math]::Round((N $x.Groups[3].Value), 2)
      if ($x.Groups[2].Value -eq 'Mua') { if (-not ($buy | Where-Object { $_.code -eq $x.Groups[1].Value })) { $buy.Add([ordered]@{ code = $x.Groups[1].Value; v = [Math]::Abs($v) }) } }
      else { if (-not ($sell | Where-Object { $_.code -eq $x.Groups[1].Value })) { $sell.Add([ordered]@{ code = $x.Groups[1].Value; v = -[Math]::Abs($v) }) } }
    }
    if (-not $buy.Count -and -not $sell.Count) { Write-Host "Bỏ qua (không tách được mã): $($it.title)"; continue }
    $store.sessions[$date] = [ordered]@{
      date = $date; net = $net
      topBuy = @($buy | Sort-Object { $_.v } -Descending)
      topSell = @($sell | Sort-Object { $_.v })
      title = $it.title; link = $it.link
    }
    $added++
    Write-Host ("Tự doanh {0}: ròng {1} tỷ, {2} mã mua, {3} mã bán" -f $date, $net, $buy.Count, $sell.Count)
  } catch { Write-Warning "Không đọc được bài $($it.link): $($_.Exception.Message)" }
}

# Giữ 30 phiên gần nhất
$keep = [ordered]@{}
foreach ($k in @($store.sessions.Keys | Sort-Object -Descending | Select-Object -First 30 | Sort-Object)) { $keep[$k] = $store.sessions[$k] }
$store.sessions = $keep
if ($added -or -not (Test-Path $outFile)) {
  $store.updated = [DateTimeOffset]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
  [System.IO.File]::WriteAllText($outFile, ($store | ConvertTo-Json -Depth 6), $utf8)
}
Write-Host "Đã có số tự doanh theo mã của $($store.sessions.Count) phiên (mới thêm $added)."
