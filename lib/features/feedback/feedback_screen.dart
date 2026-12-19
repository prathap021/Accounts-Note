import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/snackbar_helper.dart';
import '../../data/repositories/feedback_repository.dart';
import '../../providers/feedback_provider.dart';

/// Send a problem report or an idea from inside the app.
class FeedbackScreen extends ConsumerStatefulWidget {
  const FeedbackScreen({super.key});

  @override
  ConsumerState<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends ConsumerState<FeedbackScreen> {
  final _message = TextEditingController();
  FeedbackType _type = FeedbackType.bug;
  bool _includeEmail = true;
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    final result = await ref.read(feedbackSenderProvider)(
      type: _type,
      message: _message.text,
      includeEmail: _includeEmail,
    );
    if (!mounted) return;
    setState(() => _sending = false);
    result.when(
      success: (confirmed) {
        SnackbarHelper.showSuccess(
          context,
          confirmed
              ? 'Thank you! Your feedback was sent.'
              : 'Saved. It will be sent when you are back online.',
        );
        context.pop();
      },
      failure: (f) => setState(() => _error = f.userMessage),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Send feedback')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.gutter,
          AppSpacing.lg,
          AppSpacing.gutter,
          AppSpacing.xxl,
        ),
        children: [
          Text(
            'Tell us what went wrong, or what would make the app better.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Wrap(
            spacing: AppSpacing.sm,
            children: [
              for (final t in FeedbackType.values)
                ChoiceChip(
                  key: Key('feedback-type-${t.name}'),
                  label: Text(t.label),
                  selected: _type == t,
                  onSelected: _sending ? null : (_) => setState(() => _type = t),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          TextField(
            key: const Key('feedback-message'),
            controller: _message,
            enabled: !_sending,
            minLines: 5,
            maxLines: 10,
            maxLength: FeedbackRepository.maxLength,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: 'Write your message',
              errorText: _error,
            ),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
          SwitchListTile(
            key: const Key('feedback-email'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Include my email'),
            subtitle: const Text('So we can reply to you'),
            value: _includeEmail,
            onChanged: _sending ? null : (v) => setState(() => _includeEmail = v),
          ),
          const SizedBox(height: AppSpacing.md),
          FilledButton(
            key: const Key('feedback-send'),
            onPressed: _sending ? null : _send,
            child: _sending
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Send'),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'We also send the app version and your phone type, to help us '
            'find the problem. Your entries are never included.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
