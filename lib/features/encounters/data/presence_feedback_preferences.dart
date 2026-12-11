import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/storage_providers.dart';

enum PresenceFeedback {
  sound('presence_feedback.sound'),
  haptic('presence_feedback.haptic');

  const PresenceFeedback(this.storageKey);
  final String storageKey;
}

final presenceFeedbackPreferenceProvider = FutureProvider.autoDispose
    .family<bool, PresenceFeedback>((ref, preference) async {
      final storage = ref.watch(localStorageProvider);
      return await storage.getBool(preference.storageKey) ?? true;
    });
