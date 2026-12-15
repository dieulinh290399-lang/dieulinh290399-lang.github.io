# Bảng nhập số liệu thị trường (Google Sheets)

## Tạo bảng (làm 1 lần)
1. Mở https://sheets.google.com → tạo bảng tính trống, đặt tên "Số liệu thị trường".
2. **Tệp → Nhập → Tải lên** → chọn file `mau-nhap-lieu-thi-truong.csv` (trong thư mục này)
   → chọn "Thay thế bảng tính hiện tại" → **Nhập dữ liệu**.
3. **Tệp → Chia sẻ → Công bố lên web** → chọn trang tính đầu tiên, định dạng **Giá trị được phân tách bằng dấu phẩy (.csv)**
   → **Công bố**. Sao chép đường link hiện ra (dạng `https://docs.google.com/spreadsheets/d/e/.../pub?output=csv`).
4. Dán link đó vào file `data/config.json` của trang web:
   ```json
   { "sheetCsvUrl": "https://docs.google.com/spreadsheets/d/e/.../pub?output=csv" }
   ```

Lưu ý: "Công bố lên web" nghĩa là ai có link cũng xem được bảng này. Chỉ để số liệu thị trường trong bảng, không để thông tin khách hàng.

## Mỗi ngày sau 15h (5–10 phút)
Chỉ sửa cột **GiaTri** (và cột **ThanhKhoan** ở các dòng ngành). Không đổi cột **Muc**.

| Muc | Nhập gì | Lấy ở đâu |
|---|---|---|
| PHIEN | Ngày phiên, dạng dd/mm/yyyy | |
| THANH_KHOAN, SO_VOI_PHIEN_TRUOC, THOA_THUAN | Giá trị giao dịch HOSE (tỷ), % so với phiên trước, thỏa thuận HSX (tỷ) | iBoard SSI / Vietcap |
| MA | % mã trên MA20, MA50, MA200 | Vietcap → Độ rộng |
| KEO_CHI_SO, DE_CHI_SO | Mỗi mã một dòng, ghi ở cột **Ten** | Vietcap → Nhóm dẫn dắt |
| KN_RONG, TD_RONG | Mua bán ròng cả phiên của khối ngoại / tự doanh (tỷ, âm là bán ròng) | iBoard SSI / Vietcap |
| KN_MUA, KN_BAN, TD_MUA, TD_BAN | Mã ở cột **Ten**, giá trị ròng ở **GiaTri** (bán ròng ghi số âm) | iBoard SSI / Vietcap |
| NGANH_TANG, NGANH_GIAM | Tên ngành ở **Ten**, % ở **GiaTri**, thanh khoản (tỷ) ở **ThanhKhoan** | SSStock |

- Muốn thêm hay bớt mã, ngành: thêm hoặc xoá dòng, giữ nguyên chữ ở cột Muc.
- Viết số kiểu Việt Nam (14.372 hoặc 3,98) hay kiểu Mỹ (14,372 hoặc 3.98) đều được.
- Các chỉ số VN-Index, VN30, Largecap, Midcap, Smallcap **không cần nhập**: trang tự lấy từ Vietstock.
- Mua bán ròng cả phiên được lưu lại mỗi ngày, sau 10 phiên biểu đồ 10 phiên sẽ đầy đủ.

Trang web đọc lại bảng mỗi 30 phút (6h–22h). Muốn cập nhật ngay: trên GitHub vào **Actions → Cập nhật tin tức → Run workflow**.
Google mất khoảng 5 phút để link công bố nhận số mới sau khi bạn sửa bảng.
