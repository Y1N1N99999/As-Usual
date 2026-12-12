import 'dart:typed_data';

import 'package:as_usual/local_audio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sealed recordings round-trip and reject another key', () async {
    final key = List<int>.generate(32, (i) => i + 1);
    final plain = Uint8List.fromList([
      for (var i = 0; i < 64; i++) i,
    ]);
    final sealed = await sealBytes(plain, key);
    expect(sealed.sublist(0, 6), [65, 85, 69, 78, 67, 49]);
    expect(await openBytes(sealed, key), plain);
    final other = List<int>.generate(32, (i) => 255 - i);
    expect(openBytes(sealed, other), throwsA(anything));
  });

  test('pending audio and local files stay with their account', () {
    expect(pendingOwnedBy({'owner': 'user-a'}, 'user-a'), isTrue);
    expect(pendingOwnedBy({'owner': 'user-a'}, 'user-b'), isFalse);
    expect(pendingOwnedBy({}, 'user-a'), isFalse);
    expect(
      localRecordingOwnedBy('/data/recordings/user-a/visit.m4a.enc', 'user-a'),
      isTrue,
    );
    expect(
      localRecordingOwnedBy('/data/recordings/user-a/visit.m4a.enc', 'user-b'),
      isFalse,
    );
    expect(
      localRecordingOwnedBy('/data/recordings/visit.m4a', 'user-a'),
      isFalse,
    );
  });
}
