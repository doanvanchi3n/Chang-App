import 'package:flutter/foundation.dart';

abstract final class AiApiConfig {
  static const baseUrl = String.fromEnvironment('AI_API_BASE_URL');

  static Uri demoEndpoint(String base, {bool allowHttp = kDebugMode}) {
    final uri = Uri.parse(base.trim());
    final parts = uri.host.split('.').map(int.tryParse).toList();
    final ipv4 =
        parts.length == 4 &&
        parts.every((n) => n != null && n >= 0 && n <= 255);
    final local =
        ipv4 &&
        (parts[0] == 127 ||
            parts[0] == 10 ||
            (parts[0] == 192 && parts[1] == 168) ||
            (parts[0] == 172 && parts[1]! >= 16 && parts[1]! <= 31));
    if (!allowHttp ||
        uri.scheme != 'http' ||
        !local ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      throw ArgumentError(
        'AI_API_BASE_URL cần là HTTP trên IP LAN của laptop, chỉ dùng với APK debug/demo.',
      );
    }
    return uri.replace(path: '/assistant/replies');
  }
}
