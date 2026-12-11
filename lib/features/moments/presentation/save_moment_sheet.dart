import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_spacing.dart';
import '../../encounters/data/presence_providers.dart';
import '../../encounters/data/supabase_presence_repository.dart';
import '../../encounters/domain/location_observation.dart';
import '../data/moments_repository.dart';
import 'moment_notes_dialog.dart';

class SaveMomentSheet extends ConsumerStatefulWidget {
  const SaveMomentSheet({required this.mayObserve, super.key});
  final bool Function() mayObserve;

  @override
  ConsumerState<SaveMomentSheet> createState() => _SaveMomentSheetState();
}

class _SaveMomentSheetState extends ConsumerState<SaveMomentSheet> {
  List<MomentChoice>? choices;
  bool partial = false;
  bool busy = false;
  String? issue;
  String? _candidateLease;

  String? get _activeLease {
    final repository = ref.read(presenceRepositoryProvider);
    if (repository is! SupabasePresenceRepository) return null;
    return repository.foregroundLeaseId;
  }

  Future<LocationObservation> _freshFix(String lease) async {
    if (ModalRoute.of(context)?.isCurrent != true ||
        !widget.mayObserve() ||
        _activeLease != lease ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      throw StateError('Presence is unavailable');
    }
    final fix = await ref
        .read(locationObservationSourceProvider)
        .observeForeground();
    if (!mounted ||
        ModalRoute.of(context)?.isCurrent != true ||
        !widget.mayObserve() ||
        _activeLease != lease ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      throw StateError('Presence is unavailable');
    }
    return fix;
  }

  Future<void> _loadChoices() async {
    final lease = _activeLease;
    if (lease == null) {
      setState(() => issue = 'Activate or Resume presence first.');
      return;
    }
    setState(() {
      busy = true;
      issue = null;
    });
    try {
      final fix = await _freshFix(lease);
      if (!mounted) return;
      final result = await ref
          .read(momentsRepositoryProvider)
          .candidates(lease, fix);
      if (mounted) {
        setState(() {
          _candidateLease = lease;
          choices = result.choices;
          partial = result.partial;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => issue =
              'Could not find nearby experiences. Check Active Presence and your location.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _save(MomentChoice choice) async {
    final lease = _candidateLease;
    if (lease == null || busy) return;
    final notes = await promptForMomentNotes(context);
    if (!mounted || notes == null || busy) return;
    setState(() {
      busy = true;
      issue = null;
    });
    try {
      final fix = await _freshFix(lease);
      if (!mounted) return;
      await ref.read(momentsRepositoryProvider).save(lease, fix, choice, notes);
      if (!mounted) return;
      ref.invalidate(momentsProvider);
      Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(
          () => issue =
              'Could not confirm presence nearby. Check your location and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = choices;
    return SafeArea(
      top: false,
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          Text(
            'Save to My Moments',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: AppSpacing.sm),
          const Text(
            'Use your foreground location to find a place or event nearby. Only you can see your saved Moments.',
          ),
          if (issue != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Semantics(liveRegion: true, child: Text(issue!)),
          ],
          if (items == null || items.isEmpty)
            TextButton(
              onPressed: busy ? null : _loadChoices,
              child: Text(
                items == null ? 'Find nearby experiences' : 'Search again',
              ),
            ),
          if (items != null && items.isEmpty)
            const Text('No eligible experiences found nearby.'),
          if (busy) const LinearProgressIndicator(),
          for (final item in items ?? <MomentChoice>[])
            ListTile(
              leading: Icon(
                item.kind == 'event'
                    ? Icons.event_outlined
                    : Icons.place_outlined,
              ),
              title: Text(item.title),
              subtitle: Text(
                item.kind == 'event' ? 'Ticketmaster' : 'Google Maps',
              ),
              trailing: const Icon(Icons.bookmark_add_outlined),
              onTap: busy ? null : () => _save(item),
            ),
          if (partial)
            const Text('Some nearby results are temporarily unavailable.'),
        ],
      ),
    );
  }
}
