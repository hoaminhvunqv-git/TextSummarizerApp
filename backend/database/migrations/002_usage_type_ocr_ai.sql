-- 002_usage_type_ocr_ai.sql — thêm 'OCR' và 'AI' vào ràng buộc usage_type.
--
-- 'OCR' đưa hạn mức quét ảnh ra khỏi Flask-Limiter (RAM, mất khi cold start) và
-- vào `usage_quota` như mọi loại lượt khác. 'AI' là dòng duy nhất `owner_key =
-- 'g:ai'`, đếm mọi lời gọi Gemini thật trong ngày để bảo vệ key free tier
-- (20 lời gọi cộng chung mọi tính năng).
--
-- DROP theo tên cứng sẽ bỏ sót nếu ràng buộc trên DB production mang tên khác
-- (bảng 001 được dán tay vào dashboard Neon), nên ở đây gỡ mọi CHECK của bảng
-- rồi tạo lại đúng một ràng buộc. 001_init.sql không có CHECK nào khác trên
-- usage_quota nên tổng tác vụ là idempotent và không xoá dữ liệu.

DO $$
DECLARE con RECORD;
BEGIN
    FOR con IN
        SELECT pgc.conname
        FROM pg_constraint pgc
        JOIN pg_class pgr ON pgr.oid = pgc.conrelid
        WHERE pgr.relname = 'usage_quota'
          AND pgc.contype = 'c'
    LOOP
        EXECUTE format('ALTER TABLE usage_quota DROP CONSTRAINT %I', con.conname);
    END LOOP;
END
$$;

ALTER TABLE usage_quota
    ADD CONSTRAINT usage_quota_usage_type_check
    CHECK (usage_type IN ('SUMMARY','QUIZ','OCR','AI'));
