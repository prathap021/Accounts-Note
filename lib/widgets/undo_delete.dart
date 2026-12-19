import 'package:material_ui/material_ui.dart';

import '../models/transaction_model.dart';
import '../providers/transaction_provider.dart';

/// How long "Deleted … · Undo" stays up. Shorter than the sync's delete
/// grace ([SyncManager.deleteGrace], 6 s), so Undo never races the cloud
/// delete.
const undoDeleteDuration = Duration(seconds: 5);

/// "Deleted … · Undo", with a ring counting down the seconds left; it hides
/// by itself when they run out.
///
/// Takes the [messenger] and [actions] resolved *before* the delete, not a
/// ref: the row that was swiped away (or its whole day section, when it was
/// the day's last entry) is gone by the time this runs, and so is its ref.
void showUndoDelete(
  ScaffoldMessengerState messenger,
  TransactionActionsNotifier actions,
  TransactionModel previous,
) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: undoDeleteDuration,
        // A snack bar with an action otherwise stays until it is dismissed.
        persist: false,
        content: Row(
          children: [
            const _Countdown(duration: undoDeleteDuration),
            const SizedBox(width: 12),
            Expanded(child: Text('Deleted ${previous.categoryName} entry')),
          ],
        ),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => actions.undoDelete(previous),
        ),
      ),
    );
}

/// A ring that empties over [duration], with the whole seconds left inside.
class _Countdown extends StatelessWidget {
  const _Countdown({required this.duration});

  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final color =
        Theme.of(context).snackBarTheme.contentTextStyle?.color ??
        Colors.white;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 1, end: 0),
      duration: duration,
      builder: (context, left, _) {
        final seconds = (left * duration.inSeconds).ceil();
        return SizedBox(
          key: const Key('undo-countdown'),
          width: 26,
          height: 26,
          child: Stack(
            alignment: Alignment.center,
            children: [
              CircularProgressIndicator(
                value: left,
                strokeWidth: 2.5,
                color: color,
                backgroundColor: color.withValues(alpha: 0.2),
              ),
              Text(
                '$seconds',
                style: TextStyle(
                  color: color,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
