import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/auth/auth_providers.dart';
import '../../connections/data/connection_providers.dart';
import '../../connections/domain/connection_request.dart';
import '../../nearby/data/add_friends_repository.dart';
import '../../nearby/data/nearby_activity.dart';
import '../../notifications/data/notification_providers.dart';
import '../../notifications/data/push_lifecycle_provider.dart';
import '../../notifications/domain/local_notification.dart';
import '../../encounters/data/encounter_providers.dart';
import '../../chat/data/chat_providers.dart';

/// The primary navigation shell for the application, providing the bottom navigation bar.
class MainNavigationShell extends ConsumerStatefulWidget {
  const MainNavigationShell({required this.navigationShell, super.key});

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<MainNavigationShell> createState() =>
      _MainNavigationShellState();
}

class _MainNavigationShellState extends ConsumerState<MainNavigationShell>
    with WidgetsBindingObserver {
  late int _lastBranchIndex;
  StreamSubscription<Uri>? _links;
  Set<String> _lastActivityIds = {};
  bool _handlingActivity = false;
  bool _reviewing = false;

  Future<void> _markReviewed(
    String section,
    List<LocalNotification> activity,
  ) async {
    if (!_foreground ||
        _reviewing ||
        _visibleSection(GoRouter.of(context)) != section) {
      return;
    }
    final actions = ref.read(nearbyActivityActionsProvider);
    final user = actions?.currentUserId;
    if (actions == null || user == null) return;
    final encounterIds = ref
        .read(encountersForCurrentUserProvider)
        .asData
        ?.value
        .map((item) => item.id)
        .toSet();
    final requestIds = section == 'requests'
        ? ref
              .read(incomingConnectionRequestsProvider)
              .asData
              ?.value
              .where(
                (item) =>
                    item.status == ConnectionRequestStatus.pending &&
                    (item.isDirect ||
                        (encounterIds?.contains(item.encounterId) ?? false)),
              )
              .map((item) => item.id)
              .toSet()
        : null;
    final reviewed = section == 'moments' ? encounterIds : requestIds;
    final ids = [
      for (final item in activity)
        if (item.userId == user &&
            item.nearbySection == section &&
            (reviewed?.contains(item.entityId) ?? false))
          item.id,
    ];
    if (ids.isEmpty) return;
    _reviewing = true;
    try {
      await actions.review(
        ids,
        section == 'moments' ? 'encounter' : 'connectionRequest',
      );
      if (mounted && actions.currentUserId == user) {
        ref.invalidate(nearbyActivityProvider);
        ref.invalidate(notificationsProvider);
      }
    } catch (_) {
      // Keep unread state and retry on the next event or fallback read.
    } finally {
      _reviewing = false;
    }
  }

  bool get _foreground =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  void _openProfileLink(Uri? uri) {
    if (!mounted || uri == null || parseProfileLink(uri) == null) return;
    context.go(
      Uri(
        path: AppRoutes.nearby,
        queryParameters: {'section': 'friends', 'profile': uri.toString()},
      ).toString(),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(nearbyActivityProvider);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_links?.cancel());
    super.dispose();
  }

  String? _visibleSection(GoRouter router) {
    final uri = router.routerDelegate.currentConfiguration.uri;
    if (uri.path == AppRoutes.matches) return 'moments';
    if (uri.path != AppRoutes.nearby) return null;
    return uri.queryParameters['section'] ?? 'moments';
  }

  Future<void> _showNearbyAlert(List<LocalNotification> activity) async {
    if (!_foreground || _handlingActivity) return;
    final actions = ref.read(nearbyActivityActionsProvider);
    if (actions == null) return;
    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.of(context);
    _handlingActivity = true;
    try {
      // Only toast new rows. Older unread activity stays in the badge.
      final cutoff = DateTime.now().subtract(const Duration(minutes: 2));
      for (final item in activity) {
        if (item.foregroundClaimed ||
            item.timestamp.isBefore(cutoff) ||
            item.nearbySection == _visibleSection(router)) {
          continue;
        }
        if (!mounted || !_foreground || actions.currentUserId != item.userId) {
          return;
        }
        final claimed = await actions.claim(item);
        if (!mounted || !_foreground || actions.currentUserId != item.userId) {
          return;
        }
        if (claimed != true || item.nearbySection == _visibleSection(router)) {
          continue;
        }
        final encounter = item.isEncounter;
        // Await dismissal so separate arrivals cannot create a stack of alerts.
        await messenger
            .showSnackBar(
              SnackBar(
                behavior: SnackBarBehavior.floating,
                content: Text(
                  encounter
                      ? "A new shared moment!\nYou've crossed paths with someone. Discover your new encounter in Nearby."
                      : 'You have a new connection request.',
                ),
                action: SnackBarAction(
                  label: 'Open',
                  onPressed: () => router.go(
                    '${AppRoutes.nearby}?section=${item.nearbySection}',
                  ),
                ),
              ),
            )
            .closed;
      }
    } catch (_) {
      // A missing migration or connection failure must not interrupt navigation.
    } finally {
      _handlingActivity = false;
    }
  }

  @override
  void initState() {
    super.initState();
    _lastBranchIndex = widget.navigationShell.currentIndex;
    WidgetsBinding.instance.addObserver(this);
    final links = ref.read(profileLinkEventsProvider);
    if (links != null) {
      _links = links.uriLinkStream.listen(
        _openProfileLink,
        onError: (Object _) {},
      );
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        try {
          _openProfileLink(await links.getInitialLink());
        } catch (_) {
          // Unsupported link delivery leaves normal navigation available.
        }
      });
    }
  }

  // These are authorized repository reads only. Discovery/location, presence
  // activation and all mutation controllers are intentionally untouched.
  void _refreshSocial(int index) {
    if (index == 0 || index == 2) {
      ref.invalidate(encountersForCurrentUserProvider);
      ref.invalidate(incomingConnectionRequestsProvider);
      ref.invalidate(relationshipProvider);
    }
    if (index == 0 || index == 2) {
      ref.invalidate(connectionsProvider);

      ref.invalidate(chatConversationsProvider);
    }
  }

  // Groups remains deep-linkable, but is not a primary destination until usable.
  static const _visibleBranches = [0, 1, 2, 4];

  void _onTap(int destinationIndex) {
    final index = _visibleBranches[destinationIndex];
    if (index == widget.navigationShell.currentIndex) {
      _refreshSocial(index);
    }
    widget.navigationShell.goBranch(
      index,
      // When tapping the current tab again, we return to the root of that branch.
      initialLocation: index == widget.navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context) {
    final pendingPush = ref.watch(pendingPushProvider);
    if (pendingPush != null && ref.watch(productionModeProvider)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || ref.read(pendingPushProvider) != pendingPush) return;
        ref.read(pendingPushProvider.notifier).set(null);
        if (Supabase.instance.client.auth.currentUser?.id ==
            pendingPush.userId) {
          GoRouter.of(context).go(pendingPush.route);
        }
      });
    }
    final currentIndex = widget.navigationShell.currentIndex;
    final activity = ref.watch(nearbyActivityProvider).asData?.value ?? [];
    final badgeLabel = nearbyBadgeLabel(activity.length);
    final section = _visibleSection(GoRouter.of(context));
    if (activity.isNotEmpty &&
        (section == 'moments' || section == 'requests')) {
      ref.watch(encountersForCurrentUserProvider);
      if (section == 'requests') ref.watch(incomingConnectionRequestsProvider);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_markReviewed(section!, activity));
      });
    }
    ref.listen(nearbyActivityProvider, (_, next) {
      final items = next.asData?.value;
      if (items == null) return;
      final ids = items.map((item) => item.id).toSet();
      final changed =
          ids.length != _lastActivityIds.length ||
          !ids.containsAll(_lastActivityIds);
      _lastActivityIds = ids;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (changed) {
          ref.invalidate(encountersForCurrentUserProvider);
          ref.invalidate(incomingConnectionRequestsProvider);
          ref.invalidate(relationshipProvider);
          ref.invalidate(connectionsProvider);
          ref.invalidate(notificationsProvider);
        }
        unawaited(_showNearbyAlert(items));
      });
    });
    if (currentIndex != _lastBranchIndex) {
      _lastBranchIndex = currentIndex;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.navigationShell.currentIndex == currentIndex) {
          _refreshSocial(currentIndex);
        }
      });
    }
    // Use a responsive strategy for labels on narrow devices.
    // At very narrow widths, only show the selected label.
    final bool isNarrow = MediaQuery.sizeOf(context).width < 360;

    return Scaffold(
      body: widget.navigationShell,
      bottomNavigationBar: currentIndex == 3
          ? null
          : NavigationBar(
              height:
                  80 +
                  (MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0) -
                          1) *
                      24,
              elevation: 0,
              indicatorShape: const StadiumBorder(),
              selectedIndex: _visibleBranches.indexOf(currentIndex),
              onDestinationSelected: _onTap,
              labelBehavior: isNarrow
                  ? NavigationDestinationLabelBehavior.onlyShowSelected
                  : NavigationDestinationLabelBehavior.alwaysShow,
              destinations: [
                const NavigationDestination(
                  icon: Icon(Icons.home_outlined),
                  label: 'Home',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.explore_outlined),
                  label: 'Explore',
                ),
                NavigationDestination(
                  icon: Badge(
                    isLabelVisible: badgeLabel != null,
                    label: badgeLabel == null ? null : Text(badgeLabel),
                    child: const Icon(Icons.people_outline),
                  ),
                  label: 'Nearby',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.person_outline),
                  label: 'Profile',
                ),
              ],
            ),
    );
  }
}
