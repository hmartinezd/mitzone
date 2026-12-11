import '../../moments/data/moments_repository.dart';
import '../../moments/presentation/save_moment_sheet.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../../../app/theme/valinor_colors.dart';
import '../../../core/auth/auth_providers.dart';
import '../../../core/identity/current_user_provider.dart';
import '../../../core/storage/storage_providers.dart';
import '../data/encounter_providers.dart';
import '../data/foreground_location_sources.dart';
import '../data/foreground_presence_preferences.dart';
import '../data/presence_audio.dart';
import '../data/presence_feedback_preferences.dart';
import '../../../app/theme/app_spacing.dart';
import '../data/foreground_presence_refresher.dart';
import '../data/presence_providers.dart';
import '../domain/foreground_presence_controller.dart';

/// Account-keyed state prevents consent or an in-flight UI from crossing users.
class ForegroundPresenceCard extends ConsumerWidget {
  const ForegroundPresenceCard({
    this.emphasized = false,
    this.experience = false,
    super.key,
  });
  final bool experience;
  final bool emphasized;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(currentUserIdProvider)
        .when(
          data: (id) => _AccountPresenceCard(
            key: ValueKey(id),
            userId: id,
            emphasized: emphasized,
            experience: experience,
          ),
          loading: () => const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('Loading presence controls…'),
            ),
          ),
          error: (_, _) => const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('Sign in to manage voluntary presence.'),
            ),
          ),
        );
  }
}

class _AccountPresenceCard extends ConsumerStatefulWidget {
  const _AccountPresenceCard({
    super.key,
    required this.userId,
    required this.emphasized,
    required this.experience,
  });
  final bool experience;
  final bool emphasized;
  final String userId;
  @override
  ConsumerState<_AccountPresenceCard> createState() =>
      _AccountPresenceCardState();
}

class _AccountPresenceCardState extends ConsumerState<_AccountPresenceCard>
    with WidgetsBindingObserver {
  ForegroundPresenceStatus status = ForegroundPresenceStatus.inactive;
  bool consent = false;
  bool restoring = true;
  bool busy = false;
  bool stopping = false;
  bool stopFailed = false;
  bool stopConfirmed = false;
  bool expired = false;
  int activationPulse = 0;
  int _feedbackGeneration = 0;
  DateTime? expiresAt;
  Timer? expiryTimer;
  String? feedback;
  ForegroundLocationFailure? failure;
  late final ForegroundPresenceRefresher refresher;
  bool _visible = false;
  bool _refreshAuthorized = false;
  AppLifecycleState? _lifecycle;

  ForegroundPresencePreferences get preferences =>
      ForegroundPresencePreferences(
        ref.read(localStorageProvider),
        widget.userId,
      );
  bool get stillThisAccount =>
      mounted && ref.read(currentUserIdProvider).value == widget.userId;
  bool get recorded =>
      status == ForegroundPresenceStatus.recorded ||
      status == ForegroundPresenceStatus.active;
  bool get canObserve =>
      stillThisAccount &&
      _visible &&
      (_lifecycle == null || _lifecycle == AppLifecycleState.resumed);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lifecycle = WidgetsBinding.instance.lifecycleState;
    refresher = ForegroundPresenceRefresher(
      mayObserve: () => canObserve && _refreshAuthorized && !busy,
      refresh: _refresh,
    );
    unawaited(_restore());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.valuesOf(context).enabled;
    _syncRefresher();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycle = state;
    _syncRefresher();
  }

  void _syncRefresher() {
    final expiry = expiresAt;
    if (_refreshAuthorized && canObserve && !busy && expiry != null) {
      refresher.start(expiry);
    } else {
      refresher.pause();
      if (_refreshAuthorized && !canObserve && mounted) {
        ref.read(foregroundPresenceServiceProvider).cancelPendingObservation();
      }
    }
  }

  Future<void> _refresh() async {
    if (!canObserve || !_refreshAuthorized || busy) return;
    final service = ref.read(foregroundPresenceServiceProvider);
    final result = await service.refresh(
      consent: consent,
      isStillAuthorized: () =>
          canObserve &&
          _refreshAuthorized &&
          !busy &&
          expiresAt != null &&
          DateTime.now().toUtc().isBefore(expiresAt!),
    );
    if (!canObserve || !_refreshAuthorized || busy) return;
    if (result == ForegroundPresenceStatus.recorded) {
      // The secured RPC preserves the original deadline on refresh. Never
      // extend the client session, even if a stale server returns a later one.
      ref.invalidate(encountersForCurrentUserProvider);
    } else {
      refresher.pause();
      setState(() {
        _refreshAuthorized = false;
        failure = service.lastLocationFailure;
        feedback =
            'Presence updates paused. Your last record still expires automatically. Resume or use Stop.';
      });
    }
  }

  Future<void> _restore() async {
    try {
      final savedConsent = await preferences.hasConsent();
      final savedExpiry = await preferences.lastExpiry();
      if (!stillThisAccount) return;
      setState(() {
        consent = savedConsent;
        restoring = false;
        if (savedExpiry != null &&
            savedExpiry.isAfter(DateTime.now().toUtc())) {
          expiresAt = savedExpiry;
          status = ForegroundPresenceStatus.recorded;
          feedback =
              'Your last recorded presence has not reached its expiry. You can stop it below.';
        }
      });
      _scheduleExpiry();
    } catch (_) {
      if (mounted) {
        setState(() {
          restoring = false;
          feedback =
              'Couldn’t restore presence controls. Consent will be requested again. Stop is still available.';
        });
      }
    }
  }

  void _scheduleExpiry() {
    expiryTimer?.cancel();
    final expiry = expiresAt;
    if (expiry == null) return;
    final remaining = expiry.difference(DateTime.now().toUtc());
    void expire() {
      if (!mounted) return;
      refresher.pause();
      setState(() {
        _refreshAuthorized = false;
        status = ForegroundPresenceStatus.inactive;
        expiresAt = null;
        stopFailed = false;
        feedback =
            'Your last recorded presence has expired. Activate again only when you choose.';
        expired = true;
      });
    }

    if (remaining <= Duration.zero) {
      expire();
    } else {
      expiryTimer = Timer(remaining, expire);
    }
  }

  Future<void> _activate() async {
    if (busy || restoring || (recorded && _refreshAuthorized) || !canObserve) {
      return;
    }
    final resuming = recorded && expiresAt != null;
    final feedbackGeneration = ++_feedbackGeneration;
    setState(() {
      busy = true;
      feedback = null;
      stopConfirmed = false;
      expired = false;
    });
    try {
      if (!consent) {
        final accepted = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Choose to be discoverable'),
            content: const SingleChildScrollView(
              child: Text(
                'Discovery location permission is separate from presence. When you choose “Activate presence”, your current location is sent to Mitzone to create a short-lived, coarse shared-place record. While this screen is visible and the app is in the foreground, it refreshes about once a minute, for at most 30 minutes. Other people do not see your exact coordinates. This makes you eligible for shared-context encounters. Mitzone does not collect presence in the background. The record expires automatically, or you can use Stop to remove your active presence record.',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Not now'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Continue'),
              ),
            ],
          ),
        );
        if (accepted != true || !stillThisAccount) return;
        await preferences.saveConsent();
        if (!stillThisAccount) return;
        consent = true;
      }
      if (!stillThisAccount) return;
      setState(() {
        status = ForegroundPresenceStatus.locating;
        failure = null;
      });
      if (ref.read(productionModeProvider)) {
        final service = ref.read(foregroundPresenceServiceProvider);
        final result = resuming
            ? await service.refresh(
                consent: consent,
                resumeExpiry: expiresAt,
                isStillAuthorized: () =>
                    canObserve &&
                    expiresAt != null &&
                    DateTime.now().toUtc().isBefore(expiresAt!),
              )
            : await service.record(
                consent: consent,
                isStillAuthorized: () => canObserve,
                onLocationResolved: () {
                  if (stillThisAccount) {
                    setState(() => status = ForegroundPresenceStatus.recording);
                  }
                },
              );
        if (!stillThisAccount) return;
        setState(() {
          failure = service.lastLocationFailure;
          status = resuming && result != ForegroundPresenceStatus.recorded
              ? ForegroundPresenceStatus.recorded
              : result;
          if (resuming && result != ForegroundPresenceStatus.recorded) {
            feedback =
                'Couldn’t resume the existing session. Use Stop, then choose “Activate Presence” to start a new session.';
          }
          if (result == ForegroundPresenceStatus.recorded) {
            expiresAt = service.expiresAt;
            stopFailed = false;
            _refreshAuthorized = true;
            if (!resuming && widget.experience && canObserve) activationPulse++;
          }
        });
        if (result == ForegroundPresenceStatus.recorded) {
          if (!resuming && widget.experience && canObserve) {
            unawaited(_confirmActivationHaptic());
          }
          ref.invalidate(encountersForCurrentUserProvider);
          _scheduleExpiry();
          if (recorded) {
            unawaited(_playSound(PresenceSound.activate, feedbackGeneration));
          }
          try {
            await preferences.saveExpiry(expiresAt);
          } catch (_) {
            if (mounted) {
              setState(
                () => feedback =
                    'Presence was recorded, but its local status could not be saved. Stop remains available.',
              );
            }
          }
        }
      } else {
        // Explicit local/test mode only: this never calls the server gateway.
        final evidence = await ref
            .read(locationObservationSourceProvider)
            .observeForeground();
        if (!stillThisAccount) return;
        setState(
          () => status = evidence.observedAt.isUtc
              ? ForegroundPresenceStatus.recorded
              : ForegroundPresenceStatus.unavailable,
        );
        if (evidence.observedAt.isUtc) {
          ref.invalidate(encountersForCurrentUserProvider);
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          status = ForegroundPresenceStatus.unavailable;
          feedback = 'Couldn’t activate presence. Please try again.';
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
      if (mounted) _syncRefresher();
    }
  }

  Future<void> _stop() async {
    if (busy || restoring) return;
    final previousExpiry = expiresAt;
    final feedbackGeneration = ++_feedbackGeneration;
    _refreshAuthorized = false;
    refresher.pause();
    setState(() {
      busy = true;
      stopping = true;
      feedback = null;
    });
    try {
      if (ref.read(productionModeProvider)) {
        await ref.read(foregroundPresenceServiceProvider).stop();
      }
      if (!stillThisAccount) return;
      expiryTimer?.cancel();
      setState(() {
        status = ForegroundPresenceStatus.inactive;
        expiresAt = null;
        stopFailed = false;
        stopConfirmed = true;
        expired = false;
        feedback = widget.experience
            ? null
            : 'Your active presence record was stopped. This does not remove previous encounters or connections.';
      });
      if (previousExpiry != null &&
          DateTime.now().toUtc().isBefore(previousExpiry) &&
          ref.read(productionModeProvider)) {
        unawaited(_playSound(PresenceSound.stop, feedbackGeneration));
      }
      ref.invalidate(encountersForCurrentUserProvider);
      try {
        await preferences.saveExpiry(null);
      } catch (_) {
        if (mounted) {
          setState(
            () => feedback =
                'Stop was confirmed, but local status could not be updated. No new presence is being recorded.',
          );
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          stopFailed = true;
          feedback =
              'Couldn’t confirm Stop. Your previous presence may remain discoverable until its expiry. Retry Stop.';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          stopping = false;
        });
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    refresher.pause();
    expiryTimer?.cancel();
    super.dispose();
  }

  Future<void> _showSaveMoment() async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => SaveMomentSheet(
        mayObserve: () => canObserve && _refreshAuthorized && recorded,
      ),
    );
    if (mounted && saved == true) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Saved to My Moments.')));
    }
  }

  Future<void> _playSound(PresenceSound sound, int generation) async {
    if (!canObserve) return;
    try {
      final enabled = await ref.read(
        presenceFeedbackPreferenceProvider(PresenceFeedback.sound).future,
      );
      if (enabled &&
          generation == _feedbackGeneration &&
          canObserve &&
          (sound == PresenceSound.activate
              ? recorded && _refreshAuthorized
              : stopConfirmed)) {
        await playPresenceSound(sound);
      }
    } catch (_) {
      // Playback is optional and never changes the confirmed state.
    }
  }

  Future<void> _confirmActivationHaptic() async {
    try {
      final enabled = await ref.read(
        presenceFeedbackPreferenceProvider(PresenceFeedback.haptic).future,
      );
      if (enabled && canObserve && recorded && _refreshAuthorized) {
        await HapticFeedback.lightImpact();
      }
    } catch (_) {
      // Device feedback is optional and never changes the confirmed state.
    }
  }

  void _showPrivacy() async {
    final canStopRemotely =
        ref.read(productionModeProvider) &&
        !recorded &&
        !stopConfirmed &&
        !busy &&
        !restoring;
    final stop = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Presence & privacy'),
        content: const SingleChildScrollView(
          child: Text(
            'Browsing and attendance intent do not activate presence. Activation sends your current location to Mitzone to create a coarse shared-place record. Other people do not see your exact coordinates. Updates occur only while these controls are visible and the app is in the foreground, for at most 30 minutes. Stop removes the active record; existing encounters and connections are retained. Contact requires mutual acceptance, and blocks restrict access.',
          ),
        ),
        actions: [
          if (canStopRemotely)
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Stop any active presence'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    if (mounted && stop == true) await _stop();
  }

  Widget _buildExperience(BuildContext context) {
    final theme = Theme.of(context);
    final production = ref.watch(productionModeProvider);
    final active = recorded && _refreshAuthorized && !stopFailed;
    final paused = production && recorded && !_refreshAuthorized && !stopFailed;
    final blocked = busy || restoring;
    final failed =
        status == ForegroundPresenceStatus.unavailable ||
        status == ForegroundPresenceStatus.denied;
    final title = switch (true) {
      _ when restoring => 'Checking Presence…',
      _ when stopping => 'Stopping Presence…',
      _ when stopFailed => 'Stop not confirmed',
      _ when active => "You're present.",
      _ when busy => 'Activating Presence…',
      _ when paused => 'Presence updates paused',
      _ when expired => 'Presence expired',
      _ when failed => 'Presence couldn’t start',
      _ => 'Be where life happens.',
    };
    final foreground = active ? ValinorColors.canvas : ValinorColors.blue;
    final secondary = active ? ValinorColors.canvas : ValinorColors.blueGray;
    return Card(
      margin: EdgeInsets.zero,
      color: active ? ValinorColors.blue : ValinorColors.canvas,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.sm,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: _PresenceIndicator(active: active, pulse: activationPulse),
            ),
            Semantics(
              liveRegion: true,
              child: Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(color: foreground),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              active
                  ? 'Live the moment. Let connections happen.'
                  : paused
                  ? 'Your record can remain eligible until it expires. Resume to update it.'
                  : 'Discover the people, connections and moments around you.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: foreground),
            ),
            if ((active || paused) && expiresAt != null)
              Text(
                'Record expires at ${TimeOfDay.fromDateTime(expiresAt!.toLocal()).format(context)}',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(color: secondary),
              ),
            if (feedback case final message?
                when !stopConfirmed || stopFailed) ...[
              const SizedBox(height: AppSpacing.sm),
              Semantics(
                liveRegion: true,
                child: Text(
                  message,
                  style: theme.textTheme.bodySmall?.copyWith(color: secondary),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            if (!recorded || !_refreshAuthorized)
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  backgroundColor: ValinorColors.blue,
                  foregroundColor: ValinorColors.canvas,
                ),
                onPressed: blocked ? null : _activate,
                icon: const Icon(Icons.sensors),
                label: Text(recorded ? 'Resume presence' : 'Activate Presence'),
              ),
            if (recorded || stopFailed)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  foregroundColor: foreground,
                  side: BorderSide(color: foreground),
                ),
                onPressed: blocked ? null : _stop,
                icon: const Icon(Icons.stop_circle_outlined),
                label: Text(
                  stopping
                      ? 'Stopping…'
                      : stopFailed
                      ? 'Retry Stop'
                      : 'Stop Presence',
                ),
              ),
            if (active && ref.watch(myMomentsEnabledProvider))
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: foreground),
                onPressed: blocked ? null : _showSaveMoment,
                icon: const Icon(Icons.bookmark_add_outlined),
                label: const Text('Save to My Moments'),
              ),
            TextButton(
              onPressed: _showPrivacy,
              style: TextButton.styleFrom(foregroundColor: foreground),
              child: const Text(
                'Only when you choose. Always in your control.',
                textAlign: TextAlign.center,
              ),
            ),
            if (failure ==
                    ForegroundLocationFailure.permissionPermanentlyDenied ||
                failure == ForegroundLocationFailure.servicesDisabled)
              TextButton(
                onPressed: busy
                    ? null
                    : () =>
                          failure == ForegroundLocationFailure.servicesDisabled
                          ? Geolocator.openLocationSettings()
                          : Geolocator.openAppSettings(),
                child: const Text('Settings'),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.experience) return _buildExperience(context);
    final theme = Theme.of(context);
    // No device-local record is not proof that another device has no presence.
    final serverStateUnknown =
        ref.watch(productionModeProvider) && !recorded && !stopConfirmed;
    final statusLabel = restoring
        ? 'Checking presence…'
        : stopFailed
        ? 'Stop not confirmed'
        : recorded
        ? (_refreshAuthorized
              ? 'Presence active'
              : 'Presence recorded · updates paused')
        : stopConfirmed
        ? 'Presence off'
        : serverStateUnknown
        ? 'Presence status unknown'
        : 'Presence off';
    final foreground = widget.emphasized
        ? Colors.white
        : theme.colorScheme.onSurface;
    final muted = widget.emphasized
        ? Colors.white.withValues(alpha: .85)
        : theme.colorScheme.onSurfaceVariant;
    final text = restoring
        ? 'Loading presence controls…'
        : switch (status) {
            ForegroundPresenceStatus.locating => 'Finding your location…',
            ForegroundPresenceStatus.recording => 'Confirming your presence…',
            ForegroundPresenceStatus.recorded ||
            ForegroundPresenceStatus.active => 'Presence active',
            ForegroundPresenceStatus.unavailable =>
              'We couldn’t confirm your location.',
            _ =>
              stopConfirmed
                  ? 'Presence stopped.'
                  : serverStateUnknown
                  ? 'No active session is saved on this device. You can stop any presence on your account.'
                  : 'Choose when to be discoverable to people who share a place and time with you.',
          };
    final stopLabel = stopping
        ? 'Stopping…'
        : stopFailed
        ? 'Retry Stop'
        : 'Stop';
    return Card(
      color: widget.emphasized ? ValinorColors.blue : null,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Voluntary presence',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: foreground,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Presence privacy',
                  onPressed: _showPrivacy,
                  color: foreground,
                  icon: const Icon(Icons.info_outline, size: 20),
                ),
              ],
            ),
            Semantics(
              liveRegion: true,
              child: Text(
                statusLabel,
                style: theme.textTheme.titleMedium?.copyWith(color: foreground),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(color: foreground),
            ),
            const SizedBox(height: 4),
            Text(
              'Coarse place · foreground only · up to 30 minutes',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
            if (expiresAt != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Record expires at ${TimeOfDay.fromDateTime(expiresAt!.toLocal()).format(context)}.',
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ),
            if (recorded || stopFailed) ...[
              const SizedBox(height: 12),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  backgroundColor: theme.colorScheme.error,
                  foregroundColor: theme.colorScheme.onError,
                ),
                onPressed: busy || restoring ? null : _stop,
                icon: const Icon(Icons.stop_circle_outlined),
                label: Text(stopLabel),
              ),
            ],
            if (ref.watch(myMomentsEnabledProvider) &&
                recorded &&
                _refreshAuthorized &&
                !stopFailed)
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: foreground),
                onPressed: busy || restoring ? null : _showSaveMoment,
                icon: const Icon(Icons.bookmark_add_outlined),
                label: const Text('Save to My Moments'),
              ),
            if (feedback != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    feedback!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: widget.emphasized
                          ? foreground
                          : stopFailed
                          ? theme.colorScheme.error
                          : muted,
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 12),
            if (failure ==
                    ForegroundLocationFailure.permissionPermanentlyDenied ||
                failure == ForegroundLocationFailure.servicesDisabled)
              TextButton(
                onPressed: busy
                    ? null
                    : () =>
                          failure == ForegroundLocationFailure.servicesDisabled
                          ? Geolocator.openLocationSettings()
                          : Geolocator.openAppSettings(),
                child: const Text('Settings'),
              ),
            if (!recorded || !_refreshAuthorized)
              FilledButton(
                onPressed: busy || restoring ? null : _activate,
                child: Text(
                  recorded
                      ? 'Resume presence'
                      : status == ForegroundPresenceStatus.unavailable
                      ? 'Try again'
                      : 'Activate presence',
                ),
              ),
            // Missing local expiry does not prove the server has no record.
            if (!recorded && !stopFailed && ref.watch(productionModeProvider))
              TextButton(
                onPressed: busy || restoring ? null : _stop,
                style: TextButton.styleFrom(foregroundColor: foreground),
                child: Text(
                  serverStateUnknown && !stopping && !stopFailed
                      ? 'Stop any active presence'
                      : stopLabel,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PresenceIndicator extends StatelessWidget {
  const _PresenceIndicator({required this.active, required this.pulse});
  final bool active;
  final int pulse;

  @override
  Widget build(BuildContext context) {
    final animate =
        active && pulse > 0 && !MediaQuery.disableAnimationsOf(context);
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: 58,
        child: TweenAnimationBuilder<double>(
          key: ValueKey(pulse),
          tween: Tween(begin: animate ? 0 : 1, end: 1),
          duration: animate ? const Duration(milliseconds: 650) : Duration.zero,
          curve: Curves.easeOutCubic,
          builder: (_, progress, _) => Stack(
            alignment: Alignment.center,
            children: [
              for (final initialSize in [42.0, 46.0])
                if (animate && progress < 1)
                  Container(
                    width: initialSize + progress * 12,
                    height: initialSize + progress * 12,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: ValinorColors.gold.withValues(
                        alpha: .18 * (1 - progress),
                      ),
                    ),
                  ),
              for (final (size, opacity) in [
                (58.0, .08),
                (50.0, .16),
                (42.0, 1.0),
              ])
                Container(
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: ValinorColors.gold.withValues(alpha: opacity),
                  ),
                ),
              const Icon(Icons.location_on, color: Colors.white, size: 33),
            ],
          ),
        ),
      ),
    );
  }
}
