import 'dart:convert';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart' show FunctionException;

import 'domain.dart';
import 'pdf_sheets.dart';
import 'photo_quality.dart';
import 'recognize_batch.dart';
import 'store.dart';

class RecognizeException implements Exception {
  RecognizeException(this.code, this.message);
  final String? code;
  final String message;

  @override
  String toString() => message;
}

class RecognizeResult {
  RecognizeResult(
    this.draft,
    this.notes,
    this.quality, {
    this.pageStatuses = const [],
  });
  final Json draft;
  final List<String> notes;
  final String quality;
  final List<String> pageStatuses;
}

String? functionCode(FunctionException e) {
  final details = e.details;
  if (details is Map && details['error'] is String)
    return details['error'] as String;
  if (details is String) {
    try {
      final decoded = jsonDecode(details);
      if (decoded is Map && decoded['error'] is String)
        return decoded['error'] as String;
    } catch (_) {}
  }
  if (e.status == 429) return 'quota';
  if (e.status == 503) return 'recognition_not_configured';
  return null;
}

String recognitionMessage(String? code) => switch (code) {
  'recognition_not_configured' => '识别服务还没配好。原件可以留下，稍后再点重新识别。',
  'quota' => '本月或这一小时的识别页数用完了。原件可以留下，自己填一下。',
  'capacity' => '识别服务暂时比较忙，请过一会儿再试。原件还在。',
  'pdf_password' => '这份 PDF 有密码，打不开。请去掉密码后再选。',
  'pdf_damaged' => '这份 PDF 损坏了，读不了。请重新下载，或改用截图。',
  'too_large' || 'photo_too_large' => '文件太大，识别不了。请换成 20 MB 以内的文件。',
  'photo_dark' => photoIssueText(PhotoIssue.dark),
  'photo_blur' => photoIssueText(PhotoIssue.blur),
  'photo_skew' => '这张照片有点歪，字对不齐。转一下再认，或重拍。',
  'pdf_render_unavailable' =>
    '云端没能把 PDF 画成图片，这次没有开始逐项识别。请重新识别；页面能预览时，会把每一页交给模型。',
  'rate_limit_unavailable' => '识别服务暂时不可用。原件还在，可以稍后再试。',
  'invalid_path' => '原件的保存位置不符合要求，这次没有开始识别。请重新选一次文件。',
  'file_not_found' => '刚上传的原件没有找到，请重新上传。',
  'recognition_failed' => '模型没有返回分条目结果。可以重新识别，或自己填。原件还在。',
  _ => '没能自动认出来。可以重新识别，或自己填。原件还在。',
};

RecognizeResult takeDraft(Map<String, dynamic> map) {
  final failed = <int>[
    for (final n in (map.remove('failed_pages') as List? ?? const []))
      if (n is num) n.toInt(),
  ];
  final quality = '${map.remove('quality') ?? 'ok'}';
  final truncated = map.remove('truncated') == true;
  map.remove('page_count');
  map.remove('job_id');
  map.remove('status');
  map.remove('wait_ms');
  map.remove('done');
  map.remove('total');
  return RecognizeResult(map, [
    if (truncated) '页数比较多，先认了前 $recognizePageCap 页。整份原件都会保存。',
    if (failed.isNotEmpty) '第 ${failed.join('、')} 页没认出来，其他页已经放在一起。原件都留着。',
  ], quality);
}

const recognizeStepCap = 160;

/// 多张图或 PDF 交给后台按页做。单张图片仍一次返回，避免拖慢最常见的那条路径。
bool recognizeInBackground(List<String> paths) {
  return paths.length > 1 ||
      paths.any((path) => path.toLowerCase().endsWith('.pdf'));
}

Future<Map<String, dynamic>> _postRecognize(
  RecordStore store,
  Map<String, dynamic> body,
) async {
  try {
    final res = await store.client.functions.invoke('recognize', body: body);
    final data = res.data;
    if (data is! Map) {
      throw RecognizeException(
        'recognition_failed',
        recognitionMessage('recognition_failed'),
      );
    }
    final map = Map<String, dynamic>.from(data);
    if (map['error'] is String) {
      final code = map['error'] as String;
      throw RecognizeException(code, recognitionMessage(code));
    }
    return map;
  } on RecognizeException {
    rethrow;
  } on FunctionException catch (e) {
    final code = functionCode(e);
    throw RecognizeException(code, recognitionMessage(code));
  }
}

Future<RecognizeResult> invokeRecognize(
  RecordStore store,
  List<String> paths,
) async {
  if (paths.isEmpty) {
    throw RecognizeException(
      'invalid_path',
      recognitionMessage('invalid_path'),
    );
  }
  if (!recognizeInBackground(paths)) {
    return takeDraft(await _postRecognize(store, {'paths': paths}));
  }
  final started = await _postRecognize(store, {
    'paths': paths,
    'action': 'start',
  });
  final jobId = '${started['job_id'] ?? ''}';
  // 还没部署后台任务时，云函数会忽略 action，直接返回识别结果。
  if (jobId.isEmpty) return takeDraft(started);
  for (var i = 0; i < recognizeStepCap; i++) {
    final step = await _postRecognize(store, {
      'action': 'step',
      'job_id': jobId,
    });
    final status = '${step['status'] ?? ''}';
    if (status == 'done') return takeDraft(step);
    final waitMs = (step['wait_ms'] as num?)?.toInt() ?? 0;
    if (waitMs > 0) {
      await Future<void>.delayed(
        Duration(milliseconds: waitMs.clamp(200, 3000)),
      );
    }
  }
  throw RecognizeException(
    'recognition_failed',
    recognitionMessage('recognition_failed'),
  );
}

class PathRecognition {
  const PathRecognition({
    this.draft,
    this.notes = const [],
    this.quality = 'ok',
    this.error,
  });

  final Json? draft;
  final List<String> notes;
  final String quality;
  final String? error;
  bool get ok => draft != null;
}

/// 每一条路径单独交给模型。一次请求里只认第一页时，后面的图和页不会被丢掉。
Future<List<PathRecognition>> recognizePathsSeparately(
  RecordStore store,
  List<String> paths,
) async {
  final out = <PathRecognition>[];
  for (final path in paths) {
    try {
      final result = await invokeRecognize(store, [path]);
      out.add(
        PathRecognition(
          draft: result.draft,
          notes: result.notes,
          quality: result.quality,
        ),
      );
    } on RecognizeException catch (e) {
      out.add(PathRecognition(error: e.message));
    }
  }
  return out;
}

/// 已保存的原件再认一次。PDF 先在手机上按页画成图片，每一页单独识别后再合并。
Future<RecognizeResult> recognizeStoredFiles(
  RecordStore store,
  List<Json> files,
) async {
  final paths = <String>[];
  final temps = <String>[];
  var skipped = 0;
  try {
    for (final file in files) {
      final path = '${file['path'] ?? ''}';
      if (path.isEmpty) continue;
      final mime = '${file['mime'] ?? ''}';
      final isPdf =
          mime == 'application/pdf' || path.toLowerCase().endsWith('.pdf');
      if (!isPdf) {
        if (paths.length >= maxRecognizePaths) {
          skipped++;
          continue;
        }
        paths.add(path);
        continue;
      }
      final bytes = await store.download(originalsBucket, path);
      List<Uint8List> sheets = const [];
      try {
        sheets = await rasterPdfPages(bytes);
      } catch (_) {
        sheets = const [];
      }
      if (sheets.isEmpty) {
        if (paths.length >= maxRecognizePaths) {
          skipped++;
          continue;
        }
        paths.add(path);
        continue;
      }
      for (final sheet in sheets) {
        if (paths.length >= maxRecognizePaths) {
          skipped++;
          continue;
        }
        final uploaded = await store.upload(
          originalsBucket,
          sheet,
          contentType: 'image/jpeg',
          ext: 'jpg',
        );
        temps.add(uploaded);
        paths.add(uploaded);
      }
    }
    if (paths.isEmpty) {
      throw RecognizeException(null, '没有可以识别的原件。');
    }
    final pages = await recognizePathsSeparately(store, paths);
    final drafts = [
      for (final page in pages)
        if (page.draft != null) page.draft!,
    ];
    if (drafts.isEmpty) {
      final message = pages.map((page) => page.error).whereType<String>().firstOrNull;
      throw RecognizeException(null, message ?? recognitionMessage(null));
    }
    final failed = <int>[
      for (var i = 0; i < pages.length; i++)
        if (!pages[i].ok) i + 1,
    ];
    final notes = <String>[
      if (skipped > 0) '页数比较多，先认了前 $maxRecognizePaths 页。整份原件都还在。',
      if (failed.isNotEmpty) '第 ${failed.join('、')} 页没认出来，其他页已经放在一起。原件都留着。',
      for (final page in pages) ...page.notes,
    ];
    final quality = pages
        .map((page) => page.quality)
        .firstWhere((value) => value != 'ok', orElse: () => 'ok');
    return RecognizeResult(
      mergeRecognizedPages(drafts),
      notes,
      quality,
      pageStatuses: [
        for (final page in pages) page.ok ? 'ok' : 'failed',
        for (var i = 0; i < skipped; i++) 'skipped',
      ],
    );
  } finally {
    if (temps.isNotEmpty) {
      try {
        await store.removeFiles(originalsBucket, temps);
      } catch (_) {}
    }
  }
}
