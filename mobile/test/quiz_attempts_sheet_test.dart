import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/models/quiz_models.dart';
import 'package:mobile/views/quiz_attempts_sheet.dart';

void main() {
  QuizListItem buildQuiz() => QuizListItem(
        id: 7,
        questionCount: 9,
        language: 'vi',
        createdAt: DateTime(2026, 12, 12, 9, 30),
      );

  AttemptHistoryItem buildAttempt({
    required int id,
    required double score,
    required int correctCount,
    DateTime? submittedAt,
  }) =>
      AttemptHistoryItem(
        id: id,
        score: score,
        correctCount: correctCount,
        totalCount: 9,
        submittedAt: submittedAt ?? DateTime(2026, 12, 12, 14, 2),
      );

  Future<void> pumpView(
    WidgetTester tester, {
    bool isLoading = false,
    List<AttemptHistoryItem> attempts = const <AttemptHistoryItem>[],
    String? errorMessage,
    VoidCallback? onRetry,
    ValueChanged<AttemptHistoryItem>? onOpenAttempt,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: QuizAttemptsView(
            quiz: buildQuiz(),
            isLoading: isLoading,
            attempts: attempts,
            errorMessage: errorMessage,
            onRetry: onRetry ?? () {},
            onOpenAttempt: onOpenAttempt ?? (_) {},
          ),
        ),
      ),
    );
  }

  testWidgets('đang tải hiện spinner và không báo rỗng', (tester) async {
    await pumpView(tester, isLoading: true);

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Đang tải lịch sử...'), findsOneWidget);
    expect(find.text('Bạn chưa làm quiz này lần nào.'), findsNothing);
  });

  testWidgets('quiz chưa làm hiện thông báo rỗng', (tester) async {
    await pumpView(tester);

    expect(find.text('Bạn chưa làm quiz này lần nào.'), findsOneWidget);
    expect(find.text('Bấm vào quiz để làm thử.'), findsOneWidget);
    expect(find.text('Thử lại'), findsNothing);
  });

  testWidgets('hiện điểm và số câu đúng của từng lần làm', (tester) async {
    await pumpView(
      tester,
      attempts: <AttemptHistoryItem>[
        buildAttempt(id: 2, score: 8.9, correctCount: 8),
        buildAttempt(
          id: 1,
          score: 10,
          correctCount: 9,
          submittedAt: DateTime(2026, 12, 11, 20, 15),
        ),
      ],
    );

    expect(find.text('8.9/10'), findsOneWidget);
    expect(find.text('10.0/10'), findsOneWidget);
    expect(find.text('Đúng 8/9 câu'), findsOneWidget);
    expect(find.text('Đúng 9/9 câu'), findsOneWidget);
    expect(find.text('12/12/2026 14:02'), findsOneWidget);
    expect(find.text('11/12/2026 20:15'), findsOneWidget);
    expect(find.text('Hiển thị 20 lần gần nhất.'), findsNothing);
  });

  testWidgets('bấm vào một lượt gọi callback mở chi tiết', (tester) async {
    AttemptHistoryItem? opened;
    final attempt = buildAttempt(id: 2, score: 8.9, correctCount: 8);
    await pumpView(
      tester,
      attempts: <AttemptHistoryItem>[attempt],
      onOpenAttempt: (value) => opened = value,
    );

    await tester.tap(find.text('8.9/10'));
    await tester.pump();

    expect(opened, same(attempt));
  });

  testWidgets('lỗi tải hiện thông báo và nút thử lại gọi callback', (tester) async {
    var retries = 0;
    await pumpView(
      tester,
      errorMessage: 'Không tải được lịch sử làm bài.',
      onRetry: () => retries++,
    );

    expect(find.text('Không tải được lịch sử làm bài.'), findsOneWidget);
    expect(find.text('Bạn chưa làm quiz này lần nào.'), findsNothing);

    await tester.tap(find.text('Thử lại'));
    await tester.pump();

    expect(retries, 1);
  });

  testWidgets('đủ 20 lần làm thì ghi rõ chỉ hiển thị 20 lần gần nhất', (tester) async {
    final attempts = List<AttemptHistoryItem>.generate(
      20,
      (index) => buildAttempt(
        id: index + 1,
        score: 10 - index * 0.1,
        correctCount: 9 - (index % 2),
      ),
    );

    await pumpView(tester, attempts: attempts);

    expect(find.text('Hiển thị 20 lần gần nhất.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
