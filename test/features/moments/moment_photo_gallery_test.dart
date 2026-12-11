import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitzone/features/moments/data/moment_photos_repository.dart';
import 'package:mitzone/features/moments/data/moments_repository.dart';
import 'package:mitzone/features/moments/presentation/moment_photo_gallery.dart';
import 'package:mitzone/features/moments/presentation/my_moments_screen.dart';
import 'package:mitzone/features/profile/data/avatar_picker.dart';

MomentPhoto photo(int id, {bool cover = false, String revision = 'original'}) =>
    (id: '$id', revision: revision, isCover: cover);

class _Gallery implements MomentPhotosRepository {
  var photos = [photo(1, cover: true), photo(2)];
  final calls = <(MomentPhotoAction, String?, int?)>[];

  @override
  Future<void> change(
    String moment,
    MomentPhotoAction action, {
    String? photo,
    File? source,
    int? direction,
  }) async {
    expect(moment, 'saved-moment');
    calls.add((action, photo, direction));
    if (source != null) expect(source.path, '/fixture/photo.png');
    switch (action) {
      case MomentPhotoAction.add:
        photos = [...photos, _addedPhoto];
      case MomentPhotoAction.replace:
        photos = [
          for (final entry in photos)
            if (entry.id == photo)
              (id: entry.id, revision: 'replacement', isCover: entry.isCover)
            else
              entry,
        ];
      case MomentPhotoAction.remove:
        photos = photos.where((entry) => entry.id != photo).toList();
      case MomentPhotoAction.move:
        final old = photos.indexWhere((entry) => entry.id == photo);
        final entry = photos.removeAt(old);
        photos.insert(old + direction!, entry);
      case MomentPhotoAction.cover:
        photos = [
          for (final entry in photos)
            (
              id: entry.id,
              revision: entry.revision,
              isCover: entry.id == photo,
            ),
        ];
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _addedPhoto = photo(3);

class _Picker implements AvatarPicker {
  @override
  Future<PickedAvatar?> pickFromGallery() async =>
      const PickedAvatar(path: '/fixture/photo.png', name: 'photo.png');
}

Widget _app(_Gallery gallery, Widget screen) => ProviderScope(
  overrides: [
    momentPhotosRepositoryProvider.overrideWithValue(gallery),
    momentPhotoPickerProvider.overrideWithValue(_Picker()),
    momentPhotosProvider.overrideWith((_, _) => gallery.photos),
    momentPhotoImageProvider.overrideWith((_, _) async => null),
    myMomentsEnabledProvider.overrideWithValue(true),
    momentPhotosEnabledProvider.overrideWithValue(true),
    momentPhotoSummariesProvider.overrideWith(
      (_, _) async => {
        'saved-moment': (
          count: gallery.photos.length,
          cover: gallery.photos.first,
        ),
      },
    ),
    momentsProvider.overrideWith(
      (_) async => [
        (
          id: 'saved-moment',
          kind: 'event',
          savedOn: DateTime(2026, 12, 9),
          presenceConfirmed: true,
          visibility: MomentVisibility.onlyMe,
          notes: (title: 'My diary entry', description: null),
        ),
      ],
    ),
  ],
  child: MaterialApp(home: screen),
);

void main() {
  testWidgets(
    'history shows a cover and count, and gallery supports swipe and editing',
    (tester) async {
      final gallery = _Gallery();
      await tester.pumpWidget(_app(gallery, const MyMomentsScreen()));
      await tester.pumpAndSettle();
      expect(find.text('2 photos'), findsOneWidget);
      expect(
        tester.widget<MomentPhotoView>(find.byType(MomentPhotoView)).thumbnail,
        isTrue,
      );
      await tester.tap(find.text('2 photos'));
      await tester.pumpAndSettle();
      expect(find.text('1 of 2'), findsOneWidget);
      await tester.drag(find.byType(PageView), const Offset(-600, 0));
      await tester.pumpAndSettle();
      expect(find.text('2 of 2'), findsOneWidget);

      Future<void> action(String label) async {
        await tester.tap(find.byTooltip('Photo options'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      await action('Use as cover');
      expect(gallery.calls.last, (MomentPhotoAction.cover, '2', null));
      await action('Replace photo');
      expect(gallery.calls.last, (MomentPhotoAction.replace, '2', null));
      await tester.tap(find.byTooltip('Move photo earlier'));
      await tester.pumpAndSettle();
      expect(gallery.calls.last, (MomentPhotoAction.move, '2', -1));
      expect(find.text('1 of 2'), findsOneWidget);

      await tester.tap(find.text('Add photo'));
      await tester.pumpAndSettle();
      expect(gallery.calls.last, (MomentPhotoAction.add, null, null));
      expect(find.text('3 of 3'), findsOneWidget);
      await action('Remove photo');
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(gallery.calls.last, (MomentPhotoAction.remove, '3', null));
      expect(find.text('2 of 2'), findsOneWidget);
    },
  );

  testWidgets('the gallery disables adding at ten photos', (tester) async {
    final gallery = _Gallery()
      ..photos = [for (var i = 1; i <= 10; i++) photo(i)];
    await tester.pumpWidget(
      _app(gallery, const MomentPhotoGallery(momentId: 'saved-moment')),
    );
    await tester.pumpAndSettle();
    final button = tester.widget<TextButton>(
      find.widgetWithText(TextButton, '10 photo limit reached'),
    );
    expect(button.onPressed, isNull);
    expect(gallery.calls, isEmpty);
  });
}
