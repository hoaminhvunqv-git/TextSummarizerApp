import logging

from flask import Blueprint, g, request

try:
    from backend.utils.errors import AppError, ErrorCode
    from backend.utils.responses import success_response
    from backend.utils.validators import require_device_and_version
    from backend.services import quota_service
    from backend.services.ocr_service import OcrService
except ImportError:
    from utils.errors import AppError, ErrorCode
    from utils.responses import success_response
    from utils.validators import require_device_and_version
    from services import quota_service
    from services.ocr_service import OcrService

ocr_bp = Blueprint("ocr", __name__)
logger = logging.getLogger("text_summarizer.ocr")

ALLOWED_MIME_TYPES = {"image/jpeg", "image/jpg", "image/png", "image/webp"}
MAX_IMAGE_SIZE = 4 * 1024 * 1024  # 4MB

# Cùng lý do với quiz_routes: "key cạn" phải là câu khác với "Gemini hỏng".
OCR_AI_PAUSED_MESSAGE = (
    "Công cụ quét ảnh tạm ngừng hôm nay vì máy chủ AI đã hết lượt. "
    "Vui lòng thử lại sau nửa đêm."
)


def _refund_quietly(owner: str, day) -> None:
    try:
        quota_service.refund(owner, quota_service.USAGE_OCR, day)
    except Exception as exc:
        logger.error(f"Hoàn quota OCR thất bại: {type(exc).__name__}")


def _refund_ai_quietly(day) -> None:
    try:
        quota_service.refund_ai_call(day)
    except Exception as exc:
        logger.error(f"Hoàn lượt AI toàn cục thất bại: {type(exc).__name__}")


@ocr_bp.route("/api/v1/ocr", methods=["POST"])
@require_device_and_version
def extract_ocr():
    """Trích xuất văn bản từ ảnh bằng Gemini Vision OCR.

    Request: multipart/form-data, field 'image' (JPEG/PNG/WebP, tối đa 4MB).
    Response: {text, char_count}.
    Hạn mức (SPEC 5.3, 5.5): khách 1 / tài khoản 2 lượt/ngày, cộng thêm đồng hồ
    18 lời gọi AI của cả server. Flask-Limiter `20 per day` đã bỏ ở bước này để
    không có lúc nào hai bộ đếm cùng chặn /ocr; chỉ còn 30 request/phút chống spam.
    Ảnh không có chữ hoặc AI lỗi được hoàn lượt: người dùng không nhận được gì thì
    không bị tính là đã dùng.
    """
    if "image" not in request.files:
        raise AppError(ErrorCode.VALIDATION_ERROR, message="Thiếu field 'image' trong request.")

    file = request.files["image"]
    
    if file.filename == "":
        raise AppError(ErrorCode.FILE_EMPTY, message="File rỗng.")

    # Kiểm tra MIME type
    mime_type = file.mimetype.lower() if file.mimetype else ""
    if mime_type not in ALLOWED_MIME_TYPES:
        raise AppError(
            ErrorCode.FILE_UNSUPPORTED,
            message=f"Định dạng ảnh không hỗ trợ. Chỉ chấp nhận JPEG, PNG, WebP."
        )

    # Đọc nội dung file
    image_bytes = file.read()
    
    if len(image_bytes) == 0:
        raise AppError(ErrorCode.FILE_EMPTY, message="File rỗng.")

    # Kiểm tra kích thước (Flask đã có MAX_CONTENT_LENGTH nhưng kiểm tra lại cho chắc)
    if len(image_bytes) > MAX_IMAGE_SIZE:
        raise AppError(
            ErrorCode.FILE_TOO_LARGE,
            message=f"Ảnh vượt quá giới hạn 4MB (hiện tại {len(image_bytes) / 1024 / 1024:.1f}MB)."
        )

    owner = quota_service.owner_key(device_id=g.device_id)
    day = quota_service.today_vn()

    # Đồng hồ AI toàn cục trước lượt cá nhân: hết 18 là 503, chưa trừ lượt ai.
    try:
        quota_service.reserve_ai_call(day)
    except AppError as exc:
        if exc.error_code != ErrorCode.QUOTA_EXCEEDED:
            raise
        raise AppError(ErrorCode.AI_UNAVAILABLE, message=OCR_AI_PAUSED_MESSAGE)

    try:
        quota_service.reserve(owner, quota_service.USAGE_OCR, day)
    except Exception:
        _refund_ai_quietly(day)
        raise

    # Gọi OCR service
    try:
        result = OcrService.extract_text(image_bytes, mime_type)
    except Exception:
        _refund_quietly(owner, day)
        raise

    return success_response(
        data=result,
        message="Trích xuất văn bản thành công.",
    )
