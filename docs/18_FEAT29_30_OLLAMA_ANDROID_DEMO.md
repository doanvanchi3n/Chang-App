# FEAT-29/30 — demo Android với Ollama trong LAN

## Phạm vi đối chiếu

- **FEAT-29:** bắt đầu trợ lý, hội thoại tiếng Việt, hỏi làm rõ ràng buộc; M41/M42.
- **FEAT-30:** kiểm tra/sửa yêu cầu, xác nhận dữ liệu dùng cho đề xuất, tạo hoặc hủy bản nháp; M43/M44.
- Xem/giải thích/chỉnh sửa/áp dụng/hoàn tác tái sử dụng M45–M50 của FEAT-31/32.

Nguồn: [danh sách chức năng và DoD ngày 28](04_FUNCTION_LIST_AND_ROADMAP_DAY30.md),
[SRS M41–M44](01_SRS_LOGIC_FLOW_IO.md), [đặc tả use case](02_USECASE_SPECIFICATION.md).
Repo có mô tả chức năng, flow và DoD; không tìm thấy bộ user story riêng chi tiết hơn hai mã này.

## Luồng và giới hạn

1. Vào **Trợ lý AI → Lập kế hoạch học**, nhập yêu cầu. Mỗi hội thoại giữ lịch sử riêng.
2. Ollama trả JSON gồm câu trả lời và các thao tác sửa yêu cầu. Backend cập nhật bản sao
   trạng thái trước: sửa một việc giữ nguyên các việc khác, ngày, giờ và thời gian nghỉ.
   Giờ được AI trích thành `HH:mm`; code đổi sang phút, kiểm tra tổng và báo vượt khung.
3. Thiếu thông tin thì hỏi tiếp. **Kiểm tra yêu cầu** mở M43 cho người dùng sửa trước khi tạo.
   Công việc nhập tự do tạo các hoạt động tự học trong bản nháp, chưa tạo công việc trong Hộp việc.
   Chọn công việc đã có trên form để giữ liên kết với công việc đó.
4. M43 xác nhận phạm vi dữ liệu. Code xếp khối vào khoảng trống và bảo vệ lịch hiện có.
   M44 có **Hủy tạo bản nháp**, giữ yêu cầu; kết quả về muộn không tự áp dụng.
5. **Áp dụng kế hoạch** mới thêm sự kiện lịch. Không tạo lại/đánh dấu hoàn thành công việc.
   Máy chủ kiểm tra lại lịch và phiên bản ngay lúc áp dụng, chặn trùng giờ dù quyền đọc lịch cho AI bị tắt.

Khi backend/Ollama lỗi, nội dung ô nhập được giữ, **Thử lại** dùng cùng mã tin nhắn;
phản hồi đã lưu được phát lại, tránh gửi trùng. Backend chỉ gửi hội thoại hiện tại và dữ liệu
đã chọn/cho phép; không đọc các hội thoại khác. Lịch sử không giới hạn trong UI nhưng ngữ cảnh
gửi model chỉ lấy tối đa 20 tin gần nhất kèm trạng thái yêu cầu đã lưu.

Đây là **demo AI local**, không phải ứng dụng hoàn toàn offline: Supabase vẫn phụ trách
phiên đăng nhập, hội thoại, bản nháp, lịch. Laptop và điện thoại cần Internet để truy cập Supabase.
API AI cloud vẫn chưa cấu hình; bỏ `AI_API_BASE_URL` sẽ dùng luồng Edge Function cũ.

## SQL cần chạy một lần

Sau các migration trước, bao gồm `20261203010000_personal_setup_experience_review.sql`,
chạy toàn bộ [20261204010000_feat29_30_local_ollama.sql](../supabase/migrations/20261204010000_feat29_30_local_ollama.sql)
trong Supabase SQL Editor. Chưa chạy file này lên Supabase thật của bạn.

Migration thêm RPC xác thực theo JWT người gọi và hỗ trợ khối tự học chưa liên kết công việc.
Backend dùng khóa **public** hiện có trong Flutter và JWT của tài khoản; không cần service-role key.
Các thao tác tạo bản nháp chỉ ghi dữ liệu trợ lý. Các sự kiện mới và thông báo áp dụng chỉ được
ghi trong giao dịch **Áp dụng**. File không thêm dữ liệu mẫu.

## Chạy backend trên laptop Ubuntu

Mở terminal tại gốc repo. Node 20+ và Ollama với model `qwen3:1.7b` cần có sẵn.
Kiểm tra Ollama đang chạy trên loopback:

```bash
curl --fail http://127.0.0.1:11434/api/tags
ollama list
```

Nếu Ollama chưa chạy, dùng `ollama serve` trong terminal riêng; nếu chưa có model, dùng
`ollama pull qwen3:1.7b`. Không đổi địa chỉ bind của Ollama.

Lấy địa chỉ Wi-Fi laptop (tên card hiện tại là `wlp3s0`; dùng `ip -4 -br addr` nếu máy khác):

```bash
ip -4 -br addr
CHANG_LAN_IP=$(ip -4 -o addr show dev wlp3s0 | awk '{split($4,a,"/"); print a[1]; exit}')
printf 'IP laptop: %s\n' "$CHANG_LAN_IP"
node tools/assistant-local/server.mjs --host "$CHANG_LAN_IP"
```

Backend lắng nghe cổng **8080 trên đúng IP đã chọn**, không bind `0.0.0.0`.
Backend gọi cố định `http://127.0.0.1:11434/api/chat`, model `qwen3:1.7b`, `think=false`,
`stream=false`, schema JSON. API này dùng theo [chat API](https://docs.ollama.com/api/chat)
và [structured outputs](https://docs.ollama.com/capabilities/structured-outputs) của Ollama.
Không dùng tunnel hay mở port 11434 ra LAN.

Trong terminal khác, kiểm tra (thay IP bằng giá trị vừa lấy):

```bash
curl --fail http://192.168.1.82:8080/health
```

Kết quả mong đợi: `{"status":"ready","model":"qwen3:1.7b"}`.
Mở URL `/health` trên trình duyệt điện thoại để kiểm tra đường LAN; API chat dành cho native app.
Nếu bị chặn, kiểm tra cùng Wi-Fi, VPN, guest Wi-Fi/AP isolation và firewall.
Nếu UFW đang bật, có thể giới hạn cổng cho đúng IP điện thoại:

```bash
sudo ufw status
# Thay 192.168.1.90 bằng IP điện thoại và 192.168.1.82 bằng IP laptop thực tế.
sudo ufw allow from 192.168.1.90 to 192.168.1.82 port 8080 proto tcp
```

Nếu dùng dự án Supabase khác, đặt `SUPABASE_URL` và `SUPABASE_PUBLISHABLE_KEY` cho backend,
đồng thời truyền đúng các biến tương ứng cho Flutter. Mặc định dùng cấu hình public của repo.

## Build và cài APK demo

Tại gốc repo trong terminal khác (biến shell không tự truyền giữa các terminal):

```bash
CHANG_LAN_IP=$(ip -4 -o addr show dev wlp3s0 | awk '{split($4,a,"/"); print a[1]; exit}')
flutter pub get
flutter build apk --debug --dart-define=AI_API_BASE_URL=http://"$CHANG_LAN_IP":8080
/home/vanchien/Android/Sdk/platform-tools/adb devices
/home/vanchien/Android/Sdk/platform-tools/adb install -r build/app/outputs/flutter-apk/app-debug.apk
/home/vanchien/Android/Sdk/platform-tools/adb shell am start -n com.example.chang_app/.MainActivity
```

Bật USB debugging trên điện thoại và chấp nhận kết nối laptop trước khi cài bằng ADB.
Cũng có thể copy APK sang máy để cài thủ công. Dùng `install -r` giữ phiên Supabase đang có;
gỡ ứng dụng/xóa dữ liệu sẽ mất phiên ẩn danh cục bộ. Nếu IP laptop đổi, build lại với IP mới.

HTTP LAN chỉ bật trong manifest **debug**; bản release giữ `usesCleartextTraffic=false`
và cấu hình Dart chặn endpoint demo HTTP ngoài debug. Không build release cho luồng demo này.

## Kịch bản nghiệm thu

1. Nhập: **Từ 20:10 đến 21:10, ôn TOEIC 20 phút, nghỉ 10 phút, đọc tài liệu 30 phút**.
   Kiểm tra 20:10–21:10, TOEIC 20, nghỉ 10, đọc tài liệu 30; tổng **60 phút**.
   Nếu giờ đã qua, chọn ngày mai trong form trước khi tạo bản nháp.
2. Nhắn tiếp: **Chỉ sửa thời lượng TOEIC thành 30 phút, giữ nguyên các mục còn lại.**
   TOEIC 30, nghỉ 10, đọc tài liệu 30, giờ vẫn 20:10–21:10; tổng **70 phút, vượt 10 phút**.
   Form hiển thị lỗi và chặn tạo trước khi điều chỉnh. Không được tự co thời lượng để vừa.
3. Sửa TOEIC về 20 hoặc mở rộng giờ kết thúc, kiểm tra yêu cầu, tạo bản nháp.
   Xem lịch ở màn khác: chưa có sự kiện mới. Hủy ở M44 phải quay về form có dữ liệu cũ.
4. Xem trước rồi bấm **Áp dụng**: mới có 2 khối tự học và 1 khoảng nghỉ.
   Lịch đã có giữ nguyên; bấm áp dụng lặp lại không tạo trùng. Thử hoàn tác.
5. Dừng backend/Ollama, nhập tin và gửi: ô nhập còn nội dung, có lỗi và **Thử lại**.
   Khởi động lại, thử lại thành công và không sinh tin nhắn người dùng trùng.

## Kiểm tra trên máy và phần cần xác nhận thật

- Đã chạy model thật hai lượt với câu nghiệm thu: 60 → 70 phút, vượt 10, giữ nguyên
  giờ/nghỉ/đọc tài liệu và ID hoạt động. Script: `node tools/assistant-local/check-ollama.mjs`.
- Đã qua 12 test Node cho JSON patch, native Ollama request, xác thực JWT, ngữ cảnh,
  retry khi mất Ollama và backend HTTP. 33 test Flutter của trợ lý/trang FEAT-24–30
  và test transport LAN bổ sung đã qua; `dart analyze` phần thay đổi không có vấn đề.
- SQL được kiểm tra với PostgreSQL local trên toàn bộ migration: phân quyền, bản nháp
  chưa ghi lịch/công việc, chặn vượt thời lượng, áp dụng lặp, bảo vệ lịch cũ, hoàn tác.
  Fixture ở `test/sql/feat29_30_ollama_checks.sql`, luôn rollback; không chạy fixture lên dữ liệu thật.
- **Chưa xác nhận trên Android thật**: ADB chưa thấy thiết bị ở thời điểm bàn giao.
  Cần chạy SQL trên Supabase và kiểm tra luồng APK → LAN → backend → Supabase/Ollama trên điện thoại.
  Việc test model/backend riêng trên laptop không thay thế kiểm tra này.
