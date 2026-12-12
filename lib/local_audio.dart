import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

const _secure = FlutterSecureStorage();
final _aes = AesGcm.with256bits();
const _magic = [65, 85, 69, 78, 67, 49]; // AUENC1

/// 把本机待上传的录音封成 AES-GCM。播放前再解开。
Future<Uint8List> sealBytes(Uint8List plain, List<int> keyBytes) async {
  final box = await _aes.encrypt(plain, secretKey: SecretKey(keyBytes));
  return Uint8List.fromList([
    ..._magic,
    ...box.nonce,
    ...box.mac.bytes,
    ...box.cipherText,
  ]);
}

Future<Uint8List> openBytes(Uint8List sealed, List<int> keyBytes) async {
  if (sealed.length < _magic.length + 12 + 16) {
    throw StateError('录音文件不完整');
  }
  for (var i = 0; i < _magic.length; i++) {
    if (sealed[i] != _magic[i]) throw StateError('录音文件无法打开');
  }
  final nonce = sealed.sublist(_magic.length, _magic.length + 12);
  final mac = sealed.sublist(_magic.length + 12, _magic.length + 28);
  final cipher = sealed.sublist(_magic.length + 28);
  final clear = await _aes.decrypt(
    SecretBox(cipher, nonce: nonce, mac: Mac(mac)),
    secretKey: SecretKey(keyBytes),
  );
  return Uint8List.fromList(clear);
}

bool pendingOwnedBy(Map<String, dynamic> json, String userId) =>
    userId.isNotEmpty && json['owner'] == userId;

String pendingFileName(String userId) => 'pending_visit_audio_$userId.json';

bool localRecordingOwnedBy(String path, String userId) {
  if (userId.isEmpty || path.isEmpty) return false;
  return path.replaceAll('\\', '/').contains('/recordings/$userId/');
}

Future<List<int>> recordingKey(String userId) async {
  final name = 'recording_key_$userId';
  final existing = await _secure.read(key: name);
  if (existing != null && existing.isNotEmpty) return base64Decode(existing);
  final created = await (await _aes.newSecretKey()).extractBytes();
  await _secure.write(key: name, value: base64Encode(created));
  return created;
}

Future<Directory> accountRecordingsDir(String userId) async {
  final root = await getApplicationDocumentsDirectory();
  final dir = Directory('${root.path}/recordings/$userId');
  if (!dir.existsSync()) await dir.create(recursive: true);
  return dir;
}

Future<String> sealRecordingFile(String plainPath, String userId) async {
  if (!localRecordingOwnedBy(plainPath, userId)) {
    throw StateError('这段录音不属于当前账号');
  }
  final file = File(plainPath);
  final sealed = await sealBytes(
    Uint8List.fromList(await file.readAsBytes()),
    await recordingKey(userId),
  );
  final out = plainPath.endsWith('.enc') ? plainPath : '$plainPath.enc';
  await File(out).writeAsBytes(sealed, flush: true);
  if (out != plainPath && file.existsSync()) {
    try {
      await file.delete();
    } catch (_) {}
  }
  return out;
}

Future<Uint8List> readRecording(String path, String userId) async {
  if (!localRecordingOwnedBy(path, userId)) {
    throw StateError('这段录音不属于当前账号');
  }
  final bytes = Uint8List.fromList(await File(path).readAsBytes());
  if (!path.endsWith('.enc')) return bytes;
  return openBytes(bytes, await recordingKey(userId));
}

Future<String> playableRecording(String path, String userId) async {
  if (!path.endsWith('.enc')) {
    if (!localRecordingOwnedBy(path, userId)) {
      throw StateError('这段录音不属于当前账号');
    }
    return path;
  }
  final clear = await readRecording(path, userId);
  final tmp = File(
    '${(await getTemporaryDirectory()).path}/play_${DateTime.now().microsecondsSinceEpoch}.m4a',
  );
  await tmp.writeAsBytes(clear, flush: true);
  return tmp.path;
}

Future<void> deleteUnscopedRecordings() async {
  final root = await getApplicationDocumentsDirectory();
  final legacy = File('${root.path}/pending_visit_audio.json');
  if (legacy.existsSync()) {
    try {
      final decoded = jsonDecode(await legacy.readAsString());
      if (decoded is Map && decoded['local'] is String) {
        final audio = File('${decoded['local']}');
        if (audio.existsSync()) await audio.delete();
      }
    } catch (_) {}
    try {
      await legacy.delete();
    } catch (_) {}
  }
  final folder = Directory('${root.path}/recordings');
  if (!folder.existsSync()) return;
  await for (final entity in folder.list(followLinks: false)) {
    if (entity is! File) continue;
    try {
      await entity.delete();
    } catch (_) {}
  }
}

Future<void> wipeLocalAccount(String userId) async {
  if (userId.isEmpty) return;
  final root = await getApplicationDocumentsDirectory();
  final pending = File('${root.path}/${pendingFileName(userId)}');
  if (pending.existsSync()) {
    try {
      final decoded = jsonDecode(await pending.readAsString());
      if (decoded is Map && decoded['local'] is String) {
        final audio = File('${decoded['local']}');
        if (audio.existsSync()) await audio.delete();
      }
    } catch (_) {}
    try {
      await pending.delete();
    } catch (_) {}
  }
  final dir = Directory('${root.path}/recordings/$userId');
  if (dir.existsSync()) {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  }
  try {
    final all = await _secure.readAll();
    for (final key in all.keys) {
      if (key.startsWith('schedule_templates_${userId}_') ||
          key == 'recording_key_$userId' ||
          key == 'current_member_$userId' ||
          key == 'seen_activity_$userId') {
        await _secure.delete(key: key);
      }
    }
  } catch (_) {}
  await deleteUnscopedRecordings();
}
