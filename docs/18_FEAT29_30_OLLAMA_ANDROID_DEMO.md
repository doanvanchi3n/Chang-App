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
trong Supabase SQL Editor. Trong phiên kiểm tra 05/12/2026, bạn đã xác nhận chạy file này;
hội thoại và bản nháp thật đã được kiểm tra qua các RPC mới. Dự án Supabase khác vẫn cần chạy migration.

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

Trên laptop hiện tại, model nằm trong tài khoản dịch vụ `ollama`.
Dùng `sudo systemctl start ollama` để khởi động đúng dịch vụ đã cài, rồi kiểm tra `ollama list`.
Chạy `ollama serve` bằng tài khoản cá nhân có thể dùng thư mục model khác và hiện danh sách trống.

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
curl --fail http://192.168.1.236:8080/health
```

Kết quả mong đợi: `{"status":"ready","model":"qwen3:1.7b"}`.
Mở URL `/health` trên trình duyệt điện thoại để kiểm tra đường LAN; API chat dành cho native app.
Nếu bị chặn, kiểm tra cùng Wi-Fi, VPN, guest Wi-Fi/AP isolation và firewall.
Nếu UFW đang bật, có thể giới hạn cổng cho đúng IP điện thoại:

```bash
sudo ufw status
# Thay 192.168.1.106 bằng IP điện thoại và 192.168.1.236 bằng IP laptop thực tế.
sudo ufw allow from 192.168.1.106 to 192.168.1.236 port 8080 proto tcp
```

Nếu dùng dự án Supabase khác, đặt `SUPABASE_URL` và `SUPABASE_PUBLISHABLE_KEY` cho backend,
đồng thời truyền đúng các biến tương ứng cho Flutter. Mặc định dùng cấu hình public của repo.

## Build và cài APK demo

### Chạy Flutter Linux trên chính laptop

Nếu chỉ chạy `flutter run -d linux`, app chưa nhận `AI_API_BASE_URL` và sẽ gọi API cloud
chưa cấu hình. Ollama chạy trên cổng 11434; Flutter gọi **backend 8080**, backend mới gọi model.

Terminal 1 (giữ chạy; Ollama cũng phải đang chạy):

```bash
node tools/assistant-local/server.mjs --host 127.0.0.1
```

Terminal 2:

```bash
flutter run -d linux --dart-define=AI_API_BASE_URL=http://127.0.0.1:8080
```

Profile **Chặng — Linux (Ollama local)** trong VS Code cũng truyền biến này.
Phải dừng và chạy lại app khi đổi `--dart-define`; hot reload không thay cấu hình biên dịch.
SQL Supabase vẫn cần được chạy cho cả Linux lẫn Android.
Backend loopback và backend IP Wi-Fi có thể chạy song song trên hai địa chỉ riêng.

### Cài backend cố định, tự chạy khi đăng nhập

Chạy ở gốc repo, thay cho cách chạy `node` trực tiếp. Script tạo unit cố định trong
`~/.config/systemd/user` và bật tự khởi động cho cả Linux lẫn IP LAN được chọn:

```bash
sudo systemctl enable --now ollama
CHANG_LAN_IP=$(ip -4 -o addr show dev wlp3s0 | awk '{split($4,a,"/"); print a[1]; exit}')
node tools/assistant-local/install-service.mjs "$CHANG_LAN_IP"
curl --retry 5 --retry-connrefused --retry-delay 1 --fail http://127.0.0.1:8080/health
```

Kiểm tra dịch vụ:

```bash
systemctl --user status chang-assistant-linux chang-assistant-lan --no-pager
systemctl --user is-enabled chang-assistant-linux chang-assistant-lan
journalctl --user -u chang-assistant-linux -u chang-assistant-lan -n 30 --no-pager
```

Unit cố định vẫn còn sau khi khởi động lại laptop; backend tự chạy khi đăng nhập.
Nếu IP Wi-Fi đổi, chạy lại installer với IP mới và build lại APK theo IP đó.
Để khởi động lại thủ công: `systemctl --user restart chang-assistant-linux chang-assistant-lan`.
Để tắt hẳn: `systemctl --user disable --now chang-assistant-linux chang-assistant-lan`.

### APK trên điện thoại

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
- Đã qua 15 test Node cho JSON patch, native Ollama request, xác thực JWT, ngữ cảnh,
  retry khi mất Ollama, backend HTTP và unit dịch vụ cố định. 35 test Flutter của trợ lý/trang
  FEAT-24–30 đã qua; có test hồi quy phản hồi đến muộn tự cuộn vào vùng nhìn thấy.
- SQL được kiểm tra với PostgreSQL local trên toàn bộ migration: phân quyền, bản nháp
  chưa ghi lịch/công việc, chặn vượt thời lượng, áp dụng lặp, bảo vệ lịch cũ, hoàn tác.
  Fixture ở `test/sql/feat29_30_ollama_checks.sql`, luôn rollback; không chạy fixture lên dữ liệu thật.
- **Đã qua kiểm tra UI trên Linux và OPPO CPH1805 thật (Android API 27), ngày 05/12/2026**:
  UI → backend → Supabase/Ollama → lưu phản hồi → sửa riêng TOEIC → chặn vượt 10 phút
  ở form → sửa về 20 phút → mở bản nháp. Các mục còn lại, ngày/giờ và ID hoạt động giữ nguyên;
  công việc và lịch được so sánh trước/sau và không có thay đổi khi chưa bấm Áp dụng.
  Bài test nhập tiếng Việt tự động; không giả lập AI, backend hay Supabase.
- Chưa bấm Áp dụng/Hoàn tác trong bài test thiết bị này. Các phần đó có test domain/repository/UI
  và kiểm tra giao dịch PostgreSQL nêu trên; bạn có thể thử thủ công theo kịch bản nghiệm thu.

Chạy lại test thực tế (sẽ tạo hội thoại và bản nháp riêng của tài khoản app; không tự áp dụng):

```bash
flutter drive --no-pub --driver=test_driver/assistant_ollama.dart --target=integration_test/assistant_ollama_test.dart -d linux --dart-define=AI_API_BASE_URL=http://127.0.0.1:8080
CHANG_LAN_IP=$(ip -4 -o addr show dev wlp3s0 | awk '{split($4,a,"/"); print a[1]; exit}')
flutter drive --no-pub --driver=test_driver/assistant_ollama.dart --target=integration_test/assistant_ollama_test.dart -d df9d6504 --dart-define=AI_API_BASE_URL=http://"$CHANG_LAN_IP":8080
```

Sau test, build/cài lại APK với entry point mặc định theo phần trên để dùng bình thường.
Trên Android 8 không dùng `convertFlutterSurfaceToImage` trong test: thao tác chụp này có thể
làm Surface đen; ảnh xác nhận được lấy riêng bằng `adb exec-out screencap -p`.
