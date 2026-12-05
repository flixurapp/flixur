import "package:flutter_platform_alert/flutter_platform_alert.dart";

/// Shows a native OS alert dialog.
Future<void> showFatalAlert({required String title, required String message}) =>
    FlutterPlatformAlert.showAlert(
      windowTitle: title,
      text: message,
      iconStyle: .error,
    );
