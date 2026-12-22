# Lấy tin từ RSS của các báo tài chính, gộp vào data/news.json
# Chạy được trên Windows PowerShell 5.1 và PowerShell 7 (GitHub Actions).
# Chỉ lưu tiêu đề, tóm tắt ngắn và link về bài gốc.

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$outFile = Join-Path $root 'data/news.json'
$maxItems = 1500     # giữ đủ tin cho ảnh điểm tin 24 giờ
$keepDays = 7

# category: the-gioi | vi-mo | thi-truong | doanh-nghiep | auto (tự phân loại theo từ khoá)
$feeds = @(
  @{ source = 'CafeF';       url = 'https://cafef.vn/thi-truong-chung-khoan.rss';               category = 'thi-truong' },
  @{ source = 'CafeF';       url = 'https://cafef.vn/doanh-nghiep.rss';                         category = 'doanh-nghiep' },
  @{ source = 'CafeF';       url = 'https://cafef.vn/vi-mo-dau-tu.rss';                         category = 'vi-mo' },
  @{ source = 'Vietstock';   url = 'https://vietstock.vn/830/chung-khoan/co-phieu.rss';         category = 'doanh-nghiep' },
  @{ source = 'Vietstock';   url = 'https://vietstock.vn/761/kinh-te/vi-mo.rss';                category = 'vi-mo' },
  @{ source = 'Vietstock';   url = 'https://vietstock.vn/772/the-gioi/tai-chinh-quoc-te.rss';   category = 'the-gioi' },
  @{ source = 'VnExpress';   url = 'https://vnexpress.net/rss/kinh-doanh.rss';                  category = 'auto' },
  @{ source = 'Investing';   url = 'https://vn.investing.com/rss/news_1.rss';                   category = 'the-gioi' },  # tỷ giá, lãi suất
  @{ source = 'Investing';   url = 'https://vn.investing.com/rss/news_11.rss';                  category = 'the-gioi' },  # hàng hóa
  @{ source = 'Investing';   url = 'https://vn.investing.com/rss/news_285.rss';                 category = 'the-gioi' },  # nhận định
  @{ source = 'Investing';   url = 'https://vn.investing.com/rss/news_14.rss';                  category = 'the-gioi' },  # tin kinh tế: ngân hàng trung ương, lạm phát
  @{ source = 'Investing';   url = 'https://vn.investing.com/rss/news_95.rss';                  category = 'the-gioi' }   # chỉ báo kinh tế
)

# Chữ viết hoa 3 ký tự không phải mã cổ phiếu
$notTickers = @('USD','EUR','GBP','JPY','CNY','AUD','CAD','CHF','III','VII','XII','PCE','GPT','VND','GDP','CPI','FED','FDI','ODA','ETF','IPO','CEO','CFO','HSX','HNX','NHNN','SBV','ECB','BOJ','PMI','WTO','IMF','ASEAN','OPEC','EU','UBCK','VAT','BĐS','KCN','HĐQT','ĐHĐCĐ','TPHCM','TP','LNST','LNTT','ROE','ROA','NIM','EPS','USA','UAE','CNN','BBC','AI','GPU','EV','ESG','ATM','QR','SJC','DOJI','PNJX','WTI','OTC','M&A','NĐT','CTCK','CTCP','TNHH','KQKD','VCSH','MSCI','FTSE','VNI','NAV','API','APEC','RCEP','CPTPP','EVFTA','G20','G7','BRICS','JPM','IIP','PPP','BOT','BT','TTCK','VN30','HOSE','UPCOM','FOMC','PCE','NFP','ISM','SEC','DXY','TPP','VNĐ','KRX','GTGT','TNDN','TNCN','THE','AND','FOR','NEW','CEO','COO','CTO','ADB','WB','JCB','QĐ','NĐ','CP','LNG','OEM','ODM','IFC','DFC','HCM','ONE','TOP','KCX','CNC','KPI','MAX','LRT','MRT','BRT','VTV','EVN','PVN','TKV','JLL','SME','UBND','HĐND','MUA','BÁN','NAM','WSJ','NYT','FBI','NBA','UFC','VNX','PTKT','ART','USTR','BTC','ETH','IMO','IEA','UNDP','FAO','OECD','NATO','SWIFT','LME','CME','HĐTV')

function Get-Category([string]$text, [string]$fallback) {
  if ($fallback -ne 'auto') { return $fallback }
  $t = $text.ToLowerInvariant()
  if ($t -match '(?<![\p{L}])(fed|phố wall|mỹ|trung quốc|nhật bản|châu âu|ecb|opec|nvidia|trump|tập cận bình|dow jones|nasdaq|s&p|g20|nga|ukraine|toàn cầu|thế giới)(?![\p{L}])') { return 'the-gioi' }
  if ($t -match '(?<![\p{L}])(cổ phiếu|vn-index|vnindex|chứng khoán|khối ngoại|tự doanh|thanh khoản)(?![\p{L}])') { return 'thi-truong' }
  if ($t -match '(?<![\p{L}])(lãi suất|tỷ giá|gdp|cpi|lạm phát|xuất khẩu|nhập khẩu|fdi|ngân sách|thuế|nghị định|chính phủ|thủ tướng|quốc hội|bộ tài chính|ngân hàng nhà nước|đầu tư công)(?![\p{L}])') { return 'vi-mo' }
  return 'doanh-nghiep'
}

function Get-Tickers([string]$text) {
  $found = New-Object System.Collections.Generic.List[string]
  foreach ($m in [regex]::Matches($text, '(?<![\p{L}\d])([A-Z][A-Z0-9]{2})(?![\p{L}\d])')) {
    $code = $m.Groups[1].Value
    if ($notTickers -notcontains $code -and -not $found.Contains($code)) { $found.Add($code) }
  }
  return ,$found.ToArray()
}

# ---------- tin doanh nghiệp: nhắc tới một doanh nghiệp / mã cổ phiếu cụ thể ----------
# Mục Vĩ mô và Thị trường chỉ giữ tin chung; tin có doanh nghiệp hay mã cụ thể chuyển sang Doanh nghiệp.
$companyNames = 'vinataba|vinachem|pvoil|rồng việt|bình sơn|vingroup|vinhomes|vincom|vinfast|vinpearl|vinschool|vinmec|vietjet|vietnam airlines|bamboo airways|vietcombank|vietinbank|bidv|agribank|techcombank|vpbank|mb bank|mbbank|sacombank|hdbank|tpbank|lpbank|seabank|eximbank|nam a bank|abbank|bac a bank|pvcombank|kienlongbank|hòa phát|hoà phát|masan|wincommerce|fpt|viettel|vnpt|mobifone|pnj|thế giới di động|điện máy xanh|bách hóa xanh|bách hoá xanh|novaland|thaco|sun group|petrolimex|petrovietnam|pv gas|pv power|pvi|vinamilk|sabeco|habeco|đất xanh|khang điền|nam long|becamex|kinh bắc|gelex|hagl|hoàng anh gia lai|vndirect|vietcap|dohaco|aeon|samsung|toyota|honda|hyundai|grab|shopee|lazada|tiki|unilever|nestle|heineken|vinatex|vinacomin|geleximco|t&t group|hưng thịnh|phát đạt|ecopark|masterise|capitaland|lotte|gamuda|vietravel|tôn hoa sen|hoa sen group|nhựa bình minh|gemadept|vinaconex|coteccons|xây dựng hòa bình|fecon|đèo cả|imexpharm|traphaco|bảo việt|prudential|manulife|dai-ichi|vietsovpetro|lọc hóa dầu bình sơn|formosa|vsip|amata|idico|sonadezi|thaiholdings|vĩnh hoàn|nam việt|minh phú|dabaco|kido|nutifood|th true milk|highlands|phúc long|co\.opmart|saigon co\.op|momo|vnpay|zalopay|mixue|vinasun|vinspeed|boeing|airbus|central retail|go! việt nam|vng|xanh sm|gsm|vietlott|mường thanh|tasco|vietnam post|viettel post|ghn|ahamove|be group|cen land|danh khôi|văn phú|sudico|licogi|cienco|vnsteel|thép nam kim|tôn đông á|pomina|vicem|vissai|vinacapital|dragon capital|ssi am|mirae asset|kb securities'
$companyRx = [regex]::new('(?<![\p{L}\d])(' + $companyNames + ')(?![\p{L}\d])', 'IgnoreCase')
$companyGeneric = [regex]::new('(?<![\p{L}])(ceo|["\u201C\u2018\u0027]vua [\p{L}]+|ông lớn|bầu (đức|hiển|thụy|kiên)|(một|hai|ba|bộ đôi|cặp|2|3) cổ phiếu|cổ phiếu (dược|vừa|tăng \d|giảm \d|bluechip)|chốt ngày|chốt quyền|mua lại trước hạn|lô trái phiếu|cái tên lạ|doanh thu gấp|vượt kế hoạch|lãi kỷ lục|lỗ kỷ lục|báo lãi|báo lỗ|nhà máy lọc|dung quất|thị giá|giao dịch nội bộ|người nhà|thành viên hđqt|một doanh nghiệp|doanh nghiệp việt lắp|công ty|tập đoàn|ctcp|cổ đông|đhđcđ|hđqt|cổ tức|cổ phiếu thưởng|phát hành cổ phiếu|chào bán|niêm yết (bổ sung|thêm|gần|hơn|\d)|hủy niêm yết|huỷ niêm yết|thoái vốn|thâu tóm|tổng giám đốc|lãi ròng|lợi nhuận sau thuế|kế hoạch kinh doanh|đại gia|giải chấp|kỳ lân|cá mập" [a-zđ])', 'IgnoreCase')
$notCo4 = @('NHNN','UBCK','HOSE','OPEC','ASEAN','APEC','NATO','FIFA','FOMC','BRICS','IFRS','SWIFT','UPCOM','VNINDEX','CPTPP','EVFTA','RCEP','OECD','UNDP','HĐQT','ĐHĐCĐ','TPHCM','USTR','LNST','LNTT','VCSH','KQKD','CTCK','CTCP','TNHH','MSCI','FTSE','VNĐ','GDP','NVIDIA','APPLE','TESLA','EXIM','COVID','PTKT','GTGT','TNDN','TNCN','BĐS','HNX','VN30','VNX','IPO','ETF','ESOP','DPPA','HĐTV','UBND','HĐND','ECB','FED','BOJ','BOE','PBOC','DXY','LME','CME','USD','EUR','JPY','CNY','WTO','IMF','ADB','FDI','ODA','CPI','PMI','PCE','NFP','ISM','SEC','CEO','CFO','AI','EV')
function Test-Company([string]$title) {
  if ((Get-Tickers $title).Count) { return $true }
  # Mã / tên viết tắt 4-5 chữ in hoa (JBSV, VEIL...): coi là doanh nghiệp
  foreach ($m4 in [regex]::Matches($title, '(?<![\p{L}\d])([A-Z][A-Z0-9]{3,4})(?![\p{L}\d])')) { if ($notCo4 -notcontains $m4.Groups[1].Value -and $notTickers -notcontains $m4.Groups[1].Value) { return $true } }
  if ($companyRx.IsMatch($title)) { return $true }
  # "ngân hàng" + tên riêng (trừ Ngân hàng Nhà nước / trung ương / thế giới / Fed ...)
  if ([regex]::IsMatch($title, '[Nn]gân hàng (?!(?i:nhà nước|trung ương|thế giới|thương mại|số|ngoại|bán lẻ|đầu tư|phát triển|trung ương|tái thiết|thanh toán quốc tế|dự trữ))[\p{Lu}]')) { return $true }
  # "Chứng khoán Kafi", "Dược Cửu Long", "Thép Nam Kim"... : tên ngành viết liền tên riêng (phân biệt hoa/thường)
  if ([regex]::IsMatch($title, '(?<![\p{L}])([Cc]hứng khoán|[Dd]ược|[Tt]hép|[Bb]ảo hiểm|[Đđ]iện lực|[Cc]ảng|[Nn]hựa|[Tt]hủy sản|[Xx]ây dựng|[Đđ]ịa ốc|[Bb]ất động sản) (?!Việt|Mỹ|Châu|Trung|Nhật|Hàn|Âu|Á|Hoa|Anh|Đức|Pháp|Ấn|TP|Hà Nội|Đà Nẵng)\p{Lu}\p{Ll}')) { return $true }
  # Tỷ phú / lãnh đạo có tên, cổ phiếu được nhắc riêng lẻ ("một cổ phiếu ngân hàng..."), giao dịch nội bộ
  if ([regex]::IsMatch($title, '([Tt]ỷ phú|[Ll]ãnh đạo|[Cc]hủ tịch|[Cc]ổ đông lớn|[Nn]gười nhà) \p{Lu}|(?i:một cổ phiếu|một mã|(giảm sàn|tăng trần|kịch trần|nằm sàn) \d+ phiên|đăng ký (mua|bán|giao dịch))', [System.Text.RegularExpressions.RegexOptions]::None)) { return $true }
  return $companyGeneric.IsMatch($title)
}
# ---------- 3 mục: Thế giới / Trong nước / Doanh nghiệp ----------
# Dấu hiệu tin trong nước (xét trên tiêu đề, chữ thường)
$vnRx = [regex]::new('(?<![\p{L}])(việt nam|việt|vn-index|vnindex|vn30|hose|hnx|upcom|nhnn|ngân hàng nhà nước|chính phủ|thủ tướng|phó thủ tướng|chủ tịch nước|tổng bí thư|quốc hội|bộ tài chính|bộ công thương|bộ xây dựng|bộ kế hoạch|bộ nông nghiệp|bộ giao thông|bộ y tế|ủy ban chứng khoán|ubck|tp\.? ?hcm|tp hồ chí minh|hà nội|đà nẵng|hải phòng|cần thơ|bình dương|đồng nai|bắc ninh|quảng ninh|khánh hòa|tỉnh|kiều bào|tỷ đồng|nghìn tỷ|ngàn tỷ|triệu đồng|đồng/|vnđ|vnd|khối ngoại|tự doanh|ctck|nội địa|trong nước|sjc|lãi suất huy động|tín dụng|nợ xấu|vamc|ngân sách nhà nước|nsnn|kcn|khu công nghiệp)(?![\p{L}])')
# Dấu hiệu yếu: thường là tin trong nước nếu tiêu đề không nhắc nước ngoài
$vnWeakRx = [regex]::new('(?<![\p{L}])(ngân hàng|doanh thu|doanh nghiệp|trái phiếu|công nghệ số|tín dụng|tiền gửi|tiết kiệm|xuất khẩu|nhập khẩu|nhập siêu|xuất siêu|nông sản|người dân|hộ kinh doanh|nghị định|thông tư|bộ trưởng|cao tốc|sân bay|đường sắt|metro|chung cư|căn hộ|đất nền|bất động sản|giá vàng|liên ngân hàng|tỷ giá trung tâm|ngân sách|thuế|kho bạc|địa phương|cổ phiếu|chứng khoán|vốn hóa|thanh khoản|nhà đầu tư)(?![\p{L}])')
$foreignPlaces = 'mỹ|hoa kỳ|trung quốc|nhật bản|nhật|hàn quốc|đài loan|ấn độ|châu âu|eu|anh|đức|pháp|nga|ukraine|italy|canada|úc|australia|brazil|indonesia|thái lan|singapore|malaysia|philippines|châu á|quảng đông|thượng hải|bắc kinh|hồng kông|thâm quyến|chiết giang|giang tô'
$foreignInstRx = [regex]::new('(?<![\p{L}])(quốc hội|chính phủ|thủ tướng|phó thủ tướng|tổng thống|bộ trưởng|bộ tài chính|bộ thương mại|tòa án|thượng viện|hạ viện|ngân hàng trung ương|chứng khoán|cổ phiếu|thị trường chứng khoán|nhà đầu tư|người dân|xuất khẩu|nhập khẩu|thuế|ngân sách|lãi suất|giá vàng|bất động sản|tỉnh|thành phố|doanh nghiệp|ngân hàng|kinh tế|lạm phát|gdp|trái phiếu) (của )?(' + $foreignPlaces + ')(?![\p{L}])')
$foreignStartRx = [regex]::new('(^|[:;] )\W*(đức|pháp|mỹ|hoa kỳ|trung quốc|nhật bản|hàn quốc|đài loan|ấn độ|châu âu|eurozone|liên minh châu âu|nga|ukraine|italy|canada|australia|brazil|indonesia|thái lan|singapore|malaysia|philippines|châu á|israel|iran|saudi|ả rập|thổ nhĩ kỳ|argentina|mexico|chính quyền trump|ông trump|tổng thống)(?![\p{L}])')
$marketWrapRx = [regex]::new('^\W*(phiên (sáng |chiều )?\d{1,2}\/\d{1,2}|theo dấu dòng tiền|nhịp đập thị trường|thị trường chứng khoán (phiên|tuần|ngày)|chứng khoán (phiên|tuần|ngày|hôm nay)|góc nhìn chuyên gia|vn-index|khối ngoại (mua|bán)|dòng tiền (phân hóa|tuần|phiên)|tuần \d{1,2}-\d{1,2}\/\d{1,2})')
$foreignGovRx = [regex]::new('(?<![\p{L}])(thượng viện|hạ viện|nhà trắng|lầu năm góc|quốc hội (mỹ|nhật|anh|đức|pháp|hàn)|bộ thương mại mỹ|bộ tài chính mỹ)(?![\p{L}])')
# Dấu hiệu tin thế giới
$worldRx = [regex]::new('(?<![\p{L}])(fed|ecb|boj|boe|pboc|ngân hàng trung ương|cục dự trữ liên bang|(?<!thẩm )mỹ(?! phẩm| thuật| tho| đình| phước| hưng| lợi| xuyên| an)|hoa kỳ|thuế quan|trung quốc|nhật bản|người nhật|yên nhật|hàn quốc|đài loan|ấn độ|châu âu|eurozone|eu|liên minh châu âu|nước anh|bảng anh|anh quốc|italy|nga|ukraine|trung đông|israel|iran|ả rập|saudi|brazil|mexico|canada|australia|singapore|thái lan|indonesia|malaysia|philippines|châu á|châu phi|mỹ latinh|thụy sĩ|thổ nhĩ kỳ|argentina|romania|ba lan|bồ đào nha|tây ban nha|hy lạp|moldova|phố wall|dow jones|nasdaq|s&p|nikkei|hang seng|kospi|opec|trump|biden|tập cận bình|putin|toàn cầu|thế giới|quốc tế|đô la|đồng usd|euro|nhân dân tệ|bitcoin|tiền số|tiền điện tử|ethereum|crypto|wb|imf|world bank|banxico|thượng viện|hạ viện|nhà trắng)(?![\p{L}])')
# Công ty nước ngoài: tin về họ thuộc Thế giới (trừ khi nói về Việt Nam)
$foreignCoRx = [regex]::new('(?<![\p{L}\d])(bank of america|citigroup|wells fargo|hsbc|ubs|manchester united|nvidia|anthropic|openai|apple|microsoft|google|alphabet|tesla|amazon|meta|oracle|intel|amd|tsmc|softbank|berkshire|jpmorgan|goldman sachs|morgan stanley|blackrock|netflix|alibaba|tencent|byd|xiaomi|huawei|sony|nike|walmart|coca-cola|pfizer|broadcom|micron|qualcomm|arm|spacex|xai|deepseek|blackberry)(?![\p{L}\d])', 'IgnoreCase')
$priceRx = [regex]::new('(?<![\p{L}])(giá vàng|vàng miếng|vàng nhẫn|tỷ giá|giá usd|giá đô|giá bạc|giá xăng|giá dầu)(?![\p{L}])')
$vnPriceRx = [regex]::new('(?<![\p{L}])(sjc|pnj|doji|bảo tín|phú quý|mi hồng|miếng|nhẫn|trong nước|tỷ giá trung tâm|vietcombank|ngân hàng thương mại|xăng ron|xăng e5|xăng e10|điều hành|petrolimex)(?![\p{L}])')
function Get-FinalCategory([string]$title, [string]$summary, [string]$cat) {
  $tl = $title.ToLowerInvariant()
  # "Quốc hội Mỹ", "Chính phủ Nhật Bản", "chứng khoán châu Á", "tỉnh Quảng Đông"...: cơ quan / thị trường nước ngoài, không phải dấu hiệu trong nước
  $tlVN = $foreignInstRx.Replace($tl, ' ')
  $isVN = $vnRx.IsMatch($tlVN)
  $isWorld = $worldRx.IsMatch($tl)
  # Tiêu đề mở đầu bằng một nước khác ("Nhật Bản hướng tới...") hoặc nói về cơ quan Mỹ (Thượng viện, Nhà Trắng...) và không nhắc Việt Nam -> Thế giới
  if (($foreignStartRx.IsMatch($tl) -or $foreignGovRx.IsMatch($tl)) -and $tl -notmatch '(?<![\p{L}])việt(?![\p{L}])|vn-index|việt nam') { return 'the-gioi' }
  # 1) Giá vàng, tỷ giá, giá xăng dầu: trong nước nếu nói về giá ở Việt Nam, không thì thế giới
  if ($priceRx.IsMatch($tl)) { if ($vnPriceRx.IsMatch($tl) -or $isVN) { return 'trong-nuoc' } else { return 'the-gioi' } }
  # 2) Công ty nước ngoài, không dính Việt Nam
  if ($foreignCoRx.IsMatch($title) -and -not $isVN) { return 'the-gioi' }
  # 3) Doanh nghiệp / mã cổ phiếu Việt Nam cụ thể
  #    Tên doanh nghiệp Việt / mã cổ phiếu: luôn là Doanh nghiệp (kể cả "Tòa án Mỹ ... Vingroup")
  # Bản tin thị trường chung (Phiên 22/12: Khối ngoại..., Theo dấu dòng tiền..., Nhịp đập thị trường...) -> Trong nước dù có nêu mã
  if ($marketWrapRx.IsMatch($tl)) { return 'trong-nuoc' }
  if ($companyRx.IsMatch($title) -or ((Get-Tickers $title).Count -and ($isVN -or -not $isWorld))) { return 'doanh-nghiep' }
  if ((Test-Company $title) -and ($isVN -or -not $isWorld)) { return 'doanh-nghiep' }
  # 4-6) Dấu hiệu Việt Nam rõ -> trong nước; nhắc nước ngoài -> thế giới; dấu hiệu yếu -> trong nước
  if ($isVN) { return 'trong-nuoc' }
  if ($isWorld) { return 'the-gioi' }
  if ($vnWeakRx.IsMatch($tl)) { return 'trong-nuoc' }
  # 6) Tiêu đề không rõ: xem phần tóm tắt
  $sl = ([string]$summary).ToLowerInvariant(); $slVN = $foreignInstRx.Replace($sl, ' ')
  $sVN = $vnRx.IsMatch($slVN); $sW = $worldRx.IsMatch($sl)
  if ($sVN -and -not $sW) { return 'trong-nuoc' }
  if ($sW -and -not $sVN) { return 'the-gioi' }
  # 7) Còn lại theo nguồn: Investing (mục thế giới) -> Thế giới; báo trong nước -> Trong nước
  if ($cat -eq 'the-gioi') { return 'the-gioi' }
  if ($cat -eq 'auto') { $c = Get-Category "$title $summary" 'auto'; if ($c -eq 'the-gioi') { return 'the-gioi' } }
  return 'trong-nuoc'
}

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
  $w = @((Remove-Accents $title) -replace '[^a-z0-9 ]', ' ' -split '\s+' | Where-Object { $_ -and -not $stopWords.ContainsKey($_) })
  $set = New-Object 'System.Collections.Generic.HashSet[string]'
  for ($k = 0; $k -lt $w.Count - 1; $k++) { [void]$set.Add($w[$k] + ' ' + $w[$k + 1]) }
  return ,$set
}
function Get-Hits([string]$text, $words) { $n = 0; foreach ($w in $words) { if ($text.Contains($w)) { $n++ } }; return $n }

$rows = foreach ($i in $list) {
  [ordered]@{
    title = [string]$i.title; link = [string]$i.link; summary = [string]$i.summary; image = [string]$i.image
    source = [string]$i.source; feed = $(if ($i.feed) { [string]$i.feed } else { [string]$i.category }); category = (Get-FinalCategory ([string]$i.title) ([string]$i.summary) $(if ($i.feed) { [string]$i.feed } else { [string]$i.category })); tickers = @($i.tickers | Where-Object { $_ }); date = [string]$i.date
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
  $s += [Math]::Min($r.alsoIn.Count * 1.5, 3)
  $s -= [Math]::Min((Get-Hits $all $soft) * 3, 6)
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
