import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/models/quiz_models.dart';
import 'package:mobile/views/quiz_attempt_detail_view.dart';

void main() {
  final quiz = QuizListItem(
    id: 7,
    questionCount: 9,
    language: 'vi',
    createdAt: DateTime(2026, 12, 12, 9, 30),
  );

  final attempt = AttemptHistoryItem(
    id: 9,
    score: 8.9,
    correctCount: 8,
    totalCount: 9,
    submittedAt: DateTime(2026, 12, 12, 14, 2),
  );

  AttemptDetail buildDetail() => AttemptDetail(
        quizId: 7,
        attempt: attempt,
        items: <AttemptDetailItem>[
          const AttemptDetailItem(
            position: 1,
            question: 'Nội dung câu 1?',
            options: <String>['Đáp án A', 'Đáp án B', 'Đáp án C', 'Đáp án D'],
            selected: null,
            correctIndex: 1,
            isCorrect: false,
            explanation: 'Giải thích câu 1.',
          ),
          const AttemptDetailItem(
            position: 2,
            question: 'Nội dung câu 2?',
            options: <String>['Đáp án A', 'Đáp án B', 'Đáp án C', 'Đáp án D'],
            selected: 1,
            correctIndex: 1,
            isCorrect: true,
            explanation: 'Giải thích câu 2.',
          ),
          const AttemptDetailItem(
            position: 3,
            question: 'Nội dung câu 3?',
            options: <String>['Đáp án A', 'Đáp án B', 'Đáp án C', 'Đáp án D'],
            selected: 0,
            correctIndex: 3,
            isCorrect: false,
            explanation: 'Giải thích câu 3.',
          ),
        ],
      );

  Future<void> pumpBody(
    WidgetTester tester, {
    bool isLoading = false,
    AttemptDetail? detail,
    String? errorMessage,
    VoidCallback? onRetry,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: QuizAttemptDetailBody(
            quiz: quiz,
            attempt: attempt,
            isLoading: isLoading,
            detail: detail,
            errorMessage: errorMessage,
            onRetry: onRetry ?? () {},
          ),
        ),
      ),
    );
  }

  testWidgets('đang tải hiện spinner', (tester) async {
    await pumpBody(tester, isLoading: true);

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Đang tải chi tiết...'), findsOneWidget);
  });

  testWidgets('hiện điểm và đáp án đã chọn của từng câu', (tester) async {
    await pumpBody(tester, detail: buildDetail());

    expect(find.text('8.9'), findsOneWidget);
    expect(find.text('/10'), findsOneWidget);
    expect(find.text('Đúng 8/9 câu'), findsOneWidget);
    expect(find.text('Quiz 9 câu • 12/12/2026 14:02'), findsOneWidget);

    expect(find.text('Câu 1. Nội dung câu 1?'), findsOneWidget);
    expect(find.text('Bạn bỏ trống'), findsOneWidget);
    expect(find.text('Đáp án đúng: B. Đáp án B'), findsOneWidget);

    expect(find.text('Câu 2. Nội dung câu 2?'), findsOneWidget);
    expect(find.text('Bạn chọn: B. Đáp án B'), findsOneWidget);
    expect(find.text('Giải thích câu 2.'), findsOneWidget);

    expect(find.text('Câu 3. Nội dung câu 3?'), findsOneWidget);
    expect(find.text('Bạn chọn: A. Đáp án A'), findsOneWidget);
    expect(find.text('Đáp án đúng: D. Đáp án D'), findsOneWidget);

    // Câu 1 bỏ trống + câu 3 chọn sai mới có dòng đáp án đúng.
    expect(find.textContaining('Đáp án đúng:'), findsNWidgets(2));
    expect(find.text('Giải thích câu 1.'), findsOneWidget);
    expect(find.text('Giải thích câu 3.'), findsOneWidget);
  });

  testWidgets('lỗi tải hiện thông báo và nút thử lại gọi callback', (tester) async {
    var retries = 0;
    await pumpBody(
      tester,
      errorMessage: 'Không tải được chi tiết lượt làm bài.',
      onRetry: () => retries++,
    );

    expect(find.text('Không tải được chi tiết lượt làm bài.'), findsOneWidget);
    expect(find.text('Thử lại'), findsOneWidget);

    await tester.tap(find.text('Thử lại'));
    await tester.pump();

    expect(retries, 1);
  });

  testWidgets('chi tiết rỗng không crash', (tester) async {
    await pumpBody(
      tester,
      detail: AttemptDetail(
        quizId: 7,
        attempt: attempt,
        items: const <AttemptDetailItem>[],
      ),
    );

    expect(find.text('Không có chi tiết câu hỏi cho lượt này.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
