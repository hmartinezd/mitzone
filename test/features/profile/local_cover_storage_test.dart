import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitzone/features/profile/data/local_cover_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('covers strip source metadata and remain isolated by account', () async {
    final cache = await Directory.systemTemp.createTemp('mitzone-cover-test-');
    addTearDown(() => cache.delete(recursive: true));
    final storage = LocalCoverStorage(cacheDirectory: () async => cache);
    final source = File('${cache.path}/source.png');
    await source.writeAsBytes(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAIAAAB7QOjdAAAAFHRFWHRHUFMAcHJpdmF0ZS1sb2NhdGlvbiw1mt8AAAAPSURBVHicYzBParmy3hwACVwC2EEGJfoAAAAASUVORK5CYII=',
      ),
    );
    const owner = '../account-a';

    final cover = await storage.replace(owner, source);
    expect(cover.path, startsWith('${cache.path}/home_covers/'));
    expect(cover.path, isNot(contains('../')));
    expect(
      latin1.decode(await cover.readAsBytes()),
      isNot(contains('private-location')),
    );
    expect(await storage.read('account-b'), isNull);
    expect((await storage.read(owner))?.path, cover.path);

    final invalid = File('${cache.path}/invalid.png');
    await invalid.writeAsString('not an image');
    await expectLater(storage.replace(owner, invalid), throwsA(anything));
    expect(await storage.read(owner), isNotNull);

    await storage.replace('account-b', source);
    await storage.remove(owner);
    expect(await storage.read(owner), isNull);
    expect(await storage.read('account-b'), isNotNull);
  });
}
