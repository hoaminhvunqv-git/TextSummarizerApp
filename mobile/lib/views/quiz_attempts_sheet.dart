import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../core/constants.dart';
import '../models/quiz_models.dart';
import '../providers/quiz_provider.dart';
import 'quiz_attempt_detail_view.dart';

/// Mở bottom sheet lịch sử làm bài của một quiz mà không cần vào màn làm bài.
Future<void> showQuizAttemptsSheet(BuildContext context, QuizListItem quiz) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => QuizAttemptsSheet(quiz: quiz),
  );
}

class QuizAttemptsSheet extends StatefulWidget {
  const QuizAttemptsSheet({super.key, required this.quiz});

  final QuizListItem quiz;

  @override
  State<QuizAttemptsSheet> createState() => _QuizAttemptsSheetState();
}

class _QuizAttemptsSheetState extends State<QuizAttemptsSheet> {
  bool _isLoading = true;
  List<AttemptHistoryItem> _attempts = const <AttemptHistoryItem>[];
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
    final attempts = await provider.loadAttemptsForHistory(widget.quiz.id);
    if (!mounted) return;

    setState(() {
      _isLoading = false;
      if (attempts == null) {
        _errorMessage =
            provider.errorMessage ?? 'Không tải được lịch sử làm bài.';
      } else {
        _attempts = attempts;
      }
    });
  }

  /// Mở màn chi tiết đáp án của một lượt; bottom sheet vẫn ở dưới để bấm back
  /// quay lại đúng danh sách lịch sử.
  Future<void> _openDetail(AttemptHistoryItem attempt) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => QuizAttemptDetailView(
          quiz: widget.quiz,
          attempt: attempt,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return QuizAttemptsView(
      quiz: widget.quiz,
      isLoading: _isLoading,
      attempts: _attempts,
      errorMessage: _errorMessage,
      onRetry: _load,
      onOpenAttempt: _openDetail,
    );
  }
}

/// Phần hiển thị thuần của bottom sheet, tách khỏi provider để widget test
/// kiểm được đủ trạng thái tải / rỗng / có dữ liệu / lỗi mà không gọi máy chủ.
class QuizAttemptsView extends StatelessWidget {
  const QuizAttemptsView({
    super.key,
    required this.quiz,
    required this.isLoading,
    required this.attempts,
    required this.onRetry,
    required this.onOpenAttempt,
    this.errorMessage,
  });

  final QuizListItem quiz;
  final bool isLoading;
  final List<AttemptHistoryItem> attempts;
  final String? errorMessage;
  final VoidCallback onRetry;
  final ValueChanged<AttemptHistoryItem> onOpenAttempt;

  static final DateFormat _dateFormat = DateFormat('dd/MM/yyyy HH:mm');

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.72,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.history_rounded,
                  size: 20,
                  color: AppConstants.primaryColor,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Lịch sử làm quiz',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
                Text(
                  '${quiz.questionCount} câu',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              quiz.createdAt == null
                  ? 'Quiz đã tạo'
                  : 'Tạo lúc ${_dateFormat.format(quiz.createdAt!)}',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
            const SizedBox(height: 14),
            Flexible(child: _buildContent()),
          ],
        ),
      ),
    );
  }

  Widget _buildContent() {
    if (isLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: AppConstants.primaryColor),
              SizedBox(height: 10),
              Text('Đang tải lịch sử...'),
            ],
          ),
        ),
      );
    }

    if (errorMessage != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_rounded, size: 42, color: Colors.grey.shade500),
            const SizedBox(height: 10),
            Text(errorMessage!, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Thử lại'),
            ),
          ],
        ),
      );
    }

    if (attempts.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.quiz_outlined, size: 44, color: Colors.grey.shade400),
            const SizedBox(height: 10),
            const Text(
              'Bạn chưa làm quiz này lần nào.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            Text(
              'Bấm vào quiz để làm thử.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600),
            ),
          ],
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (attempts.length >= 20) ...[
          Text(
            'Hiển thị 20 lần gần nhất.',
            style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
          ),
          const SizedBox(height: 8),
        ],
        Flexible(
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: attempts.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final attempt = attempts[index];
              return _AttemptTile(
                attempt: attempt,
                onTap: () => onOpenAttempt(attempt),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _AttemptTile extends StatelessWidget {
  const _AttemptTile({required this.attempt, required this.onTap});

  final AttemptHistoryItem attempt;
  final VoidCallback onTap;

  static final DateFormat _dateFormat = DateFormat('dd/MM/yyyy HH:mm');

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: AppConstants.primaryColor.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: AppConstants.primaryColor.withValues(alpha: 0.16),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    '${attempt.score.toStringAsFixed(1)}/10',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: AppConstants.primaryColor,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Đúng ${attempt.correctCount}/${attempt.totalCount} câu',
                      style: TextStyle(fontSize: 13, color: Colors.grey.shade800),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: Colors.grey.shade600,
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                attempt.submittedAt == null
                    ? '—'
                    : _dateFormat.format(attempt.submittedAt!),
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
