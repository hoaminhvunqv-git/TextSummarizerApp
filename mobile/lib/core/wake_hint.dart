import 'dart:async';

import 'api_client.dart';

/// Bật cờ gợi ý "đang đánh thức máy chủ" khi một request treo lâu bất thường.
///
/// Ngây thơ bấm đồng hồ 8s cho mọi request sẽ nói sai: quiz ấm đã mất 17–29s, tóm
/// tắt ấm ~10s. Vì thế mốc lấy từ `ApiClient.wakeHintAfter`, chỉ 8s khi máy chủ vừa
/// nguội (SPEC 2.3), còn lại 25s.
class WakeHint {
  WakeHint(this._apiClient, this._onChanged);

  final ApiClient _apiClient;
  final void Function() _onChanged;

  Timer? _timer;
  bool _active = false;

  bool get active => _active;

  void start() {
    cancel();
    _active = false;
    _timer = Timer(_apiClient.wakeHintAfter, () {
      _active = true;
      _onChanged();
    });
  }

  /// Gọi trong `finally`: request đã về thì không còn gì để gợi ý.
  void stop() {
    cancel();
    _active = false;
  }

  void cancel() {
    _timer?.cancel();
    _timer = null;
  }
}
