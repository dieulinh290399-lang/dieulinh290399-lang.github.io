# Lấy chỉ số thị trường từ khung "Chỉ số thị trường" công khai trên vietstock.vn, ghi vào data/chi-so.json
# Gồm VN-Index, VN30, Large Cap, Mid Cap, Small Cap. Lưu thêm giá đóng cửa từng ngày để vẽ biểu đồ.

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$outFile = Join-Path $root 'data/chi-so.json'
$url = 'https://vietstock.vn/_Partials/GetTopViewedIndexNew?topCount=10'
$wanted = [ordered]@{ VNIndex = 'VN-Index'; VN30 = 'VN30'; LargeCap = 'Largecap'; MidCap = 'Midcap'; SmallCap = 'Smallcap' }
$keepDays = 60

$resp = Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 20
$raw = [System.Text.Encoding]::UTF8.GetString($resp.RawContentStream.ToArray()) | ConvertFrom-Json

$indices = foreach ($code in $wanted.Keys) {
  $x = $raw | Where-Object { $_.IndexCode -eq $code } | Select-Object -First 1
  if (-not $x) { Write-Warning "Không thấy chỉ số $code"; continue }
  [ordered]@{ code = $code; name = $wanted[$code]; value = [double]$x.LastPrice; change = [double]$x.Change; pct = [double]$x.PerChange }
}
$indices = @($indices)
if ($indices.Count -eq 0) { throw 'Không lấy được chỉ số nào' }

# Lịch sử đóng cửa theo ngày (chỉ ngày giao dịch thứ 2 - thứ 6)
$vnNow = [DateTimeOffset]::UtcNow.ToOffset([TimeSpan]::FromHours(7))
$history = @()
if (Test-Path $outFile) {
  $old = [System.IO.File]::ReadAllText($outFile, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
  foreach ($h in $old.history) {
    $d = if ($h.date -is [datetime]) { $h.date.ToString('yyyy-MM-dd') } else { [string]$h.date }
    $history += [ordered]@{ date = $d; values = $h.values }
  }
}
if ($vnNow.DayOfWeek -ne 'Saturday' -and $vnNow.DayOfWeek -ne 'Sunday' -and $vnNow.Hour -ge 9) {
  $today = $vnNow.ToString('yyyy-MM-dd')
  $vals = [ordered]@{}
  foreach ($i in $indices) { $vals[$i.code] = $i.value }
  $history = @($history | Where-Object { $_.date -ne $today }) + [ordered]@{ date = $today; values = $vals }
}
$history = @($history | Sort-Object { $_.date } | Select-Object -Last $keepDays)

$out = [ordered]@{
  updated = [DateTimeOffset]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
  source  = 'Vietstock'
  indices = $indices
  history = $history
}
[System.IO.File]::WriteAllText($outFile, ($out | ConvertTo-Json -Depth 6), (New-Object System.Text.UTF8Encoding $false))
Write-Host ("Đã cập nhật {0} chỉ số: {1}" -f $indices.Count, (($indices | ForEach-Object { "$($_.name) $($_.value)" }) -join ', '))
