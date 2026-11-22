"""Quota theo ngày cho từng chủ thể (docs/SPEC.md 5.5, bảng `usage_quota`).

Một lượt hợp lệ = tăng `count` của dòng `(owner_key, usage_type, usage_date)`.
Đặt chỗ bằng một câu SQL duy nhất có điều kiện `count < limit`, nên hai request
song song không thể cùng vượt trần và request lỗi không ăn lượt (refund).

Hai loại chủ thể dùng chung một bảng nhưng khác trần: `d:<device>` là khách,
`u:<user_id>` là tài khoản. Ngoài ra còn một dòng duy nhất cho cả server,
`g:ai`, đếm mọi lời gọi Gemini thật trong ngày (kể cả OCR và retry) — đó là
trần 18 bảo vệ key free tier, không phải lượt của ai.
"""

from datetime import date, datetime, time, timedelta
from typing import Optional

try:
    from backend.config import Config
    from backend.database.db import connection, transaction
    from backend.utils.errors import AppError, ErrorCode
    from backend.utils.time_utils import VN_TZ, iso_in_vn, now_vn
except ImportError:
    from config import Config
    from database.db import connection, transaction
    from utils.errors import AppError, ErrorCode
    from utils.time_utils import VN_TZ, iso_in_vn, now_vn

USAGE_SUMMARY = "SUMMARY"
USAGE_QUIZ = "QUIZ"
USAGE_OCR = "OCR"
USAGE_AI = "AI"

AI_OWNER = "g:ai"

ROLE_GUEST = "guest"
ROLE_ACCOUNT = "account"
ROLE_GLOBAL = "global"

# Tên thuộc tính trên Config thay vì giá trị snapshot: test (và smoke thật) đổi
# ngưỡng bằng monkeypatch trên Config, snapshot sẽ đóng băng mức cũ.
_LIMIT_ATTRS = {
    ROLE_GUEST: {
        USAGE_SUMMARY: "GUEST_SUMMARY_LIMIT",
        USAGE_QUIZ: "GUEST_QUIZ_LIMIT",
        USAGE_OCR: "GUEST_OCR_LIMIT",
    },
    ROLE_ACCOUNT: {
        USAGE_SUMMARY: "ACCOUNT_SUMMARY_LIMIT",
        USAGE_QUIZ: "ACCOUNT_QUIZ_LIMIT",
        USAGE_OCR: "ACCOUNT_OCR_LIMIT",
    },
    ROLE_GLOBAL: {USAGE_AI: "DAILY_AI_CALL_LIMIT"},
}

# Ba loại lượt người dùng thấy được trên app, theo đúng thứ tự khối trong API.md.
_USER_USAGE_TYPES = ((USAGE_SUMMARY, "summary"), (USAGE_QUIZ, "quiz"), (USAGE_OCR, "ocr"))

RESERVE_SQL = """
INSERT INTO usage_quota (owner_key, usage_type, usage_date, count)
VALUES (%s, %s, %s, 1)
ON CONFLICT (owner_key, usage_type, usage_date)
DO UPDATE SET count = usage_quota.count + 1
WHERE usage_quota.count < %s
RETURNING count;
"""

REFUND_SQL = """
UPDATE usage_quota SET count = GREATEST(count - 1, 0)
WHERE owner_key = %s AND usage_type = %s AND usage_date = %s;
"""

SELECT_USAGE_SQL = """
SELECT usage_type, count FROM usage_quota
WHERE owner_key = %s AND usage_date = %s;
"""


def today_vn() -> date:
    """Ngày nghiệp vụ theo múi giờ +07, đổi ca đúng nửa đêm Việt Nam."""
    return now_vn().date()


def resets_at(day: Optional[date] = None) -> str:
    """Thời điểm quota reset = nửa đêm +07 của ngày kế tiếp."""
    next_day = (day or today_vn()) + timedelta(days=1)
    return iso_in_vn(datetime.combine(next_day, time.min, tzinfo=VN_TZ))


def owner_key(device_id: Optional[str] = None, user_id: Optional[int] = None) -> str:
    """JWT ưu tiên device (SPEC 5.7); quota của khách không gộp vào quota user."""
    if user_id is not None:
        return f"u:{user_id}"
    if device_id:
        return f"d:{device_id}"
    raise ValueError("owner_key cần device_id hoặc user_id.")


def role_of(owner: str) -> str:
    """Vai trò suy từ prefix `owner_key`; `g:ai` là chủ thể duy nhất không phải người."""
    if owner == AI_OWNER:
        return ROLE_GLOBAL
    return ROLE_ACCOUNT if owner.startswith("u:") else ROLE_GUEST


def limit_for(usage_type: str, owner: str) -> int:
    try:
        attr = _LIMIT_ATTRS[role_of(owner)][usage_type]
    except KeyError:
        raise ValueError(f"usage_type {usage_type} không áp dụng cho chủ thể {owner!r}.")
    return getattr(Config, attr)


def reserve(owner: str, usage_type: str, day: Optional[date] = None) -> int:
    """Đặt trước một lượt và trả số lượt đã dùng sau khi đặt.

    Không có dòng nào trả về nghĩa là trần đã chạm → `QUOTA_EXCEEDED`, và DB
    không bị tăng count.
    """
    day = day or today_vn()
    with transaction() as conn:
        with conn.cursor() as cur:
            cur.execute(RESERVE_SQL, (owner, usage_type, day, limit_for(usage_type, owner)))
            row = cur.fetchone()
    if row is None:
        raise AppError(ErrorCode.QUOTA_EXCEEDED)
    return row[0]


def reserve_ai_call(day: Optional[date] = None) -> int:
    """Giữ chỗ một lời gọi Gemini trong đồng hồ toàn cục 18/ngày (SPEC 5.5).

    chủ đích dùng lại `QUOTA_EXCEEDED`: caller nào có đường lùi (tóm tắt) thì
    chuyển sang TF-IDF, caller nào không có (quiz, OCR) thì đổi nó thành
    `AI_UNAVAILABLE` — hai message này khác nhau nên app không gộp chung thành
    "bạn hết lượt".
    """
    return reserve(AI_OWNER, USAGE_AI, day)


def refund_ai_call(day: Optional[date] = None) -> None:
    """Hoàn lời gọi AI khi chưa hề có request nào tới Gemini (user hết lượt trước)."""
    refund(AI_OWNER, USAGE_AI, day)


def refund(owner: str, usage_type: str, day: Optional[date] = None) -> None:
    """Hoàn một lượt khi xử lý thất bại; `GREATEST` giữ count không bao giờ âm."""
    day = day or today_vn()
    with transaction() as conn:
        with conn.cursor() as cur:
            cur.execute(REFUND_SQL, (owner, usage_type, day))


def get_usage(owner: str, day: Optional[date] = None) -> dict:
    """Số lượt đã dùng/còn lại hôm nay, đúng shape `GET /api/v1/usage` (API.md).

    Dòng `g:ai` không bao giờ xuất hiện ở đây: SELECT lọc theo `owner_key`, và
    đồng hồ toàn cục là chuyện của server, không phải của người dùng.
    """
    day = day or today_vn()
    with connection() as conn:
        with conn.cursor() as cur:
            cur.execute(SELECT_USAGE_SQL, (owner, day))
            used_by_type = {row[0]: row[1] for row in cur.fetchall()}

    data = {}
    for usage_type, key in _USER_USAGE_TYPES:
        limit = limit_for(usage_type, owner)
        used = used_by_type.get(usage_type, 0)
        data[key] = {
            "used": used,
            "limit": limit,
            "remaining": max(limit - used, 0),
        }
    data["resets_at"] = resets_at(day)
    return data
