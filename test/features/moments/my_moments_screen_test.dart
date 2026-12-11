import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitzone/app/router/app_routes.dart';
import 'package:mitzone/features/moments/data/moments_repository.dart';
import 'package:mitzone/features/moments/presentation/my_moments_screen.dart';

class _Diary implements MomentsRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
  var entries = <Moment>[
    (
      id: 'newer',
      kind: 'event',
      savedOn: DateTime(2026, 12, 9),
      presenceConfirmed: true,
      visibility: MomentVisibility.onlyMe,
      notes: (title: null, description: null),
    ),
    (
      id: 'older',
      kind: 'place',
      savedOn: DateTime(2026, 12, 8),
      presenceConfirmed: true,
      visibility: MomentVisibility.onlyMe,
      notes: (title: null, description: null),
    ),
  ];
  final deleted = <String>[];
  @override
  Future<void> editNotes(String id, MomentNotes notes) async {
    entries = [
      for (final item in entries)
        if (item.id == id)
          (
            id: item.id,
            kind: item.kind,
            savedOn: item.savedOn,
            presenceConfirmed: item.presenceConfirmed,
            visibility: item.visibility,
            notes: notes,
          )
        else
          item,
    ];
  }

  @override
  Future<void> changeVisibility(String id, MomentVisibility visibility) async {
    entries = [
      for (final item in entries)
        if (item.id == id)
          (
            id: item.id,
            kind: item.kind,
            savedOn: item.savedOn,
            presenceConfirmed: item.presenceConfirmed,
            visibility: visibility,
            notes: item.notes,
          )
        else
          item,
    ];
  }

  @override
  Future<void> delete(String id) async {
    deleted.add(id);
    entries = entries.where((entry) => entry.id != id).toList();
  }
}

void main() {
  testWidgets('diary opens, shows private history and confirms deletion', (
    tester,
  ) async {
    final diary = _Diary();
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: MyMomentsLink()),
        ),
        GoRoute(
          path: AppRoutes.myMoments,
          builder: (_, _) => const MyMomentsScreen(),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          myMomentsEnabledProvider.overrideWithValue(true),
          experienceSharingEnabledProvider.overrideWithValue(true),
          momentsRepositoryProvider.overrideWithValue(diary),
          momentsProvider.overrideWith((_) async => diary.entries),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.tap(find.text('My Moments'));
    await tester.pumpAndSettle();
    expect(find.text('A private diary of places and events.'), findsOneWidget);
    expect(find.text('Presence confirmed nearby'), findsNWidgets(2));
    expect(
      tester.getTopLeft(find.text('Saved event')).dy,
      lessThan(tester.getTopLeft(find.text('Saved place')).dy),
    );
    await tester.tap(find.byTooltip('Edit personal notes').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'An evening out');
    await tester.enterText(find.byType(TextField).last, 'Personal diary note');
    await tester.tap(find.text('Save notes'));
    await tester.pumpAndSettle();
    expect(find.text('An evening out'), findsOneWidget);
    expect(find.text('Personal diary note'), findsOneWidget);
    expect(find.text('Presence confirmed nearby'), findsNWidgets(2));
    expect(find.text('Only me'), findsNWidgets(2));
    await tester.tap(find.text('Only me').first);
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Your choice applies to the title, description, saved date, and all photos.',
      ),
      findsOneWidget,
    );
    expect(find.text('Only friends'), findsOneWidget);
    await tester.tap(find.text('All users'));
    await tester.pumpAndSettle();
    expect(find.text('All users'), findsOneWidget);
    expect(find.text('Only me'), findsOneWidget);
    expect(find.text('Presence confirmed nearby'), findsNWidgets(2));
    await tester.tap(find.byTooltip('Delete Moment').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(diary.deleted, isEmpty);
    for (final id in ['newer', 'older']) {
      await tester.tap(find.byTooltip('Delete Moment').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(diary.deleted.last, id);
    }
    expect(find.text('No Moments yet'), findsOneWidget);
  });
}
