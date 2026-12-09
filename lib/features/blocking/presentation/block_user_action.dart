import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/identity/current_user_provider.dart';
import '../../connections/data/connection_providers.dart';
import '../../encounters/data/encounter_providers.dart';
import '../../nearby/data/nearby_activity.dart';
import '../data/block_providers.dart';

class BlockUserAction extends ConsumerStatefulWidget {
  const BlockUserAction({required this.userId, this.onBlocked, super.key});
  final VoidCallback? onBlocked;
  final String userId;
  @override
  ConsumerState<BlockUserAction> createState() => _BlockUserActionState();
}

class _BlockUserActionState extends ConsumerState<BlockUserAction> {
  bool busy = false;
  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: busy ? null : _block,
    child: const Text('Block user'),
  );
  Future<void> _block() async {
    final ok =
        await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Block user?'),
            content: const Text(
              'Blocking prevents future interaction with this person.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Block'),
              ),
            ],
          ),
        ) ??
        false;
    if (!ok || !mounted) return;
    setState(() => busy = true);
    try {
      final blockerUserId = await ref.read(currentUserIdProvider.future);
      await ref
          .read(blockRepositoryProvider)
          .block(blockerUserId: blockerUserId, blockedUserId: widget.userId);
      ref.invalidate(blockedUsersProvider);
      ref.invalidate(encountersForCurrentUserProvider);
      ref.invalidate(connectionsProvider);
      ref.invalidate(relationshipProvider);
      ref.invalidate(nearbyActivityProvider);
      if (mounted) widget.onBlocked?.call();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('This user could not be blocked.')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}
