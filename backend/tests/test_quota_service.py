from contextlib import contextmanager
from datetime import date, datetime, timedelta

import pytest

try:
    from backend.config import Config
    from backend.services import quota_service
    from backend.utils.errors import AppError, ErrorCode
except ImportError:
    from config import Config
    from services import quota_service
    from utils.errors import AppError, ErrorCode


class FakeCursor:
    def __init__(self, one=None, rows=None):
        self.one = one
        self.rows = rows or []
        self.calls = []

    def execute(self, sql, params=None):
        self.calls.append((sql, params))

    def fetchone(self):
        return self.one

    def fetchall(self):
        return self.rows

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        return False


class FakeConn:
    def __init__(self, cursor):
        self._cursor = cursor
        self.committed = 0

    def cursor(self):
        return self._cursor

    def commit(self):
        self.committed += 1

    def rollback(self):
        pass


def use_fake_db(monkeypatch, name, cursor):
    """Thay `transaction`/`connection` của quota_service bằng conn giả, không cần Postgres."""
    conn = FakeConn(cursor)

    @contextmanager
    def _cm():
        yield conn

    monkeypatch.setattr(quota_service, name, _cm)
    return conn


def test_owner_key_prefers_user_over_device():
    assert quota_service.owner_key(device_id="abc", user_id=7) == "u:7"
    assert quota_service.owner_key(device_id="abc") == "d:abc"


def test_owner_key_requires_an_owner():
    with pytest.raises(ValueError):
        quota_service.owner_key()


def test_limit_for_follows_the_role_of_the_owner():
    """Cùng một loại lượt, hai trần khác nhau theo prefix của `owner_key` (SPEC 5.5)."""
    assert quota_service.limit_for(quota_service.USAGE_SUMMARY, "d:abc") == Config.GUEST_SUMMARY_LIMIT
    assert quota_service.limit_for(quota_service.USAGE_SUMMARY, "u:7") == Config.ACCOUNT_SUMMARY_LIMIT
    assert quota_service.limit_for(quota_service.USAGE_QUIZ, "d:abc") == Config.GUEST_QUIZ_LIMIT
    assert quota_service.limit_for(quota_service.USAGE_QUIZ, "u:7") == Config.ACCOUNT_QUIZ_LIMIT
    assert quota_service.limit_for(quota_service.USAGE_OCR, "d:abc") == Config.GUEST_OCR_LIMIT
    assert quota_service.limit_for(quota_service.USAGE_OCR, "u:7") == Config.ACCOUNT_OCR_LIMIT


def test_limit_for_only_accepts_ai_on_the_global_owner():
    """`AI` là đồng hồ của server, không phải lượt của ai => không chủ thể nào khác được dùng."""
    assert quota_service.limit_for(quota_service.USAGE_AI, quota_service.AI_OWNER) == Config.DAILY_AI_CALL_LIMIT
    for owner in ("d:abc", "u:7"):
        with pytest.raises(ValueError):
            quota_service.limit_for(quota_service.USAGE_AI, owner)
    for owner in ("d:abc", "u:7", quota_service.AI_OWNER):
        with pytest.raises(ValueError):
            quota_service.limit_for("EMAIL", owner)


def test_role_of_separates_users_from_the_server_counter():
    assert quota_service.role_of("d:abc") == quota_service.ROLE_GUEST
    assert quota_service.role_of("u:7") == quota_service.ROLE_ACCOUNT
    assert quota_service.role_of(quota_service.AI_OWNER) == quota_service.ROLE_GLOBAL


def test_ceiling_design_stays_inside_the_key_budget():
    """Bất biến của cả thiết kế (SPEC 5.5): trần người dùng phải nằm trong 18.

    Free tier chỉ 20 lời gọi/ngày cho một key, cộng chung mọi tính năng. Một
    `DAILY_AI_CALL_LIMIT` >= 20 hoặc tổng trần một vai trò > 18 nghĩa là có ai đó
    đã đổi số mà không đối chiếu lại ngân sách key.
    """
    assert Config.DAILY_AI_CALL_LIMIT <= 20
    for role in (quota_service.ROLE_GUEST, quota_service.ROLE_ACCOUNT):
        total = sum(
            getattr(Config, attr) for attr in quota_service._LIMIT_ATTRS[role].values()
        )
        assert total <= Config.DAILY_AI_CALL_LIMIT, f"trần của {role} vượt ngân sách AI"
    # Tài khoản phải rộng hơn khách, nếu không thì GĐ4 không còn lý do tồn tại.
    assert quota_service.limit_for(quota_service.USAGE_SUMMARY, "u:7") > quota_service.limit_for(
        quota_service.USAGE_SUMMARY, "d:abc"
    )


def test_resets_at_is_next_midnight_plus_seven():
    assert quota_service.resets_at(date(2026, 11, 10)) == "2026-11-11T00:00:00+07:00"


def test_resets_at_without_day_is_in_the_future():
    stamp = datetime.fromisoformat(quota_service.resets_at())
    assert stamp.hour == 0 and stamp.minute == 0
    assert stamp.utcoffset() == timedelta(hours=7)
    assert stamp > datetime.now(quota_service.VN_TZ)
    assert stamp.date() == quota_service.today_vn() + timedelta(days=1)


def test_reserve_returns_count_after_booking(monkeypatch):
    cursor = FakeCursor(one=(5,))
    use_fake_db(monkeypatch, "transaction", cursor)

    day = date(2026, 11, 10)
    assert quota_service.reserve("d:abc", quota_service.USAGE_SUMMARY, day) == 5

    sql, params = cursor.calls[0]
    assert params == ("d:abc", "SUMMARY", day, Config.GUEST_SUMMARY_LIMIT)
    assert "ON CONFLICT" in sql and "RETURNING count" in sql
    # Điều kiện count < limit nằm trong chính câu UPDATE xung đột: hết lượt là không có dòng nào.
    assert "WHERE usage_quota.count < %s" in sql


def test_reserve_uses_the_account_ceiling_for_a_logged_in_owner(monkeypatch):
    """Cùng một câu hỏi, hai trần: SQL phải nhận limit của tài khoản khi owner là `u:`."""
    cursor = FakeCursor(one=(1,))
    use_fake_db(monkeypatch, "transaction", cursor)

    day = date(2026, 11, 10)
    quota_service.reserve("u:7", quota_service.USAGE_SUMMARY, day)
    assert cursor.calls[0][1] == ("u:7", "SUMMARY", day, Config.ACCOUNT_SUMMARY_LIMIT)


def test_reserve_ai_call_books_the_single_global_row(monkeypatch):
    """Một dòng `g:ai` duy nhất đếm lời gọi Gemini của cả server (SPEC 5.5)."""
    cursor = FakeCursor(one=(18,))
    use_fake_db(monkeypatch, "transaction", cursor)

    day = date(2026, 11, 10)
    assert quota_service.reserve_ai_call(day) == 18
    assert cursor.calls[0][1] == ("g:ai", "AI", day, Config.DAILY_AI_CALL_LIMIT)


def test_reserve_ai_call_raises_when_the_key_budget_is_spent(monkeypatch):
    use_fake_db(monkeypatch, "transaction", FakeCursor(one=None))
    with pytest.raises(AppError) as exc:
        quota_service.reserve_ai_call(date(2026, 11, 10))
    # Chủ đích để QUOTA_EXCEEDED sống tới caller: caller có đường lùi thì đổi nó
    # thành bản TF-IDF, caller không có thì đổi thành AI_UNAVAILABLE.
    assert exc.value.error_code == ErrorCode.QUOTA_EXCEEDED


def test_refund_ai_call_returns_the_global_slot(monkeypatch):
    cursor = FakeCursor()
    use_fake_db(monkeypatch, "transaction", cursor)

    day = date(2026, 11, 10)
    quota_service.refund_ai_call(day)
    assert cursor.calls[0][1] == ("g:ai", "AI", day)


def test_reserve_raises_quota_exceeded_when_ceiling_hit(monkeypatch):
    use_fake_db(monkeypatch, "transaction", FakeCursor(one=None))
    with pytest.raises(AppError) as exc:
        quota_service.reserve("d:abc", quota_service.USAGE_SUMMARY, date(2026, 11, 10))
    assert exc.value.error_code == ErrorCode.QUOTA_EXCEEDED
    assert exc.value.status_code == 429


def test_refund_never_goes_below_zero(monkeypatch):
    cursor = FakeCursor()
    use_fake_db(monkeypatch, "transaction", cursor)
    day = date(2026, 11, 10)

    quota_service.refund("d:abc", quota_service.USAGE_QUIZ, day)

    sql, params = cursor.calls[0]
    assert params == ("d:abc", "QUIZ", day)
    assert "GREATEST(count - 1, 0)" in sql


def test_get_usage_shape_matches_api_md(monkeypatch):
    cursor = FakeCursor(rows=[("SUMMARY", 1), ("OCR", 1)])
    use_fake_db(monkeypatch, "connection", cursor)

    data = quota_service.get_usage("d:abc", date(2026, 11, 10))

    assert data["summary"] == {
        "used": 1,
        "limit": Config.GUEST_SUMMARY_LIMIT,
        "remaining": Config.GUEST_SUMMARY_LIMIT - 1,
    }
    assert data["quiz"] == {
        "used": 0,
        "limit": Config.GUEST_QUIZ_LIMIT,
        "remaining": Config.GUEST_QUIZ_LIMIT,
    }
    assert data["ocr"] == {
        "used": 1,
        "limit": Config.GUEST_OCR_LIMIT,
        "remaining": Config.GUEST_OCR_LIMIT - 1,
    }
    assert data["resets_at"] == "2026-11-11T00:00:00+07:00"


def test_get_usage_limits_follow_the_role(monkeypatch):
    """App hiển thị `remaining` chứ không tự trừ, nên `limit` phải đúng bậc của chủ thể."""
    cursor = FakeCursor(rows=[])
    use_fake_db(monkeypatch, "connection", cursor)

    guest = quota_service.get_usage("d:abc", date(2026, 11, 10))
    account = quota_service.get_usage("u:7", date(2026, 11, 10))

    assert (guest["summary"]["limit"], account["summary"]["limit"]) == (
        Config.GUEST_SUMMARY_LIMIT,
        Config.ACCOUNT_SUMMARY_LIMIT,
    )
    assert (guest["ocr"]["limit"], account["ocr"]["limit"]) == (
        Config.GUEST_OCR_LIMIT,
        Config.ACCOUNT_OCR_LIMIT,
    )


def test_get_usage_never_exposes_the_global_ai_counter(monkeypatch):
    """`g:ai` là chuyện của server; SELECT lọc theo owner nên nó không bao giờ lọt vào đây."""
    cursor = FakeCursor(rows=[("AI", 18)])
    use_fake_db(monkeypatch, "connection", cursor)

    data = quota_service.get_usage("d:abc", date(2026, 11, 10))

    assert "ai" not in data
    assert all(block["used"] == 0 for block in (data["summary"], data["quiz"], data["ocr"]))


def test_get_usage_clamps_remaining_at_zero(monkeypatch):
    """Dữ liệu cũ còn sót (limit đã hạ) không được trả remaining âm cho app."""
    cursor = FakeCursor(rows=[("SUMMARY", 25)])
    use_fake_db(monkeypatch, "connection", cursor)

    data = quota_service.get_usage("d:abc", date(2026, 11, 10))
    assert data["summary"]["remaining"] == 0
