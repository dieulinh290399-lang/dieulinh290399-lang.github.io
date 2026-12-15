# Diệu Linh Tài Chính — trang web tin tức & dữ liệu

## Điểm tin sáng (tự động)
`scripts/build_bulletin.ps1` chạy sau mỗi lần lấy tin: soạn bản nháp cho sáng hôm sau, và lần chạy đầu tiên sau 7h sáng
thì chốt bản chính thức (không sửa nữa). Khung giờ: 7h sáng hôm trước đến 7h sáng ngày đăng.
Mỗi ngày: 5 tin thế giới, 6 tin vĩ mô/thị trường, 8 tin doanh nghiệp, xếp theo điểm quan trọng.
Soạn lại một ngày: `powershell -ExecutionPolicy Bypass -File scripts/build_bulletin.ps1 -Date 2026-12-15`.

Ảnh 16:9 nằm ngay trong trang Điểm tin sáng ("Tải ảnh PNG"); "Chọn lại tin, sửa chữ" để đổi tin và sửa chữ trên ảnh
(được nhớ trên trình duyệt theo từng ngày).

## Lọc tin quan trọng
Điểm mỗi tin tính trong `scripts/fetch_news.ps1` (phần "Chấm điểm tin quan trọng"): từ khoá chứng khoán, tài chính;
có mã cổ phiếu; nhiều báo cùng đưa tin; trừ điểm tin đời sống, quảng cáo. Tin quan trọng là tin có điểm từ
`$importantScore` (mặc định 4) trở lên. Muốn lọc chặt hơn thì tăng số này; thêm từ khoá ở `$strong` / `$soft`.

## Vĩ mô Việt Nam
30 chỉ tiêu trong 16 nhóm (GDP, lạm phát, lãi suất, PMI, tín dụng, huy động, tiền tệ, FDI, tiêu dùng, đầu tư, sản xuất,
xuất nhập khẩu, vận tải, bất động sản, trái phiếu, lao động) lấy từ các trang công khai của **dulieukinhte.com**
(giấy phép CC BY 4.0: luôn ghi nguồn "Dữ Liệu Kinh Tế" kèm link về trang gốc của từng chỉ tiêu).
`scripts/fetch_macro.ps1` chạy mỗi ngày 1 lần, mỗi trang tải 1 lần, nghỉ 2 giây giữa các trang.
Thêm hoặc đổi chỉ tiêu: sửa `data/vi-mo-nguon.json` (trang nguồn, tên dòng trong bảng, đơn vị).

Tra cứu chi tiết: script lấy **toàn bộ dòng** của khoảng 60 trang nguồn (mục `detail` trong `data/vi-mo-nguon.json`),
khoảng 1.900 chỉ tiêu, giữ cấp cha – con (ví dụ Doanh số ô tô › Toyota › Hilux), ghi ra `data/vi-mo/<nhóm>.json`
và danh sách tìm kiếm `data/vi-mo/index.json`. Trên trang Vĩ mô: thanh chọn nhóm để duyệt và ô tìm kiếm (gõ không dấu).
Link thẳng tới một nhóm: `#/vi-mo/lai-suat`, `#/vi-mo/xuat-nhap-khau`…

## Cập nhật thị trường
Chỉ số VN-Index, VN30, Large/Mid/Small Cap lấy tự động từ khung "Chỉ số thị trường" công khai của vietstock.vn
(`scripts/fetch_market.ps1` → `data/chi-so.json`, kèm lưu giá đóng cửa từng ngày để vẽ biểu đồ).
Thanh khoản (tổng, khớp lệnh, thỏa thuận), số mã tăng/giảm, khối ngoại, tự doanh, độ rộng MA20/50/200, ngành ICB,
mã kéo/đè chỉ số: lấy tự động từ **API chính thức SSI FastConnect** (`scripts/fetch_ssi.ps1` → `data/thi-truong.json`).
Trong phiên chỉ cập nhật số tổng hợp; sau 15h05 chạy một lần đầy đủ (khoảng 4 phút, gọi dữ liệu từng mã HOSE).
Khoá SSI: trên máy để trong `secrets/ssi-fastconnect.json` (không đưa lên GitHub);
trên GitHub đặt ở Settings → Secrets and variables → Actions, tên `SSI_API_KEY` và `SSI_API_SECRET`.
Khi chưa có khoá SSI, trang dùng bảng Google Sheets (`scripts/fetch_sheet.ps1`, xem `google-sheets/HUONG-DAN.md`).
Trang Thị trường có nút tải ảnh "Tổng hợp thị trường" (khổ dọc 1200×1700) vẽ từ các số liệu này.
Phần "Diễn biến phiên" tự lấy từ tin tức.

Trang tĩnh, đặt miễn phí trên GitHub Pages. Không cần máy chủ, không cần cơ sở dữ liệu.

## Các mục
| Mục | File dữ liệu | Cập nhật |
|---|---|---|
| Tin tức thị trường | `data/news.json` | **Tự động** mỗi 30 phút (6h–22h) bằng GitHub Actions |
| Điểm tin sáng | `data/diem-tin.json` + ảnh trong `assets/img/` | Thêm một mục mới mỗi sáng |
| Vĩ mô | `data/vi-mo.json` | Đang là **dữ liệu minh hoạ**, cần thay số thật |
| Hàng hóa | `data/hang-hoa.json` | Đang là **dữ liệu minh hoạ**, cần thay số thật |
| Bài viết | `data/bai-viet.json` | Thêm bài; điền mã video YouTube vào ô `youtube` |

## Nguồn tin tự động
CafeF, Vietstock, VnExpress, Investing (RSS công khai). Trang chỉ lưu tiêu đề, tóm tắt ngắn, ảnh đại diện và link về bài gốc.
Muốn thêm hoặc bớt nguồn: sửa danh sách `$feeds` trong `scripts/fetch_news.ps1`.
Mã cổ phiếu được nhận diện tự động từ chữ viết hoa 3 ký tự nên đôi khi nhận nhầm; thêm từ bị nhầm vào `$notTickers`.

## Xem thử trên máy
```powershell
powershell -ExecutionPolicy Bypass -File scripts/serve.ps1
```
Rồi mở http://localhost:8080. Lấy tin mới: `powershell -ExecutionPolicy Bypass -File scripts/fetch_news.ps1`.

## Đưa lên mạng (GitHub Pages)
1. Tạo tài khoản GitHub, tạo repository mới (ví dụ `chungkhoancungban`).
2. Tải toàn bộ thư mục này lên repository.
3. Settings → Pages → Source: *Deploy from a branch*, chọn nhánh `main`, thư mục `/ (root)`.
4. Settings → Actions → General → Workflow permissions: chọn *Read and write permissions* để máy tự cập nhật tin.
5. Tab Actions → "Cập nhật tin tức" → *Run workflow* để chạy lần đầu.
