import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:dio/dio.dart';
import 'package:http_parser/http_parser.dart';
import 'package:image_picker/image_picker.dart';
import '../core/constants.dart';
import '../core/api_client.dart';

class SummaryProvider extends ChangeNotifier {
  static const String _offlineMessage =
      'Không thể kết nối tới máy chủ. Vui lòng kiểm tra lại mạng.';
  static const String _aiOfflineMessage =
      'Chưa thể kết nối tới máy chủ AI. Vui lòng kiểm tra lại mạng.';
  static const String _formatMessage =
      'Máy chủ trả về dữ liệu không đúng định dạng.';

  final TextEditingController textController = TextEditingController();
  final ApiClient _apiClient = ApiClient();

  String _selectedLength = 'medium'; // short | medium | long
  bool _isLoading = false;
  bool _isReadingUsage = false;
  String? _errorMessage;
  bool _ocrRetryable = false;
  Map<String, dynamic>? _summaryResult;
  Map<String, dynamic>? _usage; // {summary_remaining} từ usage của API

  String get selectedLength => _selectedLength;
  bool get isLoading => _isLoading;

  /// Đang gọi `GET /usage` — màn hình dùng cờ này để phân biệt "đang đọc" với
  /// "đọc không được" thay vì đoán qua giá trị null.
  bool get isReadingUsage => _isReadingUsage;
  String? get errorMessage => _errorMessage;

  /// Lần OCR vừa rồi có đáng bấm "Thử lại" không. Màn hình dùng cờ này để không
  /// mời người dùng bấm lại một lần hết lượt hay một tấm ảnh bị từ chối.
  bool get canRetryOcr => _ocrRetryable;
  Map<String, dynamic>? get summaryResult => _summaryResult;

  /// Số lượt còn lại hôm nay; `null` = chưa có con số đáng tin.
  /// JSON số sang Dart có thể là `int` hoặc `double` nên ép qua `num`, không `as int`.
  int? get summaryRemaining {
    final raw = _usage?['summary_remaining'];
    return raw is num ? raw.toInt() : null;
  }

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
        return; // User cancelled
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
      // Ảnh gốc 12MP của camera có thể vượt trần 4MB của route `/ocr` (413) và
      // làm request chậm đi; 2048px vẫn đủ nét cho chữ và vẫn dưới mức Gemini
      // tự hạ cỡ (3072px), nên không mất độ chính xác.
      final XFile? image = await picker.pickImage(
        source: source,
        maxWidth: 2048,
        maxHeight: 2048,
        imageQuality: 85,
      );

      if (image == null) {
        return; // User cancelled
      }

      _isLoading = true;
      _errorMessage = null;
      _ocrRetryable = false;
      notifyListeners();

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
      _ocrRetryable = _isRetryable(e);
    } catch (e) {
      _errorMessage = 'Đã có lỗi xảy ra khi nhận diện văn bản từ ảnh.';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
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

  /// Chỉ lỗi tạm thời mới đáng bấm lại: chưa tới được server (mất mạng, timeout) hoặc
  /// server/AI quá tải (5xx). 400 — sai định dạng, ảnh quá to, không thấy chữ — và
  /// 429 hết lượt thì bấm lại chỉ thêm một lần chờ cho cùng kết quả.
  static bool _isRetryable(DioException e) {
    final int? status = e.response?.statusCode;
    if (status == null) return true;
    return status >= 500 && status < 600;
  }

  /// Đọc lượt còn lại của thiết bị để app không phải đoán 20/20 sau khi app bị tắt giữa ngày.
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
      final summary = data is Map ? data['summary'] : null;
      _usage = summary is Map
          ? <String, dynamic>{'summary_remaining': summary['remaining']}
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
      _errorMessage = _errorOf(
        e,
        offline: _aiOfflineMessage,
        fallback: 'Không thể tóm tắt văn bản.',
      );
    } catch (e) {
      _errorMessage = 'Đã có lỗi xảy ra khi tóm tắt.';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    textController.dispose();
    super.dispose();
  }
}
