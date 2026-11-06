import 'package:pisano_feedback_desktop_flutter_sdk/pisano_feedback_desktop_flutter_sdk.dart';

String dialogPositionLabel(PisanoDialogPosition position) {
  return switch (position) {
    PisanoDialogPosition.center => 'Center',
    PisanoDialogPosition.topLeft => 'Top left',
    PisanoDialogPosition.topCenter => 'Top center',
    PisanoDialogPosition.topRight => 'Top right',
    PisanoDialogPosition.centerLeft => 'Center left',
    PisanoDialogPosition.centerRight => 'Center right',
    PisanoDialogPosition.bottomLeft => 'Bottom left',
    PisanoDialogPosition.bottomCenter => 'Bottom center',
    PisanoDialogPosition.bottomRight => 'Bottom right',
  };
}
