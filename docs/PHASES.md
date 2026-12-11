# PHASES.md — Lộ trình thi công & Tiêu chí hoàn thành (Definition of Done)

> Mỗi lượt làm việc với AI: đưa `CLAUDE.md` + `SPEC.md` + `API.md` + **chỉ phần giai đoạn hiện tại** trong file này.
> Mỗi bước nhỏ: AI lập kế hoạch → bạn duyệt → code → test → commit.

## Bước 0 — Chuẩn bị (trước khi code)
- [x] Tạo repo Git, **commit đầu tiên chứa `.gitignore`** (`.env`, `*.jks`, `key.properties`, `.venv/`, `build/`, `__pycache__/`).
- [x] Lấy Gemini API key; tạo `.env` (không commit) và `.env.example`.
- [x] Sinh `ENCRYPTION_KEY` (32 byte base64) và **backup vào trình quản lý mật khẩu**. ~~và `JWT_SECRET`~~ — GĐ4 hoãn nên không cần sinh; biến này server chưa từng đọc.
- [x] Chuẩn bị `testdata/` theo SPEC mục 9.
- [x] Chuẩn bị `app_icon.png` và font Roboto — **đã làm, nhưng khác kế hoạch**: ảnh thật là `mobile/icons/app_icon.png` **2048×2048** RGBA (không phải 1024), và từ 2026-12-09 nó **không còn nằm trong `assets/`** vì không màn hình nào đọc nó — nhét vào đó chỉ làm APK nặng thêm 4,6 MB. Ảnh này giờ chỉ là *nguồn* để sinh biểu tượng app (xem Production bước 4). Font Roboto 4 kiểu trong `mobile/fonts/` vẫn đang đóng gói và vẫn được dùng.
- [x] Cài Flutter, Python 3.11+, Android SDK. Có điện thoại Android hoặc emulator.

---

## Giai đoạn 1 — Tóm tắt văn bản (không DB)

### 1A. Backend chạy bằng curl
1. Khung Flask: `app.py`, `config.py`, `utils/responses.py`, `utils/errors.py`, error handler toàn cục, `GET /health`, `GET /api/v1/config`.
2. `utils/text_utils.py` + `validators.py`: NFC, strip, kiểm tra 400–30.000, khoá mốc theo ngưỡng ký tự (SPEC 5.1), kiểm tra header `X-Device-ID`/`X-App-Version`.
3. `services/tfidf_service.py` (fallback) — viết **trước** Gemini để có đường chạy ngay.
4. `services/gemini_service.py` theo `PROMPTS.md` (JSON schema, timeout 15s, retry 1 lần, fallback).
5. `POST /api/v1/summaries` (chưa lưu DB, `id: null`), `Flask-Limiter` theo IP.
6. `POST /api/v1/files/extract` (TXT/DOCX/PDF, 10MB, `PDF_SCANNED`).
7. `pytest`: validate độ dài/NFC; TF-IDF trả đúng số câu và giữ thứ tự.

### 1B. Flutter
1. Khung app, theme (Navy `#143C64`, Roboto), biểu tượng launcher *(kế hoạch ghi `flutter_launcher_icons`; thực tế 2026-12-09 sinh mipmap tay, xem Production bước 6)*.
2. `core/api_client.dart` (Dio): gắn `X-Device-ID` (uuid lưu secure storage), `X-App-Version`; timeout ≥ 60s; thông báo "Đang đánh thức máy chủ..." sau 8s; xử lý lỗi → SnackBar.
3. `AndroidManifest.xml`: **thêm quyền INTERNET** và quyền camera; `minSdkVersion` theo yêu cầu image_picker. OCR chạy ở backend (Gemini Vision) nên máy không cần ML Kit.
4. HomeView 1 tab: Dán chữ / Quét ảnh (OCR qua `POST /api/v1/ocr`, có ô sửa) / Chọn file (extract → ô sửa). Chọn độ dài Ngắn/Vừa/Dài, mốc chưa mở khoá thì xám và hiện "Cần thêm ~N ký tự". Hiển thị kết quả + Copy/Chia sẻ.
5. Nút gửi bị vô hiệu hóa khi đang xử lý.

### 1C. Nối và kiểm thử
Chạy bộ `testdata/`; **kiểm thử OCR tiếng Việt** qua Gemini Vision API (`ocr_vi.jpg`).
→ Phần backend + OCR đã kiểm thử xong bằng curl ngày 2026-11-09 (kết quả ở `PROGRESS.md`). còn lại: chạy end-to-end trên máy Android thật.

### ✅ DoD Giai đoạn 1
- [x] curl: `en_400.txt` → 201, `language=en`, `source=gemini`.
- [x] curl: `vi_2500.txt` → bản tóm tắt tiếng Việt, đúng định dạng (1 đoạn văn duy nhất).
- [x] curl: `short_100.txt` + `en_250.txt` → 400 `TEXT_TOO_SHORT`; `long_31000.txt` → 400 `TEXT_TOO_LONG`.
- [x] curl: `en_400.txt` với `length=medium` hoặc `long` → 400 `LENGTH_NOT_UNLOCKED`; `vi_1200.txt` + `length=long` → 400 `LENGTH_NOT_UNLOCKED`.
- [x] Đặt sai `GEMINI_API_KEY` → vẫn 201 với `source=tfidf`.
- [x] `injection.txt` → vẫn ra bản tóm tắt bình thường.
- [x] Upload: `scanned.pdf` → `PDF_SCANNED`; `big_11mb.pdf` → `FILE_TOO_LARGE`; DOCX/TXT/PDF thường → trích xuất đúng.
- [x] curl `POST /ocr` với `ocr_vi.jpg` → 200, tiếng Việt có dấu chính xác (~7,2s).
- [ ] App (debug trên máy thật): dán chữ, quét ảnh (sửa được), chọn file → đều ra kết quả; lỗi hiển thị đúng message.
- [x] Không có secret nào trong git (`git log -p | grep -i key` sạch); `pytest` xanh.

---

## Giai đoạn 1.5 — Deploy sớm (kéo 2 việc deploy ra khỏi GĐ4, 2026-11-10)

Mục tiêu: có APK cài trên máy khác ở mạng khác dùng được **ngay khi GĐ1 xong**, không chờ các giai đoạn sau. Không auth, không DB, không quiz. *(Hai việc này từ 2026-12-09 nằm hẳn ở mục "Production" dưới đây vì GĐ4 bị bỏ, không còn gì để "kéo lên".)*

1. Backend: `ProxyFix` + `Flask-Limiter` khóa theo `X-Device-ID`, thêm `20 per day` cho `POST /summaries`; `gunicorn` vào `requirements.txt` (marker non-Windows); `render.yaml` ở gốc repo.
2. Flutter: `defaultBaseUrl` lấy từ `--dart-define=BASE_URL`; `usesCleartextTraffic=false` ở `main`, `true` ở `debug`.
3. **Người dùng làm:** tạo Web Service trên Render (hoặc `render.yaml` blueprint), điền `GEMINI_API_KEY` trong dashboard, kiểm `GET /health` ra 200.
4. **Người dùng làm:** build `flutter build apk --release --split-per-abi --dart-define=BASE_URL=https://<app>.onrender.com`, cài lên máy không cắm cáp, test 4G/WiFi khác.

### ✅ DoD Giai đoạn 1.5
- [ ] `curl https://<app>.onrender.com/health` → 200 từ máy không cùng mạng.
- [ ] APK release (debug build cũ vẫn chạy `adb reverse`) gọi được API Render, `source=gemini`.
- [ ] Thiết bị A gửi **3 lượt tóm tắt** → cả 3 trả 201 `source: "gemini"`; lượt 4 và 5 → 201 `source: "tfidf"`, `summary_remaining: 0`, **không 429**, vẫn lưu lịch sử; thiết bị B vẫn 201 `gemini`. *(Mức khách là 3/2/2 từ 2026-12-09, trước đó 2/1/1, ban đầu 20. Từ 2026-12-11 hết lượt tóm tắt chuyển TF-IDF; quiz/OCR vẫn 429.)*
- [x] `pytest` xanh; `git log -p` vẫn không có secret — **đã kiểm ngày 2026-12-09, không còn là tuyên bố**: `backend/.env` từng được Git theo dõi ở 5 commit nhưng **cả 5 blob đều 0 byte** (`git cat-file -s`), nên chưa giá trị thật nào lọt vào lịch sử; quét toàn bộ commit chỉ khớp đúng ba dòng tài liệu viết chữ `sslmode=require`; `.jks` / `*.keystore` / `key.properties` chưa từng xuất hiện trong `git log --all -- <path>`. Key nằm ở env phía server và trong `Documents\AndroidKeystores` ngoài repo.
- ~~Ghi chú chưa có ở giai đoạn này (đón ở mục **Production** bước 4): ký keystore chính thức; APK release hiện ký bằng debug key~~ → **đã làm ngày 2026-12-09**: APK release mang keystore chính thức của chủ dự án, `build.gradle.kts` không còn đường nào ký debug key. Chi tiết và tính một chiều ở mục **Production** bước 4.

---

## Giai đoạn 2 — Lịch sử, mã hóa, quota (PostgreSQL)

1. Tạo DB Neon/Supabase, `DATABASE_URL` (có `sslmode=require`) vào `.env`.
2. `database/db.py` (ThreadedConnectionPool), `database/migrate.py`, chép `schema.sql` → `migrations/001_init.sql`, chạy migrate.
3. `services/crypto_service.py` AES-256-GCM + `pytest` round-trip (nonce khác nhau mỗi lần, sai key → lỗi).
4. `services/quota_service.py`: đặt chỗ nguyên tử + hoàn lại (SPEC 5.5), ngày nghiệp vụ theo **offset cố định `+07:00`** (không dùng `ZoneInfo` vì Windows thiếu zone database, xem SPEC 5.5). `GET /usage`.
5. Cập nhật `POST /summaries`: đặt chỗ quota → xử lý → lưu bản ghi mã hóa (`original_length`, `source`) → hoàn lại quota nếu lỗi. **Cùng bước này bỏ `@limiter.limit("20 per day")` trên route** (giữ 30 request/phút) để không có hai bộ đếm cùng chặn `/summaries`; `POST /ocr` vẫn dùng limiter của GĐ1.5 vì ràng buộc `usage_type` trong schema chỉ nhận `SUMMARY`/`QUIZ`.
6. `GET /summaries` (phân trang), `GET /summaries/{id}`, `DELETE /summaries/{id}` — **có kiểm tra quyền sở hữu** (device/user), không thuộc → `NOT_FOUND`.
7. ✅ Flutter: HistoryView (pull-to-refresh, empty state, xóa), SummaryDetailView, hiển thị lượt còn lại. *(2026-11-10: `mobile/lib/views/history_view.dart`, `summary_detail_view.dart`, `providers/history_provider.dart`, `models/history_models.dart`; `flutter analyze` sạch, 4 test model mới đạt. Chưa kiểm tra trên máy thật.)*

### ✅ DoD Giai đoạn 2
- [x] Xem trực tiếp bảng `summaries` trên dashboard: các cột `*_enc` là chuỗi base64 khó đọc, không có plaintext. *(2026-11-10: `SELECT` bản ghi thật vừa ghi — 4 cột base64, giải mã bằng `ENCRYPTION_KEY` ra đúng nội dung, `original_length=1272`; dòng test đã xóa sau khi kiểm.)*
- [x] Tạo bản tóm tắt → xuất hiện trong lịch sử với nội dung giải mã đúng. *(2026-11-10: `POST` → 201 `id=2` `source=gemini`; `GET /summaries` trả đúng `id` đó, `GET /summaries/2` giải mã ra `original_text` khớp độ dài bản gốc 1.272 ký tự và bản tóm tắt tiếng Việt có dấu.)*
- [x] Đổi `X-Device-ID` khác → **không** thấy/đọc được/xóa được bản ghi của device cũ (404). *(2026-11-10: device B — `GET /summaries` total=0, `GET /summaries/2` → 404 `NOT_FOUND`, `DELETE /summaries/2` → 404 và `SELECT COUNT(*)` vẫn bằng 1.)*
- [x] Gửi 21 lần → lần 21 trả `QUOTA_EXCEEDED`; request lỗi (ví dụ quá ngắn) **không** làm tăng số lượt; bấm 2 request song song không vượt quota. *(2026-11-10: 30 request song song trên Neon → đúng 20 thành công, count=20, lượt 21 `QUOTA_EXCEEDED` và không gọi AI; `TEXT_TOO_SHORT` không đổi count.)*
- [x] Xóa 1 bản tóm tắt → biến mất khỏi DB. *(2026-11-10: `DELETE /summaries/2` (đúng chủ) → 200 `{"deleted": true}`, `SELECT COUNT(*) WHERE id=2` = 0; xóa lại → 404.)*
- [x] Log server không chứa nội dung văn bản. *(2026-11-10: log chỉ `length=1272 | time=10.55s | source`, handler 500 chỉ ghi tên exception.)*
- [x] `pytest` (crypto, validators) xanh. *(2026-11-10: 145 passed, 1 deselected.)*
- Ghi chú: 7/7 DoD phía backend đã đạt từ bước 2.6. Bước 7 (Flutter) đã có mã ở GĐ2.7 — **còn một việc chưa đóng được: xác nhận HistoryView/SummaryDetailView chạy đúng trên máy thật** (pull-to-refresh, xóa, empty state, dòng lượt còn lại). Đây là kiểm tra thủ công, cần cáp + `adb reverse`, không làm bằng `flutter analyze` hay test model.

---

## Giai đoạn 3 — Quiz

1. ✅ Hàm tính `N = clamp(floor(len/130), 3, 10)` + `pytest` (400→3, 650→5, 1300→10, 5000→10). *(2026-11-10: `Config.quiz_question_count()` trong `backend/config.py` + `backend/tests/test_quiz_count.py` — 22 passed, toàn suite 167 passed.)*
2. ✅ `gemini_service.generate_quiz` theo `PROMPTS.md`: validate JSON, xáo trộn đáp án, tính lại `correct_index`, retry 1 lần. *(2026-11-10: `normalize_quiz_questions()` + `GeminiService.generate_quiz()`; 14 test mới trong `tests/test_gemini.py`, toàn suite 181 passed. Smoke thật: 10 câu/28,8s `source=gemini`, `correct_index`=[1,2,1,0,3,1,3,3,3,0]; key sai → `AI_UNAVAILABLE` 503 sau 0,43s.)*
3. ✅ `POST /summaries/{id}/quizzes` (đặt chỗ quota QUIZ, hoàn lại nếu lỗi), `GET /summaries/{id}/quizzes`, `GET /quizzes/{id}`. *(2026-11-10: `backend/services/quiz_service.py` ghi session + N câu hỏi trong **một transaction**, kiểm sở hữu qua JOIN bản tóm tắt cha; `backend/routes/quiz_routes.py` theo thứ tự chủ sở hữu → độ dài → đặt chỗ → AI → lưu, lỗi hoàn đúng một lượt. 45 test mới (`test_quiz_service.py` 15, `test_quiz_routes.py` 30), toàn suite **232 passed, 1 deselected**. Smoke Neon thật: 2 GET trả 200, thiết bị khác 404 cả ba endpoint, `DELETE /summaries/{id}` xóa sạch `quiz_questions` nhờ CASCADE. Smoke Gemini thật: 9 câu cho 1272 ký tự sau 20,6s, `correct_index`=[3,1,3,0,3,0,0,1,1], `quiz_remaining` 19.)*
4. ✅ `POST /quizzes/{id}/attempts` (server tự chấm), `GET /quizzes/{id}/attempts`. *(2026-11-10: `quiz_service.grade_quiz()` chỉ đọc `correct_index` từ DB, `submit_attempt()` ghi một dòng `quiz_attempts` với `answers_json_enc` mã hóa, `list_attempts()` trả lịch sử không kèm đáp án; `validate_quiz_answers()` chặn sai độ dài/ngoài 0–3/kể cả `true`→1. Điểm làm tròn nửa lên bằng `Decimal` (`ROUND_HALF_UP`) vì `round(1/8*10,1)` của Python ra 1.2. Nộp bài không đặt chỗ quota, không gọi AI; route đọc quiz trước nên quiz người khác 404 chứ không lộ số câu. +62 test mới, riêng `test_quiz_service.py` 40, `test_quiz_routes.py` 62, `test_validators.py` 22; toàn suite **294 passed, 1 deselected**. Smoke Neon thật: 9 câu → đúng hết 10.0; sai hết kèm `"score": 10.0` giả trong request → vẫn 0.0; bỏ qua 1 câu → 8.9 và `selected: null` được lưu nguyên; 3 request sai → 400, số dòng không tăng; `usage.quiz.used` vẫn 0 sau 3 lần nộp; thiết bị khác 404 cả POST lẫn GET; `DELETE /summaries/{id}` → `quiz_attempts` còn 0.)*
5. ✅ Flutter QuizView: từng câu, chọn A–D, hiện đúng/sai + giải thích ngay, màn kết quả/điểm thang 10, nút làm lại, nút "Tạo Quiz" ở chi tiết tóm tắt. *(2026-11-10: `mobile/lib/models/quiz_models.dart`, `providers/quiz_provider.dart`, `views/quiz_view.dart` + `views/quiz_result_view.dart`, card "Trắc nghiệm" trong `summary_detail_view.dart` (danh sách quiz cũ + nút tạo, tắt khi bản gốc <400 ký tự), `QuizProvider` đăng ký ở `main.dart`. Lời gọi tạo quiz dùng `receiveTimeout` 90s thay vì 60s mặc định, kèm `retry_options.attempts=1` phía server để hết retry ẩn (2026-11-12; trước đó từng đặt 150s để chữa triệu chứng 54,6–59,1s). 20 test Dart mới (`flutter test test/quiz_models_test.dart test/quiz_view_test.dart` → **20 passed**), `flutter analyze` **No issues found**. Kiểm hợp đồng Dart↔backend: 4 đường dẫn trong provider khớp `app.url_map` (`quiz.create_quiz`/`list_quizzes`/`get_quiz`/`submit_attempt`), tên khóa response khớp model, body `{"answers": [...]}` được chấp nhận (201, `score 8.9` với 1 câu `null`) và key sai `answer` → 400. **Còn việc 3.5b**: bấm thật trên máy Android — cần cáp + `adb reverse`, không thay được bằng widget test.)*

### ✅ DoD Giai đoạn 3
- [x] Văn bản gốc < 400 ký tự → `QUIZ_TEXT_TOO_SHORT`, không tốn quota. *(2026-11-10, Neon thật: bản 399 ký tự → 400 `QUIZ_TEXT_TOO_SHORT` "Văn bản quá ngắn để tạo quiz (cần ít nhất 400 ký tự).", `usage_quota.quiz` vẫn `used: 0 / remaining: 20` và `COUNT(*) FROM quiz_sessions` = 0 — chặn trước khi đặt chỗ nên không có gì để hoàn.)*
- [x] Văn bản ~650 ký tự → đúng 5 câu; văn bản ≥ 1300 → 10 câu; mỗi câu 4 đáp án khác nhau. *(2026-11-11, Neon + Gemini thật: bản gốc 680 ký tự → 5 câu ở cả 2 lần tạo (15,0s / 9,7s), bản 1320 ký tự → 10 câu (19,9s — lần thử 1 dính 503 từ Gemini và retry thành công); cả 20 câu đều đủ 4 đáp án khác nhau.)*
- [x] Vị trí đáp án đúng phân bố ngẫu nhiên giữa A–D qua nhiều lần tạo. *(2026-11-11, 20 câu từ 3 lần tạo: A=3, B=6, C=8, D=3 — cả bốn vị trí đều xuất hiện.)*
- [x] Tắt/sai Gemini key → quiz trả `AI_UNAVAILABLE` (503) + quota được hoàn lại; app hiện thông báo thân thiện. *(2026-11-11, key sai đè qua env ở tiến trình thứ 2: 2 lần thử đều ClientError → 503 `AI_UNAVAILABLE` "Tính năng tạo quiz tạm thời không khả dụng. Vui lòng thử lại sau.", `usage.quiz.used` 0 → 0 và `COUNT(quiz_sessions)` 0 → 0; app hiện đúng message server qua `_messageOf` của `QuizProvider`.)*
- [x] Nộp bài: sửa tay điểm trong request không ảnh hưởng (server tự tính); điểm lưu đúng thang 10. *(2026-11-10, Neon thật: bài sai toàn bộ kèm `"score": 10.0, "correct_count": 9, "results":[…]` giả → server trả và lưu `score = 0.0`; 3 lần nộp cho cùng quiz ra 10.0 / 0.0 / 8.9 đúng công thức.)*
- [x] Xóa bản tóm tắt → quiz/câu hỏi/lượt làm liên quan bị xóa theo. *(2026-11-10, Neon thật: `DELETE /summaries/13` → `SELECT COUNT(*) FROM quiz_attempts WHERE quiz_session_id=4` = 0; GĐ3.3 đã đo `quiz_questions` cũng hết qua CASCADE.)*
- Ghi chú: **DoD GĐ3 đã đóng đủ** bằng Neon + Gemini thật ngày 2026-11-11 (script tạm, đã xóa). Còn duy nhất **3.5b** — bấm thật trên máy Android (gộp chung lượt với 1C.4 và 2.7b), không thay được bằng test tự động.

---

## Giai đoạn 4 — Tài khoản, OTP — **HOÃN VÔ THỜI HẠN (chủ dự án quyết 2026-12-09)**

Lý do: thời gian có hạn và vấn đề riêng tư của chủ dự án. Sản phẩm bàn giao chạy ở chế độ khách theo `X-Device-ID`. **Việc làm duy nhất của giai đoạn này là docs đổi nhãn** — chưa từng có dòng code auth nào được viết, nên không có gì để xoá. Thiết kế bên dưới giữ nguyên để mở lại sau này nếu cần.

1. *(hoãn)* `utils/auth_utils.py`: JWT HS256 7 ngày, decorator xác định chủ thể (JWT ưu tiên, sau đó device).
2. *(hoãn)* `services/email_service.py` (Brevo REST API, người gửi đã xác minh), `services/auth_service.py` (bcrypt, OTP bcrypt, `secrets`).
3. *(hoãn)* Các endpoint `/auth/*` theo `API.md`: giới hạn OTP (5 lần sai, 60s gửi lại, 5 phút hiệu lực), **lazy cleanup** OTP.
4. *(hoãn)* Gộp dữ liệu khách khi `verify-otp`/`login` (SPEC 5.7) trong 1 transaction.
5. *(hoãn)* Flutter: AuthView (Đăng ký, nhập OTP, Đăng nhập, Quên mật khẩu), `AuthProvider`, lưu JWT trong secure storage, interceptor tự gắn JWT và xử lý 401, nút Đăng xuất.

### DoD Giai đoạn 4 — **không áp dụng cho bản bàn giao**
- [ ] *(hoãn)* Đăng ký → nhận OTP email → xác thực → vào app; nhập sai 5 lần → khóa, phải xin mã mới; mã sau 5 phút → `OTP_EXPIRED`.
- [ ] *(hoãn)* Bảng `otp_codes` không còn bản ghi hết hạn/đã dùng sau khi thực hiện các thao tác OTP mới.
- [ ] *(hoãn)* Khách tạo 2 bản tóm tắt → đăng ký/đăng nhập → 2 bản tóm tắt xuất hiện trong tài khoản (`user_id` được cập nhật).
- [ ] *(hoãn)* Đăng nhập trên máy thứ 2 → thấy cùng lịch sử; người dùng B không truy cập được dữ liệu người dùng A.
- [ ] *(hoãn)* `forgot-password` với email không tồn tại → vẫn 200; reset mật khẩu thành công và đăng nhập được bằng mật khẩu mới.

Hai bảng `users`/`otp_codes` vẫn tồn tại trên Neon và **không được drop**: `summaries`, `quiz_sessions`, `quiz_attempts` đang có FK `user_id` tới `users`. Chúng chỉ vĩnh viễn không được ghi.

---

## Production — Deploy & APK (thuộc phạm vi bàn giao, tách ra từ GĐ4 ngày 2026-12-09)

Mục này giữ lại những việc **không phải auth** từng nằm trong GĐ4. Chúng vẫn phải làm, vì thầy yêu cầu project chạy được ngoài máy phát triển.

0. **Chốt cặp key/DB — quyết định 2026-12-10, production dùng key Gemini RIÊNG và branch Neon RIÊNG.** Lý do nằm ở `g:ai`: đồng hồ 18 lời gọi/ngày là **một dòng duy nhất trong bảng `usage_quota`**, không phải bộ đếm theo key, nên nó chỉ đúng nếu một DB đi với một key. Nửa vời hỏng theo hai hướng: *key riêng + DB chung* → server chặn ở 18 dù key mới còn nguyên 20 lượt; *key chung + DB riêng* → server gật đầu, Gemini trả 429 giữa buổi demo. Việc của chủ dự án: tạo key thứ hai trong Google AI Studio, tạo branch Neon riêng (Neon cho tách branch từ dự án có sẵn, bảng trống), dán ba giá trị `GEMINI_API_KEY` / `DATABASE_URL` / `ENCRYPTION_KEY` vào Render dashboard. **Cảnh báo một chiều:** nếu `DATABASE_URL` trỏ vào branch **đã có dữ liệu** thì `ENCRYPTION_KEY` bắt buộc là key đã mã hoá các dòng đó — key khác là giải mã fail, `GET /summaries` trả 500 và không có đường cứu dữ liệu cũ. Branch trống thì tự sinh key mới thoải mái.
   - **Quy ước tên branch Neon (chốt 2026-12-10):** branch cũ đang chứa dữ liệu dev phải đổi tên thành **`dev`**; branch production là branch **mới**, tạo từ `dev` với tuỳ chọn **Schema only** (bảng trống) và đặt tên **`production`**. Tên branch không xuất hiện trong `DATABASE_URL` (chuỗi gắn với endpoint `ep-...`), nên đổi tên không làm URL cũ hỏng — nhưng Render phải nhận URL **copy lại từ branch `production` mới**, không dùng lại URL của branch cũ. `backend/.env` trên máy dev giữ URL branch `dev`. Nếu branch `production` cũ đã trống và đúng là branch định dùng cho production thì giữ nguyên tên, không cần đổi. Không dùng branch còn dữ liệu dev cho production: nó mang theo bộ đếm `g:ai` và các dòng `*_enc` mã hoá bằng key dev.
1. ✅ Deploy backend lên Render — service thật đã tạo và chạy tại `https://textsummarizer-api-9ryd.onrender.com` (2026-12-11); blueprint `render.yaml` **đã xong**.  Blueprint từ 2026-12-10 gồm: `buildCommand` chạy migrate sau `pip install`, `--threads 8` (bất biến: ≤ `POOL_MAX_CONN` trong `database/db.py`), `--workers 1` cố định vì bộ đếm Flask-Limiter nằm trong RAM. Biến môi trường cần điền trong dashboard: `GEMINI_API_KEY`, `DATABASE_URL` (kiểm tra có `sslmode=require`), `ENCRYPTION_KEY` — theo cặp ở bước 0. ~~`JWT_SECRET`~~ bỏ vì GĐ4 hoãn. Bộ giới hạn lượt (`GUEST_*`, `DAILY_AI_CALL_LIMIT`) đã ghi tường minh trong `render.yaml`, để trống thì `config.py` tự dùng mặc định.
2. ✅ Chạy migrate trên Neon thật — `001_init.sql` và `002_usage_type_ocr_ai.sql` **đã áp dụng ngày 2026-11-22**, ledger `schema_migrations` kiểm lại đúng hai dòng. Đây là dòng ledger của **branch dev hiện tại**; branch Neon riêng của production (bước 0) bắt đầu trống và sẽ được `buildCommand` tự áp cả hai file, không phải chạy tay.
3. ✅ `baseUrl` production: đã lấy từ `--dart-define=BASE_URL` (GĐ1.5). Bắt buộc dùng `https://<app>.onrender.com` vì `AndroidManifest.xml` bản release đặt `usesCleartextTraffic="false"`. **Từ 2026-12-10 build thiếu `--dart-define` không còn chết im lặng**: `AppConstants.isBaseUrlUsable` chặn ở `main.dart` và app hiện màn hình nêu tên lỗi kèm đúng lệnh build lại — trước đó nó chạy được, mở được, và mọi nút bấm báo "không kết nối được máy chủ", dễ nghi oan cho server.
4. ✅ **Ký APK bằng keystore chính thức — xong 2026-12-09.** Ba file phải tồn tại, và không file nào trong số chúng được commit: `C:\Users\X\Documents\AndroidKeystores\textsummarizer.jks` (PKCS12, RSA 2048, alias `textsummarizer`, hết hạn sau ~27 năm), `storepass.txt` cạnh nó, và `mobile/android/key.properties` (bị chặn bởi cả `.gitignore` gốc lẫn `mobile/android/.gitignore:12`). `build.gradle.kts` **chết ngay khi thiếu `key.properties`** thay vì âm thầm quay về debug key — chủ ý, vì một bản "release" ký debug key là bản không nâng cấp được về sau.
   - **Đo được cùng ngày:** `require` nằm ở đầu script nên chạy ở pha cấu hình, tức **mọi** lệnh Gradle đều cần `key.properties` — kể cả `flutter run` debug (`./gradlew help` chết với đúng dòng lỗi đó khi trỏ vào tên file không tồn tại). Máy phát triển này có file nên luồng cắm cáp không đổi; clone sang máy khác thì phải tạo file trước khi chạy bất cứ lệnh nào. Hai hướng xử lý (giữ nguyên, hoặc chỉ bắt buộc khi thật sự build release) chưa chọn.
   - **Tính một chiều, nói thẳng:** cùng `applicationId` thì Android chỉ nhận bản mới nếu ký đúng khoá cũ. Mất `.jks` hoặc mất mật khẩu = vĩnh viễn không phát hành bản tiếp theo; không có cơ chế nào đặt lại. Vì vậy **bản sao thứ hai của cả hai file** là việc của chủ dự án, agent không giữ hộ và không được phép nhìn mật khẩu.
   - Hệ quả với máy đã cài bản debug (như `R58W70JJ0JF`): bản release **không cài đè được**, Android báo khác khoá. Gỡ bản cũ thì mất `device_id` — dữ liệu vẫn còn nguyên trên Neon, chỉ mất mã để gọi ra, và app không có màn hình nhập mã cũ.
   - Kiểm chứng thật: `flutter build apk --release` exit 0; `apksigner verify --print-certs` trên bản release ra `CN=Nguyen Quang Vinh…`, SHA-256 `089eab79…80d4` khớp fingerprint của keystore; bản debug vẫn `CN=Android Debug`.
   - Cách build để gửi cho người khác: `flutter build apk --release --split-per-abi` → bản `arm64-v8a` **18,3 MB** (bản gộp mọi loại chip trước đây 54,6 MB). Không gửi `app-debug.apk` cho ai: nó mang dấu tạm, về sau đổi dấu thì máy đó phải gỡ và cài lại.
5. ⬜ Kiểm tra `/config` + `min_app_version` (426 khi app cũ).
6. ✅ **Sinh biểu tượng app từ ảnh nguồn** — xong 2026-12-09, làm tay bằng .NET `System.Drawing` (không dùng `flutter_launcher_icons`, không cần cài gói nào). **Tên bước gốc ("trên máy thật") chưa đóng hoàn toàn:** icon mới chưa được nhìn bằng mắt trên launcher của `R58W70JJ0JF`, việc đó nằm ở #58 cùng lượt `flutter run` cắm cáp; bằng chứng hiện có là bằng chứng trong APK, không phải bằng chứng mắt thấy. Sinh 5 bản `ic_launcher.png` (48/72/96/144/192 px) cho Android cũ và 5 lớp `ic_launcher_foreground.png` (108/162/216/324/432 px) cho Android 8+; `res/mipmap-anydpi-v26/ic_launcher.xml` ghép lớp tiền cảnh với nền `#032F52` lấy từ chính góc ảnh nguồn. Ảnh nguồn 2048×2048 đã vuông và khối vẽ chiếm ~59% bề ngang nên **không phải cắt gì** — vừa khít vùng an toàn 66dp. Trong APK mới, `aapt2 dump badging` trỏ biểu tượng đúng vào tệp thích ứng này.
   - Muốn đổi ảnh: thay `mobile/icons/app_icon.png` rồi sinh lại 10 file trên; chỉ chạy `flutter run` cắm cáp là thấy icon mới, **không cần gỡ app** (bản debug vẫn cùng dấu).
7. ✅ Hiện "Đang đánh thức máy chủ, vui lòng chờ..." khi request treo lâu bất thường (SPEC 2.3, 1B bước 2) — code xong 2026-12-09. Mốc là **8s khi máy chủ vừa nguội** (chưa từng có phản hồi, hoặc phản hồi gần nhất cách ≥ 5 phút) và **25s khi server đang ấm**, vì quiz ấm vốn mất 17–29s; bấm máy 8s mù sẽ nói sai trong hầu hết lần dùng.
8. ⬜ **Checklist smoke sau deploy — cố ý không lấy `/health` làm bằng chứng.** `/health` được viết để không đụng DB và không đụng key (`backend/routes/system_routes.py`), nên một service thiếu `ENCRYPTION_KEY` vẫn trả 200 xanh. Mỗi dòng dưới đây loại đúng một khả năng, chạy từ Git Bash với `U=https://<app>.onrender.com` và `HD='-H "X-Device-ID: 3f2504e0-4f89-41d3-9a0c-0305e82c3301" -H "X-App-Version: 1.0.0"'`:
   1. `curl -s $U/health` → `{"status":"ok"}`. Mới chỉ chứng minh gunicorn sống.
   2. `curl -s $HD $U/api/v1/config` → `guest` 3/2/2 và `ai_calls_per_day: 18`. Chứng minh env được nạp thật, không phải mặc định của code.
   3. `POST /api/v1/summaries` với văn bản < 400 ký tự → phải 400 `TEXT_TOO_SHORT`. Chứng minh validator tồn tại trên bản dựng.
   4. `POST /api/v1/summaries` với `testdata/vi_500.txt` → 201. `source=tfidf` nghĩa là key Gemini thiếu/sai; 500 nghĩa `DATABASE_URL` hoặc `ENCRYPTION_KEY` có vấn đề. Đây là bước đầu tiên chạm cả DB và key — **và cũng là bước tốn tiền**: 500 ở đây vẫn trừ đồng hồ `g:ai`, vì `history_service.save_summary` chỉ nổ sau khi Gemini đã trả lời. Sửa key rồi quay lại, đừng bấm thử năm lần.
   5. `GET /api/v1/summaries?limit=1` → 200 và thấy đúng bản ghi vừa tạo. Đây mới là phép thử `ENCRYPTION_KEY` thật sự (giải mã), thứ mà `/health` không bao giờ chạm tới.
   6. `GET /api/v1/usage` → lượt còn lại đã giảm đúng, và `POST /api/v1/ocr` thêm một tấm ảnh để xác nhận `usage_type='OCR'` ghi được (điều kiện của migration `002`).
   7. **Hết lượt tóm tắt AI:** với một `X-Device-ID` mới, gửi 4 lượt liên tiếp → 3 lượt đầu 201 `source=gemini`, lượt 4 **201 `source=tfidf`**, `summary_remaining=0`; gửi lượt 5 vẫn 201 `tfidf` và **không có 429 `QUOTA_EXCEEDED`**. Kiểm `g:ai` không tăng ở lượt 4–5 (không gọi Gemini) và bản TF-IDF có trong `GET /summaries`. Đây là thay đổi 2026-12-11; OCR/quiz vẫn phải 429 khi hết lượt.
   Sau 7 dòng này mới bấm app trên máy thật. Nếu chỉ có thời gian cho một câu hỏi, hỏi `GET /api/v1/summaries?limit=1`: nó là lỗi đắt nhất và rẻ nhất để phát hiện.

### ✅ DoD Production
- [ ] **APK release** cài trên máy thật (không cắm cáp debug) → gọi được API Render; lần đầu có thể chậm (cold start) nhưng app hiển thị "Đang đánh thức máy chủ...".
- [ ] APK được ký, không chứa secret (Gemini key, JWT secret chỉ ở server). *(Điều kiện "không chứa secret" đã đạt: mọi key đọc từ env phía server, app chỉ chứa URL.)*
- [ ] Bộ `testdata/` chạy lại toàn bộ trên bản production vẫn đạt.
- [ ] Checklist smoke 7 dòng ở Production bước 8 chạy xanh trên URL production. `curl .../health` → 200 và `GET /api/v1/config` trả đúng `guest` 3/2/2 + `ai_calls_per_day: 18` **chưa đủ**: hai lệnh đó không chạm DB nên vẫn xanh khi `ENCRYPTION_KEY` thiếu.

---

## Quy trình mỗi bước (nhắc lại)
1. Dán yêu cầu: "Làm Giai đoạn X, bước Y. Lập kế hoạch + liệt kê file sẽ sửa trước, chưa viết code."
2. Duyệt kế hoạch → AI viết code → bạn chạy theo "cách test" AI đưa ra.
3. Lỗi → dán **nguyên văn log/stack trace** + file liên quan.
4. Đạt → `git commit`. Hết giai đoạn → đối chiếu DoD, gắn tag (`v0.1-phase1`...).
