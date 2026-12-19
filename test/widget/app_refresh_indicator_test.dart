import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:accounts_note/widgets/app_refresh_indicator.dart';

void main() {
  testWidgets('pulling to refresh gives a haptic tap, then refreshes', (
    tester,
  ) async {
    final haptics = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments as String);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    var refreshed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppRefreshIndicator(
            onRefresh: () async => refreshed++,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                for (final s in ['A', 'B', 'C', 'D'])
                  SizedBox(height: 200, child: Text(s)),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.fling(find.text('A'), const Offset(0, 300), 1000);
    await tester.pump();
    // The scroll, the indicator settling, and the refresh finishing.
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(seconds: 1));
    }

    expect(refreshed, 1);
    expect(haptics, ['HapticFeedbackType.mediumImpact']);
  });
}
