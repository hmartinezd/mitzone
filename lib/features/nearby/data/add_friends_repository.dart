import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/auth/auth_providers.dart';

final friendUsernamePattern = RegExp(r'^[a-z0-9_]{3,24}$');
final _shareToken = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

const _profileHost = 'venkoi.com';
const _profilePath = '/mitzone/profile/';
const _shareHttps = bool.fromEnvironment('ENABLE_HTTPS_PROFILE_LINKS');

Uri profileLink(String token) => _shareHttps
    ? Uri.https(_profileHost, '$_profilePath$token')
    : Uri(scheme: 'mitzone', host: 'profile', path: '/$token');

String? parseProfileLink(Uri? uri) {
  if (uri == null ||
      uri.hasPort ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    return null;
  }
  final String prefix;
  if (uri.scheme == 'https' && uri.host == _profileHost) {
    prefix = _profilePath;
  } else if (uri.scheme == 'mitzone' && uri.host == 'profile') {
    prefix = '/';
  } else {
    return null;
  }
  if (!uri.path.startsWith(prefix)) return null;
  final token = uri.path.substring(prefix.length);
  return _shareToken.hasMatch(token) ? token : null;
}

typedef FriendHandle = ({
  String username,
  String shareToken,
  bool discoverable,
});
typedef FriendSearchResult = ({String username, String displayName});

final addFriendsRepositoryProvider = Provider<AddFriendsRepository?>(
  (ref) => ref.watch(productionModeProvider)
      ? AddFriendsRepository(Supabase.instance.client)
      : null,
);

final friendHandleProvider = FutureProvider.autoDispose<FriendHandle?>(
  (ref) =>
      ref.watch(addFriendsRepositoryProvider)?.ownHandle() ?? Future.value(),
);

final directRequestSenderProvider = FutureProvider.autoDispose
    .family<String?, String>(
      (ref, id) =>
          ref.watch(addFriendsRepositoryProvider)?.requestSender(id) ??
          Future.value(),
    );

class AddFriendsRepository {
  const AddFriendsRepository(this.client);
  final SupabaseClient client;

  Future<FriendHandle?> ownHandle() async {
    // These lookups can return zero rows. Keep PostgREST's array response.
    final rows = await client.rpc('my_friend_handle').select();
    if (rows.isEmpty) return null;
    final row = rows.single;
    return (
      username: row['username'] as String,
      shareToken: row['share_token'] as String,
      discoverable: row['discoverable'] as bool,
    );
  }

  Future<void> setHandle(String username, bool discoverable) async {
    await client.rpc(
      'set_friend_handle',
      params: {'p_username': username, 'p_discoverable': discoverable},
    );
  }

  Future<FriendSearchResult?> find({String? username, String? token}) async {
    final rows = await client
        .rpc(
          'find_friend',
          params: {'p_username': username, 'p_share_token': token},
        )
        .select();
    if (rows.isEmpty) return null;
    final row = rows.single;
    return (
      username: row['username'] as String,
      displayName: row['display_name'] as String,
    );
  }

  Future<void> send(String username) async {
    await client.rpc(
      'send_direct_connection_request',
      params: {'p_username': username},
    );
  }

  Future<String?> requestSender(String id) async =>
      await client.rpc('direct_request_sender', params: {'p_request_id': id})
          as String?;
}
