import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitzone/features/moments/data/moment_photos_repository.dart';
import 'package:mitzone/features/moments/data/moments_repository.dart';
import 'package:mitzone/features/moments/data/visitor_experiences.dart';
import 'package:mitzone/features/profile/data/staging_profile_media.dart';
import 'package:mitzone/features/profile/data/visitor_profile.dart';
import 'package:mitzone/features/profile/presentation/other_user_profile_screen.dart';

void main() {
  const target = (peer: null, username: 'example');
  const photo = (id: 'cover', revision: 'revision', isCover: true);
  final image = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAIAAAB7QOjdAAAAD0lEQVR4nGMwT2q5st4cAAlcAthBBiX6AAAAAElFTkSuQmCC',
  );
  final entry = (
    moment: (
      id: 'moment',
      kind: 'event',
      savedOn: DateTime(2026, 12, 9),
      presenceConfirmed: true,
      notes: (
        title: 'A shared experience',
        description: 'A visitor can read this.',
      ),
      visibility: MomentVisibility.allUsers,
    ),
    photos: (count: 1, cover: photo),
  );

  Widget app({required bool allowed, Future<Uint8List?>? galleryImage}) =>
      ProviderScope(
        overrides: [
          useStagingProfileMediaProvider.overrideWithValue(true),
          experienceSharingEnabledProvider.overrideWithValue(true),
          visitorProfileProvider.overrideWith((_, key) async {
            expect(key, target);
            return {
              'display_name': 'Example Peer',
              'peer_id': 'peer',
              'bio': 'Shared biography',
            };
          }),
          visitorExperiencesProvider.overrideWith((_, key) async {
            expect(key, (target, 0));
            return allowed ? [entry] : [];
          }),
          visitorExperiencePhotosProvider.overrideWith((_, key) async {
            expect(key, ('moment', target));
            return [photo];
          }),
          momentPhotoImageProvider.overrideWith((_, key) async {
            expect(key.visitor, target);
            return key.thumbnail ? image : galleryImage;
          }),
        ],
        child: const MaterialApp(
          home: OtherUserProfileScreen(username: 'example'),
        ),
      );

  testWidgets(
    'empty authorized results hide Experiences and leave the rest of the profile',
    (tester) async {
      await tester.pumpWidget(app(allowed: false));
      await tester.pumpAndSettle();
      expect(find.text('Experiences'), findsNothing);
      expect(find.text('Shared biography'), findsOneWidget);
      expect(find.text('Add Friend'), findsOneWidget);
    },
  );

  testWidgets(
    'Experiences reuse read-only cards and remove stale content when the gallery is denied',
    (tester) async {
      final full = Completer<Uint8List?>();
      await tester.pumpWidget(app(allowed: true, galleryImage: full.future));
      await tester.pumpAndSettle();
      expect(find.text('Experiences'), findsOneWidget);
      expect(find.text('A shared experience'), findsOneWidget);
      expect(find.text('Presence confirmed nearby'), findsOneWidget);
      expect(find.byTooltip('Edit personal notes'), findsNothing);
      expect(find.byTooltip('Delete Moment'), findsNothing);
      expect(find.text('All users'), findsNothing);
      final photoButton = find.text('1 photo').hitTestable();
      await tester.scrollUntilVisible(
        photoButton,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(photoButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.text('Moment photos'), findsOneWidget);
      expect(find.byTooltip('Photo options'), findsNothing);
      expect(find.text('Add photo'), findsNothing);
      full.complete(null);
      await tester.pumpAndSettle();
      expect(find.text('Photos unavailable'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('A shared experience'), findsNothing);
      expect(find.text('Experiences'), findsNothing);
      expect(find.text('Shared biography'), findsOneWidget);
    },
  );
}
