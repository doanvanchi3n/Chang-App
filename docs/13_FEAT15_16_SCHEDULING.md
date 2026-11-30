# FEAT-15/16 — Xếp công việc và xử lý trùng lịch

## Chuẩn bị Supabase

Chạy các migration trước đó theo thứ tự, sau đó chạy toàn bộ
[`20261127020000_feat15_16_schedule_task.sql`](../supabase/migrations/20261127020000_feat15_16_schedule_task.sql)
trong SQL Editor. File này chưa được chạy lên Supabase trong quá trình code.
Không có dữ liệu mẫu hoặc thao tác sửa/xóa lịch cũ; cuối file gọi
`NOTIFY pgrst, 'reload schema'` để PostgREST nhận RPC mới ngay lập tức.

RPC `schedule_task_checked` dùng phiên đăng nhập hiện tại, xác nhận công việc/bước
thuộc người dùng và chưa hoàn thành, kiểm tra lại giờ trùng ngay trước khi ghi.
Khóa theo người dùng tuần tự hóa các lần lưu từ luồng này. Cùng ID yêu cầu được
gửi lại khi mất phản hồi để tránh tạo lịch và thông báo lần thứ hai.

## Luồng sử dụng

1. Mở **Lịch** trên thanh điều hướng mobile, tablet, desktop hoặc chạm thẻ lịch
   gần nhất trên Home.
2. Chọn ngày bằng dải tuần (`T2–CN`), nút `<` / `>` hoặc bộ chọn ngày `showChangDate`;
   nhấn **Xếp việc vào đây** trên khoảng trống hoặc **Xếp công việc** để mở M25/W25.
   Nút **Xếp vào lịch** trong chi tiết công việc (M13) cũng mở form này và điền sẵn
   công việc, bước và thời lượng dự kiến.
3. Chọn công việc, bước (hoặc cả công việc), ngày, giờ bắt đầu, thời lượng và nhắc trước.
   Thời gian kết thúc, đường trục thời gian theo giờ, lịch đã có và khoảng trống cập nhật
   trong phần xem trước.
4. Nhấn **Thêm vào lịch**. Nếu trùng giờ, M26/W26 hiển thị các lịch liên quan.
5. **Dùng giờ gợi ý** trả về M25 với giờ mới để xem trước, chưa ghi dữ liệu.
   Ví dụ lịch Tiếng Anh 19:00–20:00, đề xuất 19:10–19:35 → gợi ý 20:10–20:35
   (cách lịch Tiếng Anh 10 phút). Phải nhấn **Thêm vào lịch** lần nữa để lưu.
6. **Tự chọn giờ khác** → xác nhận lựa chọn → trở lại phần chỉnh thời gian kèm
   hướng dẫn chọn lại ngày/giờ.
7. **Vẫn thêm vào giờ trùng** tạo lịch mới theo giờ đã chọn; lịch Tiếng Anh giữ nguyên.

Giờ gợi ý tìm khoảng đủ dài còn lại trong ngày, chừa 10 phút sau lịch bị trùng
và kiểm tra cả các lịch tiếp theo. Nếu không đủ chỗ, người dùng chọn ngày/giờ khác.
Hai lịch tiếp giáp giờ kết thúc/bắt đầu không bị xem là trùng. Lịch qua nửa đêm
được kiểm tra cả phần sang ngày tiếp theo. Giờ hiển thị theo thiết bị, lưu UTC.

Mỗi lần lưu tạo một `schedule_events` và, nếu bật nhắc trước, một thông báo hẹn giờ
trong `notifications` (chỉ hiển thị trong M07 khi đến hạn); sau khi lưu hiển thị
thông báo nổi xác nhận tên lịch và khung giờ đã xếp. Xếp lịch không tự chạy
Pomodoro, hoàn thành bước hoặc thay đổi danh sách kế hoạch hôm nay. Luồng này tạo
lịch một lần (`recurrence_rule=NONE`).

## Kiểm tra

```bash
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-pub
flutter test --no-pub test/features/calendar test/features/home test/app/widgets/dialogs_test.dart test/app/widgets/adaptive_layout_test.dart
```

Các test bao gồm tính khoảng trống/trùng giờ/khoảng cách gợi ý, gọi repository,
toàn bộ luồng M25/M26 (dùng giờ gợi ý, tự chọn giờ, vẫn thêm vào giờ trùng,
rời form có xác nhận, thử lưu lại khi mất phản hồi, race condition máy chủ),
chọn ngày bằng `showChangDate`, dải tuần, điều hướng từ Home và kiểm tra responsive
ở 320/390/600/768/840/1024/1440 px, màn ngang 844×390 và cỡ chữ 2×.
Cần chạy SQL và tự kiểm tra lưu thật trên Supabase.
