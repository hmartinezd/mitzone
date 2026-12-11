import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mitzone/features/nearby/data/add_friends_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('empty lookup responses use the normal missing-handle states', () async {
    final called = <String>[];
    final client = SupabaseClient(
      'https://fixture.example',
      'fixture-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        called.add(request.url.pathSegments.last);
        expect(
          request.headers['accept'],
          isNot(contains('application/vnd.pgrst.object+json')),
        );
        return http.Response(
          '[]',
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(client.dispose);
    final repository = AddFriendsRepository(client);
    expect(await repository.ownHandle(), isNull);
    expect(await repository.find(username: 'unregistered'), isNull);
    expect(called, ['my_friend_handle', 'find_friend']);
  });

  test(
    'one result supplies the profile link token and search result',
    () async {
      const token = '01111111-2222-4333-8444-555555555555';
      final client = SupabaseClient(
        'https://fixture.example',
        'fixture-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          final isOwnHandle =
              request.url.pathSegments.last == 'my_friend_handle';
          final row = isOwnHandle
              ? {
                  'username': 'account',
                  'share_token': token,
                  'discoverable': true,
                }
              : {'username': 'other', 'display_name': 'Other profile'};
          return http.Response(
            jsonEncode([row]),
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);
      final repository = AddFriendsRepository(client);
      final own = await repository.ownHandle();
      expect(own?.discoverable, isTrue);
      expect(parseProfileLink(profileLink(own!.shareToken)), token);
      expect((await repository.find(username: 'other'))?.username, 'other');
    },
  );
}
