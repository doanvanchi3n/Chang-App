# FEAT-24, 28, 29, 30 — M38–M44

Phần này tiếp nối mục tiêu/thói quen ở FEAT-21–26. Thống kê và trợ lý có thể mở từ
thanh điều hướng web/tablet; trên mobile, vào **Thêm → Thống kê học tập / Trợ lý AI**.
Trong **Tiến độ** cũng có tab **Thống kê**.

## SQL cần chạy trên Supabase

Sau các migration trước, chạy **toàn bộ từng file** trong SQL Editor theo thứ tự:

1. [20261130020000_feat28_statistics.sql](../supabase/migrations/20261130020000_feat28_statistics.sql)
2. [20261130030000_feat28_30_assistant.sql](../supabase/migrations/20261130030000_feat28_30_assistant.sql)
3. [20261130040000_feat24_goal_milestones.sql](../supabase/migrations/20261130040000_feat24_goal_milestones.sql)

Các file dùng transaction, không thêm dữ liệu mẫu. Chúng tạo ghi chú theo tuần,
hội thoại/tin nhắn, bản nháp và huy hiệu; quyền đọc được giới hạn theo tài khoản,
quyền ghi đi qua các hàm kiểm tra phía máy chủ. Chưa thực thi các file này lên dự án Supabase thật.

## M38–M40

- **Thống kê:** Chọn tuần bằng mũi tên hoặc lịch. Tổng thời gian cộng số giây thực tế
  từ phiên `COMPLETED` / `EARLY_STOPPED`, bỏ thời gian tạm dừng. Một phiên được tính
  là đủ 25 phút khi `actual_duration_seconds >= 1500`; số việc hoàn thành lấy riêng
  từ `tasks.completed_at` với trạng thái hiện tại là `COMPLETED`.
- Ngày và tuần dùng giờ Việt Nam UTC+7. Một phiên được tính vào ngày kết thúc;
  các ngày tương lai không hiện như ngày đã bỏ lỡ. Nhóm dự án lấy liên kết hiện tại
  của công việc; phiên không còn liên kết được nhóm **Chưa gắn dự án**.
- **Nhìn lại tuần:** Các câu hỏi đều không bắt buộc. Lưu ghi chú giữ nguyên mã yêu
  cầu khi thử lại sau mất kết nối; có kiểm tra phiên bản khi chỉnh trên nhiều thiết bị.
  Rời trang/chuyển tuần có kiểm tra nội dung chưa lưu.
- **Đạt mốc:** Sau khi lưu tiến độ, đổi chỉ tiêu hoặc lưu phiên tập trung, máy chủ
  kiểm tra mục tiêu hoàn thành. Mỗi mục tiêu chỉ cấp một huy hiệu, ghi lại chỉ tiêu,
  tiến độ và thời điểm đạt mốc. Các lần điều chỉnh sau giữ nguyên huy hiệu đã cấp.
  Mở lại bằng **Chi tiết mục tiêu → Xem huy hiệu đạt mục tiêu** hoặc thông báo cột mốc.
  Mục tiêu không tự tăng sau khi đạt mốc.

## M41–M44

1. Mở **Trợ lý AI**, chọn gợi ý hoặc nhập yêu cầu. Tin nhắn và lịch sử lưu theo tài khoản.
2. Trợ lý hỏi làm rõ thời gian và việc cần làm. **Lập kế hoạch học** bắt đầu hội thoại;
   **Tự lập kế hoạch** mở form thủ công khi không dùng AI.
3. Chọn ngày, giờ, công việc, thời lượng và nghỉ giữa các việc. Nghỉ không cộng sau
   công việc cuối. Có thể bỏ/chọn lại công việc; tổng thời gian phải vừa khung giờ.
4. Xác nhận quyền dùng công việc đã chọn và quyền đối chiếu lịch trong ngày.
   Ghi chú nhìn lại tuần và hội thoại khác không được đưa vào ngữ cảnh AI.
5. **Tạo bản nháp** kiểm tra công việc còn khả dụng và xếp từng khối vào khoảng trống
   theo thứ tự đã chọn. Bản nháp lưu riêng; công việc và lịch gốc được giữ nguyên.
   Thiếu khoảng trống thì báo lỗi và cho chỉnh yêu cầu. Hủy quay về cùng form;
   kết quả về muộn không tự mở lại màn bản nháp.

Việc tạo bản nháp hiện dùng bộ xếp lịch theo quy tắc, có thể chạy khi chưa gán API.
API phục vụ hội thoại và làm rõ yêu cầu. Bản nháp tiếp tục qua các màn xem trước,
giải thích, chỉnh sửa, áp dụng và hoàn tác M45–M50 của
[FEAT-31/32](16_ASSISTANT_PLAN_LIFECYCLE.md). Chỉ nút **Áp dụng kế hoạch** mới thêm
các khung vào lịch; tạo/lưu bản nháp giữ nguyên lịch.

Nếu hủy đúng lúc yêu cầu lưu đã tới máy chủ, bản nháp riêng có thể đã được lưu;
không có sự kiện lịch nào được tạo. Thử lại cùng yêu cầu dùng cùng ID bản nháp.

## Gán API cho hội thoại

**API cloud chưa cấu hình.** Chế độ Ollama local dành cho APK Android đã bổ sung ở
[hướng dẫn FEAT-29/30](18_FEAT29_30_OLLAMA_ANDROID_DEMO.md); chế độ này không cần deploy Edge Function.
Các bước dưới đây chỉ dành cho API cloud.

Code Edge Function ở [study-assistant](../supabase/functions/study-assistant/index.ts).
Bạn chỉ cần cấu hình endpoint, khóa và model phía Supabase; Flutter không chứa khóa AI.
Endpoint nhận dạng Chat Completions JSON (`model`, `messages`, `stream: false`) và
trả `choices[0].message.content`. Nếu nhà cung cấp dùng giao thức khác, cần adapter
ở `handler.mjs` cho phần request/response.

1. Copy `.env.example` trong thư mục function thành `.env`, thay ba giá trị:

   ```dotenv
   AI_API_URL=https://your-provider.example/v1/chat/completions
   AI_API_KEY=your-secret-key
   AI_MODEL=your-model
   ```

2. Liên kết Supabase CLI với dự án của bạn, rồi chạy:

   ```bash
   supabase secrets set --env-file supabase/functions/study-assistant/.env
   supabase functions deploy study-assistant
   ```

3. `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY` dùng các biến
   môi trường phía Edge Function của Supabase. Function xác minh JWT người gọi qua
   Supabase Auth, kiểm tra chủ sở hữu cuộc trò chuyện và chỉ đọc phạm vi đã cho phép.
   Giữ kiểm tra JWT của function khi triển khai.

Chưa có API hoặc chưa deploy function: giao diện báo rõ chưa cấu hình, giữ tin nhắn
để thử lại và vẫn cho vào form lập bản nháp. Khi provider lỗi/timeout, thử lại dùng
cùng ID tin nhắn; phản hồi đã lưu được trả lại, tránh thêm phản hồi trùng. Function
giới hạn 10 lượt bắt đầu xử lý/phút/tài khoản và chặn hai lượt xử lý đồng thời cho
cùng một tin nhắn. Chưa có khóa API thật nên chưa kiểm tra kết nối provider thật.

Sau FEAT-32, quyền ghi chú tuần trong **Dữ liệu và hoạt động AI** mặc định tắt.
Nếu bật, máy chủ ghi quyền và tuần hiện tại vào tin nhắn mới; Edge Function chỉ
đọc ghi chú của đúng tài khoản/tuần đó. Bản nháp theo quy tắc không dùng ghi chú.
Đổi quyền không xóa nội dung hội thoại đã gửi trước đó.

Tham chiếu triển khai: [Supabase Auth cho Edge Functions](https://supabase.com/docs/guides/functions/auth),
[biến môi trường](https://supabase.com/docs/guides/functions/secrets),
[CORS](https://supabase.com/docs/guides/functions/cors).

## Kiểm tra sơ bộ

```bash
flutter test test/features/milestones test/features/statistics test/features/assistant test/features/progress --reporter expanded
node --test supabase/functions/study-assistant/handler_test.mjs
```

Widget test kiểm tra mobile 390px, tablet 768px, desktop 1440px, chữ lớn 2×;
lưu ghi chú, thử lại tin nhắn cùng ID, hủy tạo bản nháp và bỏ qua kết quả về muộn.
Không build web và không gọi AI thật trong test.
