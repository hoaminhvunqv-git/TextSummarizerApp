import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/api_client.dart';
import 'package:mobile/providers/summary_provider.dart';
import 'package:mobile/views/home_view.dart';
import 'package:provider/provider.dart';

/// Adapter giả: ApiClient là singleton nên test thay `httpClientAdapter` thay vì
/// tạo Dio riêng. Mọi request đi qua đây, không chạm mạng thật.
class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.payloadFor, {this.statusFor});

  final Map<String, dynamic> Function(String path) payloadFor;
  final int? Function(String path)? statusFor;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final status = statusFor?.call(options.uri.path) ?? 200;
    return ResponseBody.fromString(
      jsonEncode(payloadFor(options.uri.path)),
      status,
      headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
    );
  }

  @override
  void close({bool force = false}) {}
}

/// FilePicker giả: chỉ buộc phải cài `pickFiles`, còn lại kế thừa thân có sẵn.
/// Đăng ký qua static `FilePicker.platform` để test không dính tên kênh và codec
/// nội bộ của plugin (codec đổi theo nền tảng chạy test nên giả kênh sẽ hỏng trên
/// máy khác).
class _StubFilePicker extends FilePicker {
  _StubFilePicker(this.reply);

  /// `null` = người dùng đóng hộp chọn tệp mà không chọn gì.
  List<Map<String, dynamic>>? reply;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    final rows = reply;
    if (rows == null) return null;
    return FilePickerResult([for (final row in rows) PlatformFile.fromMap(row)]);
  }
}

Map<String, dynamic> usagePayload({
  required int summaryRemaining,
  required int quizRemaining,
  required int ocrRemaining,
}) =>
    {
      'success': true,
      'data': {
        'summary': {'used': 1, 'limit': 2, 'remaining': summaryRemaining},
        'quiz': {'used': 0, 'limit': 1, 'remaining': quizRemaining},
        'ocr': {'used': 0, 'limit': 1, 'remaining': ocrRemaining},
        'resets_at': '2026-11-23T00:00:00+07:00',
      },
    };

Map<String, dynamic> summaryPayload(String source, {int summaryRemaining = 1}) => {
      'success': true,
      'data': {
        'id': 42,
        'title': 'Tiêu đề bản tóm tắt',
        'description': 'Mô tả ngắn',
        'summary': 'Nội dung bản tóm tắt.',
        'language': 'vi',
        'source': source,
        'original_length': 450,
        'created_at': '2026-11-22T09:30:00+07:00',
        'usage': {
          'summary_remaining': summaryRemaining,
          'quiz_remaining': 1,
          'ocr_remaining': 0,
        },
      },
    };

Future<SummaryProvider> pumpHome(WidgetTester tester) async {
  final provider = SummaryProvider();
  await tester.pumpWidget(
    MultiProvider(
      providers: [ChangeNotifierProvider.value(value: provider)],
      child: const MaterialApp(home: HomeView()),
    ),
  );
  addTearDown(provider.dispose);
  return provider;
}

/// ApiClient đi qua interceptor (method channel) rồi mới tới adapter, nên phải
/// quay đồng hồ giả vài vòng chứ một frame là chưa đủ để request trả lời.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUp(() {
    // Interceptor của ApiClient đọc device_id/token qua flutter_secure_storage.
    // Không mock channel thì MissingPluginException làm chết mọi request trước
    // khi tới adapter; trả null = "thiết bị này chưa lưu gì", đúng như máy mới.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (MethodCall call) async => null,
    );
  });

  testWidgets('dòng đầu Home in đủ lượt tóm tắt, quét ảnh và quiz', (tester) async {
    ApiClient().dio.httpClientAdapter = _StubAdapter(
      (path) => usagePayload(summaryRemaining: 1, quizRemaining: 0, ocrRemaining: 1),
    );

    await pumpHome(tester);
    await settle(tester);

    expect(
      find.text('Còn lại hôm nay: 1 lượt tóm tắt · 1 lượt quét ảnh · 0 lượt quiz'),
      findsOneWidget,
    );
  });

  testWidgets('bản TF-IDF kèm lời thông báo, bản Gemini thì không', (tester) async {
    String source = 'tfidf';
    ApiClient().dio.httpClientAdapter = _StubAdapter(
      (path) => path.endsWith('/usage')
          ? usagePayload(summaryRemaining: 2, quizRemaining: 1, ocrRemaining: 0)
          : summaryPayload(source),
    );

    final provider = await pumpHome(tester);
    provider.textController.text = 'a' * 450;
    await tester.pump();
    await tester.ensureVisible(find.text('Tóm tắt văn bản'));

    await tester.tap(find.text('Tóm tắt văn bản'));
    await settle(tester);

    expect(find.textContaining('thuật toán TF-IDF'), findsOneWidget);
    // Phản hồi 201 mang usage nên dòng lượt tụt từ 2 xuống 1 mà không cần gọi thêm GET /usage.
    expect(
      find.text('Còn lại hôm nay: 1 lượt tóm tắt · 0 lượt quét ảnh · 1 lượt quiz'),
      findsOneWidget,
    );

    source = 'gemini';
    await tester.ensureVisible(find.text('Tóm tắt văn bản'));
    await tester.tap(find.text('Tóm tắt văn bản'));
    await settle(tester);

    expect(find.textContaining('thuật toán TF-IDF'), findsNothing);
  });

  testWidgets('hết lượt AI vẫn trả bản TF-IDF và báo đúng lý do', (tester) async {
    ApiClient().dio.httpClientAdapter = _StubAdapter(
      (path) => path.endsWith('/usage')
          ? usagePayload(summaryRemaining: 0, quizRemaining: 2, ocrRemaining: 2)
          : summaryPayload('tfidf', summaryRemaining: 0),
    );

    final provider = await pumpHome(tester);
    await settle(tester);

    expect(
      find.text(
        'Đã hết lượt tóm tắt AI hôm nay — vẫn tóm tắt được bằng TF-IDF, '
        'không tốn lượt. Quét ảnh: 2 · Quiz: 2.',
      ),
      findsOneWidget,
    );

    provider.textController.text = 'a' * 450;
    await tester.pump();
    await tester.ensureVisible(find.text('Tóm tắt văn bản'));
    await tester.tap(find.text('Tóm tắt văn bản'));
    await settle(tester);

    expect(
      find.textContaining('Bạn đã dùng hết lượt tóm tắt AI hôm nay'),
      findsOneWidget,
    );
    expect(find.textContaining('thuật toán TF-IDF'), findsOneWidget);
    expect(
      find.text('Đã tóm tắt bằng TF-IDF (không tốn lượt AI).'),
      findsOneWidget,
    );
  });

  testWidgets('hết cả ba loại vẫn nói TF-IDF dùng được', (tester) async {
    ApiClient().dio.httpClientAdapter = _StubAdapter(
      (path) => usagePayload(
        summaryRemaining: 0,
        quizRemaining: 0,
        ocrRemaining: 0,
      ),
    );

    await pumpHome(tester);
    await settle(tester);

    expect(
      find.text(
        'Đã hết lượt AI, quét ảnh và quiz hôm nay. Tóm tắt TF-IDF vẫn dùng được.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('lần bấm fail giữ bản cũ nhưng làm mờ và dán nhãn', (tester) async {
    bool refuseNextSummarize = false;
    ApiClient().dio.httpClientAdapter = _StubAdapter(
      (path) {
        if (path.endsWith('/usage')) {
          return usagePayload(summaryRemaining: 2, quizRemaining: 1, ocrRemaining: 1);
        }
        if (path.endsWith('/summaries') && refuseNextSummarize) {
          return {
            'success': false,
            'error': 'RATE_LIMITED',
            'message': 'Bạn thao tác quá nhanh. Vui lòng thử lại sau ít phút.',
          };
        }
        return summaryPayload('gemini');
      },
      statusFor: (path) =>
          (path.endsWith('/summaries') && refuseNextSummarize) ? 429 : 200,
    );

    final provider = await pumpHome(tester);
    provider.textController.text = 'a' * 450;
    await tester.pump();
    await tester.ensureVisible(find.text('Tóm tắt văn bản'));
    await tester.tap(find.text('Tóm tắt văn bản'));
    await settle(tester);

    // Bản vừa ra thì in nguyên màu, không có nhãn.
    expect(find.text('Nội dung bản tóm tắt.'), findsOneWidget);
    expect(find.textContaining('Kết quả của lần tóm tắt trước'), findsNothing);
    expect(_dimmedCard(tester), findsNothing);

    // SnackBar thành công còn treo thì SnackBar lỗi mới bị xếp hàng sau, nên phải
    // chờ nó tắt trước khi bấm tiếp — không là test không bao giờ thấy lời lỗi.
    await tester.pump(const Duration(seconds: 3));

    refuseNextSummarize = true;
    await tester.ensureVisible(find.text('Tóm tắt văn bản'));
    await tester.tap(find.text('Tóm tắt văn bản'));
    await settle(tester);

    // Lời server phải nguyên văn, không bị app thay bằng câu chung.
    expect(find.textContaining('thao tác quá nhanh'), findsOneWidget);
    expect(find.textContaining('Kết quả của lần tóm tắt trước'), findsOneWidget);
    expect(_dimmedCard(tester), findsOneWidget);
    // Nhưng bản chữ cũ vẫn còn đó để người dùng copy nốt.
    expect(find.text('Nội dung bản tóm tắt.'), findsOneWidget);
    expect(provider.resultIsStale, isTrue);
  });

  testWidgets('dòng lượt đọc hỏng thì chạm để xin lại được', (tester) async {
    bool usageBroken = true;
    ApiClient().dio.httpClientAdapter = _StubAdapter(
      (path) => usagePayload(summaryRemaining: 3, quizRemaining: 2, ocrRemaining: 2),
      statusFor: (path) => (usageBroken && path.endsWith('/usage')) ? 500 : 200,
    );

    await pumpHome(tester);
    await settle(tester);

    final retryLine = find.text(
      'Chưa đọc được lượt còn lại hôm nay. Chạm để thử lại.',
    );
    expect(retryLine, findsOneWidget);

    usageBroken = false;
    await tester.ensureVisible(retryLine);
    await tester.tap(retryLine);
    await settle(tester);

    expect(
      find.text('Còn lại hôm nay: 3 lượt tóm tắt · 2 lượt quét ảnh · 2 lượt quiz'),
      findsOneWidget,
    );
  });

  test('huỷ hộp chọn tệp không được kế thừa lời lỗi của lần trước', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final picker = _StubFilePicker([
      {'name': 'anh.jpg', 'path': '/tmp/anh.jpg', 'size': 120},
    ]);
    FilePicker.platform = picker;

    final provider = SummaryProvider();
    addTearDown(provider.dispose);

    await provider.extractFile();
    expect(provider.errorMessage, 'Chỉ hỗ trợ file .txt, .docx, .pdf');

    // Người dùng mở lại hộp chọn tệp rồi bấm Esc — không có request nào xảy ra.
    picker.reply = null;
    await provider.extractFile();
    expect(provider.errorMessage, isNull);
  });
}

/// Khung kết quả bị làm mờ = một `Opacity` nhạt hơn 1 bọc trực tiếp lấy `Card`.
Finder _dimmedCard(WidgetTester tester) => find.byWidgetPredicate(
      (widget) =>
          widget is Opacity && widget.opacity < 1.0 && widget.child is Card,
    );
