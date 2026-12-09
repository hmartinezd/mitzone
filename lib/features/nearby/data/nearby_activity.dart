import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/auth/auth_providers.dart';
import '../../../core/identity/current_user_provider.dart';
import '../../notifications/data/supabase_notification_repository.dart';
import '../../notifications/domain/local_notification.dart';

extension NearbyNotification on LocalNotification {
  bool get isEncounter => type == LocalNotificationType.encounter;
  String get nearbySection => isEncounter ? 'moments' : 'requests';
}

String? nearbyBadgeLabel(int count) => switch (count) {
  <= 0 => null,
  > 9 => '9+',
  _ => '$count',
};

final profileLinkEventsProvider = Provider<AppLinks?>(
  (ref) => ref.watch(productionModeProvider) ? AppLinks() : null,
);

abstract interface class NearbyActivityActions {
  String? get currentUserId;
  Future<bool> claim(LocalNotification item);
  Future<void> review(List<String> ids, String type);
}

final nearbyActivityActionsProvider = Provider<NearbyActivityActions?>(
  (ref) => ref.watch(productionModeProvider)
      ? _SupabaseNearbyActivityActions(Supabase.instance.client)
      : null,
);

class _SupabaseNearbyActivityActions implements NearbyActivityActions {
  const _SupabaseNearbyActivityActions(this.client);
  final SupabaseClient client;

  @override
  String? get currentUserId => client.auth.currentUser?.id;

  @override
  Future<bool> claim(LocalNotification item) async =>
      await client.rpc(
        'claim_nearby_notification',
        params: {'p_id': item.id, 'p_type': item.type.name},
      ) ==
      true;

  @override
  Future<void> review(List<String> ids, String type) async {
    await client.rpc(
      'review_nearby_notifications',
      params: {'p_ids': ids, 'p_type': type},
    );
  }
}

final nearbyActivityProvider =
    StreamProvider.autoDispose<List<LocalNotification>>((ref) {
      if (!ref.watch(productionModeProvider)) return Stream.value([]);
      final user = ref.watch(currentUserIdProvider).asData?.value;
      if (user == null) return Stream.value([]);
      final client = Supabase.instance.client;
      final repository = SupabaseNotificationRepository(client);
      final stream = StreamController<List<LocalNotification>>();
      var running = false;
      var pending = false;
      var disposed = false;

      Future<void> refresh() async {
        if (disposed) return;
        if (running) {
          pending = true;
          return;
        }
        running = true;
        try {
          final items = await repository.getUnreadNearby(user);
          if (disposed) return;
          stream.add(items);
        } catch (error, stack) {
          if (!disposed) stream.addError(error, stack);
        } finally {
          running = false;
          if (pending && !disposed) {
            pending = false;
            unawaited(refresh());
          }
        }
      }

      final channel = client.channel('nearby-notifications:$user');
      for (final table in ['notifications', 'encounter_alerts']) {
        for (final event in [
          PostgresChangeEvent.insert,
          PostgresChangeEvent.update,
        ]) {
          channel.onPostgresChanges(
            event: event,
            schema: 'public',
            table: table,
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'recipient_user_id',
              value: user,
            ),
            callback: (_) => unawaited(refresh()),
          );
        }
      }
      // The join reply precedes logical replication setup on the server.
      // Refresh again when replication is ready to cover the join gap.
      channel.onSystemEvents((payload) {
        if (payload is Map && payload['status'] == 'ok') unawaited(refresh());
      });
      channel.subscribe((_, _) => unawaited(refresh()));
      // Also recheck expiration, blocking, and changes made while disconnected.
      final timer = Timer.periodic(
        const Duration(seconds: 20),
        (_) => refresh(),
      );
      unawaited(refresh());
      ref.onDispose(() {
        disposed = true;
        timer.cancel();
        unawaited(client.removeChannel(channel));
        unawaited(stream.close());
      });
      return stream.stream;
    });
