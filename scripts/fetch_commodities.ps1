# Giá hàng hóa trong nước và thế giới -> data/hang-hoa.json
# - dulieukinhte.com (giấy phép CC BY 4.0): trang công khai chỉ hiện khoảng 30 kỳ gần nhất, nên mỗi lần chạy
#   ta GỘP số mới vào lịch sử đã lưu; lịch sử dài dần theo thời gian (không tải phần lịch sử trả phí).
# - Drewry World Container Index: đọc số trong bài cập nhật hằng tuần trên trang công khai của Drewry.
# Lịch sự với nguồn: chạy tối đa vài lần/ngày, mỗi trang tải 1 lần, nghỉ 2 giây giữa các trang (Drewry 10 giây).
param([switch]$Force)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$cfg = [System.IO.File]::ReadAllText((Join-Path $root 'data/hang-hoa-nguon.json'), [System.Text.Encoding]::UTF8) | ConvertFrom-Json
$outFile = Join-Path $root 'data/hang-hoa.json'
$site = 'https://dulieukinhte.com/du-lieu/'
$ua = 'Mozilla/5.0 (DieuLinhTaiChinh commodity digest; few times a day)'
$maxPoints = 800

# Không chạy lại nếu vừa cập nhật trong 3 giờ qua
$old = $null
if (Test-Path $outFile) { $old = [System.IO.File]::ReadAllText($outFile, [System.Text.Encoding]::UTF8) | ConvertFrom-Json }
if (-not $Force -and $old -and $old.updated -and -not $old.sample) {
  $upd = if ($old.updated -is [datetime]) { [DateTimeOffset]$old.updated.ToUniversalTime() } else { [DateTimeOffset]::Parse([string]$old.updated) }
  $age = [DateTimeOffset]::UtcNow - $upd
  if ($age.TotalHours -lt 3) { Write-Host 'Giá hàng hóa vừa cập nhật, bỏ qua.'; exit 0 }
}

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
  $t = [regex]::Replace($t, '<span class="kid-count".*?</span>', '', 'Singleline')
  $t = [regex]::Replace($t, '<[^>]+>', '')
  return ([System.Net.WebUtility]::HtmlDecode($t) -replace '\s+', ' ').Trim()
}
function Get-RowName([string]$s) { return ($s -replace '(?<=[^\s\d])\d+$', '').Trim() }
function Get-Iso([string]$p) {   # 14-12-2026 -> 2026-12-14
  if ($p -match '^(\d{1,2})-(\d{1,2})-(\d{4})$') { return '{0}-{1:00}-{2:00}' -f $Matches[3], [int]$Matches[2], [int]$Matches[1] }
  return $null
}

# ---------- đọc các trang dulieukinhte ----------
$tables = @{}
foreach ($p in @($cfg.items | Where-Object { $_.page } | ForEach-Object { $_.page } | Select-Object -Unique)) {
  Start-Sleep -Seconds 2
  try {
    $resp = Invoke-WebRequest -Uri ($site + $p) -UseBasicParsing -TimeoutSec 40 -UserAgent $ua
    $h = [System.Text.Encoding]::UTF8.GetString($resp.RawContentStream.ToArray())
    $i = $h.IndexOf('<table'); $e = $h.IndexOf('</table>', [Math]::Max($i, 0))
    if ($i -lt 0 -or $e -lt 0) { Write-Warning "Không thấy bảng ở $p"; continue }
    $trs = [regex]::Matches($h.Substring($i, $e - $i), '<tr[^>]*>(.*?)</tr>', 'Singleline')
    $hdr = [string[]]@([regex]::Matches($trs[0].Groups[1].Value, '<t[hd][^>]*>(.*?)</t[hd]>', 'Singleline') | ForEach-Object { Get-CellText $_.Groups[1].Value })
    $nameIdx = [Array]::IndexOf($hdr, 'Chỉ tiêu'); if ($nameIdx -lt 0) { $nameIdx = 1 }
    # Dòng có số đếm mục con dính cuối tên (vd "Vàng miếng SJC2"): dựng cây cha - con
    $rows = New-Object System.Collections.Generic.List[object]
    $stack = New-Object System.Collections.Generic.List[object]
    for ($k = 1; $k -lt $trs.Count; $k++) {
      $raw = [regex]::Matches($trs[$k].Groups[1].Value, '<t[hd][^>]*>(.*?)</t[hd]>', 'Singleline')
      $cells = [string[]]@($raw | ForEach-Object { Get-CellText $_.Groups[1].Value })
      $rawName = [System.Net.WebUtility]::HtmlDecode(([regex]::Replace($raw[$nameIdx].Groups[1].Value, '<[^>]+>', ''))) -replace '\s+', ' '
      $rawName = $rawName.Trim()
      # Số mục con nằm trong thẻ <span class="kid-count">; dùng thẻ đó nếu có (tên như "Vùng 1" + "10" không bị dính)
      $kc = [regex]::Match($raw[$nameIdx].Groups[1].Value, '<span class="kid-count"[^>]*>(\d+)</span>')
      if ($kc.Success) { $kids = [int]$kc.Groups[1].Value; $name = $cells[$nameIdx] }
      else { $name = Get-RowName $rawName; $kids = 0; $mk = [regex]::Match($rawName, '(?<=[^\s\d])(\d+)$'); if ($mk.Success) { $kids = [int]$mk.Groups[1].Value } }
      $parent = if ($stack.Count) { $stack[$stack.Count - 1].name } else { '' }
      $pts = New-Object System.Collections.Generic.List[object]
      for ($c = $nameIdx + 1; $c -lt $hdr.Count -and $c -lt $cells.Count; $c++) {
        $d = Get-Iso $hdr[$c]; $v = ConvertTo-Num $cells[$c]
        if ($d -and $v -ne $null) { $pts.Add([pscustomobject]@{ d = $d; v = $v }) }
      }
      $rows.Add([pscustomobject]@{ name = $name; parent = $parent; level = $stack.Count; kids = $kids; pts = $pts })
      if ($stack.Count) { $stack[$stack.Count - 1].left-- }
      while ($stack.Count -and $stack[$stack.Count - 1].left -le 0) { $stack.RemoveAt($stack.Count - 1) }
      if ($kids -gt 0) { $stack.Add([pscustomobject]@{ name = $name; left = $kids }) }
    }
    $tables[$p] = $rows
    Write-Host "OK  $p ($($rows.Count) dòng)"
  } catch { Write-Warning "LỖI $p : $($_.Exception.Message)" }
}

# ---------- Drewry WCI (số tuần mới nhất trong bài cập nhật) ----------
$wci = $null
if (@($cfg.items | Where-Object { $_.source -eq 'drewry' }).Count) {
  try {
    Start-Sleep -Seconds 10
    $r = Invoke-WebRequest 'https://www.drewry.co.uk/supply-chain-advisors/world-container-index-assessed-by-drewry' -UseBasicParsing -TimeoutSec 40 -UserAgent $ua
    $txt = [System.Net.WebUtility]::HtmlDecode(([regex]::Replace([System.Text.Encoding]::UTF8.GetString($r.RawContentStream.ToArray()), '<[^>]+>', ' '))) -replace '\s+', ' '
    $md = [regex]::Match($txt, 'assessment for \w+, (\d{1,2}) (\w{3})\w* (\d{4})')
    $mv = [regex]::Match($txt, 'World Container Index \(WCI\)[^$]{0,160}?\$([\d,]+) per 40ft')
    if ($md.Success -and $mv.Success) {
      $dt = [datetime]::ParseExact("$($md.Groups[1].Value) $($md.Groups[2].Value) $($md.Groups[3].Value)", 'd MMM yyyy', [Globalization.CultureInfo]::InvariantCulture)
      $wci = [pscustomobject]@{ d = $dt.ToString('yyyy-MM-dd'); v = [double]($mv.Groups[1].Value -replace ',', '') }
      Write-Host "OK  Drewry WCI $($wci.d): $($wci.v)"
    } else { Write-Warning 'Không đọc được số WCI trên trang Drewry' }
  } catch { Write-Warning "LỖI Drewry: $($_.Exception.Message)" }
}

# ---------- ghép từng mặt hàng + gộp lịch sử cũ ----------
$oldById = @{}
if ($old -and -not $old.sample) { foreach ($o in $old.items) { $oldById[$o.id] = $o } }
$items = New-Object System.Collections.Generic.List[object]
foreach ($it in $cfg.items) {
  $new = @()
  $srcName = 'Dữ Liệu Kinh Tế'; $srcUrl = ''
  if ($it.source -eq 'drewry') {
    $srcName = 'Drewry'; $srcUrl = 'https://www.drewry.co.uk/supply-chain-advisors/world-container-index-assessed-by-drewry'
    if ($wci) { $new = @($wci) }
  } else {
    $srcUrl = $site + $it.page
    $rows = $tables[$it.page]
    if ($rows) {
      if ($it.agg -eq 'avg') {
        # Trung bình các dòng lá (tỉnh/thành) theo từng ngày
        $by = @{}
        foreach ($r in ($rows | Where-Object { $_.kids -eq 0 })) { foreach ($pt in $r.pts) { if (-not $by.ContainsKey($pt.d)) { $by[$pt.d] = New-Object System.Collections.Generic.List[double] }; $by[$pt.d].Add($pt.v) } }
        $new = @($by.Keys | ForEach-Object { [pscustomobject]@{ d = $_; v = ($by[$_] | Measure-Object -Average).Average } })
      } else {
        $row = $rows | Where-Object { $_.name -eq $it.row -and (-not $it.parent -or $_.parent -eq $it.parent) } | Select-Object -First 1
        if ($row) { $new = $row.pts.ToArray() } else { Write-Warning "Không thấy dòng '$($it.row)' ở $($it.page)" }
      }
    }
  }
  $scale = if ($it.scale) { [double]$it.scale } else { 1.0 }
  $map = [ordered]@{}
  if ($oldById.ContainsKey($it.id)) { foreach ($pt in $oldById[$it.id].history) { $dk = if ($pt.d -is [datetime]) { $pt.d.ToString("yyyy-MM-dd") } else { [string]$pt.d }; $map[$dk] = [double]$pt.v } }
  foreach ($pt in $new) { $map[$pt.d] = [Math]::Round($pt.v / $scale, 4) }
  $hist = @($map.Keys | Sort-Object | ForEach-Object { [ordered]@{ d = $_; v = $map[$_] } })
  if ($hist.Count -gt $maxPoints) { $hist = $hist[($hist.Count - $maxPoints)..($hist.Count - 1)] }
  if (-not $hist.Count) { Write-Warning "Chưa có số cho $($it.id)"; continue }
  $items.Add([ordered]@{
    id = $it.id; scope = $it.scope; name = $it.name; unit = $it.unit; decimals = [int]$it.decimals
    source = $srcName; sourceUrl = $srcUrl; kw = @($it.kw); history = $hist
  })
}
if ($items.Count -lt 5) { throw "Chỉ lấy được $($items.Count) mặt hàng, giữ nguyên dữ liệu cũ" }

$out = [ordered]@{
  updated = [DateTimeOffset]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
  note = 'Giá hàng hóa. Lịch sử được lưu dần từ ngày bắt đầu theo dõi.'
  items = $items.ToArray()
}
[System.IO.File]::WriteAllText($outFile, ($out | ConvertTo-Json -Depth 6 -Compress), (New-Object System.Text.UTF8Encoding $false))
Write-Host "Đã ghi $($items.Count)/$(@($cfg.items).Count) mặt hàng vào data/hang-hoa.json"
