import logging

from flask import Blueprint, g, request

try:
    from backend.services import history_service, quota_service
    from backend.services.gemini_service import GeminiService
    from backend.utils.errors import AppError, ErrorCode
    from backend.utils.responses import success_response
    from backend.utils.validators import (
        require_device_and_version,
        validate_pagination,
        validate_summary_input,
    )
except ImportError:
    from services import history_service, quota_service
    from services.gemini_service import GeminiService
    from utils.errors import AppError, ErrorCode
    from utils.responses import success_response
    from utils.validators import (
        require_device_and_version,
        validate_pagination,
        validate_summary_input,
    )

summary_bp = Blueprint("summary", __name__)
logger = logging.getLogger("text_summarizer.summary")


def _usage_block(owner: str, day=None) -> dict:
    """Ba trường `usage` trong response, đọc thật từ `usage_quota` (SPEC 5.5).

    Bản ghi đã commit trước khi hàm này chạy, nên hỏng ở đây chỉ được phép làm
    thiếu nhãn lượt — nếu để nó nổ thì route biến một lần tóm tắt thành công
    thành 500, và client bấm lại là mất thêm lượt.
    """
    try:
        usage = quota_service.get_usage(owner, day)
    except Exception as exc:
        logger.error(f"Không đọc được usage sau khi lưu: {type(exc).__name__}")
        return {"summary_remaining": None, "quiz_remaining": None, "ocr_remaining": None}
    return {
        "summary_remaining": usage["summary"]["remaining"],
        "quiz_remaining": usage["quiz"]["remaining"],
        "ocr_remaining": usage["ocr"]["remaining"],
    }


def _refund_quietly(owner: str, usage_type: str, day) -> None:
    """DB có thể đang chết chính vì lý do khiến request fail — lỗi hoàn không được che lỗi gốc."""
    try:
        quota_service.refund(owner, usage_type, day)
    except Exception as exc:
        logger.error(f"Hoàn quota thất bại: {type(exc).__name__}")


def _refund_ai_quietly(day) -> None:
    try:
        quota_service.refund_ai_call(day)
    except Exception as exc:
        logger.error(f"Hoàn lượt AI toàn cục thất bại: {type(exc).__name__}")


def _ai_budget_left(day) -> bool:
    """Đồng hồ Gemini toàn cục còn chỗ không; chỉ `QUOTA_EXCEEDED` mới là "hết key".

    Lỗi DB thật thì để nó nổ: im lặng coi như hết key sẽ biến sự cố hạ tầng thành
    hàng loạt bản TF-IDF chất lượng thấp mà không ai biết.
    """
    try:
        quota_service.reserve_ai_call(day)
    except AppError as exc:
        if exc.error_code != ErrorCode.QUOTA_EXCEEDED:
            raise
        return False
    return True


@summary_bp.route("/api/v1/summaries", methods=["POST"])
@require_device_and_version
def create_summary():
    """Đặt chỗ quota -> gọi AI -> lưu bản ghi mã hóa (SPEC 5.5, 5.8).

    Thứ tự: validate -> đồng hồ AI toàn cục -> lượt của người dùng -> gọi AI -> lưu.
    Validate chạy trước nên yêu cầu sai không ăn lượt. Ba đường lùi của GĐ này:
    người dùng hết lượt tóm tắt trong ngày thì hoàn đồng hồ AI và trả 201 bằng
    TF-IDF; key cạn (18 lời gọi) cũng trả 201 bằng TF-IDF mà không trừ lượt ai;
    Gemini lỗi giữa chừng thì lượt người dùng được hoàn, còn đồng hồ toàn cục thì
    giữ (lời gọi đó đã thật sự tiêu pin của key).
    """
    body = request.get_json(silent=True)
    if not isinstance(body, dict):
        raise AppError(ErrorCode.VALIDATION_ERROR)

    text, length = validate_summary_input(body.get("text"), body.get("length"))

    owner = quota_service.owner_key(device_id=g.device_id)
    day = quota_service.today_vn()
    use_ai = _ai_budget_left(day)
    if not use_ai:
        logger.info("Trần 18 lời gọi AI/ngày đã chạm -> bản TF-IDF, không trừ lượt người dùng.")
    else:
        try:
            quota_service.reserve(owner, quota_service.USAGE_SUMMARY, day)
        except AppError as exc:
            # Hết lượt cá nhân => chuyển sang TF-IDF, không chặn request và không
            # gọi Gemini. Đồng hồ chung vừa giữ chỗ nhưng chưa dùng nên phải hoàn.
            if exc.error_code != ErrorCode.QUOTA_EXCEEDED:
                _refund_ai_quietly(day)
                raise
            _refund_ai_quietly(day)
            use_ai = False
            logger.info("Hết lượt tóm tắt của người dùng -> bản TF-IDF, hoàn đồng hồ AI chung.")
        except Exception:
            # Lỗi DB thật: hoàn đồng hồ chung rồi để lỗi nổ ra, không nuốt thành TF-IDF.
            _refund_ai_quietly(day)
            raise

    try:
        result = GeminiService.summarize(text, length, use_ai=use_ai)
        summary_id, created_at = history_service.save_summary(
            result, text, device_id=g.device_id
        )
    except Exception:
        if use_ai:
            _refund_quietly(owner, quota_service.USAGE_SUMMARY, day)
        raise

    if use_ai and result["source"] != "gemini":
        # Bản rẻ không tiêu lời gọi nào của người này: hoàn lại đúng một lượt (SPEC 5.5).
        _refund_quietly(owner, quota_service.USAGE_SUMMARY, day)

    data = {
        "id": summary_id,
        "title": result["title"],
        "description": result["description"],
        "summary": result["summary"],
        "language": result["language"],
        "source": result["source"],
        "original_length": len(text),
        "created_at": created_at,
        "usage": _usage_block(owner, day),
    }
    return success_response(data=data, status_code=201)


@summary_bp.route("/api/v1/summaries", methods=["GET"])
@require_device_and_version
def list_summaries():
    """Trang lịch sử của chính thiết bị đang gọi, mới nhất trước (API.md, SPEC 5.7)."""
    page, limit = validate_pagination(request.args.get("page"), request.args.get("limit"))
    return success_response(
        data=history_service.list_summaries(device_id=g.device_id, page=page, limit=limit)
    )


@summary_bp.route("/api/v1/summaries/<int:summary_id>", methods=["GET"])
@require_device_and_version
def get_summary(summary_id: int):
    """Chi tiết một bản tóm tắt kèm văn bản gốc; bản của thiết bị khác -> 404."""
    data = history_service.get_summary(summary_id, device_id=g.device_id)
    data["usage"] = _usage_block(quota_service.owner_key(device_id=g.device_id))
    return success_response(data=data)


@summary_bp.route("/api/v1/summaries/<int:summary_id>", methods=["DELETE"])
@require_device_and_version
def delete_summary(summary_id: int):
    """Xóa bản ghi của chính thiết bị gọi; quiz kèm theo bị cascade trong DB."""
    history_service.delete_summary(summary_id, device_id=g.device_id)
    return success_response(data={"deleted": True})
