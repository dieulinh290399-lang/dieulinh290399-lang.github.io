# Đọc bảng nhập liệu thị trường (Google Sheets, đã "Xuất bản lên web" dạng CSV) và ghi ra data/thi-truong.json
# Link CSV đặt trong data/config.json, khoá "sheetCsvUrl". Thử với file trên máy: -Path google-sheets/mau-nhap-lieu-thi-truong.csv
# Dòng tiền khối ngoại, tự doanh và thanh khoản được lưu lại theo từng phiên để vẽ biểu đồ 10 phiên.
param([string]$Path)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$outFile = Join-Path $root 'data/thi-truong.json'
$cfgFile = Join-Path $root 'data/config.json'
$keepSessions = 20

if ($Path) {
  $csvText = [System.IO.File]::ReadAllText((Resolve-Path $Path), [System.Text.Encoding]::UTF8)
} else {
  $cfg = [System.IO.File]::ReadAllText($cfgFile, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
  if (-not $cfg.sheetCsvUrl) { Write-Host 'Chưa có link Google Sheets trong data/config.json, bỏ qua.'; exit 0 }
  $resp = Invoke-WebRequest -Uri $cfg.sheetCsvUrl -UseBasicParsing -TimeoutSec 30
  $csvText = [System.Text.Encoding]::UTF8.GetString($resp.RawContentStream.ToArray())
}
$csvText = $csvText.TrimStart([char]0xFEFF)
$rows = @($csvText | ConvertFrom-Csv)
if (-not $rows.Count -or -not ($rows[0].PSObject.Properties.Name -contains 'Muc')) { throw 'Bảng không đúng mẫu: thiếu cột Muc' }

# Đọc số kiểu Việt Nam (14.372 / 3,98) lẫn kiểu Mỹ (14,372 / 3.98)
function ConvertTo-Num([string]$s) {
  $s = ("$s" -replace '[\s%]', '')
  if (-not $s) { return $null }
  if ($s.Contains(',') -and $s.Contains('.')) {
    if ($s.LastIndexOf(',') -gt $s.LastIndexOf('.')) { $s = $s.Replace('.', '').Replace(',', '.') } else { $s = $s.Replace(',', '') }
  } elseif ($s.Contains(',')) {
    if ($s -match '^-?\d{1,3}(,\d{3})+$') { $s = $s.Replace(',', '') } else { $s = $s.Replace(',', '.') }
  } elseif ($s -match '^-?\d{1,3}(\.\d{3})+$') {
    $s = $s.Replace('.', '')
  }
  $v = 0.0
  if ([double]::TryParse($s, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$v)) { return $v }
  Write-Warning "Không đọc được số: '$s'"
  return $null
}
function Get-Rows([string]$key) { @($rows | Where-Object { ([string]$_.Muc).Trim().ToUpperInvariant() -eq $key }) }
function Get-One([string]$key) { $r = Get-Rows $key | Select-Object -First 1; if ($r) { ConvertTo-Num $r.GiaTri } else { $null } }
function Get-Codes([string]$key) { ,@(Get-Rows $key | ForEach-Object { ([string]$_.Ten).Trim() } | Where-Object { $_ }) }
function Get-Top([string]$key) {
  ,@(Get-Rows $key | Where-Object { ([string]$_.Ten).Trim() -and (ConvertTo-Num $_.GiaTri) -ne $null } |
    ForEach-Object { [ordered]@{ code = ([string]$_.Ten).Trim().ToUpperInvariant(); v = (ConvertTo-Num $_.GiaTri) } })
}
function Get-Sectors([string]$key) {
  ,@(Get-Rows $key | Where-Object { ([string]$_.Ten).Trim() -and (ConvertTo-Num $_.GiaTri) -ne $null } |
    ForEach-Object { [ordered]@{ name = ([string]$_.Ten).Trim(); pct = (ConvertTo-Num $_.GiaTri); value = (ConvertTo-Num $_.ThanhKhoan) } })
}

# Ngày phiên
$dRaw = ([string](Get-Rows 'PHIEN' | Select-Object -First 1).GiaTri).Trim()
$date = $null
foreach ($f in 'dd/MM/yyyy', 'd/M/yyyy', 'yyyy-MM-dd', 'dd-MM-yyyy') {
  $tmp = [datetime]::MinValue
  if ([datetime]::TryParseExact($dRaw, $f, [Globalization.CultureInfo]::InvariantCulture, 'None', [ref]$tmp)) { $date = $tmp.ToString('yyyy-MM-dd'); break }
}
if (-not $date) { throw "Ngày phiên không hợp lệ: '$dRaw' (cần dạng dd/mm/yyyy)" }
$tLabel = $date.Substring(8, 2) + '/' + $date.Substring(5, 2)

# Lịch sử cũ (bỏ qua nếu file cũ là dữ liệu minh hoạ)
$old = $null
if (Test-Path $outFile) { $old = [System.IO.File]::ReadAllText($outFile, [System.Text.Encoding]::UTF8) | ConvertFrom-Json }
function Merge-History($oldList, $value) {
  $list = @()
  if ($old -and -not $old.sample -and $oldList) {
    foreach ($h in $oldList) {
      $d = if ($h.date -is [datetime]) { $h.date.ToString('yyyy-MM-dd') } else { [string]$h.date }
      if ($d -and $d -ne $date) { $list += [ordered]@{ date = $d; t = $d.Substring(8, 2) + '/' + $d.Substring(5, 2); v = [double]$h.v } }
    }
  }
  if ($value -ne $null) { $list += [ordered]@{ date = $date; t = $tLabel; v = $value } }
  return ,@($list | Sort-Object { $_.date } | Select-Object -Last $keepSessions)
}

$knNet = Get-One 'KN_RONG'
$tdNet = Get-One 'TD_RONG'
$liq = Get-One 'THANH_KHOAN'

$out = [ordered]@{
  source      = 'Google Sheets'
  updated     = [DateTimeOffset]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
  date        = $date
  liquidity   = [ordered]@{
    value = $liq; vsPrev = (Get-One 'SO_VOI_PHIEN_TRUOC'); putThrough = (Get-One 'THOA_THUAN'); putThroughExchange = 'HSX'
    history = (Merge-History $(if ($old) { $old.liquidity.history }) $liq)
  }
  ma          = @(Get-Rows 'MA' | Where-Object { (ConvertTo-Num $_.GiaTri) -ne $null } | ForEach-Object { [ordered]@{ name = ([string]$_.Ten).Trim(); pct = (ConvertTo-Num $_.GiaTri) } })
  contributors = [ordered]@{ up = (Get-Codes 'KEO_CHI_SO'); down = (Get-Codes 'DE_CHI_SO') }
  foreign     = [ordered]@{ net = $knNet; topBuy = (Get-Top 'KN_MUA'); topSell = (Get-Top 'KN_BAN'); history = (Merge-History $(if ($old) { $old.foreign.history }) $knNet) }
  prop        = [ordered]@{ net = $tdNet; topBuy = (Get-Top 'TD_MUA'); topSell = (Get-Top 'TD_BAN'); history = (Merge-History $(if ($old) { $old.prop.history }) $tdNet) }
  sectorsUp   = (Get-Sectors 'NGANH_TANG')
  sectorsDown = (Get-Sectors 'NGANH_GIAM')
}
[System.IO.File]::WriteAllText($outFile, ($out | ConvertTo-Json -Depth 8), (New-Object System.Text.UTF8Encoding $false))
Write-Host ("Phiên {0}: thanh khoản {1} tỷ, {2} ngành tăng, {3} ngành giảm" -f $date, $liq, $out.sectorsUp.Count, $out.sectorsDown.Count)
