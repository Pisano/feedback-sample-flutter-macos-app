import 'package:flutter/material.dart';

import 'feedback_demo_page.dart';

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Pisano Feedback Example',
      theme: ThemeData(colorSchemeSeed: Colors.indigo),
      home: const FeedbackDemoPage(),
    );
  }
}
