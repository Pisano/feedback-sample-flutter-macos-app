import 'package:flutter/material.dart';

class EventLogView extends StatelessWidget {
  const EventLogView({required this.entries, super.key});

  final List<String> entries;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: entries.isEmpty
          ? Center(
              child: Text(
                'No events yet',
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: entries.length,
              itemBuilder: (BuildContext context, int index) {
                return SelectableText(
                  entries[index],
                  style: const TextStyle(fontFamily: 'Menlo'),
                );
              },
            ),
    );
  }
}
