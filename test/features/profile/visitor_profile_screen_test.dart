import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitzone/features/profile/data/staging_profile_media.dart';
import 'package:mitzone/features/profile/data/visitor_profile.dart';
import 'package:mitzone/features/profile/presentation/widgets/visitor_identity_button.dart';

void main() {
  for (final (action, relationship) in <(String, Map<String, Object>)>[
    ('Add Friend', {}),
    ('Pending', {'pending': true}),
    ('Accept', {'pending': true, 'incoming_id': 'request'}),
    ('Message', {'connection_id': 'connection'}),
  ]) {
    testWidgets('read-only visitor profile displays $action', (tester) async {
      final targets = <VisitorTarget>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            useStagingProfileMediaProvider.overrideWithValue(true),
            visitorProfileProvider.overrideWith((ref, target) async {
              targets.add(target);
              return {
                'display_name': 'Example Peer',
                'peer_id': 'peer',
                'username': 'example',
                'bio': 'Shared biography',
                'interests': ['Reading'],
                'common_interests': ['Reading'],
                ...relationship,
              };
            }),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: VisitorIdentityButton(
                name: 'Example Peer',
                username: 'example',
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Example Peer'));
      await tester.pumpAndSettle();
      expect(targets, [(peer: null, username: 'example')]);
      expect(find.text('Shared biography'), findsOneWidget);
      expect(find.text('Interests in common'), findsOneWidget);
      expect(find.text(action), findsOneWidget);
      expect(find.text('Edit profile'), findsNothing);
      expect(find.bySemanticsLabel('Cover photo options'), findsNothing);
      if (action == 'Message') expect(find.text('Connected'), findsOneWidget);
    });
  }

  testWidgets('avatar opens the same screen, including the denied state', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          useStagingProfileMediaProvider.overrideWithValue(true),
          visitorProfileProvider.overrideWith((ref, target) async {
            expect(target, (peer: 'peer', username: null));
            return null;
          }),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: VisitorIdentityButton(name: 'Peer', peer: 'peer'),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(CircleAvatar));
    await tester.pumpAndSettle();
    expect(find.text('Profile unavailable'), findsOneWidget);
    expect(find.text('Message'), findsNothing);
  });
}
