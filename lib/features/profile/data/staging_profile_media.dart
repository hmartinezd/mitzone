import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/auth/auth_providers.dart';
import '../../../core/config/app_environment.dart';
import '../../../core/providers/core_providers.dart';

enum ProfileMediaKind { avatar, cover }

typedef ProfileMediaKey = ({String owner, ProfileMediaKind kind});

class ProfileMedia {
  const ProfileMedia(this.bytes, this.alignment);
  final Uint8List bytes;
  final Alignment alignment;
}

final useStagingProfileMediaProvider = Provider<bool>(
  (ref) => ref.watch(appConfigProvider).env == AppEnvironment.staging,
);

final stagingProfileMediaProvider = FutureProvider.autoDispose
    .family<ProfileMedia?, ProfileMediaKey>((ref, key) async {
      if (!ref.watch(useStagingProfileMediaProvider)) return null;
      final viewer = ref.watch(
        authSessionProvider.select((s) => s.asData?.value?.user.id),
      );
      if (viewer == null) return null;
      final result = await Supabase.instance.client.rpc<dynamic>(
        'read_profile_media',
        params: {'p_owner': key.owner, 'p_kind': key.kind.name},
      );
      if (result is! Map) return null;
      return ProfileMedia(
        base64Decode((result['png'] as String).replaceAll(RegExp(r'\s'), '')),
        Alignment(
          (result['x'] as num).toDouble(),
          (result['y'] as num).toDouble(),
        ),
      );
    });
