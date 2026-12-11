import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mitzone/features/moments/data/moment_photos_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('downloads binary bytes through the private Edge endpoint', () async {
    final binary = Uint8List.fromList([137, 80, 78, 71]);
    final client = SupabaseClient(
      'https://fixture.example',
      'fixture-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        expect(request.url.path, '/functions/v1/moment-photos');
        expect(jsonDecode(request.body), {
          'action': 'read',
          'photo': 'photo',
          'thumbnail': true,
        });
        return http.Response.bytes(
          binary,
          200,
          request: request,
          headers: {
            'Content-Type': 'application/octet-stream',
            'Cache-Control': 'private, no-store',
          },
        );
      }),
    );
    addTearDown(client.dispose);
    expect(
      await MomentPhotosRepository(client).read('photo', thumbnail: true),
      binary,
    );
  });
}
