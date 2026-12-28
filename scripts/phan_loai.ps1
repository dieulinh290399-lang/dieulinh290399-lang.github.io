# Xếp tin vào 3 mục: Thế giới / Trong nước / Doanh nghiệp (dùng trong fetch_news.ps1)
# Trong nước = thị trường chứng khoán chung + kinh tế tài chính + chính trị. Tin của riêng một doanh nghiệp/mã -> Doanh nghiệp.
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
    if ((Test-Listed $code) -and -not $found.Contains($code)) { $found.Add($code) }
  }
  return ,$found.ToArray()
}

# ---------- tin doanh nghiệp: nhắc tới một doanh nghiệp / mã cổ phiếu cụ thể ----------
# Mục Vĩ mô và Thị trường chỉ giữ tin chung; tin có doanh nghiệp hay mã cụ thể chuyển sang Doanh nghiệp.
$companyNames = 'vng|tân hiệp phát|đặng lê nguyên vũ|trung nguyên legend|kis|kafi|vinataba|vinachem|pvoil|rồng việt|bình sơn|vingroup|vinhomes|vincom|vinfast|vinpearl|vinschool|vinmec|vietjet|vietnam airlines|bamboo airways|vietcombank|vietinbank|bidv|agribank|techcombank|vpbank|mb bank|mbbank|sacombank|hdbank|tpbank|lpbank|seabank|eximbank|nam a bank|abbank|bac a bank|pvcombank|kienlongbank|hòa phát|hoà phát|masan|wincommerce|fpt|viettel|vnpt|mobifone|pnj|thế giới di động|điện máy xanh|bách hóa xanh|bách hoá xanh|novaland|thaco|sun group|petrolimex|petrovietnam|pv gas|pv power|pvi|vinamilk|sabeco|habeco|đất xanh|khang điền|nam long|becamex|kinh bắc|gelex|hagl|hoàng anh gia lai|vndirect|vietcap|dohaco|aeon|samsung|toyota|honda|hyundai|grab|shopee|lazada|tiki|unilever|nestle|heineken|vinatex|vinacomin|geleximco|t&t group|hưng thịnh|phát đạt|ecopark|masterise|capitaland|lotte|gamuda|vietravel|tôn hoa sen|hoa sen group|nhựa bình minh|gemadept|vinaconex|coteccons|xây dựng hòa bình|fecon|đèo cả|imexpharm|traphaco|bảo việt|prudential|manulife|dai-ichi|vietsovpetro|lọc hóa dầu bình sơn|formosa|vsip|amata|idico|sonadezi|thaiholdings|vĩnh hoàn|nam việt|minh phú|dabaco|kido|nutifood|th true milk|highlands|phúc long|co\.opmart|saigon co\.op|momo|vnpay|zalopay|mixue|vinasun|vinspeed|boeing|airbus|central retail|go! việt nam|vng|xanh sm|gsm|vietlott|mường thanh|tasco|vietnam post|viettel post|ghn|ahamove|be group|cen land|danh khôi|văn phú|sudico|licogi|cienco|vnsteel|thép nam kim|tôn đông á|pomina|vicem|vissai|vinacapital|dragon capital|ssi am|mirae asset|kb securities'
$companyRx = [regex]::new('(?<![\p{L}\d])(' + $companyNames + ')(?![\p{L}\d])', 'IgnoreCase')
$companyGeneric = [regex]::new('(?<![\p{L}])(ceo|["\u201C\u2018\u0027]vua [\p{L}]+|ông lớn|bầu (đức|hiển|thụy|kiên)|(một|hai|ba|bộ đôi|cặp|2|3) cổ phiếu|cổ phiếu (dược|vừa|tăng \d|giảm \d|bluechip)|chốt ngày|chốt quyền|mua lại trước hạn|lô trái phiếu|cái tên lạ|doanh thu gấp|vượt kế hoạch|lãi kỷ lục|lỗ kỷ lục|(?<!dự )báo lãi(?! suất)|báo lỗ|nhà máy lọc|dung quất|thị giá|giao dịch nội bộ|người nhà|thành viên hđqt|một doanh nghiệp|doanh nghiệp việt lắp|công ty|tập đoàn|ctcp|cổ đông|đhđcđ|hđqt|cổ tức|cổ phiếu thưởng|phát hành cổ phiếu|chào bán|niêm yết (bổ sung|thêm|gần|hơn|\d)|hủy niêm yết|huỷ niêm yết|thoái vốn|thâu tóm|tổng giám đốc|lãi ròng|lợi nhuận sau thuế|kế hoạch kinh doanh|đại gia|giải chấp|kỳ lân|cá mập" [a-zđ])', 'IgnoreCase')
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
  if ([regex]::IsMatch($title, '([Tt]ỷ phú|[Ll]ãnh đạo|[Cc]hủ tịch|[Cc]ổ đông lớn|[Nn]gười nhà) (?!Quốc hội|Nước|UBND|HĐND|Mặt trận|Hà Nội|TP|Tỉnh|Đảng|Chính phủ|Bộ|NHNN|Trung ương|Fed|Trump)\p{Lu}|(?i:một cổ phiếu|một mã|(giảm sàn|tăng trần|kịch trần|nằm sàn) \d+ phiên|đăng ký (mua|bán|giao dịch))', [System.Text.RegularExpressions.RegexOptions]::None)) { return $true }
  return $companyGeneric.IsMatch($title)
}
# ---------- 3 mục: Thế giới / Trong nước / Doanh nghiệp ----------
# Dấu hiệu tin trong nước (xét trên tiêu đề, chữ thường)
$vnRx = [regex]::new('(?<![\p{L}])(việt nam|việt|vn-index|vnindex|vn30|hose|hnx|upcom|nhnn|ngân hàng nhà nước|chính phủ|thủ tướng|phó thủ tướng|chủ tịch nước|tổng bí thư|quốc hội|bộ tài chính|bộ công thương|bộ xây dựng|bộ kế hoạch|bộ nông nghiệp|bộ giao thông|bộ y tế|ủy ban chứng khoán|ubck|tp\.? ?hcm|tp hồ chí minh|hà nội|đà nẵng|hải phòng|cần thơ|bình dương|đồng nai|bắc ninh|quảng ninh|khánh hòa|gia lai|cao bằng|lào cai|lạng sơn|thái nguyên|phú thọ|hưng yên|ninh bình|thanh hóa|nghệ an|hà tĩnh|quảng trị|quảng ngãi|đắk lắk|lâm đồng|tây ninh|đồng tháp|vĩnh long|an giang|cà mau|huế|điện biên|lai châu|sơn la|tuyên quang|miền bắc|miền nam|miền trung|đầu tư công|hiệp định art|sầu riêng|cá tra|kiều bào|tỷ đồng|triệu đồng|đồng/|vnđ|vnd|khối ngoại|tự doanh|ctck|trong nước|sjc|lãi suất huy động|vamc|ngân sách nhà nước|nsnn|kcn|khu công nghiệp)(?![\p{L}])')
# Dấu hiệu yếu: thường là tin trong nước nếu tiêu đề không nhắc nước ngoài
$vnWeakRx = [regex]::new('(?<![\p{L}])(nghìn tỷ|ngàn tỷ|nợ xấu|nội địa|tỉnh|ngân hàng|doanh thu|doanh nghiệp|trái phiếu|công nghệ số|tín dụng|tiền gửi|tiết kiệm|xuất khẩu|nhập khẩu|nhập siêu|xuất siêu|nông sản|người dân|hộ kinh doanh|nghị định|thông tư|bộ trưởng|cao tốc|sân bay|đường sắt|metro|chung cư|căn hộ|đất nền|bất động sản|giá vàng|liên ngân hàng|tỷ giá trung tâm|ngân sách|thuế|kho bạc|địa phương|cổ phiếu|chứng khoán|vốn hóa|thanh khoản|nhà đầu tư)(?![\p{L}])')
$foreignPlaces = 'mỹ|hoa kỳ|trung quốc|nhật bản|nhật|hàn quốc|đài loan|ấn độ|châu âu|eu|anh|đức|pháp|nga|ukraine|italy|canada|úc|australia|brazil|indonesia|thái lan|singapore|malaysia|philippines|châu á|quảng đông|thượng hải|bắc kinh|hồng kông|thâm quyến|chiết giang|giang tô'
$foreignInstRx = [regex]::new('(?<![\p{L}])(quốc hội|chính phủ|thủ tướng|phó thủ tướng|tổng thống|bộ trưởng|bộ tài chính|bộ thương mại|tòa án|thượng viện|hạ viện|ngân hàng trung ương|chứng khoán|cổ phiếu|thị trường chứng khoán|nhà đầu tư|người dân|xuất khẩu|nhập khẩu|thuế|ngân sách|lãi suất|giá vàng|bất động sản|tỉnh|thành phố|doanh nghiệp|ngân hàng|kinh tế|lạm phát|gdp|trái phiếu) (của )?(' + $foreignPlaces + ')(?![\p{L}])')
$foreignStartRx = [regex]::new('(^|[:;] )\W*(đức|pháp|mỹ|hoa kỳ|trung quốc|nhật bản|hàn quốc|đài loan|ấn độ|châu âu|eurozone|liên minh châu âu|nga|ukraine|italy|canada|australia|brazil|indonesia|thái lan|singapore|malaysia|philippines|châu á|israel|iran|saudi|ả rập|thổ nhĩ kỳ|argentina|mexico|chính quyền trump|ông trump|tổng thống)(?![\p{L}])')
$marketWrapRx = [regex]::new('^\W*(phiên (sáng |chiều )?\d{1,2}\/\d{1,2}|theo dấu dòng tiền|nhịp đập thị trường|thị trường chứng khoán (phiên|tuần|ngày)|chứng khoán (phiên|tuần|ngày|hôm nay)|góc nhìn chuyên gia|vn-index|khối ngoại (mua|bán)|dòng tiền (phân hóa|tuần|phiên)|tuần \d{1,2}-\d{1,2}\/\d{1,2})')
$foreignGovRx = [regex]::new('(?<![\p{L}])(thượng viện|hạ viện|nhà trắng|lầu năm góc|quốc hội (mỹ|nhật|anh|đức|pháp|hàn)|bộ thương mại mỹ|bộ tài chính mỹ)(?![\p{L}])')
# Dấu hiệu tin thế giới
$worldRx = [regex]::new('(?<![\p{L}])(fed|ecb|boj|boe|pboc|ngân hàng trung ương|cục dự trữ liên bang|(?<!thẩm )(?<!phú )(?<!đông )mỹ(?! phẩm| thuật| tho| đình| phước| hưng| lợi| xuyên| an)|hoa kỳ|thuế quan|trung quốc|nhật bản|người nhật|yên nhật|hàn quốc|đài loan|ấn độ|châu âu|eurozone|eu|liên minh châu âu|nước anh|bảng anh|anh quốc|italy|nga|ukraine|trung đông|israel|iran|ả rập|saudi|brazil|mexico|canada|australia|singapore|thái lan|indonesia|malaysia|philippines|châu á|châu phi|mỹ latinh|thụy sĩ|thổ nhĩ kỳ|argentina|romania|ba lan|bồ đào nha|tây ban nha|hy lạp|moldova|phố wall|dow jones|nasdaq|s&p|nikkei|hang seng|kospi|opec|trump|biden|tập cận bình|putin|(kinh tế|thị trường|nợ|chứng khoán|thương mại|vàng|dầu) (toàn cầu|thế giới)|dự báo thế giới|đô la|đồng usd|euro|nhân dân tệ|bitcoin|tiền số|tiền điện tử|ethereum|crypto|wb|imf|world bank|banxico|thượng viện|hạ viện|nhà trắng)(?![\p{L}])')
# Công ty nước ngoài: tin về họ thuộc Thế giới (trừ khi nói về Việt Nam)
$foreignCoRx = [regex]::new('(?<![\p{L}\d])(bank of america|citigroup|wells fargo|hsbc|ubs|manchester united|nvidia|anthropic|openai|apple|microsoft|google|alphabet|tesla|amazon|meta|oracle|intel|amd|tsmc|softbank|berkshire|jpmorgan|goldman sachs|morgan stanley|blackrock|netflix|alibaba|tencent|byd|xiaomi|huawei|sony|nike|walmart|coca-cola|pfizer|broadcom|micron|qualcomm|arm|spacex|xai|deepseek|blackberry)(?![\p{L}\d])', 'IgnoreCase')
$priceRx = [regex]::new('(?<![\p{L}])(giá vàng|vàng miếng|vàng nhẫn|tỷ giá|giá usd|giá đô|giá bạc|giá xăng, dầu|giá xăng|giá dầu)(?![\p{L}])')
$vnPriceRx = [regex]::new('(?<![\p{L}])(sjc|pnj|doji|bảo tín|phú quý|mi hồng|miếng|nhẫn|trong nước|tỷ giá trung tâm|vietcombank|ngân hàng thương mại|xăng ron|xăng e5|xăng e10|điều hành|trước tết|tết nguyên đán|từ 15h|giá xăng, dầu|giá xăng dầu|giá vàng hôm nay|petrolimex)(?![\p{L}])')

# ---------- Nhận diện bổ sung ----------
# Danh sách mã đang niêm yết (từ bảng giá SSI): chữ in hoa 3 ký tự chỉ là mã cổ phiếu khi có trong danh sách này
$listed = $null
$pxFile = Join-Path (Split-Path -Parent $PSScriptRoot) 'data/gia-cp.json'
if (Test-Path $pxFile) {
  try {
    $px = [System.IO.File]::ReadAllText($pxFile, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
    $codes = @($px.p.PSObject.Properties.Name)
    if ($codes.Count -gt 500) { $listed = New-Object 'System.Collections.Generic.HashSet[string]'; foreach ($c in $codes) { [void]$listed.Add($c) } }
  } catch { Write-Warning "Không đọc được danh sách mã: $($_.Exception.Message)" }
}
function Test-Listed([string]$code) { return ($notTickers -notcontains $code) -and ($null -eq $listed -or $listed.Contains($code)) }

# Tên riêng không phải âm tiết tiếng Việt (Viglacera, LILAMA, Timo, HD Securities...) -> nhiều khả năng là tên doanh nghiệp
$sylRx = [regex]::new('^(ngh|ng|nh|ch|gh|gi|kh|ph|qu|th|tr|[bcdghklmnprstvx])?[aeiouy]{1,3}(ch|ng|nh|[cmnpt])?$')
$okWords = New-Object 'System.Collections.Generic.HashSet[string]'
('index blog hose upcom hnx vneid margin internet online offline logistics covid data center centre fintech blockchain crypto big tech techs bluechip bluechips midcap large cap ' +
 'prime standard board vietstock daily btmc doji metro robot robotaxi container smartphone app game startup stablecoin token bitcoin dollar euro asean opec apec brics nato ' +
 'nhnn ubck ubcknn vsdc ttck ctck ctcp tnhh bhxh bhyt cccd thpt csgt noxh grdp khcn dnnn ubnd vnnic tphcm nsnn gtgt tndn tncn lnst lntt vcsh kqkd ptkt esop msci ftse cptpp evfta rcep ' +
 'pleiku krong lak dak kon halal carbon net zero noel black friday world bank forum davos top hot call put forward swap repo basel ifrs vingroup-index sandbox green growth ' +
 'russell emerging markets frontier global state street imf fdi odas city super sale website email facebook tiktok youtube zalo google viettel').Split(' ') | ForEach-Object { [void]$okWords.Add($_) }
function Get-Plain([string]$s) {
  $sb = New-Object Text.StringBuilder
  foreach ($ch in $s.ToLowerInvariant().Normalize([Text.NormalizationForm]::FormD).ToCharArray()) {
    if ([Globalization.CharUnicodeInfo]::GetUnicodeCategory($ch) -ne [Globalization.UnicodeCategory]::NonSpacingMark) { [void]$sb.Append($ch) }
  }
  return $sb.ToString().Replace([string][char]0x111, 'd')
}
function Test-Brand([string]$title) {
  foreach ($m in [regex]::Matches($title, '(?<![\p{L}\d])\p{Lu}[\p{L}\d]{3,}(?![\p{L}\d])')) {
    $p = Get-Plain $m.Value
    if ($p -match '\d' -or $sylRx.IsMatch($p) -or $okWords.Contains($p) -or $worldRx.IsMatch($m.Value.ToLowerInvariant())) { continue }
    return $true
  }
  return $false
}
# Tên doanh nghiệp tiếng Việt: "Dầu khí Nam Sông Hậu", "Cao su Sao Vàng", "gia đình ông Đào Hữu Huyền"
$sectorNameRx = [regex]::new('(?<![\p{L}])([Dd]ầu khí|[Cc]ao su|[Vv]ận tải|[Xx]i măng|[Dd]ệt may|[Ss]ữa|[Gg]ỗ|[Hh]óa chất|[Pp]hân bón|[Đđ]ạm|[Mm]ía đường|[Dd]u lịch|[Nn]hiệt điện|[Tt]hủy điện|[Đđ]ịa ốc|[Hh]ãng|[Vv]í|[Cc]huỗi|[Tt]hương hiệu) (?!Việt|Mỹ|Trung|Nhật|Hàn|Nga|Hà Nội|TP|Đà|Hải|Quảng|Cần|Biển)\p{Lu}[\p{Ll}]')
$personRx = [regex]::new('(gia đình|vợ|con trai|con gái|em trai|người nhà) (ông|bà|chủ tịch|sếp)|(?<![\p{L}])(Shark|[Bb]ầu|[Dd]oanh nhân|[Nn]hà sáng lập) \p{Lu}')
$stockPickRx = [regex]::new('(?<![\p{L}\d])(\d+ (cổ phiếu|mã) (?!sàn|hnx|giảm|tăng|chuyển)|top \d* ?cổ phiếu|cổ phiếu (nào|đắt nhất|nóng|đáng chú ý|của)|lãnh đạo doanh nghiệp|loạt lãnh đạo|chào sàn|lên sàn|chuyển nhà|vừa trở thành|nữ chủ tịch|ngân hàng đầu tiên)')
$world2Rx = [regex]::new('(?<![\p{L}])(rbi|rba|rbnz|snb|bok|boc|wgc|bca|pce|dxy|dollar|hợp đồng tương lai|elon musk|ông powell|warsh|đình chiến|cổ phiếu ai|cổ phiếu [\p{L} ]{0,12}do ai|ai chọn|đại bàng lớn nhất thế giới)(?![\p{L}])')
# Tin dòng tiền chỉ nói về một vài mã ("gom 430 tỷ tại một cổ phiếu") là tin doanh nghiệp, trừ khi nói cả phiên VN-Index
$flowOneRx = [regex]::new('(tại|vào) (một|bộ đôi|hai|ba|\d+) (cổ phiếu|mã)')
$promoRx = [regex]::new('(ai chọn|do ai chọn|ai của chúng tôi|các chiến lược ai|mục tiêu giá tăng đưa)')

# Bản tin chung của cả thị trường (có thể nêu vài mã trong tiêu đề)
$wrap2Rx = [regex]::new('^\W*(khối ngoại|tự doanh|blog chứng khoán|vốn ngoại|[^:]{0,20}vốn ngoại chuẩn bị|nhà đầu tư (nước ngoài|ngoại|cá nhân)|vietstock daily|phân tích kỹ thuật phiên|\d{1,2}/\d{1,2}: đọc gì|thị trường chứng quyền|thị trường chứng khoán|chứng khoán (việt nam|đỏ|xanh|giảm|tăng|khớp|“|")|vì sao chứng khoán|cổ phiếu (sàn )?hnx|ngày mai|hôm nay, \d+ cổ phiếu)')
# Cơ quan nhà nước ban hành/đề xuất chính sách: không coi là tin doanh nghiệp chỉ vì có chữ "công ty", "tập đoàn"
$policyRx = [regex]::new('^\W*(đề xuất|sửa|dự thảo|nghị định|nghị quyết|thông tư|luật|quy định|từ (ngày )?\d|bộ |chính phủ|thủ tướng|phó thủ tướng|quốc hội|tổng bí thư|chủ tịch nước|chủ tịch quốc hội|nhnn|ngân hàng nhà nước|ủy ban chứng khoán|ubck|cục thuế|cơ quan thuế|tp\.? ?hcm|hà nội)')

# ---------- Thời sự quốc tế: chiến sự, ngoại giao ----------
$placeRx = [regex]::new('(?<![\p{L}])(mỹ|washington|nhà trắng|lầu năm góc|cuba|havana|caribe|caribê|venezuela|nga|moskva|matxcơva|kremlin|ukraine|kyiv|iran|tehran|israel|gaza|palestine|hamas|hezbollah|liban|lebanon|syria|yemen|houthi|iraq|kuwait|saudi arabia|hormuz|biển đỏ|trung đông|trung quốc|bắc kinh|đài loan|triều tiên|hàn quốc|nhật bản|ấn độ|pakistan|afghanistan|thái lan|campuchia|myanmar|philippines|nato|eu|châu âu|liên hợp quốc|greenland|panama|colombia|mexico|sudan|serbia)(?![\p{L}])')
$warRx = [regex]::new('(?<![\p{L}])(tấn công(?! mạng)|không kích|tập kích|đòn đánh|chiến tranh(?! thương mại)|chiến sự|xung đột|giao tranh|tên lửa|ngừng bắn|đảo chính|tuyên chiến|đổ bộ|phong tỏa|phong toả|hoạt động quân sự|vũ lực|bốc cháy sau khi trúng|cắt (đứt )?quan hệ( ngoại giao)?)(?![\p{L}])')
$diploRx = [regex]::new('(?<![\p{L}])(tổng thống|chủ tịch|thủ tướng|ngoại trưởng|ngoại giao|bộ trưởng|nghị sĩ|đàm phán|hòa giải|hoà giải|trung gian|trừng phạt|đình chiến|thượng đỉnh|hội đàm|tàu chiến|quân đội|hải quân|binh sĩ|bầu cử|đắc cử|lên án|chỉ trích|cáo buộc|phản đối|không phận|căng thẳng|hạt nhân|thuế quan|fed|kinh tế|xuất khẩu|dầu)(?![\p{L}])')
$triviaRx = [regex]::new('(?<![\p{L}])(khoảnh khắc|cô gái|con gái|chụp ảnh|ảnh mình|qua ảnh|thì thầm|rapper|zootopia|đón giao thừa|xếp hàng|đắp chiếu|đời thực|tin tức thế giới \d|băng đảng|giẫm đạp)(?![\p{L}])')
$vnSubjectRx = [regex]::new('(?<![\p{L}])(việt nam|tô lâm|lê minh hưng|trần thanh mẫn|phạm gia túc|ngô lê văn|hà nội)(?![\p{L}])|^(phó )?thủ tướng (đề|dự|hội|gặp|tiếp|lên|kết)')
function Test-War([string]$t) { $t = $t.ToLowerInvariant(); return ($warRx.IsMatch($t) -and $placeRx.IsMatch($t)) }

function Get-FinalCategory([string]$title, [string]$summary, [string]$cat) {
  $tl = $title.ToLowerInvariant()
  # Chiến sự nước ngoài: kể cả khi Việt Nam lên tiếng ("Việt Nam kêu gọi chấm dứt hoạt động quân sự nhằm vào Cuba") vẫn là tin thế giới
  if ((Test-War $title) -and ($cat -eq 'quoc-te' -or $tl -match '^(đại sứ|việt nam (kêu gọi|phản đối|lên tiếng|lên án|quan ngại))')) { return 'the-gioi' }
  if ($cat -eq 'quoc-te') { if ($vnSubjectRx.IsMatch($tl)) { return 'trong-nuoc' } else { return 'the-gioi' } }
  # Bỏ các cụm chỉ nước ngoài trước khi tìm dấu hiệu Việt Nam: "Quốc hội Mỹ", "2 nghìn tỷ USD", "150 nghìn tỷ yên"
  $tlVN = $foreignInstRx.Replace($tl, ' ') -replace '(nghìn |ngàn )?tỷ (usd|yên|euro|won|bảng|nhân dân tệ|đô la|đô)', ' '
  $isVN = $vnRx.IsMatch($tlVN)
  $isWorld = $worldRx.IsMatch($tl) -or $world2Rx.IsMatch($tl)
  $clearVN = $tl -match '(?<![\p{L}])(việt|vn-index|vnindex|hose|hnx|upcom)(?![\p{L}])'
  if ($promoRx.IsMatch($tl)) { return 'the-gioi' }
  if (($foreignStartRx.IsMatch($tl) -or $foreignGovRx.IsMatch($tl)) -and -not $clearVN) { return 'the-gioi' }
  # 1) Giá vàng, tỷ giá, xăng dầu
  if ($priceRx.IsMatch($tl)) { if ($vnPriceRx.IsMatch($tl) -or $isVN) { return 'trong-nuoc' } else { return 'the-gioi' } }
  # 2) Công ty nước ngoài, không dính Việt Nam
  if ($foreignCoRx.IsMatch($title) -and -not $isVN) { return 'the-gioi' }
  # 3) Bản tin chung của thị trường chứng khoán Việt Nam
  $flowOne = $flowOneRx.IsMatch($tl) -and $tl -notmatch 'vn-index|^\W*phiên|theo dấu'
  $hot = $tl -match '\d+ cổ phiếu nóng|top cổ phiếu'
  # "Khối ngoại mua ròng FPT tuần thứ tư...": chỉ nói một mã
  if ($tl -match '^\W*(khối ngoại|tự doanh)' -and $tl -notmatch 'vn-index|phiên|theo dấu' -and ((Get-Tickers $title).Count -or $companyRx.IsMatch($title))) { $flowOne = $true }
  if (-not $hot -and -not $flowOne -and ($marketWrapRx.IsMatch($tl) -or $wrap2Rx.IsMatch($tl)) -and ($isVN -or -not $isWorld)) { return 'trong-nuoc' }
  # 4) Doanh nghiệp Việt Nam cụ thể
  $named = $companyRx.IsMatch($title)
  $tick = (Get-Tickers $title).Count -gt 0
  if ($named -or ($tick -and ($isVN -or -not $isWorld))) { return 'doanh-nghiep' }
  if ($isVN -or -not $isWorld) {
    # Tên viết tắt 3 chữ đứng đầu tiêu đề (CIM phát triển...) trên báo trong nước
    $lead = [regex]::Match($title, '^([A-Z]{2,3}) \p{Ll}')
    $isLead = $cat -ne 'the-gioi' -and $lead.Success -and $notTickers -notcontains $lead.Groups[1].Value
    $brand = $isLead -or (Test-Brand $title) -or $sectorNameRx.IsMatch($title) -or $personRx.IsMatch($title)
    # Mục thế giới của Investing/Vietstock: tên lạ mà không có dấu hiệu Việt Nam là công ty nước ngoài
    if ($brand -and $cat -eq 'the-gioi' -and -not $isVN) { return 'the-gioi' }
    if ($brand) { return 'doanh-nghiep' }
    if (-not $policyRx.IsMatch($tl) -and ((Test-Company $title) -or $stockPickRx.IsMatch($tl))) { return 'doanh-nghiep' }
  }
  # 5) Dấu hiệu Việt Nam rõ -> trong nước; nhắc nước ngoài -> thế giới; dấu hiệu yếu -> trong nước
  if ($isVN) { return 'trong-nuoc' }
  if ($isWorld) { return 'the-gioi' }
  if ($vnWeakRx.IsMatch($tl)) { return 'trong-nuoc' }
  # Báo trong nước mà tiêu đề không nhắc nước ngoài -> Trong nước
  if ($cat -in @('vi-mo','thi-truong','doanh-nghiep','trong-nuoc')) { return 'trong-nuoc' }
  $sl = ([string]$summary).ToLowerInvariant(); $slVN = $foreignInstRx.Replace($sl, ' ')
  $sVN = $vnRx.IsMatch($slVN); $sW = $worldRx.IsMatch($sl)
  if ($sVN -and -not $sW) { return 'trong-nuoc' }
  if ($sW -and -not $sVN) { return 'the-gioi' }
  if ($cat -eq 'the-gioi') { return 'the-gioi' }
  return 'trong-nuoc'
}

# ---------- Mục Trong nước: chứng khoán chung / kinh tế tài chính / chính trị ----------
$topMarket = [regex]::new('(?<![\p{L}])(chứng khoán|vn-index|vnindex|vn30|cổ phiếu|khối ngoại|tự doanh|hose|hnx|upcom|margin|nâng hạng|ttck|ctck|chứng quyền|dòng tiền cá mập|nhịp đập thị trường|vietstock daily)(?![\p{L}])')
$topEcon = [regex]::new('(?<![\p{L}])(kinh tế|lãi suất|tín dụng|nhnn|ngân hàng|tỷ giá|gdp|grdp|cpi|lạm phát|tăng trưởng|xuất khẩu|nhập khẩu|xuất nhập khẩu|nhập siêu|xuất siêu|fdi|đầu tư công|giải ngân|ngân sách|thu ngân sách|vat|chính sách thuế|thuế|giá vàng|vàng miếng|xăng dầu|giá xăng|giá điện|trái phiếu|bất động sản|nhà ở xã hội|tiền gửi|nợ xấu|nợ công|tài chính|pmi|sản xuất công nghiệp|bán lẻ|thương mại|hiệp định|lưới điện|nguồn điện|khu công nghiệp|đầu tư|tỷ usd)(?![\p{L}])')
$topPol = [regex]::new('(?<![\p{L}])(tổng bí thư|chủ tịch nước|chủ tịch quốc hội|thủ tướng|quốc hội|chính phủ|bộ chính trị|ban bí thư|trung ương đảng|ban chấp hành trung ương|đại hội đảng|bộ trưởng|nghị quyết|dự án luật|luật|bổ nhiệm|điều động|kỷ luật|đối ngoại|ngoại giao|hội đàm|chuyến thăm|thăm chính thức|sáp nhập (tỉnh|xã|bộ)|tinh gọn|chống tham nhũng)(?![\p{L}])')
$topLeader = [regex]::new('(?<![\p{L}])(tổng bí thư|chủ tịch nước|chủ tịch quốc hội|thủ tướng|bộ chính trị|ban bí thư|trung ương đảng|quốc hội)(?![\p{L}])')
$topMacro = [regex]::new('(?<![\p{L}])(gdp|cpi|lạm phát|tăng trưởng (kinh tế|tín dụng|gdp)|kinh tế việt nam|lãi suất|tỷ giá|nhnn|ngân hàng nhà nước|xuất nhập khẩu|xuất khẩu|fdi|đầu tư công|ngân sách|chính sách tiền tệ|nợ công|bộ tài chính|bộ công thương|tín dụng|tiền gửi)(?![\p{L}])')
# Chuyện đời sống, vụ án, giao thông địa phương: vẫn lưu nhưng không coi là tin quan trọng
$offTopic = [regex]::new('(?<![\p{L}])(chế tạo|chuyến xe|bị cáo|truy tố|tù|chung thân|khởi tố|chủ spa|phạt nguội|làn xe|vành đai|hồ chứa|cầu vượt|cấm chăn nuôi|xe đạp|cán bộ yếu|thời tiết|học sinh|giáo viên|bệnh viện|tái định cư|tái chế|nhựa|robot công an|tàu ngầm|tên lửa|máy bay|đón chuyến bay|xuất cảnh|hoãn xuất cảnh|hóa đơn|câu hỏi giúp bạn|tiêu tiền|đường tỉnh|chủ tịch (phường|xã))(?![\p{L}])')
function Get-Topic([string]$title) {
  $tl = $title.ToLowerInvariant()
  if ($topMarket.IsMatch($tl)) { return 'chung-khoan' }
  if ($offTopic.IsMatch($tl)) { return '' }
  if ($topMacro.IsMatch($tl)) { return 'kinh-te' }
  if ($topPol.IsMatch($tl)) { return 'chinh-tri' }
  if ($topEcon.IsMatch($tl)) { return 'kinh-te' }
  return ''
}
