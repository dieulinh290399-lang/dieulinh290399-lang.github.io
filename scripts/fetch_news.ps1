# Lấy tin từ RSS của các báo tài chính, gộp vào data/news.json
# Chạy được trên Windows PowerShell 5.1 và PowerShell 7 (GitHub Actions).
# Chỉ lưu tiêu đề, tóm tắt ngắn và link về bài gốc.

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$outFile = Join-Path $root 'data/news.json'
$maxItems = 1800     # giữ đủ tin cho ảnh điểm tin 24 giờ
$keepDays = 7

# category: the-gioi | vi-mo | thi-truong | doanh-nghiep | auto (tự phân loại theo từ khoá)
$feeds = @(
  @{ source = 'CafeF';       url = 'https://cafef.vn/thi-truong-chung-khoan.rss';               category = 'thi-truong' },
  @{ source = 'CafeF';       url = 'https://cafef.vn/doanh-nghiep.rss';                         category = 'doanh-nghiep' },
  @{ source = 'CafeF';       url = 'https://cafef.vn/vi-mo-dau-tu.rss';                         category = 'vi-mo' },
  @{ source = 'Vietstock';   url = 'https://vietstock.vn/830/chung-khoan/co-phieu.rss';         category = 'doanh-nghiep' },
  @{ source = 'Vietstock';   url = 'https://vietstock.vn/761/kinh-te/vi-mo.rss';                category = 'vi-mo' },
  @{ source = 'Vietstock';   url = 'https://vietstock.vn/768/kinh-te/kinh-te-dau-tu.rss';         category = 'vi-mo' },
  @{ source = 'Vietstock';   url = 'https://vietstock.vn/757/tai-chinh/ngan-hang.rss';          category = 'vi-mo' },
  @{ source = 'Vietstock';   url = 'https://vietstock.vn/1636/nhan-dinh-phan-tich/nhan-dinh-thi-truong.rss'; category = 'thi-truong' },
  @{ source = 'CafeF';       url = 'https://cafef.vn/tai-chinh-ngan-hang.rss';                  category = 'vi-mo' },
  @{ source = 'VnEconomy';   url = 'https://vneconomy.vn/tieu-diem.rss';                        category = 'vi-mo' },
  @{ source = 'VnEconomy';   url = 'https://vneconomy.vn/tai-chinh.rss';                        category = 'vi-mo' },
  @{ source = 'VnEconomy';   url = 'https://vneconomy.vn/chung-khoan.rss';                      category = 'thi-truong' },
  @{ source = 'Báo Chính phủ'; url = 'https://baochinhphu.vn/chinh-tri.rss';                    category = 'vi-mo' },
  @{ source = 'Báo Chính phủ'; url = 'https://baochinhphu.vn/kinh-te.rss';                      category = 'vi-mo' },
  @{ source = 'Vietstock';   url = 'https://vietstock.vn/772/the-gioi/tai-chinh-quoc-te.rss';   category = 'the-gioi' },
  @{ source = 'VnExpress';   url = 'https://vnexpress.net/rss/the-gioi.rss';                    category = 'quoc-te' },  # thời sự quốc tế
  @{ source = 'Tuổi Trẻ';    url = 'https://tuoitre.vn/rss/the-gioi.rss';                       category = 'quoc-te' },
  @{ source = 'VnEconomy';   url = 'https://vneconomy.vn/the-gioi.rss';                         category = 'quoc-te' },
  @{ source = 'VnExpress';   url = 'https://vnexpress.net/rss/kinh-doanh.rss';                  category = 'auto' },
  @{ source = 'Investing';   url = 'https://vn.investing.com/rss/news_1.rss';                   category = 'the-gioi' },  # tỷ giá, lãi suất
  @{ source = 'Investing';   url = 'https://vn.investing.com/rss/news_11.rss';                  category = 'the-gioi' },  # hàng hóa
  @{ source = 'Investing';   url = 'https://vn.investing.com/rss/news_285.rss';                 category = 'the-gioi' },  # nhận định
  @{ source = 'Investing';   url = 'https://vn.investing.com/rss/news_14.rss';                  category = 'the-gioi' },  # tin kinh tế: ngân hàng trung ương, lạm phát
  @{ source = 'Investing';   url = 'https://vn.investing.com/rss/news_95.rss';                  category = 'the-gioi' }   # chỉ báo kinh tế
)

. (Join-Path $PSScriptRoot 'phan_loai.ps1')

function Get-PlainText([string]$html) {
  if (-not $html) { return '' }
  $s = [regex]::Replace($html, '<[^>]+>', ' ')
  $s = [System.Net.WebUtility]::HtmlDecode($s)
  $s = [regex]::Replace($s, '\s+', ' ').Trim()
  if ($s.Length -gt 240) { $s = $s.Substring(0, 237).TrimEnd() + '…' }
  return $s
}

function Get-IsoDate([string]$raw) {
  $raw = "$raw".Trim()
  if (-not $raw) { return (Get-Date).ToUniversalTime().ToString('o') }
  # Báo Chính phủ ghi "12/24/2026 9:04:00 PM" theo giờ Việt Nam
  $vnD = [datetime]::MinValue
  if ([datetime]::TryParseExact($raw, 'M/d/yyyy h:mm:ss tt', [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$vnD)) { return $vnD.AddHours(-7).ToString('yyyy-MM-ddTHH:mm:ssZ') }
  $fixed = [regex]::Replace($raw, '([+-]\d{2})(\d{2})$', '$1:$2')
  $formats = @('ddd, dd MMM yyyy HH:mm:ss zzz', 'ddd, d MMM yyyy HH:mm:ss zzz', 'yyyy-MM-dd HH:mm:ss')
  foreach ($f in $formats) {
    $d = [DateTimeOffset]::MinValue
    $style = [System.Globalization.DateTimeStyles]::AssumeUniversal
    if ([DateTimeOffset]::TryParseExact($fixed, $f, [System.Globalization.CultureInfo]::InvariantCulture, $style, [ref]$d)) {
      return $d.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    }
  }
  $d2 = [DateTimeOffset]::MinValue
  if ([DateTimeOffset]::TryParse($fixed, [ref]$d2)) { return $d2.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ') }
  return (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
}

function Get-NodeText($node) {
  if ($null -eq $node) { return '' }
  if ($node -is [string]) { return $node }
  if ($node.'#cdata-section') { return [string]$node.'#cdata-section' }
  if ($node.InnerText) { return [string]$node.InnerText }
  return [string]$node
}

# Tin cũ (giữ lại để có lịch sử vài ngày)
$items = @{}
if (Test-Path $outFile) {
  try {
    $old = [System.IO.File]::ReadAllText($outFile, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
    foreach ($o in $old.items) {
      # PowerShell 7 tự đổi chuỗi ngày thành DateTime: đổi lại về chuỗi ISO
      if ($o.date -is [datetime]) { $o.date = $o.date.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ') }
      $items[$o.link] = $o
    }
  } catch { Write-Warning "Không đọc được news.json cũ: $($_.Exception.Message)" }
}

$okFeeds = 0
foreach ($f in $feeds) {
  try {
    $resp = Invoke-WebRequest -Uri $f.url -UseBasicParsing -TimeoutSec 20 -UserAgent 'Mozilla/5.0 (news-digest)'
    $bytes = $resp.RawContentStream.ToArray()
    [xml]$xml = [System.Text.Encoding]::UTF8.GetString($bytes)
    $count = 0
    foreach ($it in $xml.rss.channel.item) {
      $title = Get-PlainText (Get-NodeText $it.title)
      $link = (Get-NodeText $it.link).Trim()
      if (-not $title -or -not $link) { continue }
      # Chuyên mục Thế giới tổng hợp: chỉ lấy chiến sự, ngoại giao, kinh tế; bỏ chuyện bên lề
      if ($f.category -eq 'quoc-te') {
        $tl0 = $title.ToLowerInvariant()
        if ($triviaRx.IsMatch($tl0)) { continue }
        if ($f.source -ne 'VnEconomy' -and -not ($warRx.IsMatch($tl0) -or $diploRx.IsMatch($tl0))) { continue }
      }
      $descHtml = Get-NodeText $it.description
      $img = ''
      $mImg = [regex]::Match($descHtml, 'src=[''"]([^''"]+)[''"]')
      if ($mImg.Success) { $img = $mImg.Groups[1].Value }
      elseif ($it.enclosure -and $it.enclosure.url) { $img = [string]$it.enclosure.url }
      $summary = Get-PlainText $descHtml
      $cat = Get-Category "$title $summary" $f.category
      $items[$link] = [ordered]@{
        title    = $title
        link     = $link
        summary  = $summary
        image    = $img
        source   = $f.source
        category = $cat
        feed     = $f.category
        tickers  = Get-Tickers "$title $summary"
        date     = Get-IsoDate (Get-NodeText $it.pubDate)
      }
      $count++
    }
    $okFeeds++
    Write-Host "OK  $($f.source) $($f.url) -> $count tin"
  } catch {
    Write-Warning "LỖI $($f.url): $($_.Exception.Message)"
  }
}

# Bỏ tin trùng tiêu đề, sắp xếp mới nhất trước
$seen = @{}
$cutoff = (Get-Date).ToUniversalTime().AddDays(-$keepDays).ToString('yyyy-MM-ddTHH:mm:ssZ')
$list = foreach ($i in ($items.Values | Where-Object { [string]$_.date -ge $cutoff } | Sort-Object { $_.date } -Descending)) {
  $key = ([string]$i.title).ToLowerInvariant() -replace '\W', ''
  if ($seen.ContainsKey($key)) { continue }
  $seen[$key] = $true
  $i
}
$list = @($list | Select-Object -First $maxItems)

# ---------- Chấm điểm tin quan trọng ----------
# Điểm = từ khoá chứng khoán/tài chính + có mã cổ phiếu + nhiều báo cùng đưa tin − tin đời sống/quảng cáo.
# Tin đạt từ $importantScore trở lên được coi là quan trọng (trang web và Điểm tin sáng chỉ dùng tin này).
$importantScore = 4
$strong = @('vn-index','vnindex','vn30','chứng khoán','cổ phiếu','khối ngoại','tự doanh','thanh khoản','lãi suất',
  'tỷ giá','fed','lạm phát','cpi','gdp','trái phiếu','cổ tức','lợi nhuận','doanh thu','kết quả kinh doanh','lãi ròng',
  'báo lỗ','thua lỗ','phát hành','tăng vốn','niêm yết','ipo','sáp nhập','thoái vốn','ngân hàng nhà nước','nhnn','tín dụng',
  'giá vàng','vàng sjc','giá dầu','opec','thuế quan','thuế đối ứng','xuất khẩu','fdi','đầu tư công','nâng hạng','ftse',
  'msci','etf','margin','đhđcđ','đại hội cổ đông','hđqt','cổ đông','vốn hóa','phố wall','dow jones','nasdaq','s&p',
  'đô la','usd','nợ xấu','quỹ đầu tư','giao dịch thỏa thuận','bán ròng','mua ròng','tăng trần','giảm sàn','kế hoạch kinh doanh',
  'ngân sách','bộ tài chính','ủy ban chứng khoán','ubcknn','hose','hnx','upcom','dòng tiền','định giá','room ngoại',
  'trái phiếu doanh nghiệp','tỷ đồng','tỷ usd','ngân hàng','bất động sản','thép','dầu khí','chính sách tiền tệ','tăng trưởng',
  'thương mại','hiệp định','thủ tướng','quốc hội','nghị quyết','nghị định',
  'ông trump','tổng thống trump','tập cận bình','mỹ-trung','mỹ - trung','suy thoái','ngân hàng trung ương','ecb','boj','diều hâu','bồ câu',
  'brent','wti','đồng đô la','chứng khoán mỹ','chứng khoán châu á','nhân dân tệ','yên nhật')
$soft = @('du lịch','ẩm thực','hoa giấy','mẹo','bí quyết','cuộc sống','gia đình','nghỉ hưu','tri ân','ưu đãi','khuyến mãi',
  'mừng tuổi','tuyển dụng','tai nạn','ùn tắc','showbiz','hoa hậu','bóng đá','thời trang','nhà hàng','món ăn','sức khỏe',
  'giảm cân','cây cảnh','thú cưng','lừa đảo','cháy nhà','thời tiết','người dân xếp hàng','giới trẻ','chàng trai','cô gái',
  'tiết lộ cách','mua sắm','review','tặng quà','trúng thưởng','[pr]','mega sale','black friday','quốc phòng','chạy kpi')
$stopWords = @{}
'cua cho voi cac nhung duoc trong theo sau khi nay mot nam ngay la va co de tu tai den ra vao len xuong da se dang ve nhat hon van con tren duoi'.Split(' ') | ForEach-Object { $stopWords[$_] = $true }

function Remove-Accents([string]$s) {
  $d = $s.ToLowerInvariant().Normalize([Text.NormalizationForm]::FormD)
  $sb = New-Object Text.StringBuilder
  foreach ($ch in $d.ToCharArray()) {
    if ([Globalization.CharUnicodeInfo]::GetUnicodeCategory($ch) -ne [Globalization.UnicodeCategory]::NonSpacingMark) { [void]$sb.Append($ch) }
  }
  return $sb.ToString().Replace('đ', 'd')
}
function Get-Bigrams([string]$title) {
  # Bỏ phần chức danh mở đầu ("Tổng Bí thư, Chủ tịch nước Tô Lâm: ...") để các phát biểu khác nhau không bị coi là trùng
  $short = $title -replace '^(Tổng Bí thư|Chủ tịch nước|Chủ tịch Quốc hội|Phó Thủ tướng|Phó thủ tướng|Thủ tướng|Thống đốc)[^:]{0,45}:\s*', ''
  if ($short.Length -gt 15) { $title = $short }
  $w = @((Remove-Accents $title) -replace '[^a-z0-9 ]', ' ' -split '\s+' | Where-Object { $_ -and -not $stopWords.ContainsKey($_) })
  $set = New-Object 'System.Collections.Generic.HashSet[string]'
  for ($k = 0; $k -lt $w.Count - 1; $k++) { [void]$set.Add($w[$k] + ' ' + $w[$k + 1]) }
  return ,$set
}
function Get-Hits([string]$text, $words) { $n = 0; foreach ($w in $words) { if ($text.Contains($w)) { $n++ } }; return $n }

$rows = foreach ($i in $list) {
  [ordered]@{
    title = [string]$i.title; link = [string]$i.link; summary = [string]$i.summary; image = [string]$i.image
    source = [string]$i.source; feed = $(if ($i.feed) { [string]$i.feed } else { [string]$i.category }); category = (Get-FinalCategory ([string]$i.title) ([string]$i.summary) $(if ($i.feed) { [string]$i.feed } else { [string]$i.category })); tickers = @($i.tickers | Where-Object { $_ -and (Test-Listed $_) }); topic = ''; date = [string]$i.date
    score = 0; important = $false; dup = $false; alsoIn = @()
    _t = [DateTimeOffset]::Parse([string]$i.date).ToUnixTimeSeconds(); _bg = Get-Bigrams ([string]$i.title)
  }
}
$rows = @($rows)
$nowSec = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
$freq = @{}
foreach ($r in $rows) { if ($nowSec - $r._t -lt 172800) { foreach ($t in $r.tickers) { $freq[$t] = 1 + [int]$freq[$t] } } }

# Gom tin cùng câu chuyện: tiêu đề giống trên 50%, đăng cách nhau dưới 36 giờ
$asc = @($rows | Sort-Object { $_._t })
for ($ia = 0; $ia -lt $asc.Count; $ia++) {
  $first = $asc[$ia]
  if ($first.dup -or $first._bg.Count -lt 2) { continue }
  for ($ib = $ia + 1; $ib -lt $asc.Count -and ($asc[$ib]._t - $first._t) -lt 129600; $ib++) {
    $other = $asc[$ib]
    if ($other.dup -or $other._bg.Count -lt 2) { continue }
    $inter = 0
    foreach ($g in $other._bg) { if ($first._bg.Contains($g)) { $inter++ } }
    if ($inter / [Math]::Min($first._bg.Count, $other._bg.Count) -ge 0.5) {
      $other.dup = $true
      if ($other.source -ne $first.source -and $first.alsoIn -notcontains $other.source) { $first.alsoIn += $other.source }
    }
  }
}
# Điểm nóng: nơi được nhiều tin thế giới nhắc tới trong 36 giờ (trừ các nước lúc nào cũng có tin)
$placeCount = @{}
foreach ($r in $rows) {
  if ($r.category -ne 'the-gioi' -or $nowSec - $r._t -gt 129600) { continue }
  foreach ($p in @($placeRx.Matches($r.title.ToLowerInvariant()) | ForEach-Object { $_.Value } | Select-Object -Unique)) { $placeCount[$p] = 1 + [int]$placeCount[$p] }
}
$hotPlaces = @($placeCount.Keys | Where-Object { $placeCount[$_] -ge 6 -and $_ -notin 'mỹ','nga','trung quốc','eu','châu âu','nhật bản','hàn quốc','washington','nhà trắng','ấn độ','thái lan' })
if ($hotPlaces.Count) { Write-Host "Điểm nóng: $($hotPlaces -join ', ')" }
foreach ($r in $rows) {
  $tl = $r.title.ToLowerInvariant()
  $all = $tl + ' ' + $r.summary.ToLowerInvariant()
  $th = Get-Hits $tl $strong
  $s = [Math]::Min($th * 1.5 + (Get-Hits $all $strong) * 0.5, 6)
  if ($r.tickers.Count) { $s += 2 }
  if (@($r.tickers | Where-Object { [int]$freq[$_] -ge 3 }).Count) { $s += 1 }
  if ($r.feed -eq 'thi-truong') { $s += 1 }
  if (($r.category -eq 'the-gioi' -or $r.category -eq 'trong-nuoc') -and $th -gt 0) { $s += 1 }
  # Quyết định / tín hiệu lãi suất của ngân hàng trung ương (Fed, ECB, BoJ, BoE, PBoC, NHNN...) luôn là tin quan trọng
  if ($tl -match '(?<![\p{L}])(fed|ecb|boj|boe|pboc|ngân hàng nhà nước|nhnn|ngân hàng trung ương châu âu|ngân hàng trung ương nhật bản|ngân hàng trung ương anh|ngân hàng trung ương trung quốc|cục dự trữ liên bang)(?![\p{L}])' -and $tl -match 'lãi suất|tăng lãi|hạ lãi|cắt giảm lãi|giữ nguyên|chính sách tiền tệ|nới lỏng|thắt chặt|lạm phát') { $s += 3 }
  # Trong nước: chỉ tin chứng khoán chung, kinh tế tài chính, chính trị mới được coi là quan trọng
  if ($r.category -eq 'trong-nuoc') {
    $r.topic = Get-Topic $r.title
    # Diễn biến chính của phiên: VN-Index tăng/giảm bao nhiêu
    if ($r.topic -eq 'chung-khoan' -and $tl -match '(vn-index|chứng khoán).*(\d+ điểm|thấp nhất|cao nhất|thủng|lao dốc|bứt phá)' -and $tl -notmatch 'dự báo|kịch bản|chuyên gia|khối ngoại') { $s += 5 }
    if ($tl -match 'tổng bí thư|bộ chính trị') { $s += 5 }
    elseif ($topLeader.IsMatch($tl)) { $s += 3 }
    elseif ($r.topic -eq 'chinh-tri') { $s += 1.5 }
    if ($r.topic -eq 'kinh-te') { $s += $(if ($topMacro.IsMatch($tl)) { 2 } else { 0.5 }) }
  }
  # Thế giới: chiến sự, ngoại giao lớn
  if ($r.category -eq 'the-gioi') {
    $isHot = @($hotPlaces | Where-Object { $tl -match ('(?<![\p{L}])' + $_ + '(?![\p{L}])') }).Count -gt 0
    $isWar = Test-War $r.title
    if ($isWar) { $s += $(if ($isHot) { 5 } else { 3 }) }
    if ($isHot -and $diploRx.IsMatch($tl)) { $s += $(if ($isWar) { 1 } else { 4 }) }
    if ($tl -match '^mỹ (tấn công|tập kích|không kích)|(mỹ|quân đội mỹ) đã tấn công|cắt (đứt )?quan hệ') { $s += 5 }
  }
  if ($tl -match 'hộ (kinh )?doanh|quỹ tín dụng nhân dân') { $s -= 2.5 }
  $s += [Math]::Min($r.alsoIn.Count * 1.5, 3)
  $s -= [Math]::Min((Get-Hits $all $soft) * 3, 6)
  if ($r.category -eq 'trong-nuoc' -and -not $r.topic) { $s = [Math]::Min($s, 2) }
  if ($promoRx.IsMatch($tl)) { $s = [Math]::Min($s, 0) }
  $r.score = [Math]::Round($s, 1)
  $r.important = (-not $r.dup) -and ($r.score -ge $importantScore)
  $r.Remove('_t'); $r.Remove('_bg')
}
$list = $rows

$out = [ordered]@{
  updated = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
  count   = $list.Count
  items   = $list
}
New-Item -ItemType Directory -Force (Split-Path $outFile) | Out-Null
$json = $out | ConvertTo-Json -Depth 6
[System.IO.File]::WriteAllText($outFile, $json, (New-Object System.Text.UTF8Encoding $false))
Write-Host "Đã ghi $($list.Count) tin từ $okFeeds/$($feeds.Count) nguồn vào $outFile"
if ($okFeeds -eq 0) { exit 1 }
