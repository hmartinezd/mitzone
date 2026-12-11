import 'package:flutter/material.dart';

import 'package:go_router/go_router.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/valinor_colors.dart';

class HomeMomentsCards extends StatelessWidget {
  const HomeMomentsCards({required this.showDiary, super.key});

  final bool showDiary;

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: _MomentShortcut(
            label: 'Shared Moments',
            subtitle: "People you've crossed paths with.",
            icon: Icons.people_outline,
            onTap: () => context.go(AppRoutes.nearby),
          ),
        ),
        if (showDiary) ...[
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: _MomentShortcut(
              label: 'My Moments',
              subtitle: "Keep the experiences you've lived.",
              icon: Icons.photo_outlined,
              onTap: () => context.push(AppRoutes.myMoments),
            ),
          ),
        ],
      ],
    ),
  );
}

class _MomentShortcut extends StatelessWidget {
  const _MomentShortcut({
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: ValinorColors.blue),
            const SizedBox(height: AppSpacing.xs),
            Text(
              label,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    ),
  );
}

class QuietMomentsCard extends StatelessWidget {
  const QuietMomentsCard({required this.onExplore, super.key});
  final VoidCallback onExplore;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 20),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'No shared moments yet',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 6),
        Text(
          'Start with a place or activity you love.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: onExplore,
          icon: const Icon(Icons.explore_outlined),
          label: const Text('Browse nearby activities'),
        ),
      ],
    ),
  );
}
