import 'package:flutter/material.dart';
import 'package:pisano_feedback_desktop_flutter_sdk/pisano_feedback_desktop_flutter_sdk.dart';

enum DialogHeaderStyle { none, title, imageAndTitle }

const String _headerTitle = 'We value your feedback';

PisanoDialogHeader? dialogHeader(DialogHeaderStyle style) {
  return switch (style) {
    DialogHeaderStyle.none => null,
    DialogHeaderStyle.title => const PisanoDialogHeader(title: _headerTitle),
    DialogHeaderStyle.imageAndTitle => const PisanoDialogHeader(
      title: _headerTitle,
      image: Icon(Icons.forum_rounded, size: 28),
      backgroundColor: Color(0xFF1F2A44),
    ),
  };
}
