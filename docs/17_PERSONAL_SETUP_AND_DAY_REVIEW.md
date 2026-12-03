# Thiết lập, cá nhân, thông báo và rà soát cuối ngày

## Cài đặt dữ liệu

Chạy `supabase/migrations/20261203010000_personal_setup_experience_review.sql` trong Supabase SQL Editor **sau các migration cũ**, gần nhất là `20261130050000_feat31_32_plan_lifecycle.sql`. File không thêm dữ liệu mẫu. Migration đã được thử với PostgreSQL 16 cục bộ; chưa chạy trên Supabase của bạn.

Không cần bucket mới cho ảnh đại diện. Ảnh được thu nhỏ tối đa 256px, chuyển PNG và lưu cùng hồ sơ riêng tư. Chấp nhận PNG/JPEG/WebP tối đa 8 MB đầu vào; ảnh lưu tối đa 400.000 ký tự.

## Luồng sử dụng

- **M03/M04:** giới thiệu → chọn ít nhất một ưu tiên → ngày/khung giờ ưu tiên → xem thiết lập → lưu và vào Chặng. Có thể bỏ qua thiết lập. Quay lại giữ lựa chọn. Xem lại giới thiệu từ menu không đặt lại onboarding.
- **M08:** avatar hoặc tab Cá nhân → hồ sơ. Tên, vai trò, lĩnh vực, ảnh, ưu tiên và giờ học là bản đang chỉnh. Chỉ nút Lưu hồ sơ mới ghi dữ liệu; Hủy khôi phục bản đã lưu. Rời trang có thay đổi sẽ hỏi bỏ chỉnh sửa.
- **M09:** Cá nhân → Cài đặt trải nghiệm, hoặc Thông báo → Cài đặt thông báo. Công tắc, giờ yên tĩnh, mascot, giảm chuyển động và âm thanh chỉ có hiệu lực sau khi lưu. Giờ yên tĩnh theo Việt Nam, hỗ trợ qua nửa đêm, không cho bắt đầu bằng kết thúc.
- **M07:** chuông → tất cả/chưa đọc/nhắc lịch/công việc; có bộ lọc loại bổ sung. Ưu tiên chưa đọc áp dụng trong từng nhóm ngày. Menu từng dòng cho đánh dấu đã đọc/chưa đọc. Đọc thông báo không hoàn thành công việc. Thông báo mới của lịch/AI mở đúng ngày lịch/bản kế hoạch; tham chiếu cũ vẫn mở công việc/thói quen/mục tiêu phù hợp.
- **M10:** Hôm nay → Rà soát cuối ngày, hoặc Cá nhân → Rà soát cuối ngày. Có thể chọn ngày đã qua. Mặc định giữ việc trong ngày; chọn chuyển sang ngày kế tiếp hoặc trả về Hộp việc, xem trước số việc/phút, rồi Lưu điều chỉnh. Cả lô được kiểm tra và ghi trong một giao dịch. Hạn nộp, trạng thái hoàn thành và lịch đã xếp giữ nguyên. Không tự chuyển việc khi mở màn hình hoặc chọn cách xử lý.
- **AI:** tab Trợ lý AI trên mobile, rail trên tablet, menu trên desktop và liên kết trong Cá nhân. Giữ nguyên luồng kiểm tra yêu cầu → bản nháp → xem/chỉnh → xác nhận áp dụng → hoàn tác có kiểm tra.

Ưu tiên và giờ học chỉ là sở thích, không tự tạo công việc/lịch/mục tiêu/lời nhắc. Thời lượng phiên và nghỉ đã lưu trở thành mặc định khi mở chuẩn bị tập trung; người dùng vẫn chọn thời lượng khác cho từng phiên. Nghỉ 0 phút đi về Hôm nay sau khi lưu phiên.

Trung tâm thông báo và badge dùng cùng view RLS `visible_notifications`. Tắt nhắc lịch/hạn việc chỉ tạm ẩn loại tương ứng, không xóa thông báo. Giờ yên tĩnh tạm ẩn nhắc nhở và gợi ý; thông báo xác nhận áp dụng kế hoạch/cột mốc vẫn hiện. Dấu đã đọc không bị đổi khi ẩn. Đánh dấu tất cả chỉ tác động các thông báo đang được phép hiển thị. Danh sách/badge làm mới mỗi phút và khi mở lại ứng dụng.

Lưu hồ sơ/cài đặt/rà soát dùng UUID ổn định khi thử lại, kiểm tra phiên bản và quyền sở hữu trên server. Dữ liệu đã đổi sẽ yêu cầu tải lại, giữ nội dung đang nhập cho đến khi người dùng chọn tải lại. Bộ nhớ cục bộ chỉ giữ thiết lập trải nghiệm/giờ học, không lưu tên hoặc ảnh.

**Trợ lý AI vẫn chưa cấu hình API.** Phần này không thêm khóa hay URL dịch vụ. Xem `15_STATISTICS_MILESTONES_AND_ASSISTANT.md` và `16_ASSISTANT_PLAN_LIFECYCLE.md` cho bước cấu hình Edge Function.

## Kiểm tra

- Domain: khoảng giờ, ngày, thời lượng, giờ yên tĩnh UTC+7 và tuần tự hóa.
- Widget: M03/M04/M08/M09/M10 ở 320px/chữ lớn, 768px, 1440px; lưu/hủy hồ sơ, lỗi/thử lại cài đặt, xem trước rà soát không ghi sớm.
- Onboarding: intro → thiết lập → vào ứng dụng; quay lại, bỏ qua, chống lưu đôi, lỗi marker cục bộ/thử lại, xem lại intro.
- Thông báo: phân trang, phạm vi người dùng, trạng thái đã đọc, bộ lọc, deep link hiện có và giao diện nhỏ.
- SQL: `test/sql/personal_settings_checks.sql` chạy trong database cục bộ sau các migration; kiểm tra RLS, chống lưu trùng/ghi đè, nguyên tử cả lô, giữ hạn/lịch, lọc thông báo và tham chiếu lịch mới. File test tự rollback, không dùng làm migration.
- Hồi quy các luồng dùng chung điều hướng, mascot, tập trung, mục tiêu/thói quen, thống kê và kế hoạch AI.

Không build web hoặc chạy SQL lên Supabase trong lần triển khai này.
