import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitzone/app/theme/app_theme.dart';
import 'package:mitzone/features/home/presentation/widgets/home_profile_header.dart';
import 'package:mitzone/features/profile/data/local_cover_storage.dart';
import 'package:mitzone/features/profile/domain/user_profile.dart';
import 'package:mitzone/features/profile/presentation/widgets/profile_avatar.dart';

void main() {
  testWidgets(
    'compact Home header scales and exposes device-only cover controls',
    (tester) async {
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const profile = UserProfile(
        id: 'owner',
        displayName: 'Taylor Rivera',
        city: 'New York',
        bio: 'A fan of local music and weekend walks.',
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localCoverProvider(profile.id).overrideWith((_) async => null),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: const Scaffold(
              body: SingleChildScrollView(
                child: HomeProfileHeader(profile: profile),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ProfileAvatar), findsOneWidget);
      expect(find.text('Taylor Rivera'), findsOneWidget);
      expect(find.text('New York'), findsOneWidget);
      expect(find.text('Edit profile'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip('Edit cover photo'));
      await tester.pumpAndSettle();
      expect(find.text('Saved only on this device.'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Choose photo'),
        60,
        scrollable: find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.text('Choose photo'), findsOneWidget);
      expect(find.text('Remove cover photo'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
