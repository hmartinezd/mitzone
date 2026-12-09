import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/identity/current_user_provider.dart';
import '../../../shared/widgets/mitzone_card.dart';
import '../../../shared/widgets/mitzone_empty_state.dart';
import '../../chat/data/chat_providers.dart';
import '../../blocking/presentation/block_user_action.dart';
import '../../connections/data/connection_providers.dart';
import '../../connections/domain/connection.dart';
import '../../connections/domain/connection_request.dart';
import '../../encounters/data/encounter_providers.dart';
import 'add_friends_panel.dart';
import '../../encounters/data/encounter_resolvers.dart';
import '../../matches/presentation/matches_screen.dart';
import '../../navigation/presentation/feature_destination_header.dart';
import '../../profile/presentation/widgets/profile_avatar.dart';

class NearbyScreen extends StatelessWidget {
  const NearbyScreen({
    this.showConnections = false,
    this.section,
    this.token,
    super.key,
  });

  final bool showConnections;
  final String? section;
  final String? token;

  @override
  Widget build(BuildContext context) {
    final selected = showConnections ? 'connections' : section ?? 'moments';
    final sections = {
      'moments': 'Shared moments',
      'requests': 'Requests',
      'connections': 'Connections',
      'friends': 'Add Friends',
    };
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          const FeatureDestinationHeader(
            title: 'Nearby',
            subtitle:
                'Shared experiences, requests and people you chose to connect with.',
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final entry in sections.entries)
                  ChoiceChip(
                    label: Text(entry.value),
                    selected: selected == entry.key,
                    onSelected: (_) =>
                        context.go('${AppRoutes.nearby}?section=${entry.key}'),
                  ),
              ],
            ),
          ),
          Expanded(
            child: switch (selected) {
              'connections' => _ConnectionsPanel(
                onViewSharedMoments: () => context.go(AppRoutes.nearby),
              ),
              'requests' => const _IncomingRequestsPanel(),
              'friends' => AddFriendsPanel(key: ValueKey(token), token: token),
              _ => const MatchesScreen(showRequests: false),
            },
          ),
        ],
      ),
    );
  }
}

class _IncomingRequestsPanel extends ConsumerWidget {
  const _IncomingRequestsPanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final encounters = ref.watch(encountersForCurrentUserProvider);
    return ref
        .watch(incomingConnectionRequestsProvider)
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => Center(
            child: TextButton(
              onPressed: () =>
                  ref.invalidate(incomingConnectionRequestsProvider),
              child: const Text('Requests could not be loaded. Retry'),
            ),
          ),
          data: (requests) {
            final moments = encounters.value ?? [];
            final items = requests
                .where(
                  (request) =>
                      request.status == ConnectionRequestStatus.pending &&
                      (request.isDirect ||
                          moments.any(
                            (moment) => moment.id == request.encounterId,
                          )),
                )
                .toList();
            if (items.isEmpty &&
                (encounters.isLoading || encounters.hasError)) {
              return Center(
                child: encounters.hasError
                    ? TextButton(
                        onPressed: () =>
                            ref.invalidate(encountersForCurrentUserProvider),
                        child: const Text(
                          'Requests could not be loaded. Retry',
                        ),
                      )
                    : const CircularProgressIndicator(),
              );
            }
            if (items.isEmpty) {
              return const MitzoneEmptyState(
                title: 'No incoming requests',
                message:
                    'New requests will appear here for you to accept or decline.',
                icon: Icons.person_add_alt_1_outlined,
              );
            }
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                ConnectionRequestsSection(requests: items, encounters: moments),
              ],
            );
          },
        );
  }
}

class _ConnectionsPanel extends ConsumerWidget {
  const _ConnectionsPanel({required this.onViewSharedMoments});
  final VoidCallback onViewSharedMoments;
  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(connectionsProvider)
      .when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Your connections could not be loaded.'),
                TextButton(
                  onPressed: () => ref.invalidate(connectionsProvider),
                  child: const Text('Try again'),
                ),
              ],
            ),
          ),
        ),
        data: (items) => items.isEmpty
            ? MitzoneEmptyState(
                title: 'No connections yet',
                message:
                    'Your mutual connections will appear here. Review shared moments to choose who to connect with.',
                icon: Icons.people_outline,
                primaryAction: TextButton(
                  onPressed: onViewSharedMoments,
                  child: const Text('Review shared moments'),
                ),
              )
            : ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (_, index) =>
                    _ConnectionCard(connection: items[index]),
              ),
      );
}

class _ConnectionCard extends ConsumerStatefulWidget {
  const _ConnectionCard({required this.connection});
  final Connection connection;
  @override
  ConsumerState<_ConnectionCard> createState() => _ConnectionCardState();
}

class _ConnectionCardState extends ConsumerState<_ConnectionCard> {
  bool opening = false;
  Future<void> message(String userId) async {
    if (opening) return;
    setState(() => opening = true);
    try {
      final conversation = await ref
          .read(chatRepositoryProvider)
          .getOrCreateConversation(
            connectionId: widget.connection.id,
            userId: userId,
          );
      ref.invalidate(chatConversationsProvider);
      if (mounted) {
        context.push('${AppRoutes.chat}/${conversation.id}');
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'This conversation is unavailable. Please try again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => opening = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => ref
      .watch(currentUserIdProvider)
      .when(
        loading: () => const Card(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Text('Loading connection…'),
          ),
        ),
        error: (_, _) => const Card(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Text('Sign in to view this connection.'),
          ),
        ),
        data: (userId) {
          final otherId = widget.connection.userAId == userId
              ? widget.connection.userBId
              : widget.connection.userAId;
          final profile = ref.watch(encounterProfileProvider(otherId));
          final name = profile.value?.displayName ?? 'Connection';
          return MitzoneCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    ProfileAvatar(
                      displayName: name,
                      avatarUri: profile.value?.avatarUri,
                      radius: 24,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        name,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  profile.hasError
                      ? 'Profile details are unavailable.'
                      : widget.connection.isDirect
                      ? 'Direct connection'
                      : 'You both chose to connect.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: opening ? null : () => message(userId),
                  icon: const Icon(Icons.chat_bubble_outline),
                  label: Text(opening ? 'Opening…' : 'Message'),
                ),
                if (widget.connection.isDirect)
                  BlockUserAction(userId: otherId),
              ],
            ),
          );
        },
      );
}
