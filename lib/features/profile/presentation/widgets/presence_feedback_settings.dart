import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme/app_spacing.dart';
import '../../../../core/storage/storage_providers.dart';
import '../../../encounters/data/presence_feedback_preferences.dart';

class PresenceFeedbackSettings extends ConsumerStatefulWidget {
  const PresenceFeedbackSettings({super.key});

  @override
  ConsumerState<PresenceFeedbackSettings> createState() =>
      _PresenceFeedbackSettingsState();
}

class _PresenceFeedbackSettingsState
    extends ConsumerState<PresenceFeedbackSettings> {
  final pending = <PresenceFeedback>{};

  Future<void> _save(PresenceFeedback preference, bool value) async {
    setState(() => pending.add(preference));
    try {
      await ref
          .read(localStorageProvider)
          .setBool(preference.storageKey, value);
      if (mounted) {
        ref.invalidate(presenceFeedbackPreferenceProvider(preference));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save your Presence preference.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => pending.remove(preference));
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('Presence feedback', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: AppSpacing.sm),
      for (final (preference, label) in [
        (PresenceFeedback.sound, 'Presence sounds'),
        (PresenceFeedback.haptic, 'Activation haptics'),
      ])
        Builder(
          builder: (_) {
            final value = ref.watch(
              presenceFeedbackPreferenceProvider(preference),
            );
            return SwitchListTile(
              title: Text(label),
              subtitle: preference == PresenceFeedback.sound
                  ? const Text(
                      'Plays after confirmed activation, Resume, or Stop.',
                    )
                  : null,
              value: value.value ?? true,
              onChanged: !value.hasValue || pending.contains(preference)
                  ? null
                  : (enabled) => _save(preference, enabled),
            );
          },
        ),
    ],
  );
}
