import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/api_client.dart';
import 'package:mobile/providers/summary_provider.dart';
import 'package:mobile/views/home_view.dart';
import 'package:provider/provider.dart';

/// Adapter giữ request treo tới khi test mở khoá `release`, để đồng hồ gợi ý kịp chạy.
class _HangingAdapter implements HttpClientAdapter {
  _HangingAdapter({required this.answerUsage});

  /// `false` = không có phản hồi nào từ đầu, tức app chưa từng thấy server thức.
  final bool answerUsage;
  final Completer<void> release = Completer<void>();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final isUsage = options.uri.path.endsWith('/usage');
    if (!isUsage || !answerUsage) await release.future;
    final payload = isUsage
        ? {
            'success': true,
            'data': {
              'summary': {'used': 0, 'limit': 2, 'remaining': 2},
              'quiz': {'used': 0, 'limit': 1, 'remaining': 1},
              'ocr': {'used': 0, 'limit': 1, 'remaining': 1},
              'resets_at': '2026-11-23T00:00:00+07:00',
            },
          }
        : {
            'success': true,
            'data': {
              'id': 7,
              'title': 'Tiêu đề',
              'description': 'Mô tả',
              'summary': 'Nội dung.',
              'language': 'vi',
              'source': 'gemini',
              'original_length': 450,
              'created_at': '2026-11-22T09:30:00+07:00',
              'usage': {
                'summary_remaining': 1,
                'quiz_remaining': 1,
                'ocr_remaining': 1,
              },
            },
          };
    return ResponseBody.fromString(
      jsonEncode(payload),
      isUsage ? 200 : 201,
      headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
    );
  }

  @override
  void close({bool force = false}) {}
}

const String _wakeText = 'Đang đánh thức máy chủ, vui lòng chờ...';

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

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> startSummary(WidgetTester tester, SummaryProvider provider) async {
  provider.textController.text = 'a' * 450;
  await tester.pump();
  await tester.ensureVisible(find.text('Tóm tắt văn bản'));
  await tester.tap(find.text('Tóm tắt văn bản'));
  await tester.pump();
}

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (MethodCall call) async => null,
    );
  });

  // Chạy TRƯỚC test ấm: ApiClient là singleton nên `_lastResponseAt` giữ xuyên
  // trong file. Test này cần trạng thái "chưa từng nhận phản hồi nào".
  testWidgets('máy chưa từng trả lời: gợi ý đánh thức bật sau 8 giây', (tester) async {
    final adapter = _HangingAdapter(answerUsage: false);
    ApiClient().dio.httpClientAdapter = adapter;

    final provider = await pumpHome(tester);
    await startSummary(tester, provider);

    await tester.pump(const Duration(seconds: 7));
    expect(find.text(_wakeText), findsNothing);
    expect(find.text('Đang phân tích văn bản...'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    expect(find.text(_wakeText), findsOneWidget);

    adapter.release.complete();
    await settle(tester);
    expect(find.text(_wakeText), findsNothing);
  });

  testWidgets('máy đang ấm: không vội báo đánh thức, chỉ nói sau 25 giây', (tester) async {
    final adapter = _HangingAdapter(answerUsage: true);
    ApiClient().dio.httpClientAdapter = adapter;

    final provider = await pumpHome(tester);
    await settle(tester); // GET /usage thành công => server đang thức

    await startSummary(tester, provider);

    await tester.pump(const Duration(seconds: 20));
    expect(find.text(_wakeText), findsNothing,
        reason: 'quiz/tóm tắt ấm vốn đã >8s, báo "đánh thức" ở mốc đó là nói sai');
    expect(find.text('Đang phân tích văn bản...'), findsOneWidget);

    await tester.pump(const Duration(seconds: 6));
    expect(find.text(_wakeText), findsOneWidget);

    adapter.release.complete();
    await settle(tester);
    expect(find.text(_wakeText), findsNothing);
  });
}
