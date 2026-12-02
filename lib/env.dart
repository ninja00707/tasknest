import 'dart:html' as html;

class Env {
  static bool? _isLiveOverride;

  /// Local `flutter run -d web-server` talks to the dev backend directly.
  /// Any other hostname (the deployed HTTPS site) uses same-origin `/api`
  /// and `/socket.io`, so no rebuild is needed when switching environments.
  static bool get isLive {
    if (_isLiveOverride != null) return _isLiveOverride!;
    final host = html.window.location.hostname;
    return host != 'localhost' && host != '127.0.0.1';
  }

  static set isLive(bool value) => _isLiveOverride = value;

  /// Override this if your IIS hostname (e.g. "loop") doesn't resolve on clients.
  /// Set to e.g. 'http://10.100.0.23:82' to force a fixed IP for WebSocket.
  static String? socketHostOverride;

  static String get baseUrl {
    if (isLive) {
      return '/api/';
    } else {
      return 'http://localhost:5050/api/';
    }
  }

  static String get socketUrl {
    if (isLive) {
      if (socketHostOverride != null) return socketHostOverride!;
      return '';
    } else {
      return 'http://localhost:5050';
    }
  }
}
