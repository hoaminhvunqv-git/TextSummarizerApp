import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/main.dart';

void main() {
  // Bản release không chạy được trong test nên phần kích hoạt guard (kReleaseMode)
  // phải kiểm bằng mắt ở lượt #58; ở đây chứng minh màn hình báo lỗi nói đúng lệnh.
  testWidgets('Màn hình thiếu BASE_URL nêu tên lỗi và cách build lại', (tester) async {
    await tester.pumpWidget(const MissingBaseUrlApp());

    expect(find.textContaining('chưa được trỏ vào máy chủ'), findsOneWidget);
    expect(find.textContaining('--dart-define=BASE_URL='), findsOneWidget);
  });
}
