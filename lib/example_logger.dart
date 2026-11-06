import 'dart:async';

import 'package:pisano_feedback_desktop_flutter_sdk/pisano_feedback_desktop_flutter_sdk.dart';

final class ExampleLogger implements PisanoLogger {
  const ExampleLogger({required this.onLine});

  final void Function(String line) onLine;

  @override
  void log(PisanoLogLevel level, String message) {
    scheduleMicrotask(() => onLine('sdk ${level.name} $message'));
  }
}
