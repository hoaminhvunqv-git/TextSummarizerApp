import 'dart:convert';

import 'package:dio/dio.dart';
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
  _StubAdapter(this.payloadFor);

  final Map<String, dynamic> Function(String path) payloadFor;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      jsonEncode(payloadFor(options.uri.path)),
      200,
      headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
    );
  }

  @override
  void close({bool force = false}) {}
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

Map<String, dynamic> summaryPayload(String source) => {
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
          'summary_remaining': 1,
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

    expect(find.textContaining('chế độ rút gọn của máy chủ'), findsOneWidget);
    // Phản hồi 201 mang usage nên dòng lượt tụt từ 2 xuống 1 mà không cần gọi thêm GET /usage.
    expect(
      find.text('Còn lại hôm nay: 1 lượt tóm tắt · 0 lượt quét ảnh · 1 lượt quiz'),
      findsOneWidget,
    );

    source = 'gemini';
    await tester.ensureVisible(find.text('Tóm tắt văn bản'));
    await tester.tap(find.text('Tóm tắt văn bản'));
    await settle(tester);

    expect(find.textContaining('chế độ rút gọn của máy chủ'), findsNothing);
  });
}
