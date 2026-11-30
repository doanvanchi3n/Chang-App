# FEAT-31/32 — Bản nháp, áp dụng và hoàn tác kế hoạch

M45 → M46 giải thích hoặc M47 chỉnh sửa → lưu bản nháp → M45 → áp dụng → M48.
M49 giữ yêu cầu để thử lại, sửa hoặc mở form xếp lịch thủ công. M50 mở lại bản
nháp/kết quả, lưu quyền dữ liệu và xem lịch sử. Giao diện dùng chung cho mobile,
tablet và desktop; hỗ trợ chữ lớn và thao tác bàn phím.

Quy tắc nghiệm thu:

- Chỉnh thứ tự, giờ, thời lượng hoặc bỏ khối chỉ sửa bản nháp; có xác nhận khi rời
  chỉnh sửa chưa lưu. Giải thích dựa trên yêu cầu và dữ liệu thực sự đã dùng.
- Áp dụng có kiểm tra lại quyền sở hữu, trạng thái công việc, phiên bản bản nháp,
  thời gian và xung đột ngay tại máy chủ; ghi cả batch hoặc không ghi gì.
- Bấm lại/thử lại không thêm lịch trùng; không tạo lại hay hoàn thành công việc gốc.
- Hoàn tác chỉ gỡ các sự kiện của đúng đợt áp dụng. Nếu một sự kiện đã sửa/xóa sau
  đó, dừng toàn bộ hoàn tác và báo rõ; giữ lịch khác và lịch sử.
- Quyền mặc định: công việc được chọn bật, lịch được chọn bật, ghi chú tuần tắt.
  Quyền mới áp dụng cho yêu cầu mới; không xóa hội thoại hay lịch đã tạo.
- Trợ lý AI **chưa cấu hình API**. Xem trước/chỉnh sửa/áp dụng bản nháp theo quy
  tắc hoạt động độc lập với provider hội thoại sau khi chạy các migration cần thiết.

## SQL cần chạy

Sau các migration đã ghi trong [hướng dẫn M38–M44](15_STATISTICS_MILESTONES_AND_ASSISTANT.md),
chạy [20261130050000_feat31_32_plan_lifecycle.sql](../supabase/migrations/20261130050000_feat31_32_plan_lifecycle.sql)
trong Supabase SQL Editor. File không thêm dữ liệu mẫu hoặc chứa khóa API.
Migration chạy lại được, giữ bản nháp M44 cũ trong lịch sử, thêm phiên bản bản nháp,
quyền dữ liệu và lịch sử riêng theo tài khoản. RPC ghi có kiểm tra chủ sở hữu;
bảng lịch sử chỉ cho người dùng đọc. Xóa hội thoại giữ các kế hoạch/lịch sử để còn
hoàn tác. Mỗi lần áp dụng lưu ảnh chụp các sự kiện để phát hiện thay đổi trước khi gỡ.

Sự kiện nghỉ dùng loại `PERSONAL`, tự học dùng `STUDY`, nhắc trước 0 phút; không
tự bắt đầu phiên tập trung. Các thao tác lịch từ ứng dụng cùng khóa theo tài khoản
để kiểm tra trùng giờ và ghi batch trong một transaction. Lỗi trùng, dữ liệu cũ,
thời gian đã qua hoặc thay đổi sau áp dụng đều có thông báo và không ghi dở batch.
Hoàn tác thành công giữ trạng thái `REVERTED`; muốn áp dụng lại, tạo yêu cầu mới.

API hội thoại vẫn **chưa được cấu hình**. Nếu đã triển khai Edge Function bản cũ,
triển khai lại `study-assistant` để hỗ trợ quyền ghi chú tuần. Thiết lập endpoint,
khóa và model theo tài liệu M38–M44. Không đặt khóa AI trong Flutter.

## Kiểm tra sơ bộ

```bash
flutter test test/features/assistant test/features/progress/feat24_30_pages_test.dart --reporter expanded
node supabase/functions/study-assistant/handler_test.mjs
```

[Test SQL](../supabase/tests/feat31_32_plan_lifecycle.sql) dùng tài khoản và dữ liệu
giả trong transaction rồi rollback; chỉ chạy trên database kiểm thử dùng riêng.
Đã dùng PostgreSQL 16 cục bộ để kiểm tra migration và RPC thật: sửa/lưu, dữ liệu
cũ, retry, áp dụng đủ batch, hoàn tác, xung đột, phân quyền, xóa hội thoại và quyền
ghi chú. Widget test bao phủ 390/768/1440px, chữ lớn 2×, lưu/hủy chỉnh sửa, chống bấm
lặp, xác nhận hoàn tác, M49 và lưu quyền lỗi/thử lại. Không build web hay gọi API thật.

Tham chiếu: [PostgreSQL transaction locks](https://www.postgresql.org/docs/16/explicit-locking.html),
[Supabase RLS](https://supabase.com/docs/guides/database/postgres/row-level-security).
