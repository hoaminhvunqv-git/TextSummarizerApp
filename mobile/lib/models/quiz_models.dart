/// Model cho nhóm endpoint quiz (docs/API.md): tạo/đọc quiz và nộp bài.
///
/// Tên khóa giữ nguyên snake_case như response thật của backend trên Neon
/// (2026-11-10) — cùng lý do với `history_models.dart`: hai key từng bị nhầm
/// `length` / `selected_length` nên ánh xạ phải có test giữ chân.
library;

import 'json_parse.dart';

class QuizQuestion {
  const QuizQuestion({
    required this.id,
    required this.position,
    required this.question,
    required this.options,
    required this.correctIndex,
    required this.explanation,
  });

  final int id;

  /// Đánh từ 1 phía server, dùng để in "Câu 3/9".
  final int position;
  final String question;
  final List<String> options;

  /// Vị trí đáp án đúng **sau khi xáo trộn** (0–3). Server đã xáo nên app không được
  /// tự xáo lại, nếu không `correct_index` và đáp án hiển thị sẽ lệch nhau.
  final int correctIndex;
  final String explanation;

  factory QuizQuestion.fromJson(Map<String, dynamic> json) => QuizQuestion(
        id: jsonInt(json['id']) ?? 0,
        position: jsonInt(json['position']) ?? 0,
        question: json['question'] as String? ?? '',
        options: (json['options'] as List?)?.map((e) => '$e').toList(growable: false) ?? const <String>[],
        correctIndex: jsonInt(json['correct_index']) ?? -1,
        explanation: json['explanation'] as String? ?? '',
      );

  /// Bỏ trống (`null`) tính là sai — đúng quy tắc `grade_quiz` của server (SPEC 5.4),
  /// để điểm tạm hiện trên máy và điểm server chấm không lệch nhau.
  bool isCorrect(int? selected) => selected != null && selected == correctIndex;
}

/// Response của `POST /summaries/{id}/quizzes` và `GET /quizzes/{id}` — hai shape
/// giống nhau, chỉ khác khối `usage` đi kèm ở lần tạo.
class Quiz {
  const Quiz({
    required this.id,
    required this.summaryId,
    required this.language,
    required this.createdAt,
    required this.questions,
    this.quizRemaining,
  });

  final int id;
  final int summaryId;
  final String language;
  final DateTime? createdAt;

  /// Đã xếp theo `position` tăng dần kể từ lúc server ghi DB, app giữ nguyên thứ tự.
  final List<QuizQuestion> questions;

  /// `usage.quiz_remaining` — chỉ có khi vừa tạo quiz, dùng để cập nhật dòng lượt còn lại.
  final int? quizRemaining;

  factory Quiz.fromJson(Map<String, dynamic> json) => Quiz(
        id: jsonInt(json['id']) ?? 0,
        summaryId: jsonInt(json['summary_id']) ?? 0,
        language: json['language'] as String? ?? 'vi',
        createdAt: jsonDate(json['created_at']),
        questions: _questions(json['questions']),
        quizRemaining: jsonInt(_usage(json)?['quiz_remaining']),
      );
}

/// Một dòng trong `GET /summaries/{id}/quizzes`: đủ để mở quiz mà không giải mã câu hỏi.
class QuizListItem {
  const QuizListItem({
    required this.id,
    required this.questionCount,
    required this.language,
    required this.createdAt,
  });

  final int id;
  final int questionCount;
  final String language;
  final DateTime? createdAt;

  factory QuizListItem.fromJson(Map<String, dynamic> json) => QuizListItem(
        id: jsonInt(json['id']) ?? 0,
        questionCount: jsonInt(json['question_count']) ?? 0,
        language: json['language'] as String? ?? 'vi',
        createdAt: jsonDate(json['created_at']),
      );
}

/// Một câu trong `results` mà server trả về sau khi chấm.
class QuestionResult {
  const QuestionResult({
    required this.position,
    required this.selected,
    required this.correctIndex,
    required this.isCorrect,
  });

  final int position;

  /// `null` = câu đó bỏ trống.
  final int? selected;
  final int correctIndex;
  final bool isCorrect;

  factory QuestionResult.fromJson(Map<String, dynamic> json) => QuestionResult(
        position: jsonInt(json['position']) ?? 0,
        selected: jsonInt(json['selected']),
        correctIndex: jsonInt(json['correct_index']) ?? -1,
        isCorrect: json['is_correct'] == true,
      );
}

/// Response 201 của `POST /quizzes/{id}/attempts`: điểm do **server** chấm.
class AttemptResult {
  const AttemptResult({
    required this.attemptId,
    required this.score,
    required this.correctCount,
    required this.totalCount,
    required this.results,
    required this.submittedAt,
  });

  final int attemptId;

  /// Thang 10, một chữ số thập phân.
  final double score;
  final int correctCount;
  final int totalCount;
  final List<QuestionResult> results;
  final DateTime? submittedAt;

  factory AttemptResult.fromJson(Map<String, dynamic> json) {
    final raw = json['results'];
    return AttemptResult(
      attemptId: jsonInt(json['attempt_id']) ?? 0,
      score: (json['score'] as num?)?.toDouble() ?? 0,
      correctCount: jsonInt(json['correct_count']) ?? 0,
      totalCount: jsonInt(json['total_count']) ?? 0,
      results: raw is List
          ? raw
              .whereType<Map<dynamic, dynamic>>()
              .map((e) => QuestionResult.fromJson(e.cast<String, dynamic>()))
              .toList(growable: false)
          : const <QuestionResult>[],
      submittedAt: jsonDate(json['submitted_at']),
    );
  }
}

/// Một dòng trong `GET /quizzes/{id}/attempts`: điểm một lần làm trước của quiz.
/// Server trả mới nhất trước và không kèm đáp án đã mã hoá.
class AttemptHistoryItem {
  const AttemptHistoryItem({
    required this.id,
    required this.score,
    required this.correctCount,
    required this.totalCount,
    required this.submittedAt,
  });

  final int id;

  /// Thang 10, một chữ số thập phân; cột `real` của Neon nên JSON có thể ra int.
  final double score;
  final int correctCount;
  final int totalCount;
  final DateTime? submittedAt;

  factory AttemptHistoryItem.fromJson(Map<String, dynamic> json) => AttemptHistoryItem(
        id: jsonInt(json['id']) ?? 0,
        score: (json['score'] as num?)?.toDouble() ?? 0,
        correctCount: jsonInt(json['correct_count']) ?? 0,
        totalCount: jsonInt(json['total_count']) ?? 0,
        submittedAt: jsonDate(json['submitted_at']),
      );
}

/// Một câu trong chi tiết một lượt làm cũ. Khác [QuestionResult] ở chỗ có thêm
/// nội dung câu hỏi, bốn lựa chọn và giải thích để màn lịch sử không cần mở quiz.
class AttemptDetailItem {
  const AttemptDetailItem({
    required this.position,
    required this.question,
    required this.options,
    required this.selected,
    required this.correctIndex,
    required this.isCorrect,
    required this.explanation,
  });

  final int position;
  final String question;
  final List<String> options;

  /// `null` = câu đó bỏ trống.
  final int? selected;
  final int correctIndex;
  final bool isCorrect;
  final String explanation;

  factory AttemptDetailItem.fromJson(Map<String, dynamic> json) => AttemptDetailItem(
        position: jsonInt(json['position']) ?? 0,
        question: json['question'] as String? ?? '',
        options: (json['options'] as List?)
                ?.map((e) => '$e')
                .toList(growable: false) ??
            const <String>[],
        selected: jsonInt(json['selected']),
        correctIndex: jsonInt(json['correct_index']) ?? -1,
        isCorrect: json['is_correct'] == true,
        explanation: json['explanation'] as String? ?? '',
      );
}

/// Response của `GET /quizzes/{id}/attempts/{attempt_id}`: điểm của lượt làm
/// cộng chi tiết từng câu. Server chỉ trả chi tiết cho đúng thiết bị sở hữu quiz.
class AttemptDetail {
  const AttemptDetail({
    required this.quizId,
    required this.attempt,
    required this.items,
  });

  final int quizId;
  final AttemptHistoryItem attempt;
  final List<AttemptDetailItem> items;

  factory AttemptDetail.fromJson(Map<String, dynamic> json) {
    final rawAttempt = json['attempt'];
    final rawItems = json['items'];
    return AttemptDetail(
      quizId: jsonInt(json['quiz_id']) ?? 0,
      attempt: rawAttempt is Map
          ? AttemptHistoryItem.fromJson(rawAttempt.cast<String, dynamic>())
          : const AttemptHistoryItem(
              id: 0,
              score: 0,
              correctCount: 0,
              totalCount: 0,
              submittedAt: null,
            ),
      items: rawItems is List
          ? rawItems
              .whereType<Map<dynamic, dynamic>>()
              .map((e) => AttemptDetailItem.fromJson(e.cast<String, dynamic>()))
              .toList(growable: false)
          : const <AttemptDetailItem>[],
    );
  }
}

Map<String, dynamic>? _usage(Map<String, dynamic> json) {
  final usage = json['usage'];
  return usage is Map ? usage.cast<String, dynamic>() : null;
}

List<QuizQuestion> _questions(Object? raw) {
  if (raw is! List) return const <QuizQuestion>[];
  return raw
      .whereType<Map<dynamic, dynamic>>()
      .map((json) => QuizQuestion.fromJson(json.cast<String, dynamic>()))
      .toList(growable: false);
}

/// A–D theo thứ tự 0–3, khớp cách server lưu `correct_index`.
String optionLetter(int index) => String.fromCharCode(65 + index);
