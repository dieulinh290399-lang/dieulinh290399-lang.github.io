# Danh sách báo cáo nghiên cứu của VIS Rating (visrating.com/nghien-cuu) về trái phiếu và ngân hàng -> data/bao-cao.json
# Chỉ lưu tiêu đề, tóm tắt ngắn, ngày, loại, ngành và link về bài gốc trên VIS Rating.
# Lịch sự với nguồn: tối đa 6 giờ chạy 1 lần, chỉ đọc trang đầu; lần đầu (chưa có file) đọc lần lượt các trang cũ, nghỉ 2 giây/trang.
param([switch]$Force, [int]$MaxPages = 20)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$outFile = Join-Path $root 'data/bao-cao.json'
$ua = 'Mozilla/5.0 (DieuLinhTaiChinh research list; few times a day)'

$old = $null
if (Test-Path $outFile) { $old = [System.IO.File]::ReadAllText($outFile, [System.Text.Encoding]::UTF8) | ConvertFrom-Json }
if (-not $Force -and $old -and $old.updated) {
  $upd = if ($old.updated -is [datetime]) { [DateTimeOffset]$old.updated.ToUniversalTime() } else { [DateTimeOffset]::Parse([string]$old.updated) }
  if (([DateTimeOffset]::UtcNow - $upd).TotalHours -lt 6) { Write-Host 'Danh sách báo cáo vừa cập nhật, bỏ qua.'; exit 0 }
}

function Get-Text([string]$h) { return ([System.Net.WebUtility]::HtmlDecode(([regex]::Replace($h, '<[^>]+>', ' '))) -replace '\s+', ' ').Trim() }
function Read-Page([int]$n) {
  $url = 'https://visrating.com/nghien-cuu' + $(if ($n -gt 1) { "?page=$n" } else { '' })
  $r = Invoke-WebRequest $url -UseBasicParsing -TimeoutSec 40 -UserAgent $ua
  $h = [System.Text.Encoding]::UTF8.GetString($r.RawContentStream.ToArray())
  $rows = New-Object System.Collections.Generic.List[object]
  foreach ($m in [regex]::Matches($h, '<div class="rs-table-row">(.*?)</div>\s*(?=<div class="rs-table-row">|</div>)', 'Singleline')) {
    $b = $m.Groups[1].Value
    $date = ([regex]::Match($b, 'rs-cell-date">\s*(\d{2})/(\d{2})/(\d{4})'))
    $link = ([regex]::Match($b, '<a href="(https://visrating\.com/nghien-cuu/[^"]+)"')).Groups[1].Value
    $title = Get-Text ([regex]::Match($b, '<strong>(.*?)</strong>', 'Singleline')).Groups[1].Value
    $sum = Get-Text ([regex]::Match($b, '</strong>\s*<span>(.*?)</span>', 'Singleline')).Groups[1].Value
    $type = Get-Text ([regex]::Match($b, 'rs-type-badge">(.*?)</span>', 'Singleline')).Groups[1].Value
    $sector = Get-Text ([regex]::Match($b, 'rs-cell-sector">\s*<span>(.*?)</span>', 'Singleline')).Groups[1].Value
    $en = ([regex]::Match($b, 'href="(https://visrating\.com/research/[^"]+)"')).Groups[1].Value
    if (-not $date.Success -or -not $link -or -not $title) { continue }
    if ($sum.Length -gt 260) { $sum = $sum.Substring(0, 257).TrimEnd() + '…' }
    $rows.Add([ordered]@{
      date = "$($date.Groups[3].Value)-$($date.Groups[2].Value)-$($date.Groups[1].Value)"
      title = $title; summary = $sum; type = $type; sector = $sector; link = $link; en = $en
    })
  }
  return ,$rows
}
# Chỉ giữ báo cáo liên quan trái phiếu hoặc ngân hàng
function Test-Topic($x) { return ("$($x.sector) $($x.type) $($x.title)" -match '(?i)trái phiếu|ngân hàng|tín dụng|TCTD') }

$byLink = [ordered]@{}
if ($old -and $old.items) { foreach ($x in $old.items) { $byLink[[string]$x.link] = $x } }
$pages = if ($old -and $old.items -and @($old.items).Count) { 1 } else { $MaxPages }
$added = 0
for ($n = 1; $n -le $pages; $n++) {
  if ($n -gt 1) { Start-Sleep -Seconds 2 }
  try { $rows = Read-Page $n } catch { Write-Warning "Trang $n : $($_.Exception.Message)"; break }
  if (-not $rows.Count) { break }
  foreach ($x in $rows) { if ((Test-Topic $x) -and -not $byLink.Contains($x.link)) { $byLink[$x.link] = $x; $added++ } }
  Write-Host "OK  trang $n ($($rows.Count) báo cáo)"
}
$items = @($byLink.Values | Sort-Object { [string]$_.date } -Descending | Select-Object -First 400)
$out = [ordered]@{ updated = [DateTimeOffset]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ'); source = 'VIS Rating'; sourceUrl = 'https://visrating.com/nghien-cuu'; items = $items }
[System.IO.File]::WriteAllText($outFile, ($out | ConvertTo-Json -Depth 4), (New-Object System.Text.UTF8Encoding $false))
Write-Host "Đã ghi $($items.Count) báo cáo trái phiếu / ngân hàng (mới thêm $added)."
