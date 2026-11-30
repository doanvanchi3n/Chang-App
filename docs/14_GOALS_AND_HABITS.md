# FEAT-21, 22, 23, 25, 26 — Mục tiêu và thói quen

## Supabase

Chạy các migration trước đó, sau đó chạy toàn bộ
[`20261130010000_feat21_26_goals_habits.sql`](../supabase/migrations/20261130010000_feat21_26_goals_habits.sql)
trong SQL Editor. File chưa được chạy lên Supabase trong quá trình triển khai.
Không có dữ liệu mẫu. Các cột ngày bắt đầu/ngày ghi nhận của dữ liệu cũ được
bổ sung từ ngày tạo tương ứng theo giờ Việt Nam; lịch sử cũ được giữ nguyên.

Các bảng nghiệp vụ tiếp tục dùng RLS. Ghi dữ liệu qua RPC `apply_learning_change`:
kiểm tra quyền sở hữu, phạm vi ngày, số lượng, mục tiêu/dự án liên quan và phiên bản
đang chỉnh sửa. Một mã yêu cầu cố định được dùng lại khi mất phản hồi để tránh cộng
hai lần. Bảng lưu mã yêu cầu không cấp quyền đọc/ghi trực tiếp cho client.

## M31–M34: Mục tiêu

- Mở **Mục tiêu** ở thanh điều hướng mobile hoặc **Tiến độ** trên tablet/desktop.
- M31 hiển thị các mục tiêu có khoảng thực hiện giao với tuần được chọn. Không tự
  đặt lại số lượng khi chuyển tuần. Mục tiêu nhiều tuần giữ nguyên tổng tiến độ.
- M32: tạo tên, cách đo, số lượng, đơn vị, ngày bắt đầu/hạn, dự án và lý do.
  Có xem trước, kiểm tra đầu vào và xác nhận khi bỏ bản nháp.
- Cách **Số lượng tự cập nhật**: M33 thêm số lượng mới, ví dụ `40 + 10 = 50/100`.
  Ngày ghi nhận từ ngày bắt đầu đến hôm nay, không quá hạn mục tiêu. Có ghi chú,
  lịch sử, sửa/xóa lần nhập sai kèm xác nhận. Số lượng hỗ trợ tối đa 2 số thập phân.
- Cách **Phiên tập trung**: `study_goal_totals` tính trực tiếp số phiên đã kết thúc
  (`COMPLETED` hoặc `EARLY_STOPPED`) có số giây thực tế đạt thời lượng tối thiểu,
  nằm trong khoảng ngày đã chọn. Dự án là liên kết tham khảo, không thay đổi số
  phiên khi chuyển công việc sang dự án khác. Mỗi phiên tính một lần, không tạo log
  nhập tay. Tiến độ tự làm mới khi lưu kết quả phiên tập trung.
- M34 giữ nguyên số lượng thực tế và lịch sử khi đổi chỉ tiêu. Ví dụ đổi đích
  `100 → 80`, đã học `40`, tỷ lệ `40% → 50%`; không tạo thêm tiến độ.
  Đơn vị, cách đo và ngày bắt đầu giữ nguyên để bảo toàn ý nghĩa lịch sử.
  Mục tiêu tự động cũng giữ thời lượng tối thiểu ban đầu.

## M35–M37: Thói quen

- M35 có chọn ngày, dải tuần, tiến độ trong ngày và nút **Tạo thói quen**.
  Danh sách chỉ hiện thói quen từ ngày bắt đầu, đúng các ngày lặp hoặc ngày đã ghi nhận.
  Khi tạo với ngày bắt đầu ở tương lai, danh sách chuyển đến ngày đó để xem trước;
  không cho điểm danh trước ngày thực hiện.
- M36 dùng chung khi tạo/sửa: tên, thời lượng, các thứ trong tuần, ngày bắt đầu,
  bật/tắt nhắc, giờ nhắc và mục tiêu liên quan. Form sửa điền sẵn và có **Lưu thay đổi**.
  Ngày bắt đầu được giữ nguyên khi sửa; đổi ngày lặp có hiệu lực từ hôm nay hoặc
  ngày bắt đầu nếu thói quen chưa đến hạn, không thay đổi lịch quá khứ.
- Nhấn tên mở M37. **Đánh dấu đã làm** lưu trạng thái đúng ngày đang xem; snackbar
  có **Hoàn tác** trong 4 giây và danh sách/chi tiết vẫn có nút hoàn tác sau đó.
  Có thể sửa ghi nhận ngày đã qua; không điểm danh ngày nghỉ hoặc ngày tương lai.
- M37 có lịch tuần, heatmap tháng, chuỗi hiện tại/dài nhất và tỷ lệ thực hiện tháng.
  Ngày nghỉ theo kế hoạch không làm đứt chuỗi; ngày chưa bắt đầu/chưa đến phân biệt
  với ngày chưa ghi nhận. Hôm nay còn thời gian thực hiện nên chưa làm đứt chuỗi.
- Liên kết mục tiêu chỉ thể hiện mục đích. Điểm danh thói quen **không tự cộng** từ,
  bài hay số lượng vào mục tiêu. Lịch sử được giữ qua các lần chỉnh sửa.

## Ngày và thông báo

Ngày thực hiện dùng giờ Việt Nam (`Asia/Ho_Chi_Minh`, UTC+7), độc lập múi giờ thiết bị.
Provider tự cập nhật khi sang ngày mới. Giờ thông báo lưu UTC, hiển thị theo ngày thực hiện.

Lưu/mở thói quen chuẩn bị lời nhắc trong `notifications` cho 30 ngày tiếp theo;
không tạo trùng một lời nhắc/thói quen/ngày. Đổi/tắt giờ nhắc sẽ hủy những lời nhắc
chưa đến hạn và tạo lại theo lịch mới. Điểm danh sớm bỏ lời nhắc chưa đến hạn hôm đó.
Nhấn thông báo mở đúng M37. Đây là thông báo trong ứng dụng, chưa bổ sung push nền
của hệ điều hành. Để nhắc liên tục khi không mở ứng dụng quá 30 ngày cần bổ sung job
máy chủ ở giai đoạn triển khai notification service.

## Kiểm tra gọn

```bash
flutter test test/features/progress test/features/notifications test/app/widgets/dialogs_test.dart
```

Test model, repository HTTP giả lập, cộng/đổi đích, điểm danh/hoàn tác, bắt đầu từ ngày
đã chọn, sửa form, thử lại khi mất phản hồi và các màn ở 390/768/1440 px, chữ 2×.
Không build web hay chạy toàn bộ test dự án. Cần kiểm tra lưu thật sau khi chạy SQL.
