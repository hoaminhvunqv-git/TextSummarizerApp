from flask import Blueprint, jsonify

try:
    from backend.config import Config
    from backend.extensions import limiter
    from backend.utils.responses import success_response
except ImportError:
    from config import Config
    from extensions import limiter
    from utils.responses import success_response

system_bp = Blueprint("system", __name__)


@system_bp.route("/health", methods=["GET"])
@limiter.exempt
def health():
    """Kiểm tra máy chủ còn sống (không prefix /api/v1, không auth, không đụng DB)."""
    return jsonify({"status": "ok"}), 200


@system_bp.route("/api/v1/config", methods=["GET"])
def get_config():
    """Trả về phiên bản tối thiểu và các hạn mức của hệ thống.

    Hạn mức chia theo vai trò vì khách và tài khoản có trần khác nhau (SPEC 5.5);
    app chưa dùng các số này (mọi con số hiển thị đều lấy từ `GET /usage`), chúng
    ở đây để một bản debug build hoặc curl kiểm tra được trần thật của server.
    """
    data = {
        "min_app_version": Config.MIN_APP_VERSION,
        "limits": {
            "min_chars": Config.MIN_CHARS,
            "max_chars": Config.MAX_CHARS,
            "max_file_mb": Config.MAX_FILE_MB,
            "guest": {
                "summary": Config.GUEST_SUMMARY_LIMIT,
                "quiz": Config.GUEST_QUIZ_LIMIT,
                "ocr": Config.GUEST_OCR_LIMIT,
            },
            "account": {
                "summary": Config.ACCOUNT_SUMMARY_LIMIT,
                "quiz": Config.ACCOUNT_QUIZ_LIMIT,
                "ocr": Config.ACCOUNT_OCR_LIMIT,
            },
            "ai_calls_per_day": Config.DAILY_AI_CALL_LIMIT,
        },
        "length_unlock_chars": Config.LENGTH_UNLOCK_CHARS,
    }
    return success_response(data=data)
