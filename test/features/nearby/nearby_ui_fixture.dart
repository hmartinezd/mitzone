import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mitzone/app/router/app_routes.dart';
import 'package:mitzone/app/theme/app_theme.dart';
import 'package:mitzone/core/auth/auth_providers.dart';
import 'package:mitzone/features/connections/data/connection_providers.dart';
import 'package:mitzone/features/connections/domain/connection_request.dart';
import 'package:mitzone/features/encounters/data/encounter_providers.dart';
import 'package:mitzone/features/navigation/presentation/main_navigation_shell.dart';
import 'package:mitzone/features/nearby/data/add_friends_repository.dart';
import 'package:mitzone/features/nearby/data/nearby_activity.dart';
import 'package:mitzone/features/nearby/presentation/nearby_screen.dart';
import 'package:mitzone/features/notifications/domain/local_notification.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const fixtureToken = '01111111-2222-4333-8444-555555555555';

class NearbyUiFixture implements NearbyActivityActions {
  NearbyUiFixture({this.nativeLinks = false});

  final bool nativeLinks;
  final updates = StreamController<List<LocalNotification>>.broadcast();
  List<LocalNotification> unread = [];
  final claimed = <String>{};
  bool delivered = false;
  late final router = GoRouter(
    initialLocation: '/fixture/home',
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => MainNavigationShell(navigationShell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/fixture/home',
                builder: (_, _) => Center(
                  child: FilledButton(
                    onPressed: deliver,
                    child: const Text('Deliver test request'),
                  ),
                ),
              ),
            ],
          ),
          _placeholder('/fixture/explore'),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.nearby,
                builder: (_, state) => NearbyScreen(
                  section: state.uri.queryParameters['section'],
                  token: parseProfileLink(
                    Uri.tryParse(state.uri.queryParameters['profile'] ?? ''),
                  ),
                ),
              ),
            ],
          ),
          _placeholder('/fixture/groups'),
          _placeholder('/fixture/profile'),
        ],
      ),
    ],
  );

  StatefulShellBranch _placeholder(String path) => StatefulShellBranch(
    routes: [GoRoute(path: path, builder: (_, _) => const SizedBox.shrink())],
  );

  @override
  String get currentUserId => 'fixture-user';

  void deliver() {
    delivered = true;
    unread = [
      LocalNotification(
        id: 'fixture-alert',
        type: LocalNotificationType.connectionRequest,
        userId: currentUserId,
        timestamp: DateTime.now(),
        entityId: 'fixture-request',
        destination: AppRoutes.nearby,
      ),
    ];
    updates.add(unread);
  }

  @override
  Future<bool> claim(LocalNotification item) async => claimed.add(item.id);

  @override
  Future<void> review(List<String> ids, String type) async {
    if (type != 'connectionRequest') return;
    unread = unread.where((item) => !ids.contains(item.id)).toList();
    updates.add(unread);
  }

  Widget app() => ProviderScope(
    overrides: [
      productionModeProvider.overrideWithValue(false),
      profileLinkEventsProvider.overrideWithValue(
        nativeLinks ? AppLinks() : null,
      ),
      addFriendsRepositoryProvider.overrideWithValue(_FixtureFriends()),
      nearbyActivityActionsProvider.overrideWithValue(this),
      nearbyActivityProvider.overrideWith(
        (_) => Stream.multi((listener) {
          listener.add(unread);
          final subscription = updates.stream.listen(listener.add);
          listener.onCancel = subscription.cancel;
        }),
      ),
      encountersForCurrentUserProvider.overrideWith((_) async => []),
      incomingConnectionRequestsProvider.overrideWith(
        (_) async => [
          if (delivered)
            ConnectionRequest(
              id: 'fixture-request',
              senderUserId: 'fixture-friend',
              recipientUserId: currentUserId,
              encounterId: null,
              createdAt: DateTime.now(),
              status: ConnectionRequestStatus.pending,
            ),
        ],
      ),
    ],
    child: MaterialApp.router(
      theme: AppTheme.lightTheme,
      routerConfig: router,
      debugShowCheckedModeBanner: false,
    ),
  );

  void dispose() {
    router.dispose();
    unawaited(updates.close());
  }
}

class _FixtureFriends extends AddFriendsRepository {
  _FixtureFriends()
    : super(
        SupabaseClient(
          'http://127.0.0.1:9',
          'fixture-only',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
      );

  @override
  Future<FriendHandle> ownHandle() async =>
      (username: 'fixture_owner', shareToken: fixtureToken, discoverable: true);

  @override
  Future<FriendSearchResult?> find({String? username, String? token}) async =>
      username == 'fixture_friend' || token == fixtureToken
      ? (username: 'fixture_friend', displayName: 'Fixture Friend')
      : null;

  @override
  Future<String> requestSender(String id) async => 'Fixture Friend';
}

void main() => runApp(NearbyUiFixture(nativeLinks: true).app());
