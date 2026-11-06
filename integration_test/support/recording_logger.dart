import 'package:pisano_feedback_desktop_flutter_sdk/pisano_feedback_desktop_flutter_sdk.dart';

final class RecordingLogger implements PisanoLogger {
  final List<String> messages = [];

  @override
  void log(PisanoLogLevel level, String message) {
    messages.add(message);
  }

  int count(String message) => messages.where((m) => m == message).length;

  bool mentions(String text) => messages.any((m) => m.contains(text));
}
