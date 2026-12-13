# API.md — TextSummarizer AI

Base URL: `https://<host>/api/v1`  ·  Content-Type: `application/json` (trừ upload file/ảnh: `multipart/form-data`)

## 1. Header chung
| Header | Bắt buộc | Ý nghĩa |
|---|---|---|
| `X-Device-ID` | Có (mọi endpoint nghiệp vụ) | UUID v4 do app tạo, lưu trong `flutter_secure_storage`; từ 2026-11-10 còn là **chìa khóa xác định chủ thể tính lượt** (`d:<device_id>` trong bảng `usage_quota`, khách 3 tóm tắt / 2 quiz / 2 OCR mỗi ngày — mức từ 2026-12-09, trước đó 2/1/1 — SPEC 5.5) |
| `X-App-Version` | Có | Ví dụ `1.0.0`; thấp hơn `min_app_version` → 426 |
| `Authorization: Bearer <JWT>` | **Không dùng** | Định danh theo user thuộc GĐ4 (hoãn 2026-12-09). Backend chưa từng đọc header này, app đã bỏ luôn nhánh gắn header |

## 2. Định dạng response chuẩn
**Thành công (200/201):**
```json
{ "success": true, "message": "Xử lý thành công", "data": { } }
```
**Lỗi:**
```json
{ "success": false, "error_code": "TEXT_TOO_SHORT", "message": "Văn bản quá ngắn để tóm tắt. Hãy nhập ít nhất 400 ký tự." }
```
Mọi exception không lường trước → `500 INTERNAL_ERROR` (không lộ stack trace).
App **hiển thị nguyên văn `message`** cho mọi lỗi mà request đi tới được backend (kể cả 4xx/5xx, tức cả 429 hết lượt). Khi không nhận được response nào, app tự nói **"Không thể kết nối tới máy chủ. Vui lòng kiểm tra lại mạng."** — không nói "máy chủ AI", vì thứ đang chết là dịch vụ của chính mình; lời "máy chủ AI tạm ngừng hôm nay" chỉ được phép đến từ `message` 503 của server (từ 2026-12-10, tổng hợp ở `PROGRESS.md`).

## 3. Danh sách endpoint

| Method | Path | Auth | Giai đoạn | Mô tả |
|---|---|---|---|---|
| GET | `/health` *(không có prefix `/api/v1`)* | Không | 1 | Kiểm tra sống (Render, ping) |
| GET | `/config` | Không | 1 | `min_app_version`, giới hạn |
| POST | `/summaries` | Device | 1 (GĐ2 lưu DB) | Tóm tắt văn bản |
| POST | `/files/extract` | Device | 1 | Trích text từ TXT/DOCX/PDF |
| POST | `/ocr` | Device | 1 | Gemini Vision OCR |
| GET | `/usage` | Device | 2 | Lượt còn lại hôm nay |
| GET | `/summaries?page=&limit=` | Device | 2 | Danh sách lịch sử (phân trang) |
| GET | `/summaries/{id}` | Device | 2 | Chi tiết (gồm văn bản gốc) |
| DELETE | `/summaries/{id}` | Device | 2 | Xóa (cascade quiz) |
| POST | `/summaries/{id}/quizzes` | Device | 3 | Tạo quiz |
| GET | `/summaries/{id}/quizzes` | Device | 3 | Danh sách quiz của bản tóm tắt |
| GET | `/quizzes/{id}` | Device | 3 | Chi tiết quiz + câu hỏi |
| POST | `/quizzes/{id}/attempts` | Device | 3 | Nộp bài, chấm điểm |
| GET | `/quizzes/{id}/attempts` | Device | 3 | Lịch sử làm bài |
| GET | `/quizzes/{id}/attempts/{attempt_id}` | Device | 3 | Chi tiết đáp án của một lượt |
| POST | `/auth/register` | Không | **4 — hoãn, chưa triển khai** | Đăng ký, gửi OTP |
| POST | `/auth/verify-otp` | Không | **4 — hoãn, chưa triển khai** | Xác thực OTP đăng ký, trả JWT |
| POST | `/auth/resend-otp` | Không | **4 — hoãn, chưa triển khai** | Gửi lại OTP |
| POST | `/auth/login` | Không | **4 — hoãn, chưa triển khai** | Đăng nhập, trả JWT, gộp dữ liệu khách |
| POST | `/auth/forgot-password` | Không | **4 — hoãn, chưa triển khai** | Gửi OTP đặt lại mật khẩu |
| POST | `/auth/reset-password` | Không | **4 — hoãn, chưa triển khai** | Đặt mật khẩu mới bằng OTP |
| GET | `/auth/me` | JWT | **4 — hoãn, chưa triển khai** | Thông tin tài khoản |

Bảy dòng `/auth/*` cuối bảng **không tồn tại trên server**: mọi request tới chúng trả 404. Hợp đồng vẫn ghi ở đây vì lược đồ DB (`users`, `otp_codes`) đã dựng sẵn từ đầu — chi tiết mẫu ở cuối mục 4 đều là **thiết kế để dành**.


## 4. Chi tiết & JSON mẫu

### POST `/summaries`
Request:
```json
{ "text": "<400–30000 ký tự>", "length": "medium" }
```
`length`: `short | medium | long`, mặc định `medium`.
Giới hạn theo `X-Device-ID`: **3 lượt tóm tắt AI/ngày** và 30 request/phút (→ 429 `RATE_LIMITED`). Hết 3 lượt AI **không còn 429**: request thứ 4 trở đi vẫn trả 201 với `source: "tfidf"`, không gọi Gemini, không trừ thêm lượt và vẫn lưu lịch sử; TF-IDF không có trần ngày, chỉ chịu 30 request/phút. Trần do bảng `usage_quota` giữ (đặt chỗ nguyên tử, mốc nửa đêm +07, không mất khi restart server); `Flask-Limiter` chỉ còn vai trò 30 request/phút trên route này. *Mức 4 dành cho hạng tài khoản vẫn còn trong `config.py` nhưng **không với tới được**: GĐ4 hoãn nên cả năm chỗ gọi `owner_key()` chỉ truyền `device_id`, không đường nào sinh `owner_key` dạng `u:<user_id>`.*
Đứng sau trần người dùng còn một **đồng hồ toàn cục 18 lời gọi AI/ngày cho cả server** (`g:ai`): cạn là hết, nhưng `/summaries` **không** báo lỗi — nó tự lùi về bản TF-IDF và **không trừ lượt người dùng** (201, `source: "tfidf"`). `POST /ocr` và tạo quiz không có đường lùi nên trả 503 `AI_UNAVAILABLE`.
Độ dài bản tóm tắt = tỷ lệ số từ bản gốc (12% / 22% / 35%, kẹp trong 25–120 / 40–260 / 60–450 từ). Mốc `medium` cần bản gốc ≥ 1.000 ký tự, `long` cần ≥ 2.000 ký tự; chưa đạt thì trả `LENGTH_NOT_UNLOCKED`.

Response 201 (GĐ2 trở đi có `id`; GĐ1 `id` = `null`):
```json
{
  "success": true, "message": "Xử lý thành công",
  "data": {
    "id": 12,
    "title": "Tác động của AI tới giáo dục",
    "description": "Bài viết phân tích lợi ích và rủi ro của AI trong lớp học.",
    "summary": "AI đang thay đổi cách dạy và học bằng cách cá nhân hoá lộ trình, nhưng cũng tạo rủi ro người học lệ thuộc công cụ và cần quy minh bạch.",
    "language": "vi",
    "source": "gemini",
    "original_length": 1840,
    "created_at": "2026-11-03T09:30:00+07:00",
    "usage": { "summary_remaining": 1, "quiz_remaining": 1, "ocr_remaining": 0 }
  }
}
```

Ghi chú theo giai đoạn: ở GĐ1 `id` = `null` và `usage.*` = `null` (chưa lưu DB, chưa theo dõi quota). Từ **bước 2.5**, `id` là số của dòng vừa ghi vào `summaries`, `created_at` là mốc DB ghi nhận đổi sang `+07:00`, `usage.summary_remaining`/`quiz_remaining`/`ocr_remaining` có giá trị thật từ `usage_quota`. Nội dung văn bản chỉ được lưu ở dạng mã hóa; response trả plaintext cho đúng người gọi (kiểm tra quyền sở hữu ở 2.6).
- **`usage` có thể là `{ "summary_remaining": null, "quiz_remaining": null, "ocr_remaining": null }`** (từ 2026-11-12): bản ghi đã commit thành công nhưng lần đọc `usage_quota` kế tiếp thất bại. Server **không** hoàn lượt trong tình huống này — lượt đã thật sự tiêu — và response vẫn là 201, vì báo lỗi ở đây sẽ khiến app bấm lại và đốt thêm lượt. App hiển thị "chưa đọc được lượt còn lại" thay vì một con số.
- **Bản TF-IDF thì không tiêu lượt** (từ 2026-11-22; mở rộng 2026-12-11): `source: "tfidf"` + 201 nghĩa là không có lượt AI nào bị giữ lại. Nếu do Gemini fail sau khi đặt chỗ, server hoàn đúng một lượt SUMMARY (matrix ở SPEC 5.5); nếu do hết lượt cá nhân hoặc hết đồng hồ chung thì không đặt chỗ nên `usage.summary_remaining` giữ nguyên (thường là 0). App không hiện cảnh báo, chỉ một dòng chữ phụ giải thích lý do.
- **Hết lượt tóm tắt cá nhân (từ 2026-12-11):** request thứ 4 trở đi trả **201** với `source: "tfidf"`, `summary_remaining: 0`, không gọi Gemini và vẫn lưu lịch sử. Đây là ngoại lệ chỉ của `/summaries`; `POST /ocr` và tạo quiz vẫn trả 429 `QUOTA_EXCEEDED` khi hết lượt của người dùng. App hiện dòng lượt "Đã hết lượt tóm tắt AI hôm nay — vẫn tóm tắt được bằng TF-IDF..." và không hiện lỗi đỏ.
- **503 khi pool DB hết chỗ** (từ 2026-11-12): mã `INTERNAL_ERROR` nhưng status **503**, message đúng là "Máy chủ đang bận, vui lòng thử lại sau ít phút." — đây là quá tải, không phải lỗi code, nên app hiện thông báo và cho bấm lại.

### POST `/files/extract` (multipart, field `file`)
Response:
```json
{ "success": true, "message": "Xử lý thành công",
  "data": { "text": "...", "char_count": 5230, "filename": "bai.docx" } }
```
Lỗi: `FILE_TOO_LARGE` (413), `FILE_UNSUPPORTED`, `PDF_SCANNED`, `TEXT_TOO_LONG`, `FILE_EMPTY`.

### POST `/ocr` (multipart, field `image`)
Request: Ảnh chụp văn bản (jpeg/png/webp, tối đa 4MB).
Response:
```json
{ "success": true, "message": "Xử lý thành công",
  "data": { "text": "Nội dung văn bản trích xuất từ ảnh...", "char_count": 1234 } }
```
Lỗi: `FILE_TOO_LARGE` (413), `FILE_UNSUPPORTED` (sai định dạng), `OCR_NO_TEXT` (không nhận diện được chữ), `QUOTA_EXCEEDED` (429, hết lượt OCR của mình), `AI_UNAVAILABLE` (503, máy chủ AI hết ngân sách), `INVALID_DEVICE_ID` (400).

Ghi chú (từ 2026-11-22): OCR có sổ lượt riêng trong `usage_quota` với `usage_type = 'OCR'` — **2 lượt/ngày** (nới từ 1 ngày 2026-12-09), không trừ vào lượt tóm tắt; biến `ACCOUNT_OCR_LIMIT` bằng 2 vẫn nằm trong `config.py` nhưng vô nghĩa trên thực tế vì GĐ4 hoãn nên mọi request chỉ đếm theo `d:<device_id>`. bộ đếm `Flask-Limiter` "20 per day" từng chặn route này đã gỡ để không có hai sổ cùng ghi nợ. `OCR_NO_TEXT` được **hoàn lượt** vì ảnh không có chữ thì chưa hề tốn công nhận dạng. Khi đồng hồ AI toàn cục 18/ngày cạn, route trả 503 kèm message riêng: *"Công cụ quét ảnh tạm ngừng hôm nay vì máy chủ AI đã hết lượt. Vui lòng thử lại sau nửa đêm."* — khác hẳn 429 "bạn hết lượt" để app không gộp hai chuyện.

### GET `/usage`
```json
{ "success": true, "message": "Xử lý thành công",
  "data": { "summary": { "used": 1, "limit": 3, "remaining": 2 },
            "quiz":    { "used": 2, "limit": 2, "remaining": 0 },
            "ocr":     { "used": 1, "limit": 2, "remaining": 1 },
            "resets_at": "2026-11-04T00:00:00+07:00" } }
```
Chủ thể luôn là `d:<X-Device-ID>` — nhánh `u:<user_id>` thuộc GĐ4 đã hoãn (2026-12-09) nên không xảy ra ở bản bàn giao; `used`/`remaining` đọc thật từ bảng `usage_quota`, `remaining` không bao giờ âm; `resets_at` là nửa đêm +07 kế tiếp. Thiếu `DATABASE_URL` → 500 `INTERNAL_ERROR` (endpoint không đoán số lượt).
`limit` đã là trần **của đúng vai trò người gọi** — trong thực tế chỉ có khách 3/2/2 (nới từ 2/1/1 ngày 2026-12-09), còn tài khoản 4/2/2 là thiết kế để dành (SPEC 5.5) — nên app chỉ việc in `remaining`, không tự chia vai trò. Khối `ocr` thêm vào 2026-11-22; app đọc ba số này để in một dòng ở đầu Home. Đồng hồ toàn cục `g:ai` **không bao giờ** xuất hiện ở đây — SELECT lọc theo `owner_key`, và đó là chuyện của server chứ không phải lượt của ai.
Vì `POST /ocr` không trả khối `usage`, app gọi lại `GET /usage` ngay sau mỗi lần quét ảnh (tương tự: sau mỗi lần tạo quiz thành công) để dòng lượt không hiển thị số của lúc trước.

### GET `/summaries?page=1&limit=20`
`limit` mặc định 20, tối đa 50. Không trả `original_text`/`summary` đầy đủ.
```json
{ "success": true, "message": "Xử lý thành công",
  "data": { "items": [ { "id": 12, "title": "...", "description": "...", "language": "vi", "source": "gemini", "created_at": "..." } ],
            "page": 1, "limit": 20, "total": 37 } }
```
Sắp xếp `created_at DESC, id DESC` (id break tie khi hai bản ghi cùng một giây). `total` là số bản ghi **của riêng người gọi**, không phải cả bảng; lịch sử trống → 200 với `items: []`, không phải 404. `page`/`limit` không phải số nguyên hoặc vượt khoảng → 400 `VALIDATION_ERROR`. Đọc lịch sử **không** trừ lượt tóm tắt.

### GET `/summaries/{id}`
`data` = như response tạo summary + `original_text`:
```json
{ "success": true, "message": "Xử lý thành công",
  "data": { "id": 12, "title": "...", "description": "...", "summary": "...",
            "original_text": "...", "original_length": 1840, "language": "vi",
            "source": "gemini", "created_at": "2026-11-03T09:30:00+07:00",
            "usage": { "summary_remaining": 1, "quiz_remaining": 1, "ocr_remaining": 1 } } }
```
Bản ghi không thuộc người gọi (SPEC 5.7) hoặc id không dạng số → 404 `NOT_FOUND`, trả về y hệt nhau để không dò được id nào từng tồn tại. `original_length` là độ dài `original_text` đã NFC + strip, luôn bằng nhau khi giải mã lại.

### DELETE `/summaries/{id}`
`data`: `{ "deleted": true }` (HTTP 200). Bản ghi của thiết bị/tài khoản khác → 404 `NOT_FOUND` và **không** bị xóa; `quiz_sessions` của bản ghi bị xóa theo nhờ `ON DELETE CASCADE`. Xóa lại lần hai → 404.

### POST `/summaries/{id}/quizzes`
Request body rỗng `{}`. Lỗi: `QUIZ_TEXT_TOO_SHORT`, `QUOTA_EXCEEDED` (429, hết lượt quiz của mình), `AI_UNAVAILABLE` (503, ngân sách AI của server đã cạn), `NOT_FOUND`.
```json
{ "success": true, "message": "Xử lý thành công",
  "data": {
    "id": 5, "summary_id": 12, "question_count": 5, "language": "vi",
    "created_at": "...",
    "questions": [
      { "id": 31, "position": 1,
        "question": "Lợi ích chính của AI trong giáo dục là gì?",
        "options": ["Cá nhân hóa việc học", "Giảm số giáo viên", "Tăng học phí", "Bỏ kiểm tra"],
        "correct_index": 0,
        "explanation": "Văn bản nhấn mạnh khả năng điều chỉnh nội dung theo từng học sinh." }
    ],
    "usage": { "summary_remaining": 2, "quiz_remaining": 0, "ocr_remaining": 1 }
  } }
```
`question_count = clamp(floor(char_count / 130), 3, 10)` tính trên `original_length` của bản tóm tắt (SPEC 5.4), nên văn bản 500 ký tự cho 3 câu và ≥ 1300 ký tự cho 10 câu. `position` đánh từ **1**, `correct_index` là vị trí **đã xáo trộn** (0–3) nên đáp án đúng không luôn nằm ở đầu. Một quiz và toàn bộ câu hỏi của nó được ghi trong **một transaction**: không tồn tại trạng thái quiz thiếu câu. Thứ tự chặn của server là *chủ sở hữu → độ dài → đồng hồ AI toàn cục → đặt chỗ QUIZ → gọi AI → lưu DB*, vì vậy bản tóm tắt của thiết bị khác (404) và văn bản quá ngắn (400 `QUIZ_TEXT_TOO_SHORT`) **không** trừ lượt; người dùng không có đường lùi nên khi đồng hồ 18 lời gọi đã cạn, route trả 503 `AI_UNAVAILABLE` với message riêng — *"Tính năng tạo quiz tạm ngừng hôm nay vì máy chủ AI đã hết lượt. Vui lòng thử lại sau nửa đêm."* — và **không** trừ lượt quiz. Lỗi AI hoặc lỗi ghi DB được hoàn lại đúng một lượt QUIZ; lượt `g:ai` đã đốt thì giữ.

### GET `/summaries/{id}/quizzes`
```json
{ "success": true, "message": "Xử lý thành công",
  "data": { "summary_id": 12,
            "items": [ { "id": 5, "summary_id": 12, "question_count": 5, "language": "vi", "created_at": "2026-11-10T09:30:00+07:00" } ],
            "total": 1 } }
```
Mọi quiz từng tạo từ một bản tóm tắt, mới nhất trước (`created_at DESC, id DESC`). Trang này **không** kèm `questions`: thiết bị mở quiz nào thì gọi `GET /quizzes/{id}` để tránh giải mã hàng loạt. Chưa có quiz → 200 với `items: []`; bản tóm tắt không thuộc người gọi → 404 `NOT_FOUND` (kiểm quyền sở hữu ngay trong câu SELECT, không phải lọc sau khi đọc). Đọc danh sách **không** trừ lượt.

### GET `/quizzes/{id}`
`data` giống hệt response tạo quiz nhưng **không có** `usage`:
```json
{ "success": true, "message": "Xử lý thành công",
  "data": { "id": 5, "summary_id": 12, "question_count": 5, "language": "vi",
            "created_at": "2026-11-10T09:30:00+07:00",
            "questions": [ { "id": 31, "position": 1, "question": "...", "options": ["...", "...", "...", "..."], "correct_index": 0, "explanation": "..." } ] } }
```
Câu hỏi trả về theo `position` tăng dần và kèm `correct_index` + `explanation` (thiết bị tự chấm từng câu ngay khi chọn — SPEC 5.4). Quiz của thiết bị khác hoặc id không tồn tại → 404 `NOT_FOUND` với cùng một thông điệp "Không tìm thấy quiz này."; id không phải số cũng 404.

### POST `/quizzes/{id}/attempts`
Request (mảng độ dài **đúng bằng** `question_count`, `null` = bỏ qua):
```json
{ "answers": [0, 2, null, 1, 3] }
```
Response **201**:
```json
{ "success": true, "message": "Xử lý thành công",
  "data": { "attempt_id": 9, "score": 6.0, "correct_count": 3, "total_count": 5,
            "results": [ { "position": 1, "selected": 0, "correct_index": 0, "is_correct": true } ],
            "submitted_at": "2026-11-10T20:55:36+07:00" } }
```
`score = correct_count / total_count * 10`, lấy 1 chữ số thập phân và **làm tròn nửa lên** (`ROUND_HALF_UP`) — 1/8 câu đúng ra `1.3`, không phải `1.2`. Câu `null` tính là sai. `results` trả đủ mọi câu theo `position` tăng dần; `correct_index` lấy từ DB, nên cùng một bài nộp luôn cho cùng một điểm.

Server **tự chấm, không tin client**: mọi trường `score` / `correct_count` / `total_count` / `results` gửi kèm đều bị bỏ qua. Thứ tự chặn là *chủ sở hữu → độ dài mảng*, nên quiz của thiết bị khác trả 404 chứ không phải 400 — client không dò được số câu của bản ghi người khác. Mảng sai độ dài hoặc giá trị ngoài 0–3 → 400 `VALIDATION_ERROR` và **không ghi dòng nào**. Đáp án nộp được lưu mã hoá ở `quiz_attempts.answers_json_enc` (`null` vẫn là `null` trong mảng). Nộp bài **không** trừ lượt, không gọi AI; làm lại bao nhiêu lần tuỳ ý, mỗi lần là một dòng `quiz_attempts`.

### GET `/quizzes/{id}/attempts`
```json
{ "success": true, "message": "Xử lý thành công",
  "data": { "quiz_id": 5, "total": 2,
            "items": [ { "id": 9, "score": 6.0, "correct_count": 3, "total_count": 5,
                         "submitted_at": "2026-11-10T20:55:36+07:00" } ] } }
```
Tối đa 20 lượt làm bài gần nhất của một quiz, mới nhất trước (`submitted_at DESC, id DESC`). Trang này **không** kèm `answers` hay `results` để giữ response nhẹ; bấm vào một lượt sẽ gọi endpoint chi tiết bên dưới. Chưa làm lần nào → 200 với `items: []`; quiz không thuộc người gọi hoặc id không phải số → 404 `NOT_FOUND` ("Không tìm thấy quiz này."). Đọc lịch sử **không** trừ lượt.

### GET `/quizzes/{id}/attempts/{attempt_id}`

Chi tiết một lượt làm cũ: điểm của lượt, câu hỏi, đáp án người dùng đã chọn, đáp án đúng và giải thích. Endpoint chỉ đọc dữ liệu đã lưu, **không** gọi AI và **không** trừ bất kỳ lượt nào.

Response **200**:
```json
{ "success": true, "message": "Xử lý thành công",
  "data": { "quiz_id": 5,
            "attempt": { "id": 9, "score": 6.0, "correct_count": 3, "total_count": 5,
                         "submitted_at": "2026-11-10T20:55:36+07:00" },
            "items": [ { "position": 1, "question": "...", "options": ["...", "...", "...", "..."],
                         "selected": 0, "correct_index": 0, "is_correct": true, "explanation": "..." },
                       { "position": 2, "question": "...", "options": ["...", "...", "...", "..."],
                         "selected": null, "correct_index": 2, "is_correct": false, "explanation": "..." } ] } }
```
`items` theo `position` tăng dần và cùng độ dài với quiz. `selected: null` nghĩa là câu bỏ trống; `is_correct` do server tính từ `selected` và `correct_index` hiện có. `score` / `correct_count` / `total_count` lấy đúng dòng đã chấm lúc nộp. Đáp án được giải mã từ `quiz_attempts.answers_json_enc`; đổi `ENCRYPTION_KEY` sẽ làm các lượt cũ không đọc được. Lượt không thuộc quiz, của thiết bị khác, hoặc id không phải số → cùng một 404 `NOT_FOUND` ("Không tìm thấy lượt làm bài này.").

> Trạng thái app (2026-12-13): mục **"Các lần làm trước"** gọi danh sách lịch sử ngay sau khi nộp bài và lọc bỏ lượt vừa nộp. Mỗi dòng có mũi tên và bấm được để mở màn **Chi tiết lượt làm**, nơi hiển thị đáp án đã chọn, đáp án đúng khi sai, câu bỏ trống và giải thích. Lỗi tải chi tiết chỉ hiện thông báo + nút thử lại trong màn chi tiết, không chặn màn điểm.

### Nhóm `/auth/*` — GĐ4 **HOÃN VÔ THỜI HẠN** (chủ dự án quyết 2026-12-09)

Bảy endpoint dưới đây **chưa được cài đặt**: không có `auth_routes.py`, không có `auth_service.py`, `app.py` không đăng ký blueprint nào cho chúng, nên mọi đường dẫn trả 404. `requirements.txt` cũng **không** chứa `PyJWT` hay `bcrypt`. Các JSON mẫu giữ nguyên làm **thiết kế để dành**, không mô tả hành vi đang chạy.

### POST `/auth/register`
```json
{ "email": "a@example.com", "password": "Min8chars!" }
```
→ 201 `{ "email": "a@example.com", "otp_expires_in": 300 }`. Lỗi: `EMAIL_EXISTS`, `VALIDATION_ERROR`.
Nếu email đã tồn tại nhưng **chưa xác thực**: cập nhật mật khẩu mới và gửi lại OTP.

### POST `/auth/verify-otp`
```json
{ "email": "a@example.com", "otp": "123456", "purpose": "REGISTER" }
```
→ `{ "token": "<JWT>", "user": { "id": 1, "email": "a@example.com" } }` và gộp dữ liệu khách (nếu có `X-Device-ID`). Lỗi: `OTP_INVALID`, `OTP_EXPIRED`, `OTP_TOO_MANY_ATTEMPTS`.

### POST `/auth/resend-otp`
`{ "email": "...", "purpose": "REGISTER" }` → lỗi `OTP_RESEND_COOLDOWN` nếu < 60s.

### POST `/auth/login`
`{ "email": "...", "password": "..." }` → `{ "token": "<JWT>", "user": {...}, "merged": { "summaries": 3 } }`.
Lỗi: `INVALID_CREDENTIALS`, `EMAIL_NOT_VERIFIED`.

### POST `/auth/forgot-password`
`{ "email": "..." }` → luôn 200 (không tiết lộ email tồn tại hay không).

### POST `/auth/reset-password`
`{ "email": "...", "otp": "123456", "new_password": "..." }` → 200. Lỗi OTP như trên.

### GET `/config`
```json
{ "success": true, "message": "Xử lý thành công",
  "data": { "min_app_version": "1.0.0",
            "limits": { "min_chars": 400, "max_chars": 30000, "max_file_mb": 10,
                        "guest":   { "summary": 3, "quiz": 2, "ocr": 2 },
                        "account": { "summary": 4, "quiz": 2, "ocr": 2 },
                        "ai_calls_per_day": 18 },
            "length_unlock_chars": { "short": 400, "medium": 1000, "long": 2000 } } }
```
Hai khóa phẳng `daily_summary`/`daily_quiz` (mặc định 20 cho mọi chủ thể) đã **bỏ** ngày 2026-11-22 vì chúng không còn là sự thật: trần phụ thuộc vai trò. App không đọc nhóm khóa nào ở đây — số hiển thị luôn lấy từ `GET /usage`, server mới là bên chọn trần theo vai trò; `/config` chỉ để curl/debug kiểm tra cấu hình thật của server. Khối `account` chỉ là cấu hình khai báo: bao lâu GĐ4 còn hoãn thì server không bao giờ chọn trần theo đó, vì `owner_key()` luôn ra `d:<device_id>`.

### GET `/health`
`{ "status": "ok" }` (không cần header, không đụng DB nặng).

## 5. Bảng error_code

| error_code | HTTP | Message (tiếng Việt, hiển thị cho người dùng) |
|---|---|---|
| `TEXT_TOO_SHORT` | 400 | Văn bản quá ngắn để tóm tắt. Hãy nhập ít nhất 400 ký tự. |
| `LENGTH_NOT_UNLOCKED` | 400 | Mốc tóm tắt bạn chọn cần văn bản dài hơn. Hãy nhập thêm nội dung hoặc chọn mốc Ngắn. |
| `TEXT_TOO_LONG` | 400 | Văn bản vượt quá giới hạn 30.000 ký tự. Vui lòng chia nhỏ nội dung. |
| `QUIZ_TEXT_TOO_SHORT` | 400 | Văn bản quá ngắn để tạo quiz (cần ít nhất 400 ký tự). |
| `FILE_TOO_LARGE` | 413 | Dung lượng file vượt quá 10MB. |
| `FILE_UNSUPPORTED` | 400 | Chỉ hỗ trợ file .txt, .docx, .pdf. |
| `FILE_EMPTY` | 400 | File không có nội dung văn bản. |
| `PDF_SCANNED` | 400 | Không thể đọc văn bản từ file này. Hãy dùng tính năng Quét ảnh OCR. |
| `VALIDATION_ERROR` | 400 | Dữ liệu gửi lên không hợp lệ. **Hai nhánh mới 2026-12-10:** `text`/`length` không phải chuỗi ở `POST /summaries` (trước đây nổ 500), và mọi `HTTPException` 4xx chưa có mã riêng — 405 sai phương thức, 415 sai kiểu nội dung (trước đây mang `INTERNAL_ERROR` + mô tả tiếng Anh của werkzeug). |
| `INVALID_DEVICE_ID` | 400 | Thiết bị không hợp lệ. Hãy khởi động lại ứng dụng. |
| `UNAUTHORIZED` | 401 | Phiên đăng nhập hết hạn. Vui lòng đăng nhập lại. |
| `INVALID_CREDENTIALS` | 401 | Email hoặc mật khẩu không đúng. |
| `EMAIL_NOT_VERIFIED` | 403 | Email chưa được xác thực. |
| `NOT_FOUND` | 404 | Không tìm thấy dữ liệu. |
| `EMAIL_EXISTS` | 409 | Email đã được đăng ký. |
| `OTP_INVALID` | 400 | Mã OTP không đúng. |
| `OTP_EXPIRED` | 400 | Mã OTP đã hết hạn. Hãy yêu cầu mã mới. |
| `OTP_TOO_MANY_ATTEMPTS` | 429 | Nhập sai quá nhiều lần. Hãy yêu cầu mã mới. |
| `OTP_RESEND_COOLDOWN` | 429 | Vui lòng đợi 60 giây trước khi gửi lại mã. |
| `QUOTA_EXCEEDED` | 429 | Bạn đã dùng hết quota trong ngày. Vui lòng quay lại vào ngày mai. *(do bảng `usage_quota`, mốc nửa đêm +07; đây là "hết lượt **của bạn**" — đừng nhầm với 503 bên dưới. **Từ 2026-12-11 chỉ còn quiz/OCR dùng mã này; `/summaries` hết lượt trả 201 TF-IDF.**)* |
| `RATE_LIMITED` | 429 | Bạn thao tác quá nhanh. Vui lòng thử lại sau ít phút. *(chỉ giới hạn số request/phút)* |
| `UPDATE_REQUIRED` | 426 | Vui lòng cập nhật ứng dụng lên phiên bản mới. |
| `AI_UNAVAILABLE` | 503 | Mặc định: "Tính năng tạo quiz tạm thời không khả dụng. Vui lòng thử lại sau." **Hai route quá hạn đã gửi message riêng của chúng** — quiz: "Tính năng tạo quiz tạm ngừng hôm nay vì máy chủ AI đã hết lượt. Vui lòng thử lại sau nửa đêm." · OCR: "Công cụ quét ảnh tạm ngừng hôm nay vì máy chủ AI đã hết lượt. Vui lòng thử lại sau nửa đêm." Quiz còn dùng mã này khi JSON Gemini hỏng sau 1 lần retry. |
| `INTERNAL_ERROR` | 500 | Đã có lỗi xảy ra. Vui lòng thử lại. *(riêng trường hợp pool DB hết chỗ → **503** "Máy chủ đang bận, vui lòng thử lại sau ít phút.")* |

Bốn mã `UNAUTHORIZED`, `INVALID_CREDENTIALS`, `EMAIL_NOT_VERIFIED`, `EMAIL_EXISTS` và cả nhóm `OTP_*` **đã được khai báo trong `backend/utils/errors.py` nhưng không route nào raise** — chúng thuộc GĐ4 đã hoãn, giữ lại vì bảng `users`/`otp_codes` đã tồn tại. App không có nhánh xử lý nào cho chúng.

Ghi chú: tóm tắt **không bao giờ** trả `AI_UNAVAILABLE` — khi đồng hồ AI toàn cục cạn, hoặc khi người dùng hết lượt tóm tắt, nó trả 201 với `source: "tfidf"` (không trừ thêm lượt). `QUOTA_EXCEEDED` và `AI_UNAVAILABLE` là hai tình huống khác nhau và app phải hiện đúng message server gửi: "hết lượt của bạn" ≠ "máy chủ AI tạm ngừng hôm nay". Từ 2026-12-11 hai mã này chỉ còn áp dụng cho quiz/OCR.
