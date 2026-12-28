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
# Bài Vietstock đã đọc nhưng chưa có số tổng: cho đọc lại (bản đọc cũ chưa lấy số tiền)
$seenVs = @($store.sessions.Values | Where-Object { $_.source -ne 'Vietstock' -or $null -ne $_.net } | ForEach-Object { $_.link })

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

    # Ngày phiên và tổng ròng. CafeF có 2 kiểu trình bày:
    #  - "Top 10 mua ròng và bán ròng · HoSE 15/12/2026" ... "Tự doanh bán ròng 201,28 tỷ đồng Top 10"
    #  - "Top cổ phiếu mua/bán ròng của Tự doanh CTCK phiên 16/12" ... "khối tự doanh công ty chứng khoán bán ròng hơn 162 tỷ đồng"
    $year = if ($it.date) { (Get-Utc $it.date).ToString('yyyy') } else { (Get-Date).ToString('yyyy') }
    $date = $null
    $m = [regex]::Match($txt, 'Top 10 mua ròng và bán ròng · HoSE (\d{2})/(\d{2})/(\d{4})')
    if ($m.Success) { $date = "$($m.Groups[3].Value)-$($m.Groups[2].Value)-$($m.Groups[1].Value)" }
    else {
      $m = [regex]::Match($txt, '(?i)Top cổ phiếu mua/bán ròng của Tự doanh CTCK phiên (\d{1,2})/(\d{1,2})(?:/(\d{4}))?')
      if ($m.Success) { $y = if ($m.Groups[3].Success) { $m.Groups[3].Value } else { $year }; $date = '{0}-{1:00}-{2:00}' -f $y, [int]$m.Groups[2].Value, [int]$m.Groups[1].Value }
    }
    if (-not $date) { Write-Host "Bỏ qua (không thấy bảng top mã): $($it.title)"; continue }
    $net = $null
    $t = [regex]::Match($txt, 'Tự doanh (mua|bán) ròng ([\d\.,]+) tỷ đồng Top 10')
    if (-not $t.Success) { $t = [regex]::Match($txt, '(?i)tự doanh công ty chứng khoán (mua|bán) ròng (?:hơn |gần |khoảng |xấp xỉ )?([\d\.,]+) tỷ đồng') }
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
      date = $date; net = $net; source = 'CafeF'
      topBuy = @($buy | Sort-Object { $_.v } -Descending)
      topSell = @($sell | Sort-Object { $_.v })
      title = $it.title; link = $it.link
    }
    $added++
    Write-Host ("Tự doanh {0}: ròng {1} tỷ, {2} mã mua, {3} mã bán" -f $date, $net, $buy.Count, $sell.Count)
  } catch { Write-Warning "Không đọc được bài $($it.link): $($_.Exception.Message)" }
}


# ---------- Dự phòng: bài "Theo dấu dòng tiền cá mập dd/mm" của Vietstock (khi CafeF không đăng bài phiên đó) ----------
# Bài viết dạng văn xuôi: lấy các mã được nêu trong phần nói về tự doanh (trước đoạn khối ngoại),
# xếp vào mua hay bán theo từ khoá gần nhất phía trước mã (mua ròng, gom, giải ngân / bán ròng, rút vốn, xả).
$notCodes = @('CTCK', 'VND', 'USD', 'HOSE', 'HNX', 'ETF', 'TCTD', 'NĐT', 'GDP', 'FILI', 'QUAN', 'UPCOM', 'VNINDEX', 'VN30', 'VN-INDEX')
$vsCands = @($news.items | Where-Object {
  $_.link -match 'vietstock\.vn' -and $_.title -match '(?i)cá mập' -and $_.title -match '(?i)tự doanh' -and $seenVs -notcontains $_.link -and
  (-not $_.date -or (Get-Utc $_.date) -gt $cut)
} | Select-Object -First 4)
foreach ($it in $vsCands) {
  try {
    $md = [regex]::Match($it.title, 'cá mập (\d{1,2})/(\d{1,2})')
    if (-not $md.Success) { continue }
    $year = if ($it.date) { (Get-Utc $it.date).ToString('yyyy') } else { (Get-Date).ToString('yyyy') }
    $date = '{0}-{1:00}-{2:00}' -f $year, [int]$md.Groups[2].Value, [int]$md.Groups[1].Value
    if ($store.sessions.Contains($date) -and $store.sessions[$date].source -ne 'Vietstock') { continue }   # đã có bài CafeF (có số tiền từng mã)
    Start-Sleep -Seconds 2
    $r = Invoke-WebRequest $it.link -UseBasicParsing -UserAgent 'Mozilla/5.0 (compatible; DieuLinhTaiChinh/1.0)' -TimeoutSec 30
    $html = [System.Text.Encoding]::UTF8.GetString($r.RawContentStream.ToArray())
    $i = $html.IndexOf('id="vst_detail"'); if ($i -lt 0) { Write-Host "Bỏ qua (không thấy nội dung): $($it.title)"; continue }
    $body = [System.Net.WebUtility]::HtmlDecode(($html.Substring($i, [Math]::Min(40000, $html.Length - $i)) -replace '(?s)<script.*?</script>', ' ' -replace '<[^>]+>', ' ')) -replace '\s+', ' '
    $stop = [regex]::Match($body, '(?i)Về phía (nhà đầu tư nước ngoài|khối ngoại)|Top 10 mã tự doanh|MÃ CHỨNG KHOÁN LIÊN QUAN| - \d{1,2}:\d{2} \d{1,2}/\d{1,2}/\d{4}')
    if ($stop.Success) { $body = $body.Substring(0, $stop.Index) }
    # Đoạn tổng: "Tự doanh mua ròng hơn 114 tỷ đồng ..." -> lấy số tổng, chỉ đọc mã trong đoạn tự doanh (tới chữ "Khối ngoại" kế tiếp)
    $net = $null
    $mt = [regex]::Match($body, '(?i)(khối )?tự doanh[^.]{0,40}?(mua|bán) ròng (hơn |gần |khoảng |tới |đến )?([\d.,]+) ?(nghìn tỷ|ngàn tỷ|tỷ)')
    if ($mt.Success) {
      $raw = $mt.Groups[4].Value
      $num = if ($raw -match '^\d{1,3}(,\d{3})+$') { [double]($raw -replace ',', '') } else { [double]::Parse(($raw -replace ',', '.'), [Globalization.CultureInfo]::InvariantCulture) }
      if ($mt.Groups[5].Value -ne 'tỷ') { $num *= 1000 }
      $net = [Math]::Round($(if ($mt.Groups[2].Value -match '(?i)bán') { -$num } else { $num }), 2)
      $seg = $body.Substring($mt.Index)
      $ke = [regex]::Match($seg.Substring([Math]::Min(20, $seg.Length)), '(?<=[.!?] {1,3})(Khối ngoại|Nhà đầu tư nước ngoài)')   # chỉ cắt khi bắt đầu câu mới
      if ($ke.Success) { $seg = $seg.Substring(0, $ke.Index + 20) }
      $body = $seg
    }
    # Số tiền từng mã: "HCM (363 tỷ đồng)"
    $vals = @{}
    foreach ($mv in [regex]::Matches($body, '(?<![\p{L}\d])([A-Z][A-Z0-9]{2,7}) ?\((hơn |gần |khoảng )?([\d.,]+) ?(tỷ|nghìn tỷ)')) {
      $vv = [double]::Parse(($mv.Groups[3].Value -replace ',', '.'), [Globalization.CultureInfo]::InvariantCulture)
      if ($mv.Groups[4].Value -ne 'tỷ') { $vv *= 1000 }
      $vals[$mv.Groups[1].Value] = $vv
    }
    # Dạng "GEX dẫn đầu với hơn 211 tỷ đồng, tiếp đến là VIB 87 tỷ đồng"; bỏ các con số chung chung ("đều dưới 14 tỷ")
    foreach ($mv in [regex]::Matches($body, '(?<![\p{L}\d])([A-Z][A-Z0-9]{2,7})(?![\p{L}\d]) ?([^,.();A-Z\d]{0,30}?)(?:hơn |gần |khoảng )?([\d.,]+) ?(tỷ|nghìn tỷ|ngàn tỷ)')) {
      if ($vals.ContainsKey($mv.Groups[1].Value) -or $mv.Groups[2].Value -match '(?i)dưới|trên|từ|mỗi|đều|tổng|cùng|và|khối ngoại') { continue }
      $vv = [double]::Parse(($mv.Groups[3].Value -replace ',', '.'), [Globalization.CultureInfo]::InvariantCulture)
      if ($mv.Groups[4].Value -ne 'tỷ') { $vv *= 1000 }
      $vals[$mv.Groups[1].Value] = $vv
    }
    $buyRx = '(?i)(mua ròng|dồn vào|chiều mua|gom|giải ngân|dòng tiền mua|được mua|mua vào)'
    $sellRx = '(?i)(bán ròng|chiều bán|rút vốn|rút ròng|xả|bị bán|bán ra|bán mạnh)'
    $buy = New-Object System.Collections.Generic.List[string]; $sell = New-Object System.Collections.Generic.List[string]
    $ctx = ''
    foreach ($sent in ($body -split '(?<=(?<!\.)[\.!?])\s+')) {
      # Câu chỉ nói về khối ngoại (không nhắc tự doanh): bỏ qua, tránh lẫn mã của khối ngoại
      if ($sent -match '(?i)khối ngoại|nước ngoài' -and $sent -notmatch '(?i)tự doanh|CTCK') { continue }
      # "Nếu không tính GEX và VIB, tự doanh bán ròng...": không phải mã bị bán
      if ($sent -match '(?i)nếu không tính|không kể|loại trừ|sau phiên|từ đầu tháng') { continue }
      # Câu dẫn không nêu mã ("Tiền của tự doanh dồn vào rất ít mã."): nhớ chiều cho câu sau
      if ($sent -cnotmatch '(?<![\p{L}\d])[A-Z][A-Z0-9]{2,7}(?![\p{L}\d])') { if ($sent -match '(?i)dồn vào') { $ctx = 'buy' }; continue }
      foreach ($mm in [regex]::Matches($sent, '(?<![\p{L}\d])([A-Z][A-Z0-9]{2,7})(?![\p{L}\d])')) {
        $code = $mm.Groups[1].Value
        if ($notCodes -contains $code) { continue }
        $before = $sent.Substring(0, $mm.Index)
        $lb = [regex]::Matches($before, $buyRx); $ls = [regex]::Matches($before, $sellRx)
        $pb = if ($lb.Count) { $lb[$lb.Count - 1].Index } else { -1 }; $ps = if ($ls.Count) { $ls[$ls.Count - 1].Index } else { -1 }
        if ($pb -gt $ps) { $ctx = 'buy' } elseif ($ps -gt $pb) { $ctx = 'sell' }
        else {
          # KhÃ´ng cÃ³ tá»« khoÃ¡ phÃ­a trÆ°á»›c: dÃ¹ng tá»« khoÃ¡ gáº§n nháº¥t phÃ­a sau trong cÃ¹ng cÃ¢u; khÃ´ng cÃ³ thÃ¬ giá»¯ chiá»u cá»§a cÃ¢u trÆ°á»›c
          $after = $sent.Substring($mm.Index)
          $ab = [regex]::Match($after, $buyRx); $as = [regex]::Match($after, $sellRx)
          if ($ab.Success -and (-not $as.Success -or $ab.Index -lt $as.Index)) { $ctx = 'buy' }
          elseif ($as.Success) { $ctx = 'sell' }
        }
        if ($buy.Contains($code) -or $sell.Contains($code)) { continue }
        if ($ctx -eq 'buy') { $buy.Add($code) } elseif ($ctx -eq 'sell') { $sell.Add($code) }
      }
    }
    if (-not $buy.Count -and -not $sell.Count) { Write-Host "Bỏ qua (không tách được mã): $($it.title)"; continue }
    $store.sessions[$date] = [ordered]@{
      date = $date; net = $net; source = 'Vietstock'
      topBuy = @($buy | ForEach-Object { [ordered]@{ code = $_; v = $(if ($vals.ContainsKey($_)) { $vals[$_] } else { $null }) } })
      topSell = @($sell | ForEach-Object { [ordered]@{ code = $_; v = $(if ($vals.ContainsKey($_)) { -$vals[$_] } else { $null }) } })
      title = $it.title; link = $it.link
    }
    $added++
    Write-Host ("Tự doanh {0} (Vietstock): mua {1} | bán {2}" -f $date, ($buy -join ','), ($sell -join ','))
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
