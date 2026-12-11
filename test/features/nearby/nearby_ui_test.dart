import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitzone/app/router/app_routes.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'nearby_ui_fixture.dart';

void main() {
  for (final section in ['friends', 'connections', 'requests', 'moments']) {
    testWidgets('$section opens the unified visitor profile', (tester) async {
      final fixture = NearbyUiFixture(visitorProfiles: true)..deliver();
      await tester.pumpWidget(fixture.app());
      fixture.router.go(
        Uri(
          path: AppRoutes.nearby,
          queryParameters: {
            'section': section,
            if (section == 'friends')
              'profile': 'mitzone://profile/$fixtureToken',
          },
        ).toString(),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fixture Friend'));
      await tester.pumpAndSettle();
      expect(find.text('Visitor profile fixture'), findsOneWidget);
      expect(
        fixture.visited.single.peer,
        section == 'friends' ? null : 'fixture-friend',
      );
      expect(
        fixture.visited.single.username,
        section == 'friends' ? 'fixture_friend' : null,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      fixture.dispose();
    });
  }

  testWidgets('new request updates the badge, alerts once and opens Requests', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final fixture = NearbyUiFixture();
    await tester.pumpWidget(fixture.app());
    await tester.pumpAndSettle();
    expect(find.text('1'), findsNothing);
    await tester.tap(find.text('Deliver test request'));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);
    expect(find.text('You have a new connection request.'), findsOneWidget);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Direct connection request'), findsOneWidget);
    expect(find.text('1'), findsNothing);
    expect(fixture.claimed, {'fixture-alert'});
    await tester.pumpWidget(const SizedBox.shrink());
    fixture.dispose();
  });

  testWidgets(
    'HTTPS profile link opens Add Friends with the matching profile',
    (tester) async {
      final fixture = NearbyUiFixture();
      await tester.pumpWidget(fixture.app());
      final uri = Uri(
        path: AppRoutes.nearby,
        queryParameters: {
          'section': 'friends',
          'profile': 'https://venkoi.com/mitzone/profile/$fixtureToken',
        },
      );
      fixture.router.go(uri.toString());
      await tester.pumpAndSettle();
      expect(find.text('Fixture Friend'), findsOneWidget);
      expect(find.text('Send connection request'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byType(QrImageView),
        140,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byType(QrImageView), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      fixture.dispose();
    },
  );
}
