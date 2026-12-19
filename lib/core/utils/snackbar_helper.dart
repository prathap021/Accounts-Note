import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'app_log.dart';

class SnackbarHelper {
  static void showSuccess(BuildContext context, String message) {
    _show(context, message, AppColors.income, Icons.check_circle_rounded);
  }

  /// A neutral note, for something that is not a failure, such as the user
  /// backing out of a sign-in.
  static void showInfo(BuildContext context, String message) {
    _show(
      context,
      message,
      Theme.of(context).colorScheme.inverseSurface,
      Icons.info_outline_rounded,
    );
  }

  static void showError(BuildContext context, String message) {
    // What the user was told, next to the underlying error in the log.
    appLog('Error shown to the user: $message');
    _show(context, message, AppColors.expense, Icons.error_rounded);
  }

  static void _show(
    BuildContext context,
    String message,
    Color color,
    IconData icon,
  ) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(icon, color: Colors.white, size: 20),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        backgroundColor: color,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
  }
}
