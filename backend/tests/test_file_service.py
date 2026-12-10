"""Test tầng service cho `file_service.extract_text` (docs/API.md mục /files/extract).

Route chỉ đọc kết quả; thứ cần giữ chân ở đây là **lượng việc** server bỏ ra cho một
file, vì production chạy một tiến trình duy nhất (SPEC 2.2: `gunicorn --workers 1`).
"""

import pytest

try:
    from backend.config import Config
    from backend.services import file_service
    from backend.utils.errors import AppError, ErrorCode
except ImportError:
    from config import Config
    from services import file_service
    from utils.errors import AppError, ErrorCode


class _FakePages:
    """Giả `pypdf` đủ để đếm số trang thật sự được giải mã."""

    def __init__(self, page_count, chunk_chars, touched):
        self._pages = list(range(page_count))
        self._chunk = "a" * chunk_chars
        self.touched = touched

    def __iter__(self):
        for index in self._pages:
            self.touched.append(index)
            yield _FakePage(self._chunk)


class _FakePage:
    def __init__(self, text):
        self._text = text

    def extract_text(self):
        return self._text


class _FakeReader:
    def __init__(self, page_count, chunk_chars, touched):
        self._page_count = page_count
        self._chunk_chars = chunk_chars
        self._touched = touched

    @property
    def pages(self):
        return _FakePages(self._page_count, self._chunk_chars, self._touched)


@pytest.fixture
def reader_with(monkeypatch):
    def install(page_count, chunk_chars=1000):
        touched = []
        monkeypatch.setattr(
            file_service,
            "PdfReader",
            lambda _content: _FakeReader(page_count, chunk_chars, touched),
        )
        return touched

    return install


def test_pdf_stops_being_parsed_once_the_text_passes_the_ceiling(reader_with):
    touched = reader_with(60)

    text = file_service._extract_pdf(b"khong-can-noi-dung-that")

    # 60 trang × 1000 ký tự nhưng trần là 30.000: route sẽ trả TEXT_TOO_LONG nên
    # dừng ngay trang đầu tiên vượt trần cho đỡ đốt CPU, kết quả vẫn "quá dài".
    assert len(text) > Config.MAX_CHARS
    assert len(touched) < 60
    assert touched == list(range(len(touched)))


def test_short_pdf_still_reads_every_page(reader_with):
    touched = reader_with(4, chunk_chars=120)

    text = file_service._extract_pdf(b"khong-can-noi-dung-that")

    # File nằm dưới trần thì không được mất chữ nào ở cuối.
    assert len(touched) == 4
    assert text == "\n".join(["a" * 120] * 4)


def test_truncated_pdf_text_is_not_reported_as_a_scanned_file(reader_with):
    reader_with(60)

    # Văn bản dài vượt trần không phải PDF scan: phải trả về chữ để route nói
    # TEXT_TOO_LONG, không phải PDF_SCANNED.
    assert file_service._extract_pdf(b"...")
