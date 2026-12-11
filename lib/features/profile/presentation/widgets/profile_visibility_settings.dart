import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/auth/auth_providers.dart';

const _fields = {
  'avatar': 'Profile photo',
  'cover': 'Cover photo',
  'bio': 'Biography',
  'city': 'City',
  'interests': 'Interests',
};

const _choices = {
  'discoverable': 'Discoverable users',
  'connections': 'Connections only',
  'private': 'Only me',
};

final _visibilityProvider = FutureProvider.autoDispose<Map<String, dynamic>>((
  ref,
) async {
  final owner = ref.watch(authSessionProvider).asData?.value?.user.id;
  if (owner == null) return {};
  final rows = await Supabase.instance.client
      .from('profile_visibility')
      .select('avatar, cover, bio, city, interests')
      .eq('owner_id', owner);
  return rows.isEmpty ? {} : rows.single;
});

class ProfileVisibilitySettings extends ConsumerStatefulWidget {
  const ProfileVisibilitySettings({super.key});

  @override
  ConsumerState<ProfileVisibilitySettings> createState() =>
      _ProfileVisibilitySettingsState();
}

class _ProfileVisibilitySettingsState
    extends ConsumerState<ProfileVisibilitySettings> {
  bool saving = false;

  Future<void> save(String field, String value) async {
    final owner = ref.read(authSessionProvider).asData?.value?.user.id;
    if (owner == null) return;
    setState(() => saving = true);
    try {
      await Supabase.instance.client.from('profile_visibility').upsert({
        'owner_id': owner,
        field: value,
      });
      if (mounted) ref.invalidate(_visibilityProvider);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save profile visibility.')),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ExpansionTile(
      title: const Text('Profile visibility'),
      children: [
        const ListTile(
          subtitle: Text(
            'Discoverable users must have a valid way to reach your profile. '
            'Your Add Friends discoverability setting still controls search and profile links.',
          ),
        ),
        ref
            .watch(_visibilityProvider)
            .when(
              loading: () => const LinearProgressIndicator(),
              error: (_, _) => TextButton(
                onPressed: () => ref.invalidate(_visibilityProvider),
                child: const Text('Could not load visibility. Retry'),
              ),
              data: (prefs) => Column(
                children: [
                  for (final field in _fields.entries)
                    ListTile(
                      title: Text(field.value),
                      subtitle: Text(
                        _choices[prefs[field.key]] ??
                            (field.key == 'cover' || field.key == 'interests'
                                ? 'Only me'
                                : 'Existing connections and eligible Shared Moments'),
                      ),
                      trailing: PopupMenuButton<String>(
                        tooltip:
                            'Change ${field.value.toLowerCase()} visibility',
                        enabled: !saving,
                        onSelected: (value) => save(field.key, value),
                        itemBuilder: (_) => [
                          for (final choice in _choices.entries)
                            PopupMenuItem(
                              value: choice.key,
                              child: Text(choice.value),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
      ],
    );
  }
}
