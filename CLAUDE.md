# CLAUDE.md — Quy tắc làm việc cho AI (TextSummarizer AI)

> Đặt file này ở **gốc repo**. (Nếu dùng công cụ khác, đổi tên thành `AGENTS.md` / `.cursorrules` / tương đương.)
> Tài liệu chi tiết: `docs/SPEC.md` (nguồn sự thật), `docs/API.md`, `docs/PROMPTS.md`, `docs/PHASES.md`, `backend/database/schema.sql`.

## Dự án
Ứng dụng **Android** (Flutter) tóm tắt văn bản Anh–Việt + tạo quiz ABCD. Backend Flask + PostgreSQL cloud (Neon/Supabase), AI = Gemini, fallback = TF-IDF.

## Quy trình bắt buộc
1. **Chỉ làm đúng giai đoạn/bước được yêu cầu.** Không tự thêm tính năng, không làm trước giai đoạn sau.
2. **Trước khi viết code:** nêu kế hoạch ngắn + liệt kê file sẽ tạo/sửa. Chờ người dùng đồng ý.
3. **Mỗi bước một mục tiêu kiểm chứng được.** Kết thúc bước phải ghi: (a) cách chạy, (b) cách test (lệnh curl / thao tác trên app), (c) kết quả mong đợi.
4. Gợi ý commit message sau mỗi bước xong.
5. Khi không chắc về yêu cầu: **hỏi**, đừng tự đoán. Khi tên model/API/package có thể đã đổi: nói rõ cần kiểm tra tài liệu chính thức.
6. **Theo dõi tiến độ bằng `docs/PROGRESS.md`** theo mục "Theo dõi tiến độ" bên dưới. Đây là bước bắt buộc, không được bỏ qua

## Quy tắc code
- **Không đổi tên** file, bảng, cột, endpoint, error_code đã định nghĩa trong docs. Muốn thêm thì thêm, không sửa tên.
- Mọi response API theo đúng `docs/API.md` (`success`, `message`, `data` / `error_code`). Dùng helper chung ở `backend/utils/responses.py`.
- **Không hard-code secret.** Luôn đọc từ biến môi trường (`config.py`). `.env` phải nằm trong `.gitignore`; cập nhật `.env.example` khi thêm biến mới.
- **Không log nội dung văn bản người dùng** (original text, summary, câu hỏi, OTP, mật khẩu, token). Chỉ log: id, độ dài, thời gian xử lý, `source` (gemini/tfidf), mã lỗi.
- DB: dùng **psycopg2** + SQL thuần có tham số (`%s`). **Cấm** nối chuỗi SQL. Không dùng SQLAlchemy. Thay đổi schema = thêm file migration mới trong `backend/database/migrations/`, không sửa tay DB.
- Mã hóa: **AES-256-GCM** (`cryptography` → `AESGCM`), nonce 12 byte ngẫu nhiên mỗi lần, lưu `base64(nonce+ciphertext)`. **Cấm** dùng Fernet.
- Mọi endpoint đọc/xóa bản ghi phải **kiểm tra quyền sở hữu** (user_id hoặc device_id). Không thuộc về người gọi → trả `NOT_FOUND`.
- Validate ở backend là quyết định cuối cùng; app chỉ validate sơ bộ.
- Chuẩn hóa Unicode **NFC** + `strip()` trước khi đếm ký tự.
- Flutter: `provider` cho state, `Navigator` cơ bản (không go_router), `dio` có interceptor, font **Roboto**, chỉ Android.
- Không tạo thêm package/thư viện ngoài danh sách trong SPEC mục 3 mà không hỏi.

## Ngoài phạm vi (không tự làm)
Dark mode, đa ngôn ngữ giao diện, đăng nhập Google/Facebook, iOS, cache offline, push notification, thanh toán, chia sẻ lịch sử giữa người dùng, refresh token.
**Tài khoản + OTP + JWT (GĐ4) — hoãn vô thời hạn theo quyết định chủ dự án 2026-12-09:** không tự thêm `auth_routes.py`, không tự cài `bcrypt`/`PyJWT`, không tự dựng màn đăng nhập. Bảng `users`/`otp_codes` trên Neon **không được drop** (FK đang trỏ tới).

## Lệnh thường dùng
```bash
# Backend
cd backend && python -m venv .venv && source .venv/bin/activate   # Windows: .venv\Scripts\activate
pip install -r requirements-dev.txt  # = requirements.txt (bản production, khoá ==) + pytest
python app.py                      # dev
pytest                             # test
# Mobile
cd mobile && flutter pub get && flutter run
flutter build apk --release --split-per-abi   # bản arm64-v8a ~18,3 MB, dùng cho Samsung A14
```

**Bản để gửi cho người khác bắt buộc kèm `--dart-define`:**
```bash
flutter build apk --release --split-per-abi --dart-define=BASE_URL=https://<app>.onrender.com
```
Thiếu cờ này thì từ 2026-12-10 app mở lên hiện thẳng màn hình "Bản cài đặt này chưa được trỏ vào máy chủ" thay vì chạy rồi báo mất kết nối (`AppConstants.isBaseUrlUsable`, chặn ngay trong `main.dart`). Bản debug `flutter run` dùng `http://127.0.0.1:5000` qua `adb reverse` và **không bị chặn**.

**Bao giờ cũng dùng `--split-per-abi` khi build để gửi cho người khác**, không gửi `app-debug.apk`: bản đó ký bằng debug keystore tự sinh trên máy phát triển, về sau đổi sang keystore chính thức thì máy đã cài phải gỡ và cài lại (và gỡ là mất `device_id` của máy đó — dữ liệu vẫn còn trên Neon, chỉ mất mã để gọi ra).

Việc ký **áp cho mọi lệnh Gradle của module app, không riêng build release**: `require(...)` nằm ở đầu `mobile/android/app/build.gradle.kts` nên chạy ở pha cấu hình, thiếu `mobile/android/key.properties` (bị `.gitignore` chặn, không commit) là cả `flutter run` debug cũng chết (đã đo bằng `./gradlew help`). Chết ngay chứ không âm thầm ký debug là **chủ ý** — một bản "release" ký debug key là bản không nâng cấp được về sau. Đây là tình trạng hiện tại, chưa phải quyết định cuối — xem `docs/PHASES.md` mục Production bước 4.
