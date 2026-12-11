import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../shared/widgets/mitzone_card.dart';
import '../../../shared/widgets/mitzone_empty_state.dart';
import '../../../shared/widgets/mitzone_page_body.dart';
import '../data/moments_repository.dart';
import '../../profile/data/visitor_profile.dart';
import '../data/visitor_experiences.dart';
import 'moment_notes_dialog.dart';
import '../data/moment_photos_repository.dart';
import 'moment_photo_gallery.dart';

class MyMomentsLink extends ConsumerWidget {
  const MyMomentsLink({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(myMomentsEnabledProvider)) return const SizedBox.shrink();
    return TextButton.icon(
      onPressed: () => context.push(AppRoutes.myMoments),
      icon: const Icon(Icons.bookmark_outline),
      label: const Text('My Moments'),
    );
  }
}

class MyMomentsScreen extends ConsumerWidget {
  const MyMomentsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(myMomentsEnabledProvider);
    return Scaffold(
      body: MitzonePageBody(
        title: 'My Moments',
        onBack: () => context.pop(),
        scrollable: false,
        child: Expanded(
          child: enabled
              ? ref
                    .watch(momentsProvider)
                    .when(
                      loading: () =>
                          const Center(child: CircularProgressIndicator()),
                      error: (_, _) => Center(
                        child: TextButton(
                          onPressed: () => ref.invalidate(momentsProvider),
                          child: const Text('Could not load My Moments. Retry'),
                        ),
                      ),
                      data: (moments) {
                        final enablePhotos = ref.watch(
                          momentPhotosEnabledProvider,
                        );
                        final summary = enablePhotos
                            ? ref
                                  .watch(
                                    momentPhotoSummariesProvider(
                                      moments.map((m) => m.id).join(','),
                                    ),
                                  )
                                  .asData
                                  ?.value
                            : null;
                        return moments.isEmpty
                            ? const MitzoneEmptyState(
                                title: 'No Moments yet',
                                message:
                                    'While Active Presence is on, choose Save to My Moments to keep a nearby place or event.',
                                icon: Icons.bookmark_outline,
                              )
                            : ListView.builder(
                                itemCount: moments.length + 1,
                                itemBuilder: (context, index) {
                                  if (index == 0) {
                                    return const Padding(
                                      padding: EdgeInsets.only(
                                        bottom: AppSpacing.md,
                                      ),
                                      child: Text(
                                        'A private diary of places and events.',
                                      ),
                                    );
                                  }
                                  final moment = moments[index - 1];
                                  return Padding(
                                    key: ValueKey(moment.id),
                                    padding: const EdgeInsets.only(
                                      bottom: AppSpacing.md,
                                    ),
                                    child: MomentCard(
                                      moment: moment,
                                      photosEnabled: enablePhotos,
                                      photos: summary?[moment.id],
                                    ),
                                  );
                                },
                              );
                      },
                    )
              : const Text('My Moments is unavailable.'),
        ),
      ),
    );
  }
}

class MomentCard extends ConsumerStatefulWidget {
  const MomentCard({
    required this.moment,
    required this.photosEnabled,
    this.photos,
    this.visitor,
    this.onVisitorUnavailable,
    super.key,
  });
  final VisitorTarget? visitor;
  final VoidCallback? onVisitorUnavailable;
  final bool photosEnabled;
  final MomentPhotoSummary? photos;
  final Moment moment;

  @override
  ConsumerState<MomentCard> createState() => MomentCardState();
}

class MomentCardState extends ConsumerState<MomentCard> {
  String? providerLabel;
  bool busy = false;

  Future<void> _loadLabel() async {
    setState(() => busy = true);
    try {
      final value = await ref
          .read(momentsRepositoryProvider)
          .placeLabel(widget.moment.id);
      if (value == null) throw StateError('Place name unavailable');
      if (mounted) setState(() => providerLabel = value);
    } catch (_) {
      if (mounted) _feedback('Could not load the current place name.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _feedback(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  Future<void> _edit() async {
    final notes = await promptForMomentNotes(
      context,
      editing: true,
      initial: widget.moment.notes,
    );
    if (!mounted || notes == null) return;
    setState(() => busy = true);
    try {
      await ref
          .read(momentsRepositoryProvider)
          .editNotes(widget.moment.id, notes);
      if (mounted) ref.invalidate(momentsProvider);
    } catch (_) {
      if (mounted) _feedback('Could not save your notes.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Delete this Moment?'),
        content: const Text(
          'This removes the experience from your private diary.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() => busy = true);
    try {
      await ref.read(momentsRepositoryProvider).delete(widget.moment.id);
      if (mounted) ref.invalidate(momentsProvider);
    } catch (_) {
      if (mounted) _feedback('Could not delete this Moment.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _openGallery() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => MomentPhotoGallery(
          momentId: widget.moment.id,
          visitor: widget.visitor,
          onVisitorUnavailable: widget.onVisitorUnavailable,
        ),
      ),
    );
    if (mounted && widget.visitor != null) {
      ref.invalidate(visitorExperiencesProvider);
    }
  }

  IconData _audienceIcon(MomentVisibility value) => switch (value) {
    MomentVisibility.onlyMe => Icons.lock_outline,
    MomentVisibility.onlyFriends => Icons.people_outline,
    MomentVisibility.allUsers => Icons.visibility_outlined,
  };

  Future<void> _changeAudience() async {
    final selected = await showDialog<MomentVisibility>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: const Text('Who can see this Moment?'),
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.sm,
            ),
            child: Text(
              'Your choice applies to the title, description, saved date, and all photos.',
            ),
          ),
          for (final visibility in MomentVisibility.values)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialog, visibility),
              child: Row(
                children: [
                  Icon(_audienceIcon(visibility), size: 20),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(child: Text(visibility.label)),
                  if (widget.moment.visibility == visibility)
                    const Icon(Icons.check),
                ],
              ),
            ),
        ],
      ),
    );
    if (!mounted || selected == null || selected == widget.moment.visibility) {
      return;
    }
    setState(() => busy = true);
    try {
      await ref
          .read(momentsRepositoryProvider)
          .changeVisibility(widget.moment.id, selected);
      if (mounted) ref.invalidate(momentsProvider);
    } catch (_) {
      if (mounted) _feedback('Could not change who can see this Moment.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final owned = widget.visitor == null;
    final showAudience = owned && ref.watch(experienceSharingEnabledProvider);
    final event = widget.moment.kind == 'event';
    final theme = Theme.of(context);
    final date = MaterialLocalizations.of(
      context,
    ).formatMediumDate(widget.moment.savedOn);
    return MitzoneCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.photos case final photos?) ...[
            Semantics(
              button: true,
              label: 'View Moment photos',
              child: InkWell(
                onTap: _openGallery,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppSpacing.sm),
                  child: AspectRatio(
                    aspectRatio: 2.5,
                    child: MomentPhotoView(
                      photo: photos.cover,
                      thumbnail: true,
                      visitor: widget.visitor,
                      onVisitorUnavailable: widget.onVisitorUnavailable,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          Row(
            children: [
              CircleAvatar(
                backgroundColor: theme.colorScheme.primaryContainer,
                child: Icon(
                  event ? Icons.event_outlined : Icons.place_outlined,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.moment.notes.title ??
                          (event ? 'Saved event' : 'Saved place'),
                      style: theme.textTheme.titleMedium,
                    ),
                    Text(date),
                  ],
                ),
              ),
              if (owned)
                IconButton(
                  onPressed: busy ? null : _edit,
                  tooltip: 'Edit personal notes',
                  icon: const Icon(Icons.edit_outlined),
                ),
              if (owned)
                IconButton(
                  onPressed: busy ? null : _delete,
                  tooltip: 'Delete Moment',
                  icon: const Icon(Icons.delete_outline),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          if (widget.moment.presenceConfirmed)
            const Text('Presence confirmed nearby'),
          if (widget.moment.notes.description case final description?)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Text(description),
            ),
          if (showAudience)
            TextButton.icon(
              onPressed: busy ? null : _changeAudience,
              icon: Icon(_audienceIcon(widget.moment.visibility), size: 18),
              label: Text(widget.moment.visibility.label),
            ),
          if (owned && !event && providerLabel == null)
            TextButton(
              onPressed: busy ? null : _loadLabel,
              child: const Text('View place name'),
            ),
          if (widget.photosEnabled && (owned || widget.photos != null))
            TextButton.icon(
              onPressed: _openGallery,
              icon: const Icon(Icons.photo_library_outlined),
              label: Text(switch (widget.photos?.count) {
                null => 'Photo memories',
                1 => '1 photo',
                final count => '$count photos',
              }),
            ),
          if (providerLabel case final label?)
            Text('$label · Google Maps', style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}
