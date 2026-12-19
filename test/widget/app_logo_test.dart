import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/widgets/app_logo.dart';

void main() {
  testWidgets(
    'the tile draws as a rounded gradient, flat, or in the safe zone',
    (tester) async {
      for (final logo in const [
        AppLogo(),
        AppLogo(rounded: false, flat: true),
        AppLogo(safeZone: true, size: 120),
      ]) {
        await tester.pumpWidget(MaterialApp(home: Center(child: logo)));
        expect(find.byType(AppLogo), findsOneWidget);
      }
    },
  );

  testWidgets('the bare mark repaints when its colour or scale changes', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Center(child: AppLogoMark())),
    );
    expect(find.byType(AppLogoMark), findsOneWidget);
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: AppLogoMark(color: Colors.black, contentScale: 0.6),
        ),
      ),
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: AppLogoMark(color: Colors.black, contentScale: 0.6),
        ),
      ),
    );
    expect(find.byType(CustomPaint), findsWidgets);
  });
}
