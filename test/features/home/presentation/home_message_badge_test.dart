import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitzone/app/router/app_routes.dart';
import 'package:mitzone/features/chat/data/chat_unread.dart';
import 'package:mitzone/features/home/presentation/widgets/home_header.dart';

void main() {
  testWidgets('Home message badge changes independently and opens Chat', (
    tester,
  ) async {
    final counts = StreamController<int?>();
    addTearDown(counts.close);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) =>
              const Scaffold(body: HomeHeader(displayName: null)),
        ),
        GoRoute(
          path: AppRoutes.chat,
          builder: (_, _) => const Scaffold(body: Text('Chat list')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [unreadChatCountProvider.overrideWith((_) => counts.stream)],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    for (final (count, label) in [
      (0, null),
      (1, '1'),
      (9, '9'),
      (10, '9+'),
      (0, null),
    ]) {
      counts.add(count);
      await tester.pumpAndSettle();
      final badge = tester.widget<Badge>(find.byType(Badge));
      expect(badge.isLabelVisible, label != null);
      if (label != null) expect(find.text(label), findsOneWidget);
    }
    await tester.tap(find.byTooltip('Messages'));
    await tester.pumpAndSettle();
    expect(find.text('Chat list'), findsOneWidget);
  });
}
