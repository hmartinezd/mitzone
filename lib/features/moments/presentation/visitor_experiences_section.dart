import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_spacing.dart';
import '../../profile/data/visitor_profile.dart';
import '../data/visitor_experiences.dart';
import 'my_moments_screen.dart';

class VisitorExperiencesSection extends ConsumerStatefulWidget {
  const VisitorExperiencesSection({required this.visitor, super.key});

  final VisitorTarget visitor;

  @override
  ConsumerState<VisitorExperiencesSection> createState() =>
      _VisitorExperiencesSectionState();
}

class _VisitorExperiencesSectionState
    extends ConsumerState<VisitorExperiencesSection> {
  int page = 0;
  final denied = <String>{};

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(visitorExperiencesProvider((widget.visitor, page)));
    return state.when(
      skipLoadingOnRefresh: false,
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
      data: (rows) {
        final entries = rows
            .take(experiencePageSize)
            .where((row) => !denied.contains(row.moment.id))
            .toList();
        if (entries.isEmpty && page == 0 && rows.length <= experiencePageSize) {
          return const SizedBox.shrink();
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (entries.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.lg),
              Text(
                'Experiences',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: AppSpacing.sm),
              for (final entry in entries)
                Padding(
                  key: ValueKey(entry.moment.id),
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: MomentCard(
                    moment: entry.moment,
                    photosEnabled: true,
                    photos: entry.photos,
                    visitor: widget.visitor,
                    onVisitorUnavailable: () {
                      if (!mounted) return;
                      setState(() => denied.add(entry.moment.id));
                    },
                  ),
                ),
            ],
            if (page > 0 || rows.length > experiencePageSize)
              Wrap(
                children: [
                  if (page > 0)
                    TextButton(
                      onPressed: () => setState(() => page--),
                      child: const Text('Previous experiences'),
                    ),
                  if (rows.length > experiencePageSize)
                    TextButton(
                      onPressed: () => setState(() => page++),
                      child: const Text('More experiences'),
                    ),
                ],
              ),
          ],
        );
      },
    );
  }
}
