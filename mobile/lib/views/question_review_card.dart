import 'package:flutter/material.dart';

import '../core/constants.dart';
import '../models/quiz_models.dart';

/// Một câu trong màn kết quả hoặc màn xem lại lịch sử.
///
/// Dùng chung để câu đúng/sai, câu bỏ trống và đáp án đúng không bị lệch giữa
/// lần nộp vừa xong và các lần làm cũ.
class QuestionReviewCard extends StatelessWidget {
  const QuestionReviewCard({
    super.key,
    required this.position,
    required this.question,
    required this.options,
    required this.selected,
    required this.correctIndex,
    required this.isCorrect,
    this.explanation = '',
    this.showExplanation = false,
  });

  final int position;
  final String question;
  final List<String> options;
  final int? selected;
  final int correctIndex;
  final bool isCorrect;
  final String explanation;
  final bool showExplanation;

  String _optionText(int index) =>
      index >= 0 && index < options.length
          ? '${optionLetter(index)}. ${options[index]}'
          : '';

  @override
  Widget build(BuildContext context) {
    final color =
        isCorrect ? AppConstants.successColor : AppConstants.errorColor;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  isCorrect
                      ? Icons.check_circle_rounded
                      : Icons.cancel_rounded,
                  size: 18,
                  color: color,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Câu $position. $question',
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              selected == null
                  ? 'Bạn bỏ trống'
                  : 'Bạn chọn: ${_optionText(selected!)}',
              style: TextStyle(fontSize: 13, color: Colors.grey.shade800),
            ),
            if (!isCorrect) ...[
              const SizedBox(height: 2),
              Text(
                'Đáp án đúng: ${_optionText(correctIndex)}',
                style: const TextStyle(
                  fontSize: 13,
                  color: AppConstants.successColor,
                ),
              ),
            ],
            if (showExplanation && explanation.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppConstants.primaryColor.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  explanation,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.4,
                    color: Colors.grey.shade800,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
