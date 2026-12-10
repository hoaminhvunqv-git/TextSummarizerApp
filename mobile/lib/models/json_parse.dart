/// Hai hàm parse JSON dùng chung cho mọi model (`history_models.dart`, `quiz_models.dart`).
///
/// Lý do tồn tại: `fromJson` trước đây cast thẳng (`json['id'] as int`,
/// `DateTime.parse(... as String)`), nên **một dòng dữ liệu lạ** làm hỏng cả danh sách
/// vì throw. Ở màn lịch sử hậu quả nặng hơn bình thường: `HistoryProvider.refresh()`
/// gán `_items = []` trước khi parse, nên một dòng hỏng xoá trắng cả trang thay vì chỉ
/// làm hỏng một thẻ. Từ đây mọi khoá sai kiểu trả `null` để model tự chọn giá trị mặc
/// định, không còn đường nào ném exception.
library;

/// Cột `real` của Neon khiến số thập phân sang Dart dưới dạng `double`, còn số nguyên
/// thì lẫn `int`/`double` tuỳ cột — nên mọi số nguyên đi qua đây thay vì `as int`.
int? jsonInt(Object? value) => value is num ? value.toInt() : null;

/// Ngày tháng dạng ISO-8601 có offset mà `iso_in_vn` phía server sinh ra.
/// `tryParse` coi chuỗi không parse được là `null` thay vì ném `FormatException`.
DateTime? jsonDate(Object? value) => value is String ? DateTime.tryParse(value) : null;
