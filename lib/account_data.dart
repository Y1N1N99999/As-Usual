import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'local_audio.dart';
import 'store.dart';

class ExportBundle {
  const ExportBundle({
    required this.files,
    required this.expected,
    required this.got,
    required this.failed,
    this.failedKeys = const [],
    this.folder = '',
  });
  final List<File> files;
  final int expected;
  final int got;
  final List<String> failed;
  final List<String> failedKeys;
  final String folder;
}

/// 用户点按后导出自己的云端资料，以及这台手机上的日程模板。
Future<ExportBundle> exportAccountBundle(
  RecordStore store, {
  Set<String>? onlyKeys,
  ExportBundle? previous,
}) async {
  final raw = await store.client.rpc('export_my_data');
  final data = Map<String, dynamic>.from(raw as Map);
  final templates = <String, List<Map<String, dynamic>>>{};
  final templateErrors = <String>[];
  for (final member in store.members.where((m) => m.owner == store.uid)) {
    try {
      final items = await store.loadScheduleTemplates(member.id);
      if (items.isEmpty) continue;
      templates[member.id] = [for (final item in items) item.toJson()];
    } catch (_) {
      templateErrors.add('本机日程模板读取失败：${store.displayName(member)}');
    }
  }
  data['schedule_templates'] = templates;

  final folder = previous != null && previous.folder.isNotEmpty
      ? Directory(previous.folder)
      : Directory(
          '${(await getTemporaryDirectory()).path}/as_usual_export_${DateTime.now().millisecondsSinceEpoch}',
        );
  await folder.create(recursive: true);
  final files = <File>[
    File('${folder.path}/如常资料.json'),
    File('${folder.path}/请先读我.txt'),
  ];
  await files[0].writeAsString(
    const JsonEncoder.withIndent('  ').convert(data),
  );
  await files[1].writeAsString(
    '这是你从「如常」导出的资料。看病录音和转写里可能有别人的话。请不要在未经允许时公开或发到网上。\n',
  );

  final listed = data['files'];
  final seen = <String>{};
  final failed = <String>[...templateErrors];
  final failedKeys = <String>[];
  var expected = 0;
  var got = previous?.got ?? 0;
  var index = previous?.files.length ?? 0;
  if (previous != null) {
    files
      ..clear()
      ..addAll(previous.files);
  }
  if (listed is List) {
    for (final item in listed) {
      if (item is! Map) continue;
      final bucket = '${item['bucket']}';
      final path = '${item['path']}';
      if (bucket != originalsBucket && bucket != recordingsBucket) continue;
      if (path.isEmpty || path.contains('..') || path.startsWith('/')) {
        failed.add('路径无效');
        continue;
      }
      final key = '$bucket|$path';
      if (!seen.add(key)) continue;
      expected++;
      if (onlyKeys != null && !onlyKeys.contains(key)) continue;
      if (previous != null && !previous.failedKeys.contains(key)) continue;
      index++;
      try {
        final bytes = await store.download(bucket, path);
        if (bytes.isEmpty) throw StateError('empty');
        final name = path.split('/').where((part) => part.isNotEmpty).last;
        final file = File('${folder.path}/$index-$bucket-$name');
        await file.writeAsBytes(bytes);
        files.add(file);
        got++;
      } catch (_) {
        failed.add('$bucket/${nameSafe(path)}');
        failedKeys.add(key);
      }
    }
  }
  return ExportBundle(
    files: files,
    expected: expected,
    got: got,
    failed: failed,
    failedKeys: failedKeys,
    folder: folder.path,
  );
}

Future<void> cleanupExportFolder(String folder) async {
  if (folder.trim().isEmpty) return;
  final dir = Directory(folder);
  if (await dir.exists()) await dir.delete(recursive: true);
}

String nameSafe(String path) =>
    path.split('/').where((part) => part.isNotEmpty).last;

Future<void> deleteAccountAndLocal(RecordStore store) async {
  final uid = store.uid;
  await store.client.rpc('delete_my_account');
  await wipeLocalAccount(uid);
  await store.client.auth.signOut();
}
