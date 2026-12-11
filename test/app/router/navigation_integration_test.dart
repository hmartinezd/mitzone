import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitzone/app/router/app_router.dart';
import 'package:mitzone/app/router/app_routes.dart';
import 'package:mitzone/core/identity/app_identity.dart';
import 'package:mitzone/core/identity/identity_gateway.dart';
import 'package:mitzone/core/identity/identity_providers.dart';
import 'package:mitzone/core/config/app_config.dart';
import 'package:mitzone/core/config/app_environment.dart';
import 'package:mitzone/core/providers/core_providers.dart';
import 'package:mitzone/features/foundation/presentation/entry_failure_screen.dart';
import 'package:mitzone/features/onboarding/data/onboarding_providers.dart';
import 'package:mitzone/features/onboarding/data/onboarding_status_store.dart';
import 'package:mitzone/features/onboarding/presentation/onboarding_screen.dart';
import 'package:mitzone/features/profile/domain/user_profile.dart';
import 'package:mitzone/features/profile/data/profile_providers.dart';
import 'package:mitzone/features/profile/data/profile_repository.dart';
import 'package:mitzone/features/splash/presentation/splash_screen.dart';
import 'package:mitzone/features/home/presentation/home_screen.dart';
import 'package:mitzone/core/storage/storage_providers.dart';

import '../../support/memory_local_storage.dart';

import 'package:mitzone/features/events/presentation/events_screen.dart';
import 'package:mitzone/features/explore/presentation/explore_screen.dart';
import 'package:mitzone/features/nearby/presentation/nearby_screen.dart';
import 'package:mitzone/features/groups/presentation/groups_screen.dart';
import 'package:mitzone/features/matches/presentation/matches_screen.dart';
import 'package:mitzone/features/chat/presentation/chat_screen.dart';
import 'package:mitzone/features/profile/presentation/profile_screen.dart';
import 'package:mitzone/features/navigation/presentation/main_navigation_shell.dart';
import 'package:mitzone/features/connections/data/connection_providers.dart';
import 'package:mitzone/features/connections/domain/connection_request.dart';

class MockOnboardingStore implements OnboardingStatusStore {
  bool completed = false;
  @override
  Future<bool> isCompleted() async => completed;
  @override
  Future<void> markCompleted() async => completed = true;
}

class MockIdentityGateway implements IdentityGateway {
  bool shouldFail = false;
  @override
  Future<AppIdentity> ensureIdentity() async {
    if (shouldFail) throw Exception('Failure');
    return const AppIdentity(
      id: 'test-id',
      type: AppIdentityType.localDevelopment,
    );
  }

  @override
  Future<AppIdentity?> getExistingIdentity() async => null;
}

class MockProfileRepository implements ProfileRepository {
  UserProfile? profile;
  @override
  Future<UserProfile?> getProfile(String identityId) async => profile;
  @override
  Future<UserProfile> saveMinimumProfile({
    required String identityId,
    required String displayName,
    String? avatarUri,
  }) async {
    final newProfile = UserProfile(
      id: identityId,
      displayName: displayName,
      avatarUri: avatarUri,
    );
    profile = newProfile;
    return newProfile;
  }

  @override
  Future<UserProfile> saveProfile(UserProfile p) async {
    profile = p;
    return p;
  }
}

void main() {
  late MockOnboardingStore onboardingStore;
  late MockIdentityGateway identityGateway;
  late MockProfileRepository profileRepo;

  setUp(() {
    onboardingStore = MockOnboardingStore();
    identityGateway = MockIdentityGateway();
    profileRepo = MockProfileRepository();
  });

  Widget createTestWidget({
    String? initialLocation,
    List<ConnectionRequest> Function()? readIncomingRequests,
  }) {
    return ProviderScope(
      overrides: [
        localStorageProvider.overrideWithValue(MemoryLocalStorage()),
        appConfigProvider.overrideWithValue(
          AppConfig.validated(env: AppEnvironment.local),
        ),
        onboardingStatusStoreProvider.overrideWithValue(onboardingStore),
        identityGatewayProvider.overrideWithValue(identityGateway),
        profileRepositoryProvider.overrideWithValue(profileRepo),
        if (readIncomingRequests != null)
          incomingConnectionRequestsProvider.overrideWith(
            (ref) async => readIncomingRequests(),
          ),
        if (initialLocation != null)
          routerInitialLocationProvider.overrideWithValue(initialLocation),
      ],
      child: Consumer(
        builder: (context, ref, _) {
          final router = ref.watch(routerProvider);
          return MaterialApp.router(routerConfig: router);
        },
      ),
    );
  }

  group('Navigation Integration', () {
    testWidgets(
      'returning to Nearby refreshes incoming requests without restarting',
      (tester) async {
        var reads = 0;
        var requests = <ConnectionRequest>[];
        profileRepo.profile = const UserProfile(
          id: 'test-id',
          displayName: 'Test Owner',
        );
        await tester.pumpWidget(
          createTestWidget(
            initialLocation: AppRoutes.matches,
            readIncomingRequests: () {
              reads++;
              return requests;
            },
          ),
        );
        await tester.pumpAndSettle();
        // Shared Moments is the default section and does not read Requests.
        expect(reads, 0);
        await tester.tap(find.widgetWithText(ChoiceChip, 'Requests'));
        await tester.pumpAndSettle();
        expect(find.text('No incoming requests'), findsOneWidget);
        final initialReads = reads;
        expect(initialReads, greaterThan(0));
        await tester.tap(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text('Profile'),
          ),
        );
        await tester.pumpAndSettle();
        expect(reads, initialReads);
        requests = [
          ConnectionRequest(
            id: 'new-request',
            senderUserId: 'peer',
            recipientUserId: 'test-id',
            encounterId: null,
            createdAt: DateTime.utc(2026, 12, 10),
            status: ConnectionRequestStatus.pending,
          ),
        ];
        await tester.tap(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text('Nearby'),
          ),
        );
        await tester.pumpAndSettle();
        expect(reads, greaterThan(initialReads));
        expect(find.text('Accept'), findsOneWidget);
        final refreshed = reads;
        requests = [];
        await tester.tap(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text('Nearby'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ChoiceChip, 'Requests'));
        await tester.pumpAndSettle();
        expect(reads, greaterThan(refreshed));
        expect(find.text('No incoming requests'), findsOneWidget);
        expect(
          tester
              .widget<NavigationBar>(find.byType(NavigationBar))
              .selectedIndex,
          2,
        );
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets('Splash -> Onboarding when not completed', (tester) async {
      onboardingStore.completed = false;
      await tester.pumpWidget(createTestWidget());

      expect(find.byType(SplashScreen), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      expect(find.byType(OnboardingScreen), findsOneWidget);
    });

    testWidgets('Splash -> Entry Failure without authentication', (
      tester,
    ) async {
      onboardingStore.completed = true;
      profileRepo.profile = null;
      await tester.pumpWidget(createTestWidget());

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      expect(find.byType(EntryFailureScreen), findsOneWidget);
    });

    testWidgets('Splash fails closed even when a local profile exists', (
      tester,
    ) async {
      onboardingStore.completed = true;
      profileRepo.profile = const UserProfile(id: 'id', displayName: 'User');
      await tester.pumpWidget(createTestWidget());

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      expect(find.byType(EntryFailureScreen), findsOneWidget);
      expect(find.byType(MainNavigationShell), findsNothing);
    });

    testWidgets('Splash -> Entry Failure on critical error', (tester) async {
      onboardingStore.completed = true;
      identityGateway.shouldFail = true;
      await tester.pumpWidget(createTestWidget());

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      expect(find.byType(EntryFailureScreen), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('Entry Failure "Try again" returns to Splash', (tester) async {
      onboardingStore.completed = true;
      identityGateway.shouldFail = true;

      await tester.pumpWidget(createTestWidget());
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      expect(find.byType(EntryFailureScreen), findsOneWidget);

      await tester.tap(find.text('Try again'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(SplashScreen), findsOneWidget);

      // Clear splash timers
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('Main Navigation tabs work', (tester) async {
      onboardingStore.completed = true;
      profileRepo.profile = const UserProfile(id: 'id', displayName: 'User');
      await tester.pumpWidget(
        createTestWidget(initialLocation: AppRoutes.home),
      );
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      expect(find.byType(HomeScreen), findsOneWidget);

      final navBar = find.byType(NavigationBar);

      // Tap Events
      await tester.tap(
        find.descendant(of: navBar, matching: find.text('Explore')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ExploreScreen), findsOneWidget);

      // Tap Matches
      await tester.tap(
        find.descendant(of: navBar, matching: find.text('Nearby')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(MatchesScreen), findsOneWidget);

      expect(
        find.descendant(of: navBar, matching: find.text('Groups')),
        findsNothing,
      );

      // Tap Profile
      await tester.tap(
        find.descendant(of: navBar, matching: find.text('Profile')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ProfileScreen), findsOneWidget);
      expect(find.text('User'), findsOneWidget);
    });

    group('Direct Route Tests', () {
      for (final route in [
        AppRoutes.explore,
        AppRoutes.nearby,
        AppRoutes.groups,
      ]) {
        testWidgets('Canonical destination $route opens the correct branch', (
          tester,
        ) async {
          profileRepo.profile = const UserProfile(
            id: 'test-id',
            displayName: 'Test Owner',
          );
          await tester.pumpWidget(createTestWidget(initialLocation: route));
          await tester.pumpAndSettle();
          expect(
            find.byType(
              route == AppRoutes.explore
                  ? ExploreScreen
                  : route == AppRoutes.nearby
                  ? NearbyScreen
                  : GroupsScreen,
            ),
            findsOneWidget,
          );
          if (route != AppRoutes.groups) {
            expect(
              tester
                  .widget<NavigationBar>(find.byType(NavigationBar))
                  .selectedIndex,
              route == AppRoutes.explore ? 1 : 2,
            );
          } else {
            expect(find.byType(NavigationBar), findsNothing);
          }
          if (route == AppRoutes.groups) {
            expect(find.text('Groups are not available yet'), findsOneWidget);
          }
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('Directly access /app/home', (tester) async {
        onboardingStore.completed = true;
        profileRepo.profile = const UserProfile(id: 'id', displayName: 'User');
        await tester.pumpWidget(
          createTestWidget(initialLocation: AppRoutes.home),
        );
        await tester.pumpAndSettle();

        expect(find.byType(HomeScreen), findsOneWidget);
        expect(find.byType(MainNavigationShell), findsOneWidget);

        final navBar = tester.widget<NavigationBar>(find.byType(NavigationBar));
        expect(navBar.selectedIndex, 0);
      });

      testWidgets('Directly access /app/events', (tester) async {
        onboardingStore.completed = true;
        profileRepo.profile = const UserProfile(id: 'id', displayName: 'User');
        await tester.pumpWidget(
          createTestWidget(initialLocation: AppRoutes.events),
        );
        await tester.pumpAndSettle();

        expect(find.byType(EventsScreen), findsOneWidget);
        expect(find.byType(MainNavigationShell), findsOneWidget);

        final navBar = tester.widget<NavigationBar>(find.byType(NavigationBar));
        expect(navBar.selectedIndex, 1);
      });

      testWidgets('Directly access /app/matches', (tester) async {
        onboardingStore.completed = true;
        profileRepo.profile = const UserProfile(id: 'id', displayName: 'User');
        await tester.pumpWidget(
          createTestWidget(initialLocation: AppRoutes.matches),
        );
        await tester.pumpAndSettle();

        expect(find.byType(MatchesScreen), findsOneWidget);
        expect(find.byType(MainNavigationShell), findsOneWidget);

        final navBar = tester.widget<NavigationBar>(find.byType(NavigationBar));
        expect(navBar.selectedIndex, 2);
      });

      testWidgets('Directly access /app/chat', (tester) async {
        onboardingStore.completed = true;
        profileRepo.profile = const UserProfile(id: 'id', displayName: 'User');
        await tester.pumpWidget(
          createTestWidget(initialLocation: AppRoutes.chat),
        );
        await tester.pumpAndSettle();

        expect(find.byType(ChatScreen), findsOneWidget);
        expect(find.byType(MainNavigationShell), findsNothing);

        expect(find.byType(NavigationBar), findsNothing);
      });

      testWidgets('Directly access /app/profile', (tester) async {
        onboardingStore.completed = true;
        profileRepo.profile = const UserProfile(id: 'id', displayName: 'User');
        await tester.pumpWidget(
          createTestWidget(initialLocation: AppRoutes.profile),
        );
        await tester.pumpAndSettle();

        expect(find.byType(ProfileScreen), findsOneWidget);
        expect(find.byType(MainNavigationShell), findsOneWidget);

        final navBar = tester.widget<NavigationBar>(find.byType(NavigationBar));
        expect(navBar.selectedIndex, 3);
      });
    });

    group('Responsive and Text Scaling', () {
      testWidgets('Navigation works at 320x480', (tester) async {
        tester.view.physicalSize = const Size(320, 480);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        onboardingStore.completed = true;
        profileRepo.profile = const UserProfile(id: 'id', displayName: 'User');
        await tester.pumpWidget(
          createTestWidget(initialLocation: AppRoutes.home),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(NavigationBar), findsOneWidget);

        // Verify only selected label is shown at narrow width (rule < 360)
        final navBar = tester.widget<NavigationBar>(find.byType(NavigationBar));
        expect(
          navBar.labelBehavior,
          NavigationDestinationLabelBehavior.onlyShowSelected,
        );

        final navBarFinder = find.byType(NavigationBar);
        expect(
          find.descendant(of: navBarFinder, matching: find.text('Home')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: navBarFinder, matching: find.text('Explore')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: navBarFinder, matching: find.text('Nearby')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: navBarFinder, matching: find.text('Groups')),
          findsNothing,
        );
        expect(
          find.descendant(of: navBarFinder, matching: find.text('Profile')),
          findsOneWidget,
        );
      });

      testWidgets('Navigation works at 414x896', (tester) async {
        tester.view.physicalSize = const Size(414, 896);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        onboardingStore.completed = true;
        profileRepo.profile = const UserProfile(id: 'id', displayName: 'User');
        await tester.pumpWidget(
          createTestWidget(initialLocation: AppRoutes.home),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(NavigationBar), findsOneWidget);

        final navBarFinder = find.byType(NavigationBar);
        expect(
          find.descendant(of: navBarFinder, matching: find.text('Home')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: navBarFinder, matching: find.text('Explore')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: navBarFinder, matching: find.text('Nearby')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: navBarFinder, matching: find.text('Groups')),
          findsNothing,
        );
        expect(
          find.descendant(of: navBarFinder, matching: find.text('Profile')),
          findsOneWidget,
        );
      });

      testWidgets('Navigation works at 896x414 (Landscape)', (tester) async {
        tester.view.physicalSize = const Size(896, 414);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        onboardingStore.completed = true;
        profileRepo.profile = const UserProfile(id: 'id', displayName: 'User');
        await tester.pumpWidget(
          createTestWidget(initialLocation: AppRoutes.home),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(NavigationBar), findsOneWidget);

        final navBarFinder = find.byType(NavigationBar);
        expect(
          find.descendant(of: navBarFinder, matching: find.text('Home')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: navBarFinder, matching: find.text('Explore')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: navBarFinder, matching: find.text('Nearby')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: navBarFinder, matching: find.text('Groups')),
          findsNothing,
        );
        expect(
          find.descendant(of: navBarFinder, matching: find.text('Profile')),
          findsOneWidget,
        );
      });

      testWidgets('Navigation works at 1024x768 (Tablet)', (tester) async {
        tester.view.physicalSize = const Size(1024, 768);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        onboardingStore.completed = true;
        profileRepo.profile = const UserProfile(id: 'id', displayName: 'User');
        await tester.pumpWidget(
          createTestWidget(initialLocation: AppRoutes.home),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(NavigationBar), findsOneWidget);

        final navBarFinder = find.byType(NavigationBar);
        expect(
          find.descendant(of: navBarFinder, matching: find.text('Home')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: navBarFinder, matching: find.text('Explore')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: navBarFinder, matching: find.text('Nearby')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: navBarFinder, matching: find.text('Groups')),
          findsNothing,
        );
        expect(
          find.descendant(of: navBarFinder, matching: find.text('Profile')),
          findsOneWidget,
        );
      });

      testWidgets('Navigation works with 2.0 text scaling', (tester) async {
        onboardingStore.completed = true;
        profileRepo.profile = const UserProfile(id: 'id', displayName: 'User');

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
            child: createTestWidget(initialLocation: AppRoutes.home),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(MainNavigationShell), findsOneWidget);
        expect(find.byType(NavigationBar), findsOneWidget);

        final navBar = tester.widget<NavigationBar>(find.byType(NavigationBar));
        expect(navBar.selectedIndex, 0);

        final navBarFinder = find.byType(NavigationBar);
        expect(
          find.descendant(of: navBarFinder, matching: find.text('Home')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: navBarFinder, matching: find.text('Explore')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: navBarFinder, matching: find.text('Nearby')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: navBarFinder, matching: find.text('Groups')),
          findsNothing,
        );
        expect(
          find.descendant(of: navBarFinder, matching: find.text('Profile')),
          findsOneWidget,
        );
      });
    });

    testWidgets('Branch state is preserved', (tester) async {
      // Force a small viewport to ensure content overflows and scrolling is possible
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      onboardingStore.completed = true;
      profileRepo.profile = const UserProfile(id: 'id', displayName: 'User');
      await tester.pumpWidget(
        createTestWidget(initialLocation: AppRoutes.events),
      );
      await tester.pumpAndSettle();

      // EventsScreen content should be scrollable via SingleChildScrollView in MitzonePageBody
      final scrollableFinder = find.byType(Scrollable).first;

      // Scroll down significantly
      await tester.drag(scrollableFinder, const Offset(0, -300));
      await tester.pump();

      // Get current scroll offset
      final scrollPosition = tester
          .state<ScrollableState>(scrollableFinder)
          .position;
      final initialOffset = scrollPosition.pixels;
      expect(initialOffset, greaterThan(0));

      // Switch to Home
      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);

      // Return to Events
      await tester.tap(find.text('Explore'));
      await tester.pumpAndSettle();
      expect(find.byType(EventsScreen), findsOneWidget);

      // Verify scroll offset is preserved
      final newScrollPosition = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      expect(newScrollPosition.pixels, initialOffset);
    });
  });
}
