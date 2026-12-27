# Lịch chia cổ tức, phát hành thêm theo tuần (thứ 2 - thứ 6) -> data/co-tuc.json
# Nguồn: bài tổng hợp "Cổ tức tuần dd-dd/mm" của Vietstock (RSS chuyên mục Cổ tức), đăng cuối tuần cho tuần kế tiếp.
# Đọc bảng trong bài (cổ tức tiền, cổ phiếu, quyền mua nếu có) và các câu nêu cổ tức cổ phiếu / phát hành thêm.
# Mỗi bài chỉ đọc một lần; tối đa 3 giờ chạy 1 lần.
param([switch]$Force)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$outFile = Join-Path $root 'data/co-tuc.json'
$ua = 'Mozilla/5.0 (compatible; DieuLinhTaiChinh/1.0)'

$store = [ordered]@{ updated = ''; source = 'Vietstock'; weeks = [ordered]@{} }
if (Test-Path $outFile) {
  $old = [System.IO.File]::ReadAllText($outFile, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
  foreach ($p in $old.weeks.PSObject.Properties) { $store.weeks[$p.Name] = $p.Value }
  if (-not $Force -and $old.updated) {
    $upd = if ($old.updated -is [datetime]) { [DateTimeOffset]$old.updated.ToUniversalTime() } else { [DateTimeOffset]::Parse([string]$old.updated) }
    if (([DateTimeOffset]::UtcNow - $upd).TotalHours -lt 3) { Write-Host 'Lịch cổ tức vừa cập nhật, bỏ qua.'; exit 0 }
  }
}
$seen = @($store.weeks.Values | ForEach-Object { [string]$_.link })

function Get-Text([string]$h) { return ([System.Net.WebUtility]::HtmlDecode(([regex]::Replace($h, '<[^>]+>', ' '))) -replace '\s+', ' ').Trim() }
function Get-Iso([string]$d) { if ($d -match '(\d{1,2})/(\d{1,2})/(\d{4})') { return '{0}-{1:00}-{2:00}' -f $Matches[3], [int]$Matches[2], [int]$Matches[1] }; return '' }
function Get-Num([string]$s) { $s = $s -replace '%', '' -replace ',', '.'; $v = 0.0; if ([double]::TryParse($s.Trim(), [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$v)) { return $v }; return $null }
function Format-Vnd([double]$v) { return ([Math]::Round($v)).ToString('#,##0', [Globalization.CultureInfo]::InvariantCulture) }
# "Đợt 1/2026" -> "đợt 1/2026"; "2026" -> "năm 2026"; "Bằng tiền" -> ""
function Get-Period([string]$s) {
  $s = $s.Trim()
  if ($s -match '^(?i)đợt\s*(.+)$') { return 'đợt ' + $Matches[1] }
  if ($s -match '^\d{4}$') { return 'năm ' + $s }
  if ($s -match '^(?i)(còn lại|bổ sung)') { return $s.ToLowerInvariant() }
  return ''
}

# RSS chuyên mục Cổ tức
$rss = Invoke-WebRequest 'https://vietstock.vn/738/doanh-nghiep/co-tuc.rss' -UseBasicParsing -TimeoutSec 30 -UserAgent $ua
[xml]$x = [System.Text.Encoding]::UTF8.GetString($rss.RawContentStream.ToArray())
$cands = @($x.rss.channel.item | ForEach-Object {
  $t = ([string]$_.title).Trim(); $l = ([string]$_.link).Trim()
  $m = [regex]::Match($t, '(?i)^(?:Cổ tức\s+)?tuần\s+(\d{1,2})(?:/(\d{1,2}))?\s*-\s*(\d{1,2})/(\d{1,2})(?:/(\d{4}))?')
  # Tiêu đề không ghi ngày ("... tuần cuối năm 2026?") hoặc bài đăng cuối tuần: vẫn mở ra xem, lấy ngày trong nội dung
  $pd = [DateTimeOffset]::MinValue; $weekend = $false
  if ([DateTimeOffset]::TryParse((([string]$_.pubDate) -replace '([+-]\d{2})(\d{2})$', '$1:$2'), [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$pd)) { $weekend = $pd.DayOfWeek -in 'Saturday', 'Sunday' }
  if (($m.Success -or $t -match '(?i)(?<!\p{L})tuần(?!\p{L})' -or $weekend) -and $seen -notcontains $l) { [pscustomobject]@{ title = $t; link = $l; m = $m; pub = [string]$_.pubDate } }
})

$added = 0
foreach ($c in $cands) {
  try {
    Start-Sleep -Seconds 2
    $r = Invoke-WebRequest $c.link -UseBasicParsing -TimeoutSec 40 -UserAgent $ua
    $html = [System.Text.Encoding]::UTF8.GetString($r.RawContentStream.ToArray())
    $i = $html.IndexOf('id="vst_detail"'); if ($i -lt 0) { Write-Host "Bỏ qua (không thấy nội dung): $($c.title)"; continue }
    $body = $html.Substring($i, [Math]::Min(150000, $html.Length - $i))
    $foot = [regex]::Match($body, '(?s) - \d{1,2}:\d{2} \d{1,2}/\d{1,2}/\d{4}'); if ($foot.Success) { $body = $body.Substring(0, $foot.Index) }

    # Tuần: ngày trong tiêu đề, không có thì trong bài ("tuần 28-31/12/2026", "tuần cuối cùng của năm 2026 (28-31/12)")
    $wm = $c.m
    if (-not $wm.Success) { $wm = [regex]::Match((Get-Text $body), '(?i)(?<!\p{L})tuần[^.]{0,40}?(\d{1,2})(?:/(\d{1,2})(?:/\d{4})?)?\s*[-–]\s*(\d{1,2})/(\d{1,2})(?:/(\d{4}))?') }
    if (-not $wm.Success) { Write-Host "Bỏ qua (không phải lịch tuần): $($c.title)"; continue }
    $toM = [int]$wm.Groups[4].Value; $fromM = if ($wm.Groups[2].Success) { [int]$wm.Groups[2].Value } else { $toM }
    $pubY = if ($c.pub -match '(20\d{2})') { [int]$Matches[1] } else { (Get-Date).Year }
    $year = if ($fromM -gt $toM) { $pubY + 1 } else { $pubY }
    if ($wm.Groups[5].Success) { $year = [int]$wm.Groups[5].Value }
    elseif ($body -match 'tuần\s+\d{1,2}(?:/\d{1,2})?-\d{1,2}/\d{1,2}/(\d{4})') { $year = [int]$Matches[1] }
    $fromY = if ($fromM -gt $toM) { $year - 1 } else { $year }
    $from = Get-Date -Year $fromY -Month $fromM -Day ([int]$wm.Groups[1].Value)
    $to = Get-Date -Year $year -Month $toM -Day ([int]$wm.Groups[3].Value)
    if (($to - $from).TotalDays -gt 7 -or ($to - $from).TotalDays -lt 0) { Write-Host "Bỏ qua (không phải lịch tuần): $($c.title)"; continue }
    $wk = $from.ToString('yyyy-MM-dd')

    $rows = New-Object System.Collections.Generic.List[object]
    # 1) Bảng trong bài
    foreach ($tm in [regex]::Matches($body, '(?s)<table.*?</table>')) {
      $tbl = $tm.Value
      $trs = @([regex]::Matches($tbl, '(?s)<tr[^>]*>(.*?)</tr>') | ForEach-Object { , @([regex]::Matches($_.Groups[1].Value, '(?s)<t[dh][^>]*>(.*?)</t[dh]>') | ForEach-Object { Get-Text $_.Groups[1].Value }) })
      $hi = -1; for ($k = 0; $k -lt $trs.Count; $k++) { if (($trs[$k] -join '|') -match 'Mã CK' -and ($trs[$k] -join '|') -match 'GDKHQ') { $hi = $k; break } }
      if ($hi -lt 0) { continue }
      $hdr = $trs[$hi]
      $col = @{}; for ($k = 0; $k -lt $hdr.Count; $k++) { $col[$hdr[$k]] = $k }
      $ix = { param($pat) foreach ($kk in $col.Keys) { if ($kk -match $pat) { return $col[$kk] } }; return -1 }
      $cSym = & $ix 'Mã CK'; $cEx = & $ix 'GDKHQ'; $cPay = & $ix 'thực hiện'; $cRate = & $ix 'Tỷ lệ'; $cCont = & $ix 'Nội dung'; $cPrice = & $ix 'Giá'; $cEx2 = & $ix 'Sàn'
      # Loại bảng: đọc chú thích ngay trước bảng
      $cap = Get-Text $body.Substring([Math]::Max(0, $tm.Index - 600), [Math]::Min(600, $tm.Index))
      $cap = ($cap -split '(?<=[\.:])\s+')[-1]
      $kind = if ($cap -match '(?i)quyền mua|phát hành thêm') { 'rights' } elseif ($cap -match '(?i)cổ phiếu') { 'stock' } else { 'cash' }
      $capT = Get-Text ([regex]::Match($tbl, '(?s)<tr[^>]*>(.*?)</tr>').Groups[1].Value)
      if ($capT -match '(?i)quyền mua|phát hành thêm') { $kind = 'rights' } elseif ($capT -match '(?i)bằng cổ phiếu') { $kind = 'stock' } elseif ($capT -match '(?i)bằng tiền') { $kind = 'cash' }
      for ($k = $hi + 1; $k -lt $trs.Count; $k++) {
        $row = $trs[$k]
        if ($row.Count -le $cEx -or $cSym -lt 0) { continue }
        $sym = ($row[$cSym] -replace '[^A-Z0-9]', ''); if ($sym.Length -lt 3) { continue }
        $ex = Get-Iso $row[$cEx]; if (-not $ex) { continue }
        $pay = if ($cPay -ge 0 -and $row.Count -gt $cPay) { Get-Iso $row[$cPay] } else { '' }
        $rateS = if ($cRate -ge 0 -and $row.Count -gt $cRate) { $row[$cRate] } else { '' }
        $period = if ($cCont -ge 0 -and $row.Count -gt $cCont) { Get-Period $row[$cCont] } else { '' }
        $rate = Get-Num $rateS
        $text = switch ($kind) {
          'cash' { 'Trả cổ tức ' + $(if ($period) { $period + ' ' } else { '' }) + 'bằng tiền' + $(if ($rate -ne $null) { ', ' + (Format-Vnd ($rate * 100)) + ' đồng/CP' } else { '' }) }
          'stock' { 'Trả cổ tức ' + $(if ($period) { $period + ' ' } else { '' }) + 'bằng cổ phiếu' + $(if ($rate -ne $null) { ', tỷ lệ 100:' + $rate.ToString([Globalization.CultureInfo]::InvariantCulture) } else { '' }) }
          default { 'Thực hiện quyền mua cổ phiếu phát hành thêm' + $(if ($rate -ne $null) { ', tỷ lệ 100:' + $rate.ToString([Globalization.CultureInfo]::InvariantCulture) } else { '' }) + $(if ($cPrice -ge 0 -and $row.Count -gt $cPrice -and $row[$cPrice]) { ', giá ' + $row[$cPrice] + ' đồng/CP' } else { '' }) }
        }
        $rows.Add([ordered]@{ sym = $sym; ex = $ex; pay = $pay; text = $text; kind = $kind; exch = $(if ($cEx2 -ge 0 -and $row.Count -gt $cEx2) { $row[$cEx2] } else { '' }) })
      }
    }
    # 2) Câu văn: cổ tức cổ phiếu / phát hành thêm, vd "CMG sẽ chốt quyền chi trả ... tỷ lệ 10% (100 cp nhận 10 cp mới)... Ngày giao dịch không hưởng quyền là 23/12/2026."
    $txt = Get-Text ($body -replace '(?s)<table.*?</table>', ' ')
    foreach ($pm in [regex]::Matches($txt, '(?<![\p{L}\d])([A-Z][A-Z0-9]{2})(?![\p{L}\d])[^.]{0,160}?\((\d+)\s*cp nhận\s*([\d.,]+)\s*cp(?: mới)?\)(?:[^.]|\.\d)*\.\s*(?:[^.]{0,80}?)Ngày giao dịch không hưởng quyền (?:là |vào )?(?:ngày )?(\d{1,2}/\d{1,2}(?:/\d{4})?)')) {
      $sym = $pm.Groups[1].Value
      $exS = $pm.Groups[4].Value; if ($exS -notmatch '/\d{4}$') { $exS += '/' + $year }
      $ex = Get-Iso $exS
      if (@($rows | Where-Object { $_.sym -eq $sym -and $_.kind -ne 'cash' }).Count) { continue }
      $ratio = '{0}:{1}' -f $pm.Groups[2].Value, ($pm.Groups[3].Value -replace ',', '.')
      # "trả cổ tức bằng cổ phiếu ..., tương ứng phát hành thêm 144.9 triệu cp" vẫn là cổ tức, không phải quyền mua
      # Xét cả phần đầu câu đứng trước mã ("chia cổ tức bằng cổ phiếu là BCM, ...")
      $pre = $txt.Substring([Math]::Max(0, $pm.Index - 200), [Math]::Min(200, $pm.Index)); $pre = ($pre -split '\.\s')[-1]
      $ctx = $pre + $pm.Value
      $isRights = ($ctx -match '(?i)quyền mua|giá \d') -or ($ctx -match '(?i)phát hành thêm' -and $ctx -notmatch '(?i)cổ tức|cổ phiếu thưởng')
      $text = if ($isRights) { 'Thực hiện quyền mua cổ phiếu phát hành thêm, tỷ lệ ' + $ratio } else { 'Trả cổ tức bằng cổ phiếu, tỷ lệ ' + $ratio }
      $rows.Add([ordered]@{ sym = $sym; ex = $ex; pay = ''; text = $text; kind = $(if ($isRights) { 'rights' } else { 'stock' }); exch = '' })
    }
    # Chỉ nhận khi có sự kiện nằm đúng trong tuần
    $inWk = @($rows | Where-Object { $_.ex -ge $wk -and $_.ex -le $to.ToString('yyyy-MM-dd') })
    if ($rows.Count -and -not $inWk.Count) { Write-Host "Bỏ qua (ngày không khớp tuần): $($c.title)"; continue }
    if (-not $rows.Count) { Write-Host "Bỏ qua (không đọc được lịch): $($c.title)"; continue }
    $store.weeks[$wk] = [ordered]@{ from = $wk; to = $to.ToString('yyyy-MM-dd'); title = $c.title; link = $c.link; rows = @($rows | Sort-Object { $_.ex } -Descending) }
    $added++
    Write-Host ("Tuần {0} -> {1}: {2} sự kiện ({3})" -f $wk, $to.ToString('yyyy-MM-dd'), $rows.Count, $c.title)
  } catch { Write-Warning "Không đọc được bài $($c.link): $($_.Exception.Message)" }
}

$keep = [ordered]@{}
foreach ($k in @($store.weeks.Keys | Sort-Object -Descending | Select-Object -First 26 | Sort-Object)) { $keep[$k] = $store.weeks[$k] }
$store.weeks = $keep
$store.updated = [DateTimeOffset]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
[System.IO.File]::WriteAllText($outFile, ($store | ConvertTo-Json -Depth 6), (New-Object System.Text.UTF8Encoding $false))
Write-Host "Lịch cổ tức: $($store.weeks.Count) tuần (mới thêm $added)."
