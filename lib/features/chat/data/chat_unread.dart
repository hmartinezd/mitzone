import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/auth/auth_providers.dart';
import 'chat_providers.dart';

String? messageBadgeLabel(int count) => switch (count) {
  <= 0 => null,
  > 9 => '9+',
  _ => '$count',
};

final unreadChatCountProvider = StreamProvider.autoDispose<int?>((ref) {
  if (!const bool.fromEnvironment('ENABLE_STAGING_CHAT_UNREAD')) {
    return Stream.value(null);
  }
  final user = ref.watch(authSessionProvider).asData?.value?.user.id;
  if (user == null) return Stream.value(null);
  final client = Supabase.instance.client;
  final stream = StreamController<int?>();
  var loading = false;
  var pending = false;

  Future<void> refresh() async {
    if (!ref.mounted) return;
    if (loading) {
      pending = true;
      return;
    }
    loading = true;
    try {
      final count = await client.rpc<int>('count_unread_chat_messages');
      if (ref.mounted) stream.add(count);
    } on PostgrestException catch (error, stack) {
      if (!ref.mounted) return;
      if (error.code == 'PGRST202' || error.code == '42883') {
        stream.add(
          null,
        ); // The installed client also supports pre-migration Staging.
      } else {
        stream.addError(error, stack);
      }
    } catch (error, stack) {
      if (ref.mounted) stream.addError(error, stack);
    } finally {
      loading = false;
      if (pending && ref.mounted) {
        pending = false;
        unawaited(refresh());
      }
    }
  }

  final channel = client.channel('unread-chat:$user')
    ..onPostgresChanges(
      event: PostgresChangeEvent.all,
      schema: 'public',
      table: 'notifications',
      filter: PostgresChangeFilter(
        type: PostgresChangeFilterType.eq,
        column: 'recipient_user_id',
        value: user,
      ),
      callback: (change) {
        if (!ref.mounted || change.newRecord['type'] != 'newMessage') return;
        final conversation = change.newRecord['entity_id'];
        if (change.eventType == PostgresChangeEvent.insert &&
            conversation is String) {
          ref.invalidate(chatConversationsProvider);
          ref.invalidate(chatMessagesProvider(conversation));
        }
        unawaited(refresh());
      },
    )
    ..onSystemEvents((event) {
      if (event is Map && event['status'] == 'ok') unawaited(refresh());
    })
    ..subscribe((_, _) => unawaited(refresh()));

  // Reconcile missed changes and conversation access after connectivity loss.
  final timer = Timer.periodic(const Duration(seconds: 20), (_) => refresh());
  unawaited(refresh());
  ref.onDispose(() {
    timer.cancel();
    unawaited(client.removeChannel(channel));
    unawaited(stream.close());
  });
  return stream.stream;
});
