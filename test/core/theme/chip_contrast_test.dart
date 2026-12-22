import 'dart:math' as math;

import 'package:clean_gallery/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The text of a chip reads on its background, picked or not: until 1.2.1 a
/// picked one was white on yellow in the light theme.
void main() {
  double contrast(Color a, Color b) {
    final (x, y) = (a.computeLuminance(), b.computeLuminance());
    return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
  }

  for (final (name, theme) in [
    ('light', AppTheme.light()),
    ('dark', AppTheme.dark()),
  ]) {
    testWidgets('chips are readable in the $name theme', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Column(
              children: [
                for (final selected in [true, false]) ...[
                  ChoiceChip(
                    label: Text('choice $selected'),
                    selected: selected,
                    onSelected: (_) {},
                  ),
                  FilterChip(
                    label: Text('filter $selected'),
                    selected: selected,
                    onSelected: (_) {},
                  ),
                  InputChip(
                    label: Text('input $selected'),
                    selected: selected,
                    onPressed: () {},
                  ),
                ],
              ],
            ),
          ),
        ),
      );
      for (final kind in ['choice', 'filter', 'input']) {
        for (final selected in [true, false]) {
          final label = tester.element(find.text('$kind $selected'));
          expect(
            contrast(
              DefaultTextStyle.of(label).style.color!,
              selected
                  ? theme.colorScheme.primaryContainer
                  : theme.colorScheme.surface,
            ),
            greaterThan(4.5),
            reason: '$kind, picked: $selected',
          );
        }
      }
    });
  }
}
