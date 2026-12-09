import io
import pytest
from unittest.mock import patch

from backend.app import create_app
from backend.config import Config
from backend.services import quota_service
from backend.utils.errors import AppError, ErrorCode

DEVICE_ID = "3f2504e0-4f89-41d3-9a0c-0305e82c3301"
OTHER_DEVICE = "7c9e6679-7425-40de-944b-e07fc1f90ae7"
ENDPOINT = "/api/v1/ocr"
JPEG = b"\xff\xd8\xff\xe0" + b"\x00" * 1000


class TestConfig(Config):
    TESTING = True
    # Limiter 30 request/phút dùng RAM chung với cả tiến trình test; các test dưới
    # đây đo đúng bộ đếm `usage_quota`, không phải bộ đếm chống spam.
    RATELIMIT_ENABLED = False


class FakeQuota:
    """`usage_quota` trong bộ nhớ: test OCR không được chạm Neon thật."""

    def __init__(self):
        self.used = {}
        self.calls = []
        self.ai_used = 0
        self.ai_limit = Config.DAILY_AI_CALL_LIMIT
        self.ocr_limit = {
            "guest": Config.GUEST_OCR_LIMIT,
            "account": Config.ACCOUNT_OCR_LIMIT,
        }

    def _limit(self, owner):
        return self.ocr_limit["account" if owner.startswith("u:") else "guest"]

    def reserve(self, owner, usage_type, day=None):
        self.calls.append(("reserve", owner, usage_type))
        if usage_type != quota_service.USAGE_OCR:
            raise AssertionError(f"OCR phải trừ lượt OCR, không phải {usage_type}")
        if self.used.get(owner, 0) >= self._limit(owner):
            raise AppError(ErrorCode.QUOTA_EXCEEDED)
        self.used[owner] = self.used.get(owner, 0) + 1
        return self.used[owner]

    def refund(self, owner, usage_type, day=None):
        self.calls.append(("refund", owner, usage_type))
        if usage_type == quota_service.USAGE_OCR:
            self.used[owner] = max(self.used.get(owner, 0) - 1, 0)

    def reserve_ai_call(self, day=None):
        self.calls.append(("reserve-ai", quota_service.AI_OWNER, quota_service.USAGE_AI))
        if self.ai_used >= self.ai_limit:
            raise AppError(ErrorCode.QUOTA_EXCEEDED)
        self.ai_used += 1
        return self.ai_used

    def refund_ai_call(self, day=None):
        self.calls.append(("refund-ai", quota_service.AI_OWNER, quota_service.USAGE_AI))
        self.ai_used = max(self.ai_used - 1, 0)

    def ocr_used(self, owner=f"d:{DEVICE_ID}"):
        return self.used.get(owner, 0)


@pytest.fixture(autouse=True)
def quota(monkeypatch):
    fake = FakeQuota()
    monkeypatch.setattr(quota_service, "reserve", fake.reserve)
    monkeypatch.setattr(quota_service, "refund", fake.refund)
    monkeypatch.setattr(quota_service, "reserve_ai_call", fake.reserve_ai_call)
    monkeypatch.setattr(quota_service, "refund_ai_call", fake.refund_ai_call)
    return fake


@pytest.fixture
def app():
    """Tạo Flask app test."""
    app = create_app(TestConfig)
    app.config["TESTING"] = True
    return app


@pytest.fixture
def client(app):
    """Tạo test client."""
    return app.test_client()


def headers(device_id=DEVICE_ID):
    return {"X-Device-ID": device_id, "X-App-Version": "1.0.0"}


def post_ocr(client, image=JPEG, filename="test.jpg", device_id=DEVICE_ID, custom_headers=None):
    return client.post(
        ENDPOINT,
        data={"image": (io.BytesIO(image), filename)},
        content_type="multipart/form-data",
        headers=headers(device_id) if custom_headers is None else custom_headers,
    )


def ocr_ok(text="Xin chào thế giới"):
    """Patch OcrService để không đốt key Gemini thật."""
    return patch(
        "backend.routes.ocr_routes.OcrService.extract_text",
        return_value={"text": text, "char_count": len(text)},
    )


class TestOcrEndpoint:
    """Kiểm thử POST /api/v1/ocr."""

    def test_ocr_success_jpeg(self, client, quota):
        """OCR thành công với ảnh JPEG, trừ đúng một lượt OCR của thiết bị."""
        with ocr_ok("Xin chào thế giới"):
            response = post_ocr(client)

        assert response.status_code == 200
        result = response.get_json()
        assert result["success"] is True
        assert result["data"]["text"] == "Xin chào thế giới"
        assert result["data"]["char_count"] == len("Xin chào thế giới")
        assert quota.ocr_used() == 1
        assert quota.ai_used == 1

    def test_ocr_success_png(self, client):
        """OCR thành công với ảnh PNG."""
        with patch("backend.routes.ocr_routes.OcrService.extract_text") as mock_ocr:
            mock_ocr.return_value = {"text": "Test text", "char_count": 9}
            
            image_data = b"\x89PNG\r\n\x1a\n" + b"\x00" * 1000
            data = {"image": (io.BytesIO(image_data), "test.png")}
            
            response = client.post(
                "/api/v1/ocr",
                data=data,
                content_type="multipart/form-data",
                headers={
                    "X-Device-ID": "3f2504e0-4f89-41d3-9a0c-0305e82c3301",
                    "X-App-Version": "1.0.0",
                },
            )
            
            assert response.status_code == 200

    def test_ocr_missing_image_field(self, client):
        """Thiếu field 'image' → 400 VALIDATION_ERROR."""
        response = client.post(
            "/api/v1/ocr",
            data={},
            content_type="multipart/form-data",
            headers={
                "X-Device-ID": "3f2504e0-4f89-41d3-9a0c-0305e82c3301",
                "X-App-Version": "1.0.0",
            },
        )
        
        assert response.status_code == 400
        result = response.get_json()
        assert result["error_code"] == "VALIDATION_ERROR"

    def test_ocr_empty_file(self, client):
        """File rỗng → 400 FILE_EMPTY."""
        data = {"image": (io.BytesIO(b""), "empty.jpg")}
        
        response = client.post(
            "/api/v1/ocr",
            data=data,
            content_type="multipart/form-data",
            headers={
                "X-Device-ID": "3f2504e0-4f89-41d3-9a0c-0305e82c3301",
                "X-App-Version": "1.0.0",
            },
        )
        
        assert response.status_code == 400
        result = response.get_json()
        assert result["error_code"] == "FILE_EMPTY"

    def test_ocr_unsupported_format(self, client):
        """Định dạng không hỗ trợ → 400 FILE_UNSUPPORTED."""
        image_data = b"GIF89a" + b"\x00" * 1000
        data = {"image": (io.BytesIO(image_data), "test.gif")}
        
        response = client.post(
            "/api/v1/ocr",
            data=data,
            content_type="multipart/form-data",
            headers={
                "X-Device-ID": "3f2504e0-4f89-41d3-9a0c-0305e82c3301",
                "X-App-Version": "1.0.0",
            },
        )
        
        assert response.status_code == 400
        result = response.get_json()
        assert result["error_code"] == "FILE_UNSUPPORTED"

    def test_ocr_file_too_large(self, client):
        """Ảnh vượt 4MB → 413 FILE_TOO_LARGE."""
        # Tạo ảnh 5MB
        image_data = b"\xff\xd8\xff\xe0" + b"\x00" * (5 * 1024 * 1024)
        data = {"image": (io.BytesIO(image_data), "big.jpg")}
        
        response = client.post(
            "/api/v1/ocr",
            data=data,
            content_type="multipart/form-data",
            headers={
                "X-Device-ID": "3f2504e0-4f89-41d3-9a0c-0305e82c3301",
                "X-App-Version": "1.0.0",
            },
        )
        
        assert response.status_code == 413
        result = response.get_json()
        assert result["error_code"] == "FILE_TOO_LARGE"

    def test_ocr_no_text_detected(self, client, quota):
        """Không nhận diện được chữ -> 400 OCR_NO_TEXT và lượt được hoàn lại.

        Ảnh trắng là lỗi của ảnh, không phải lỗi của người dùng: họ không nhận
        được văn bản nào thì không bị tính là đã dùng (SPEC 5.3).
        """
        with patch(
            "backend.routes.ocr_routes.OcrService.extract_text",
            side_effect=AppError(ErrorCode.OCR_NO_TEXT),
        ):
            response = post_ocr(client, filename="blank.jpg")

        assert response.status_code == 400
        assert response.get_json()["error_code"] == "OCR_NO_TEXT"
        assert quota.ocr_used() == 0
        # Đồng hồ toàn cục giữ lại: lời gọi đã thật sự chạm tới key.
        assert quota.ai_used == 1

    def test_invalid_request_books_nothing(self, client, quota):
        """Validate chạy trước đặt chỗ: yêu cầu sai không đốt lượt nào, kể cả đồng hồ chung."""
        post_ocr(client, image=b"", filename="empty.jpg")

        assert quota.calls == []
        assert quota.used == {}
        assert quota.ai_used == 0

    def test_guest_ocr_limit_blocks_one_past_the_ceiling(self, client, quota):
        """Trần OCR của khách đến là chặn (SPEC 5.3, 5.5); thiết bị khác không liên lụy.

        Số lượt lấy từ `Config.GUEST_OCR_LIMIT` chứ không viết cứng: đổi trần chỉ
        sửa một chỗ trong config thì test vẫn đo đúng trần thật. Bộ đếm là
        `usage_quota`, không còn Flask-Limiter `20 per day`: hết lượt là 429
        `QUOTA_EXCEEDED` ("bạn hết lượt"), khác hẳn 503 "máy chủ tạm ngừng".
        """
        with ocr_ok():
            accepted = [post_ocr(client) for _ in range(Config.GUEST_OCR_LIMIT)]
            blocked = post_ocr(client)
            other = post_ocr(client, device_id=OTHER_DEVICE)

        assert all(r.status_code == 200 for r in accepted)
        assert blocked.status_code == 429
        assert blocked.get_json()["error_code"] == "QUOTA_EXCEEDED"
        assert other.status_code == 200
        assert quota.ocr_used(f"d:{OTHER_DEVICE}") == 1

    def test_exhausted_key_pauses_ocr_without_spending_a_slot(self, client, quota):
        """18 lời gọi của key là trần phía server: 503 + message riêng, chưa trừ lượt ai.

        "hết lượt của bạn" và "máy chủ hết ngân sách AI" phải là hai câu khác nhau
        để app không gộp thành một thông báo đánh nhầm người dùng.
        """
        quota.ai_used = Config.DAILY_AI_CALL_LIMIT

        with ocr_ok():
            response = post_ocr(client)

        assert response.status_code == 503
        payload = response.get_json()
        assert payload["error_code"] == ErrorCode.AI_UNAVAILABLE
        assert "Công cụ quét ảnh tạm ngừng hôm nay" in payload["message"]
        assert quota.ocr_used() == 0
        assert quota.calls == [("reserve-ai", quota_service.AI_OWNER, quota_service.USAGE_AI)]

    def test_slot_exhaustion_gives_the_global_clock_back(self, client, quota):
        """Bị chặn ở lượt cá nhân nghĩa là chưa gọi Gemini => đồng hồ chung được hoàn.

        Không hoàn thì một thiết bị bấm lại liên tục sẽ khóa OCR của cả ngày. Số lượt
        lặp theo trần `Config.GUEST_OCR_LIMIT` để đổi trần không phá vỡ nghiệm đúng.
        """
        with ocr_ok():
            for _ in range(Config.GUEST_OCR_LIMIT):
                post_ocr(client)
            blocked = post_ocr(client)

        assert blocked.status_code == 429
        assert ("refund-ai", quota_service.AI_OWNER, quota_service.USAGE_AI) in quota.calls
        # Mỗi lượt thành công đốt một suất; lượt bị chặn trả lại suất vừa giữ.
        assert quota.ai_used == Config.GUEST_OCR_LIMIT

    def test_ocr_missing_device_id(self, client):
        """Thiếu X-Device-ID → 400 INVALID_DEVICE_ID."""
        image_data = b"\xff\xd8\xff\xe0" + b"\x00" * 1000
        data = {"image": (io.BytesIO(image_data), "test.jpg")}
        
        response = client.post(
            "/api/v1/ocr",
            data=data,
            content_type="multipart/form-data",
            headers={"X-App-Version": "1.0.0"},
        )
        
        assert response.status_code == 400
        result = response.get_json()
        assert result["error_code"] == "INVALID_DEVICE_ID"

    def test_ocr_invalid_device_id(self, client):
        """X-Device-ID không hợp lệ → 400 INVALID_DEVICE_ID."""
        image_data = b"\xff\xd8\xff\xe0" + b"\x00" * 1000
        data = {"image": (io.BytesIO(image_data), "test.jpg")}
        
        response = client.post(
            "/api/v1/ocr",
            data=data,
            content_type="multipart/form-data",
            headers={
                "X-Device-ID": "not-a-uuid",
                "X-App-Version": "1.0.0",
            },
        )
        
        assert response.status_code == 400
        result = response.get_json()
        assert result["error_code"] == "INVALID_DEVICE_ID"

    def test_ocr_old_app_version(self, client):
        """X-App-Version cũ → 426 UPDATE_REQUIRED."""
        image_data = b"\xff\xd8\xff\xe0" + b"\x00" * 1000
        data = {"image": (io.BytesIO(image_data), "test.jpg")}
        
        response = client.post(
            "/api/v1/ocr",
            data=data,
            content_type="multipart/form-data",
            headers={
                "X-Device-ID": "3f2504e0-4f89-41d3-9a0c-0305e82c3301",
                "X-App-Version": "0.9.0",
            },
        )
        
        assert response.status_code == 426
        result = response.get_json()
        assert result["error_code"] == "UPDATE_REQUIRED"

    def test_day_limiter_removed_from_ocr(self, client, quota):
        """Flask-Limiter `20 per day` đã bị bỏ trên /ocr: bộ đếm ngày chỉ còn một.

        Nếu cả hai cùng chặn thì người dùng nhận 429 vì lý do sai, và cold start
        của Render sẽ đặt lại riêng bộ đếm RAM.
        """
        import inspect

        from backend.routes.ocr_routes import extract_ocr

        source = inspect.getsource(extract_ocr)
        assert "limiter.limit" not in source

        quota.ocr_limit["guest"] = 100
        quota.ai_limit = 100
        with ocr_ok():
            statuses = [post_ocr(client).status_code for _ in range(25)]

        assert statuses == [200] * 25
