import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:dio/dio.dart';
import 'package:http_parser/http_parser.dart';
import 'package:image_picker/image_picker.dart';
import '../core/constants.dart';
import '../core/api_client.dart';
import '../core/wake_hint.dart';

class SummaryProvider extends ChangeNotifier {
  static const String _offlineMessage =
      'Không thể kết nối tới máy chủ. Vui lòng kiểm tra lại mạng.';
  static const String _formatMessage =
      'Máy chủ trả về dữ liệu không đúng định dạng.';

  final TextEditingController textController = TextEditingController();
  final ApiClient _apiClient = ApiClient();

  String _selectedLength = 'medium'; // short | medium | long
  bool _isLoading = false;
  bool _isReadingUsage = false;
  String? _errorMessage;
  Map<String, dynamic>? _summaryResult;
  Map<String, dynamic>? _usage; // {summary_remaining, quiz_remaining, ocr_remaining}
  bool _resultIsStale = false;
  late final WakeHint _wake = WakeHint(_apiClient, notifyListeners);

  String get selectedLength => _selectedLength;
  bool get isLoading => _isLoading;

  /// `true` khi request đang treo quá mốc — màn Home đổi chữ loading thành
  /// "Đang đánh thức máy chủ..." (SPEC 2.3).
  bool get wakeHint => _wake.active;

  /// Đang gọi `GET /usage` — màn hình dùng cờ này để phân biệt "đang đọc" với
  /// "đọc không được" thay vì đoán qua giá trị null.
  bool get isReadingUsage => _isReadingUsage;
  String? get errorMessage => _errorMessage;

  /// Bản tóm tắt của lần **gần nhất thành công** — vẫn còn giá trị đọc dù lần bấm
  /// sau đó thất bại, nên màn Home không xoá mất bản chữ người dùng chưa kịp copy.
  Map<String, dynamic>? get summaryResult => _summaryResult;

  /// `true` khi [summaryResult] đến từ một lần bấm trước còn lần bấm này thất bại.
  /// Giữ lại là có chủ đích nên phải dán nhãn: không nhãn thì khung chữ nằm im dưới
  /// lời lỗi bị đọc thành kết quả mới, tức app nói dối về văn bản đang soạn.
  bool get resultIsStale => _resultIsStale;

  /// Số lượt còn lại hôm nay; `null` = chưa có con số đáng tin.
  /// JSON số sang Dart có thể là `int` hoặc `double` nên ép qua `num`, không `as int`.
  int? get summaryRemaining => _remainingOf('summary_remaining');
  int? get quizRemaining => _remainingOf('quiz_remaining');
  int? get ocrRemaining => _remainingOf('ocr_remaining');

  int? _remainingOf(String key) {
    final raw = _usage?[key];
    return raw is num ? raw.toInt() : null;
  }

  /// `GET /usage` trả mỗi loại lượt thành một khối `{used, limit, remaining}`.
  static Object? _remainingIn(Object? block) =>
      block is Map ? block['remaining'] : null;

  int get charCount => textController.text.trim().length;

  bool get isValidLength =>
      charCount >= AppConstants.minChars && charCount <= AppConstants.maxChars;

  int unlockCharsFor(String length) =>
      AppConstants.lengthUnlockChars[length] ?? AppConstants.minChars;

  bool isLengthUnlocked(String length) => charCount >= unlockCharsFor(length);

  /// Số ký tự bản gốc còn thiếu để mở khoá một mốc tóm tắt
  int missingCharsFor(String length) {
    final int missing = unlockCharsFor(length) - charCount;
    return missing > 0 ? missing : 0;
  }

  bool get canSubmit => isValidLength && isLengthUnlocked(_selectedLength);

  SummaryProvider() {
    textController.addListener(() {
      // Văn bản bị xoá bớt có thể khiến mốc đang chọn bị khoá lại
      if (!isLengthUnlocked(_selectedLength)) {
        _selectedLength = 'short';
      }
      notifyListeners();
    });
  }

  void setSelectedLength(String length) {
    if (!isLengthUnlocked(length)) return;
    if (_selectedLength != length) {
      _selectedLength = length;
      notifyListeners();
    }
  }

  /// Dán văn bản từ Clipboard vào ô soạn thảo, trả về true nếu dán thành công
  Future<bool> pasteFromClipboard() async {
    final clipboardData = await Clipboard.getData(Clipboard.kTextPlain);
    if (clipboardData != null && clipboardData.text != null && clipboardData.text!.trim().isNotEmpty) {
      textController.text = clipboardData.text!;
      textController.selection = TextSelection.fromPosition(
        TextPosition(offset: textController.text.length),
      );
      notifyListeners();
      return true;
    }
    return false;
  }

  /// Xóa sạch văn bản
  void clearText() {
    textController.clear();
    _errorMessage = null;
    _summaryResult = null;
    _resultIsStale = false;
    notifyListeners();
  }

  /// Cập nhật nội dung văn bản (dùng khi OCR quét xong hoặc tải file)
  void setText(String newText) {
    textController.text = newText;
    notifyListeners();
  }

  /// Trích xuất văn bản từ file (TXT/DOCX/PDF)
  Future<void> extractFile() async {
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['txt', 'docx', 'pdf'],
        allowMultiple: false,
        // Không có cờ này thì `file.bytes` luôn null trên Android và lời gọi
        // `file.bytes!` bên dưới là một lần crash ngay khi người dùng chọn tệp.
        withData: true,
      );

      if (result == null || result.files.isEmpty) {
        // Huỷ hộp chọn tệp không phải là một request mới nên không có gì xoá hộ
        // `_errorMessage`: lời của lần lỗi trước vẫn treo ở đó và màn Home in lại
        // nguyên SnackBar đó, thành ra bấm "Chọn tệp" rồi Esc cũng bị báo lỗi.
        _errorMessage = null;
        return;
      }

      final file = result.files.first;
      final fileName = file.name.toLowerCase();
      
      // Check extension
      if (!fileName.endsWith('.txt') && !fileName.endsWith('.docx') && !fileName.endsWith('.pdf')) {
        _errorMessage = 'Chỉ hỗ trợ file .txt, .docx, .pdf';
        notifyListeners();
        return;
      }

      final bytes = file.bytes;
      if (bytes == null) {
        _errorMessage = 'Không đọc được nội dung file. Vui lòng thử lại.';
        notifyListeners();
        return;
      }

      _isLoading = true;
      _errorMessage = null;
      notifyListeners();

      // Create multipart form data
      final formData = FormData.fromMap({
        'file': MultipartFile.fromBytes(
          bytes,
          filename: file.name,
        ),
      });

      final response = await _apiClient.dio.post(
        '/api/v1/files/extract',
        data: formData,
      );

      if (response.statusCode == 200) {
        final body = response.data;
        final data = body is Map ? body['data'] : null;
        final extractedText = data is Map ? data['text'] : null;
        if (extractedText is String) {
          setText(extractedText);
        } else {
          _errorMessage = _formatMessage;
        }
      } else {
        _errorMessage = _messageOf(response.data, 'Không thể trích xuất văn bản từ file.');
      }
    } on DioException catch (e) {
      _errorMessage = _errorOf(e, offline: _offlineMessage, fallback: 'Lỗi khi trích xuất file.');
    } catch (e) {
      _errorMessage = 'Đã có lỗi xảy ra khi trích xuất file.';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Nhận diện văn bản từ ảnh (OCR) bằng Gemini Vision API
  Future<void> recognizeText(ImageSource source) async {
    try {
      final ImagePicker picker = ImagePicker();
      final XFile? image = await picker.pickImage(source: source);

      if (image == null) {
        _errorMessage = null; // như "Chọn tệp": huỷ không được kế thừa lời lỗi cũ
        return;
      }

      _isLoading = true;
      _errorMessage = null;
      notifyListeners();
      _wake.start();

      // Đọc file ảnh thành bytes
      final imageBytes = await image.readAsBytes();
      
      // Tạo multipart form data
      final formData = FormData.fromMap({
        'image': MultipartFile.fromBytes(
          imageBytes,
          filename: image.name,
          contentType: MediaType.parse(_getMimeType(image.path)),
        ),
      });

      // Gọi API OCR
      final response = await _apiClient.dio.post(
        '/api/v1/ocr',
        data: formData,
      );

      if (response.statusCode == 200) {
        final body = response.data;
        final data = body is Map ? body['data'] : null;
        final extractedText = data is Map ? data['text'] : null;
        if (extractedText is String) {
          setText(extractedText);
        } else {
          _errorMessage = _formatMessage;
        }
      } else {
        _errorMessage = _messageOf(response.data, 'Không thể trích xuất văn bản từ ảnh.');
      }
    } on DioException catch (e) {
      _errorMessage = _errorOf(
        e,
        offline: _offlineMessage,
        fallback: 'Lỗi khi nhận diện văn bản từ ảnh.',
      );
    } catch (e) {
      _errorMessage = 'Đã có lỗi xảy ra khi nhận diện văn bản từ ảnh.';
    } finally {
      _wake.stop();
      _isLoading = false;
      notifyListeners();
    }

    // OCR không trả usage trong phản hồi nên phải hỏi lại; người dùng chọn ảnh
    // thật thì lượt quét đã giảm, kể cả khi máy chủ báo không nhận ra chữ.
    await loadUsage();
  }

  /// Lấy MIME type từ đường dẫn file
  String _getMimeType(String path) {
    final extension = path.toLowerCase().split('.').last;
    switch (extension) {
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      default:
        return 'image/jpeg';
    }
  }

  /// Ưu tiên đúng thông điệp tiếng Việt của server: "hết lượt", "văn bản quá ngắn"
  /// và "mất mạng" là ba chuyện khác nhau — gộp lại thì người dùng không biết làm gì tiếp.
  String _messageOf(Object? body, String fallback) {
    if (body is Map) {
      final message = body['message'];
      if (message is String && message.isNotEmpty) return message;
    }
    return fallback;
  }

  String _errorOf(DioException e, {required String offline, required String fallback}) {
    if (e.type == DioExceptionType.connectionError || e.response == null) {
      return offline;
    }
    return _messageOf(e.response!.data, fallback);
  }

  /// Đọc lượt còn lại của thiết bị để app không phải đoán trần hôm nay sau khi bị tắt giữa ngày.
  /// Server đã chọn trần theo vai trò (khách hay tài khoản) nên app chỉ việc in số `remaining`.
  ///
  /// Thất bại là bỏ trắng (`_usage = null`), không giữ số của lần đọc trước: một con số
  /// cũ là lời nói dối về lượt hôm nay, còn màn hình thì luôn nói được "chưa đọc được".
  /// Bỏ qua khi đang tóm tắt vì phản hồi 201 mang usage mới hơn kết quả của GET này.
  Future<void> loadUsage() async {
    if (_isLoading) return;
    _isReadingUsage = true;
    notifyListeners();

    try {
      final body = (await _apiClient.dio.get('/api/v1/usage')).data;
      final data = body is Map ? body['data'] : null;
      _usage = data is Map
          ? <String, dynamic>{
              'summary_remaining': _remainingIn(data['summary']),
              'quiz_remaining': _remainingIn(data['quiz']),
              'ocr_remaining': _remainingIn(data['ocr']),
            }
          : null;
    } catch (_) {
      _usage = null;
    } finally {
      _isReadingUsage = false;
      notifyListeners();
    }
  }

  /// Bắt đầu gửi yêu cầu tóm tắt
  Future<void> summarize() async {
    if (!canSubmit || _isLoading) return;

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    _wake.start();

    try {
      final response = await _apiClient.dio.post(
        '/api/v1/summaries',
        data: {
          'text': textController.text.trim(),
          'length': _selectedLength,
        },
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        final body = response.data;
        final data = body is Map ? body['data'] : null;
        if (data is! Map) {
          _errorMessage = _formatMessage;
        } else {
          _summaryResult = data.cast<String, dynamic>();
          // Response 201 đã mang sẵn usage nên không phải gọi thêm GET /usage.
          final usage = _summaryResult!['usage'];
          if (usage is Map) _usage = usage.cast<String, dynamic>();
        }
      } else {
        _errorMessage = _messageOf(response.data, 'Không thể tóm tắt văn bản.');
      }
    } on DioException catch (e) {
      // Request tới được backend: server đã giải thích bằng tiếng Việt, dùng lại lời đó
      // (hết lượt, văn bản quá ngắn, mốc chưa mở khoá, buộc cập nhật app...).
      // Còn khi không tới được server thì phải nói "máy chủ", không nói "máy chủ AI":
      // thứ đang chết là dịch vụ của chính mình, đổ cho AI sẽ khiến người dùng chờ
      // nhầm chỗ — 503 "máy chủ AI tạm ngừng" là message riêng do server gửi.
      _errorMessage = _errorOf(
        e,
        offline: _offlineMessage,
        fallback: 'Không thể tóm tắt văn bản.',
      );
    } catch (e) {
      _errorMessage = 'Đã có lỗi xảy ra khi tóm tắt.';
    } finally {
      _wake.stop();
      _isLoading = false;
      _resultIsStale = _errorMessage != null && _summaryResult != null;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _wake.cancel();
    textController.dispose();
    super.dispose();
  }
}
