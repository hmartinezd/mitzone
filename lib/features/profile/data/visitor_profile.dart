import 'dart:convert';

import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/auth/auth_providers.dart';
import 'staging_profile_media.dart';

typedef VisitorTarget = ({String? peer, String? username});

final visitorProfileProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>?, VisitorTarget>((ref, target) async {
      final viewer = ref.watch(authSessionProvider).asData?.value?.user.id;
      if (viewer == null) return null;
      return Supabase.instance.client.rpc<Map<String, dynamic>?>(
        'get_visitor_profile',
        params: {'p_peer': target.peer, 'p_username': target.username},
      );
    });

final visitorMediaProvider = FutureProvider.autoDispose
    .family<ProfileMedia?, (VisitorTarget, ProfileMediaKind)>((ref, key) async {
      final profile = ref.watch(visitorProfileProvider(key.$1)).asData?.value;
      if (profile == null) return null;
      final permitted = key.$2 == ProfileMediaKind.cover
          ? profile['cover'] == true
          : profile['avatar_uri'] == 'mitzone:avatar';
      if (!permitted) return null;
      final data = await Supabase.instance.client.rpc<Map<String, dynamic>?>(
        'read_visitor_media',
        params: {
          'p_peer': key.$1.peer,
          'p_username': key.$1.username,
          'p_kind': key.$2.name,
        },
      );
      if (data == null) return null;
      return ProfileMedia(
        base64Decode((data['png'] as String).replaceAll(RegExp(r'\s'), '')),
        Alignment((data['x'] as num).toDouble(), (data['y'] as num).toDouble()),
      );
    });
