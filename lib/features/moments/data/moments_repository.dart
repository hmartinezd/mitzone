import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/auth/auth_providers.dart';
import '../../../core/config/app_environment.dart';
import '../../../core/providers/core_providers.dart';
import '../../encounters/domain/location_observation.dart';

final myMomentsEnabledProvider = Provider<bool>(
  (ref) =>
      const bool.fromEnvironment('ENABLE_MY_MOMENTS') &&
      ref.watch(appConfigProvider).env == AppEnvironment.staging,
);

final experienceSharingEnabledProvider = Provider<bool>(
  (ref) =>
      const bool.fromEnvironment('ENABLE_EXPERIENCE_SHARING') &&
      ref.watch(myMomentsEnabledProvider),
);

enum MomentVisibility {
  onlyMe('only_me', 'Only me'),
  onlyFriends('only_friends', 'Only friends'),
  allUsers('all_users', 'All users');

  const MomentVisibility(this.value, this.label);
  final String value;
  final String label;

  static MomentVisibility fromValue(Object? value) =>
      values.firstWhere((entry) => entry.value == value, orElse: () => onlyMe);
}

typedef MomentNotes = ({String? title, String? description});
typedef Moment = ({
  String id,
  String kind,
  DateTime savedOn,
  bool presenceConfirmed,
  MomentNotes notes,
  MomentVisibility visibility,
});
typedef MomentChoice = ({String id, String title, String kind});

final momentsRepositoryProvider = Provider<MomentsRepository>(
  (ref) => MomentsRepository(Supabase.instance.client),
);

final momentsProvider = FutureProvider.autoDispose<List<Moment>>((ref) async {
  final owner = ref.watch(authSessionProvider).asData?.value?.user.id;
  if (owner == null) return [];
  return ref
      .watch(momentsRepositoryProvider)
      .list(withVisibility: ref.watch(experienceSharingEnabledProvider));
});

Moment parseMoment(Map<String, dynamic> row) => (
  id: row['id'] as String,
  kind: row['kind'] as String,
  savedOn: DateTime.parse(row['saved_on'] as String),
  presenceConfirmed: row['verification'] == 'presence_confirmed_nearby',
  notes: (
    title: row['personal_title'] as String?,
    description: row['personal_description'] as String?,
  ),
  visibility: MomentVisibility.fromValue(row['visibility']),
);

class MomentsRepository {
  const MomentsRepository(this.client);
  final SupabaseClient client;

  Future<List<Moment>> list({bool withVisibility = false}) async {
    final moments = <Moment>[];
    const pageSize = 100;
    const fields =
        'id,kind,saved_on,verification,personal_title,personal_description';
    for (var offset = 0; ; offset += pageSize) {
      final rows = await client
          .from('moments')
          .select(withVisibility ? '$fields,visibility' : fields)
          .order('saved_on', ascending: false)
          .order('id', ascending: false)
          .range(offset, offset + pageSize - 1);
      moments.addAll(rows.map(parseMoment));
      if (rows.length < pageSize) return moments;
    }
  }

  Future<void> changeVisibility(String id, MomentVisibility visibility) async {
    final rows = await client
        .from('moments')
        .update({'visibility': visibility.value})
        .eq('id', id)
        .select('id');
    if (rows.isEmpty) throw StateError('Moment unavailable');
  }

  Future<void> editNotes(String id, MomentNotes notes) async {
    final rows = await client
        .from('moments')
        .update(_notes(notes))
        .eq('id', id)
        .select('id');
    if (rows.isEmpty) throw StateError('Moment unavailable');
  }

  Future<void> delete(String id) async {
    // A returning row distinguishes an authorized delete from a filtered request.
    final rows = await client
        .from('moments')
        .delete()
        .eq('id', id)
        .select('id');
    if (rows.isEmpty) throw StateError('Moment unavailable');
  }

  Future<String?> placeLabel(String id) async {
    final data = await _invoke({'action': 'label', 'id': id});
    return data['title'] as String?;
  }

  Future<({List<MomentChoice> choices, bool partial})> candidates(
    String lease,
    LocationObservation fix,
  ) async {
    final data = await _invoke({
      'action': 'candidates',
      ..._observation(lease, fix),
    });
    return (
      choices: [
        for (final candidate in data['candidates'] as List)
          (
            id: candidate['id'] as String,
            title: candidate['title'] as String,
            kind: candidate['kind'] as String,
          ),
      ],
      partial: data['partial'] == true,
    );
  }

  Future<void> save(
    String lease,
    LocationObservation fix,
    MomentChoice choice,
    MomentNotes notes,
  ) async {
    await _invoke({
      'action': 'save',
      ..._observation(lease, fix),
      'id': choice.id,
      'kind': choice.kind,
      ..._notes(notes),
    });
  }

  Future<Map<String, dynamic>> _invoke(Map<String, dynamic> payload) async {
    final response = await client.functions.invoke('my-moments', body: payload);
    return response.data as Map<String, dynamic>;
  }

  Map<String, String?> _notes(MomentNotes notes) => {
    'personal_title': notes.title,
    'personal_description': notes.description,
  };

  Map<String, dynamic> _observation(String lease, LocationObservation fix) => {
    'lease': lease,
    'latitude': fix.latitude,
    'longitude': fix.longitude,
    'observed_at': fix.observedAt.toIso8601String(),
    'accuracy': fix.accuracyMeters,
    'mocked': fix.isMocked,
  };
}
