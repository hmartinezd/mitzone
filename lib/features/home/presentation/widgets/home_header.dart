import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/router/app_routes.dart';

class HomeHeader extends StatelessWidget {
  const HomeHeader({
    required this.displayName,
    this.showGreeting = true,
    super.key,
  });
  final String? displayName;
  final bool showGreeting;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      IconButton(
        tooltip: 'Profile',
        onPressed: () => context.go(AppRoutes.profile),
        icon: const Icon(Icons.person_outline),
      ),
      Expanded(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Mitzone',
              style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            if (showGreeting)
              Text(
                displayName == null ? 'Welcome back' : 'Hi, $displayName',
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
      ),
      IconButton(
        tooltip: 'Messages',
        onPressed: () => context.push(AppRoutes.chat),
        icon: const Icon(Icons.chat_bubble_outline),
        style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
    ],
  );
}
