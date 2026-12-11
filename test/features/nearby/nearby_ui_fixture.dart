import 'package:mitzone/features/profile/data/staging_profile_media.dart';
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
import 'package:mitzone/core/identity/current_user_provider.dart';
import 'package:mitzone/features/connections/domain/connection.dart';
import 'package:mitzone/features/connections/domain/connection_repository.dart';
import 'package:mitzone/features/encounters/data/encounter_resolvers.dart';
import 'package:mitzone/features/encounters/domain/encounter.dart';
import 'package:mitzone/features/profile/data/visitor_profile.dart';
import 'package:mitzone/features/profile/domain/public_profile.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const fixtureToken = '01111111-2222-4333-8444-555555555555';

class NearbyUiFixture implements NearbyActivityActions {
  NearbyUiFixture({this.nativeLinks = false, this.visitorProfiles = false});

  final bool visitorProfiles;
  final visited = <VisitorTarget>[];
  final moment = Encounter(
    id: 'fixture-moment',
    currentUserId: 'fixture-user',
    otherUserId: 'fixture-friend',
    eventId: 'cell:fixture',
    overlapStart: DateTime.utc(2026, 12, 9, 9),
    overlapEnd: DateTime.utc(2026, 12, 9, 9, 6),
  );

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
      useStagingProfileMediaProvider.overrideWithValue(visitorProfiles),
      if (visitorProfiles) ...[
        visitorProfileProvider.overrideWith((ref, target) async {
          visited.add(target);
          return {
            'display_name': 'Visitor profile fixture',
            'peer_id': 'fixture-friend',
          };
        }),
        currentUserIdProvider.overrideWithValue(AsyncData(currentUserId)),
        connectionsProvider.overrideWith(
          (ref) async => [
            Connection(
              id: 'fixture-connection',
              userAId: currentUserId,
              userBId: 'fixture-friend',
              encounterId: moment.id,
              connectedAt: moment.overlapEnd,
            ),
          ],
        ),
        encounterProfileProvider.overrideWith(
          (ref, id) async => PublicProfile(
            id: id,
            displayName: id == currentUserId
                ? 'Fixture Owner'
                : 'Fixture Friend',
          ),
        ),
        encounterEventProvider.overrideWith((ref, id) => null),
        relationshipProvider(
          moment,
        ).overrideWith((ref) async => RelationshipState.none),
      ],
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
      encountersForCurrentUserProvider.overrideWith(
        (_) async => visitorProfiles ? [moment] : [],
      ),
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
