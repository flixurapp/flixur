import "dart:js_interop";

@JS("alert")
external void _jsAlert(JSString text);

/// Shows a browser alert dialog via `window.alert`.
Future<void> showFatalAlert({
  required String title,
  required String message,
}) async => _jsAlert((title.isEmpty ? message : "$title: $message").toJS);
