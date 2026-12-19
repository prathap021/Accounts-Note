import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/core/theme/app_theme.dart';

/// Chip labels must always have a colour. The theme once gave chips a
/// state-dependent TextStyle, which chips don't resolve: every label came out
/// with no colour and showed white on the light chips in the filter and form
/// sheets, so the category names could not be read.
void main() {
  for (final dark in [false, true]) {
    testWidgets('chip labels in a sheet are readable (dark: $dark)', (
      tester,
    ) async {
      final theme = dark ? AppTheme.dark() : AppTheme.light();
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  builder: (_) => Wrap(
                    children: [
                      ChoiceChip(
                        label: const Text('Bills'),
                        selected: false,
                        onSelected: (_) {},
                      ),
                      ChoiceChip(
                        label: const Text('All'),
                        selected: true,
                        onSelected: (_) {},
                      ),
                      ActionChip(
                        label: const Text('Full amount'),
                        onPressed: () {},
                      ),
                    ],
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      TextStyle? styleOf(String text) =>
          tester.renderObject<RenderParagraph>(find.text(text)).text.style;
      final scheme = theme.colorScheme;

      expect(styleOf('Bills')?.color, scheme.onSurface);
      expect(styleOf('All')?.color, scheme.primary,
          reason: 'the selected chip reads in the accent colour');
      expect(styleOf('Full amount')?.color, scheme.onSurface);
      expect(styleOf('Bills')?.fontWeight, FontWeight.w700);
    });
  }
}
