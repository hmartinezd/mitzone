import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../chat/data/chat_unread.dart';
import '../../../../app/router/app_routes.dart';

class HomeHeader extends ConsumerWidget {
  const HomeHeader({
    required this.displayName,
    this.showGreeting = true,
    super.key,
  });
  final String? displayName;
  final bool showGreeting;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(unreadChatCountProvider).asData?.value ?? 0;
    final label = messageBadgeLabel(count);
    return Row(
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
          tooltip: count > 0 ? 'Messages, $count unread' : 'Messages',
          onPressed: () => context.push(AppRoutes.chat),
          icon: Badge(
            backgroundColor: Theme.of(context).colorScheme.error,
            isLabelVisible: label != null,
            label: label == null ? null : ExcludeSemantics(child: Text(label)),
            child: const Icon(Icons.chat_bubble_outline),
          ),
          style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
        ),
      ],
    );
  }
}
