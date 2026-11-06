import 'package:flutter/foundation.dart';
import 'package:pisano_feedback_desktop_flutter_sdk/pisano_feedback_desktop_flutter_sdk.dart';

import 'stage_survey.dart';

const String _code = String.fromEnvironment('PISANO_CODE');
const String _macosApplicationId = String.fromEnvironment(
  'PISANO_MACOS_APPLICATION_ID',
);
const String _macosAccessKey = String.fromEnvironment(
  'PISANO_MACOS_ACCESS_KEY',
);
const String _windowsApplicationId = String.fromEnvironment(
  'PISANO_WINDOWS_APPLICATION_ID',
);
const String _windowsAccessKey = String.fromEnvironment(
  'PISANO_WINDOWS_ACCESS_KEY',
);
const String _windowsBundleId = String.fromEnvironment(
  'PISANO_WINDOWS_BUNDLE_ID',
);

PisanoApiConfig? stageApiConfig(TargetPlatform platform) {
  final (String applicationId, String accessKey) = switch (platform) {
    TargetPlatform.macOS => (_macosApplicationId, _macosAccessKey),
    TargetPlatform.windows => (_windowsApplicationId, _windowsAccessKey),
    _ => ('', ''),
  };
  if (_code.isEmpty || applicationId.isEmpty || accessKey.isEmpty) {
    return null;
  }
  return PisanoApiConfig(
    apiUrl: stageApiUrl,
    applicationId: applicationId,
    accessKey: accessKey,
    code: _code,
    windowsBundleId: _windowsBundleId.isEmpty ? null : _windowsBundleId,
  );
}
