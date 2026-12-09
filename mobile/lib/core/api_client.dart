import 'dart:async';
import 'package:dio/dio.dart';
import 'constants.dart';
import 'storage_service.dart';

class ApiClient {
  static final ApiClient _instance = ApiClient._internal();
  factory ApiClient() => _instance;

  late final Dio dio;
  final StorageService _storageService = StorageService();

  /// Lần nhận được phản hồi HTTP gần nhất (kể cả 4xx/5xx — server trả lỗi vẫn là
  /// server đang thức). `null` = từ khi mở app chưa có phản hồi nào.
  DateTime? _lastResponseAt;

  /// Cold start chỉ đáng ngờ khi máy chủ đã nguội từ vài phút: Render free ngủ sau
  /// ~15 phút không ai gọi, Neon auto-suspend sau ~5 phút. Không có mốc này thì mọi
  /// lần tạo quiz (17–29s khi ấm) cũng bị báo "đang đánh thức máy chủ" — nói sai
  /// nhiều lần thì người dùng sẽ không tin dòng đó nữa.
  bool get likelyColdStart =>
      _lastResponseAt == null ||
      DateTime.now().difference(_lastResponseAt!) >= const Duration(minutes: 5);

  /// Mốc bật dòng "Đang đánh thức máy chủ...": ngắn khi vừa ngủ dậy, dài khi ấm.
  Duration get wakeHintAfter =>
      likelyColdStart ? const Duration(seconds: 8) : const Duration(seconds: 25);

  ApiClient._internal() {
    dio = Dio(
      BaseOptions(
        baseUrl: AppConstants.defaultBaseUrl,
        connectTimeout: const Duration(seconds: 60),
        receiveTimeout: const Duration(seconds: 60),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
      ),
    );

    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          // Tự động gắn X-Device-ID và X-App-Version theo SPEC 1 & API.md
          final deviceId = await _storageService.getDeviceId();
          options.headers['X-Device-ID'] = deviceId;
          options.headers['X-App-Version'] = AppConstants.appVersion;

          return handler.next(options);
        },
        onResponse: (response, handler) {
          _lastResponseAt = DateTime.now();
          return handler.next(response);
        },
        onError: (DioException error, handler) {
          // Có response nghĩa là server còn sống, chỉ là request bị từ chối.
          if (error.response != null) _lastResponseAt = DateTime.now();
          // Chuẩn hóa thông điệp lỗi mạng/timeout
          return handler.next(error);
        },
      ),
    );
  }

  /// Thay đổi Base URL khi deploy Render hoặc test IP mạng nội bộ
  void updateBaseUrl(String newUrl) {
    dio.options.baseUrl = newUrl;
  }

  /// Gọi thử GET /health
  Future<bool> checkHealth() async {
    try {
      final response = await dio.get('/health');
      return response.statusCode == 200 && response.data['status'] == 'ok';
    } catch (_) {
      return false;
    }
  }

  /// Gọi thử GET /api/v1/config
  Future<Map<String, dynamic>?> getConfig() async {
    try {
      final response = await dio.get('/api/v1/config');
      if (response.statusCode == 200 && response.data['success'] == true) {
        return response.data['data'] as Map<String, dynamic>;
      }
      return null;
    } catch (_) {
      return null;
    }
  }
}
