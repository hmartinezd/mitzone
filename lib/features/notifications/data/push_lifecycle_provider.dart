import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/auth/auth_providers.dart';
import 'device_token_providers.dart';
import 'push_notification_service.dart';
import 'notification_providers.dart';
import '../../nearby/data/nearby_activity.dart';

typedef PendingPush = ({String userId, String route});

final pendingPushProvider = NotifierProvider<PendingPushNotifier, PendingPush?>(
  PendingPushNotifier.new,
);

class PendingPushNotifier extends Notifier<PendingPush?> {
  @override
  PendingPush? build() => null;
  void set(PendingPush? destination) => state = destination;
}

final pushLifecycleProvider = Provider<PushNotificationService?>((ref) {
  final userId = ref.watch(
    authSessionProvider.select((session) => session.value?.user.id),
  );
  if (userId == null) return null;
  final repository = ref.watch(deviceTokenRepositoryProvider);
  if (repository == null) return null;
  final service = PushNotificationService(repository, userId);
  service.onForeground = () async {
    if (!ref.mounted) return;
    ref.invalidate(notificationsProvider);
    ref.invalidate(nearbyActivityProvider);
  };
  service.onTap = (data) async {
    final route = PushNotificationService.route(data);
    if (route != null && ref.mounted) {
      ref.read(pendingPushProvider.notifier).set((
        userId: userId,
        route: route,
      ));
    }
  };
  unawaited(service.start());
  ref.onDispose(() => unawaited(service.dispose()));
  return service;
});
