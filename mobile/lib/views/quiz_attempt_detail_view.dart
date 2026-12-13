import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../core/constants.dart';
import '../models/quiz_models.dart';
import '../providers/quiz_provider.dart';
import 'question_review_card.dart';

/// Xem lại một lượt làm cũ: điểm, câu hỏi, đáp án đã chọn và đáp án đúng.
class QuizAttemptDetailView extends StatefulWidget {
  const QuizAttemptDetailView({
    super.key,
    required this.quiz,
    required this.attempt,
  });

  final QuizListItem quiz;
  final AttemptHistoryItem attempt;

  @override
  State<QuizAttemptDetailView> createState() => _QuizAttemptDetailViewState();
}

class _QuizAttemptDetailViewState extends State<QuizAttemptDetailView> {
  bool _isLoading = true;
  AttemptDetail? _detail;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final provider = context.read<QuizProvider>();
    final detail = await provider.loadAttemptDetail(
      quizId: widget.quiz.id,
      attemptId: widget.attempt.id,
    );
    if (!mounted) return;

    setState(() {
      _isLoading = false;
      _detail = detail;
      if (detail == null) {
        _errorMessage =
            provider.errorMessage ?? 'Không tải được chi tiết lượt làm bài.';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Chi tiết lượt làm')),
      body: QuizAttemptDetailBody(
        quiz: widget.quiz,
        attempt: widget.attempt,
        isLoading: _isLoading,
        detail: _detail,
        errorMessage: _errorMessage,
        onRetry: _load,
      ),
    );
  }
}

/// Phần hiển thị thuần để widget test không cần gọi máy chủ.
class QuizAttemptDetailBody extends StatelessWidget {
  const QuizAttemptDetailBody({
    super.key,
    required this.quiz,
    required this.attempt,
    required this.isLoading,
    required this.detail,
    required this.onRetry,
    this.errorMessage,
  });

  final QuizListItem quiz;
  final AttemptHistoryItem attempt;
  final bool isLoading;
  final AttemptDetail? detail;
  final String? errorMessage;
  final VoidCallback onRetry;

  static final DateFormat _dateFormat = DateFormat('dd/MM/yyyy HH:mm');

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: AppConstants.primaryColor),
            SizedBox(height: 10),
            Text('Đang tải chi tiết...'),
          ],
        ),
      );
    }

    if (errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_rounded, size: 48, color: Colors.grey.shade500),
              const SizedBox(height: 12),
              Text(errorMessage!, textAlign: TextAlign.center),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Thử lại'),
              ),
            ],
          ),
        ),
      );
    }

    final data = detail;
    if (data == null) {
      return const Center(child: Text('Không có chi tiết cho lượt làm này.'));
    }

    final shownAttempt = data.attempt;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
          decoration: BoxDecoration(
            color: AppConstants.primaryColor,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              Text(
                shownAttempt.score.toStringAsFixed(1),
                style: const TextStyle(
                  fontSize: 40,
                  height: 1.1,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              const Text(
                '/10',
                style: TextStyle(fontSize: 13, color: Colors.white70),
              ),
              const SizedBox(height: 8),
              Text(
                'Đúng ${shownAttempt.correctCount}/${shownAttempt.totalCount} câu',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Quiz ${quiz.questionCount} câu • '
                '${shownAttempt.submittedAt == null ? '—' : _dateFormat.format(shownAttempt.submittedAt!)}',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: Colors.white70),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (data.items.isEmpty)
          const Center(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Text('Không có chi tiết câu hỏi cho lượt này.'),
            ),
          )
        else
          for (final item in data.items) ...[
            QuestionReviewCard(
              position: item.position,
              question: item.question,
              options: item.options,
              selected: item.selected,
              correctIndex: item.correctIndex,
              isCorrect: item.isCorrect,
              explanation: item.explanation,
              showExplanation: true,
            ),
            const SizedBox(height: 10),
          ],
      ],
    );
  }
}
