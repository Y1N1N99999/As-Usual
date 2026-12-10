import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:disk_space_plus/disk_space_plus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FunctionException;
import 'domain.dart';
import 'photo_quality.dart';
import 'store.dart';
import 'ui_common.dart';

class ShotPage {
  ShotPage({required this.bytes, required this.mime, required this.label});
  Uint8List bytes;
  String mime;
  String label;
  String? remotePath;

  bool get pdf => mime == 'application/pdf';
}

class CaptureReady {
  CaptureReady({
    required this.files,
    required this.draft,
    required this.recognized,
    required this.hash,
    this.preview,
    this.warning,
    this.duplicateId,
  });

  factory CaptureReady.duplicate(String id) => CaptureReady(
    files: const [],
    draft: const {},
    recognized: false,
    hash: '',
    duplicateId: id,
  );

  final List<Json> files;
  final Json draft;
  final bool recognized;
  final String hash;
  final Uint8List? preview;
  final String? warning;
  final String? duplicateId;
}

/// 选完照片或 PDF 后先给用户看，再上传、再识别。
class CapturePage extends StatefulWidget {
  const CapturePage({super.key, required this.store, required this.pages});
  final RecordStore store;
  final List<ShotPage> pages;

  @override
  State<CapturePage> createState() => _CapturePageState();
}

enum _Fix { retake, rotate, accept, manual }

class _CapturePageState extends State<CapturePage> {
  late final List<ShotPage> pages = widget.pages;
  final pager = PageController();
  int index = 0;
  bool busy = false;
  bool allowPop = false;
  String status = '';
  String? holdError;
  bool offerCleanup = false;

  @override
  void dispose() {
    pager.dispose();
    super.dispose();
  }

  ShotPage? get current => pages.isEmpty ? null : pages[index.clamp(0, pages.length - 1)];

  Future<void> _pop([CaptureReady? ready]) async {
    setState(() => allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context, ready);
    });
  }

  Future<void> _cancel() async {
    if (busy) return;
    final paths = [for (final p in pages) if (p.remotePath != null) p.remotePath!];
    for (final p in pages) {
      p.remotePath = null;
    }
    if (paths.isNotEmpty) {
      try {
        await widget.store.removeFiles(originalsBucket, paths);
      } catch (_) {}
    }
    await _pop();
  }

  Future<Uint8List?> _jpegFile(String path) async {
    final b = await FlutterImageCompress.compressWithFile(
      path,
      minWidth: 2000,
      minHeight: 2000,
      quality: 85,
      format: CompressFormat.jpeg,
      keepExif: false,
    );
    if (b == null || b.isEmpty) return null;
    return Uint8List.fromList(b);
  }

  Future<void> _rotate(int degrees) async {
    final page = current;
    if (page == null || page.pdf || busy) return;
    setState(() => busy = true);
    try {
      final out = await FlutterImageCompress.compressWithList(
        page.bytes,
        quality: 85,
        rotate: degrees,
        format: CompressFormat.jpeg,
        keepExif: false,
      );
      if (out.isEmpty) throw StateError('这张照片转不过去，请重拍。');
      final old = page.remotePath;
      page
        ..bytes = Uint8List.fromList(out)
        ..mime = 'image/jpeg'
        ..remotePath = null;
      if (old != null) {
        try {
          await widget.store.removeFiles(originalsBucket, [old]);
        } catch (_) {}
      }
    } catch (e) {
      if (mounted) message(context, humanError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _retake() async {
    if (busy) return;
    final shot = await ImagePicker().pickImage(source: ImageSource.camera);
    if (shot == null) return;
    final bytes = await _jpegFile(shot.path);
    if (bytes == null) {
      if (mounted) message(context, '这张照片处理失败，请再拍一张。');
      return;
    }
    if (bytes.length > maxOriginalBytes) {
      if (mounted) message(context, '这张照片超过 20 MB，请离近一点重新拍，或少拍一点。');
      return;
    }
    final page = current;
    if (page == null) {
      setState(() => pages.add(ShotPage(bytes: bytes, mime: 'image/jpeg', label: '第 1 页')));
      return;
    }
    final old = page.remotePath;
    setState(() {
      page
        ..bytes = bytes
        ..mime = 'image/jpeg'
        ..label = page.pdf ? '照片' : page.label
        ..remotePath = null;
    });
    if (old != null) {
      try {
        await widget.store.removeFiles(originalsBucket, [old]);
      } catch (_) {}
    }
  }

  Future<void> _add() async {
    if (busy || pages.length >= 10) {
      if (pages.length >= 10 && mounted) message(context, '一次最多 10 页。');
      return;
    }
    final source = await showSheet<String>(
      context,
      Builder(
        builder: (c) => SheetFrame(title: '再加一页', children: [
          BigChoice(icon: Icons.photo_camera_outlined, title: '拍照', subtitle: '再拍一页', onTap: () => Navigator.pop(c, 'camera')),
          BigChoice(icon: Icons.photo_library_outlined, title: '从相册选', subtitle: '可以多选', onTap: () => Navigator.pop(c, 'gallery')),
          BigChoice(icon: Icons.picture_as_pdf_outlined, title: '加一份 PDF', subtitle: '多页会按页识别', onTap: () => Navigator.pop(c, 'pdf')),
        ]),
      ),
    );
    if (source == null || !mounted) return;
    try {
      if (source == 'pdf') {
        final picked = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['pdf'], withData: true);
        if (picked == null || picked.files.isEmpty) return;
        final bytes = picked.files.first.bytes;
        if (bytes == null || bytes.isEmpty) throw StateError('无法读取所选 PDF 文件，请重新选择。');
        if (bytes.length > maxOriginalBytes) throw StateError('PDF 太大了，请控制在 20 MB 以内。');
        setState(() => pages.add(ShotPage(bytes: Uint8List.fromList(bytes), mime: 'application/pdf', label: picked.files.first.name)));
      } else {
        final picker = ImagePicker();
        final List<XFile> files;
        if (source == 'camera') {
          final shot = await picker.pickImage(source: ImageSource.camera);
          files = [?shot];
        } else {
          files = await picker.pickMultiImage();
        }
        if (files.isEmpty) return;
        for (final x in files) {
          if (pages.length >= 10) break;
          final bytes = await _jpegFile(x.path);
          if (bytes == null) throw StateError('有一张照片处理失败，请重新选择。');
          if (bytes.length > maxOriginalBytes) throw StateError('有一张照片超过 20 MB，请重新拍摄或选择较小的图片。');
          pages.add(ShotPage(bytes: bytes, mime: 'image/jpeg', label: '第 ${pages.length + 1} 页'));
        }
        setState(() {});
      }
    } catch (e) {
      if (mounted) message(context, humanError(e));
    }
  }

  Future<void> _delete() async {
    final page = current;
    if (page == null || busy) return;
    final old = page.remotePath;
    setState(() {
      pages.removeAt(index);
      if (index >= pages.length) index = pages.isEmpty ? 0 : pages.length - 1;
    });
    if (old != null) {
      try {
        await widget.store.removeFiles(originalsBucket, [old]);
      } catch (_) {}
    }
    if (pages.isEmpty && mounted) await _pop();
  }

  Future<_Fix?> _askFix(String text, {required bool allowAccept}) {
    return showDialog<_Fix>(
      context: context,
      builder: (c) => AlertDialog(
        content: Text(text, style: const TextStyle(fontSize: 17, height: 1.5)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, _Fix.retake), child: const Text('重拍')),
          TextButton(onPressed: () => Navigator.pop(c, _Fix.rotate), child: const Text('转一下')),
          TextButton(onPressed: () => Navigator.pop(c, _Fix.manual), child: const Text('自己填')),
          if (allowAccept) TextButton(onPressed: () => Navigator.pop(c, _Fix.accept), child: const Text('就用这次的')),
        ],
      ),
    );
  }

  Future<void> _freeUp() async {
    await showSheet<void>(
      context,
      ListenableBuilder(
        listenable: widget.store,
        builder: (c, _) {
          final docs = widget.store.of('doc').where((d) => filesOf(d).isNotEmpty).toList();
          return SheetFrame(title: '删掉不需要的原件', children: [
            const Text('删的是照片和 PDF。认出来的文字还在。', style: TextStyle(height: 1.5)),
            if (docs.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('现在没有原件', style: TextStyle(color: muted))),
            for (final d in docs)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${d.data['title'] ?? d.data['category']}'),
                subtitle: Text(monthDay(d.data['date'])),
                trailing: TextButton(
                  onPressed: () async {
                    try {
                      final paths = [for (final f in filesOf(d)) '${f['path']}'];
                      await widget.store.removeFiles(originalsBucket, paths);
                      await widget.store.save('doc', {...d.data, 'files': <Json>[]}, old: d);
                      await widget.store.refreshStatus();
                      if (c.mounted) message(c, '原件已删除');
                    } catch (e) {
                      if (c.mounted) message(c, humanError(e));
                    }
                  },
                  child: const Text('删除原件', style: TextStyle(color: rose)),
                ),
              ),
          ]);
        },
      ),
    );
  }

  String _hash() => sha256.convert([for (final p in pages) ...p.bytes]).toString();

  Json _blank() => {'category': '其他', 'title': '其他', 'date': newDay(), 'hospital': '', 'items': <Json>[]};

  Uint8List? get _preview {
    final shot = pages.where((p) => !p.pdf).firstOrNull;
    return shot?.bytes;
  }

  List<Json> get _files => [
    for (final p in pages)
      if (p.remotePath != null) {'path': p.remotePath, 'mime': p.mime},
  ];

  Future<void> _finish({required bool recognized, required Json draft, String? warning}) {
    if ('${draft['date'] ?? ''}'.isEmpty) draft['date'] = newDay();
    if ('${draft['title'] ?? ''}'.isEmpty) draft['title'] = draft['category'] ?? '其他';
    return _pop(CaptureReady(
      files: _files,
      draft: draft,
      recognized: recognized,
      hash: _hash(),
      preview: _preview,
      warning: warning,
    ));
  }

  Future<int?> _phoneFree() async {
    try {
      final mb = await DiskSpacePlus().getFreeDiskSpace;
      if (mb == null || mb.isNaN || mb.isInfinite) return null;
      return (mb * 1024 * 1024).round();
    } catch (_) {
      return null;
    }
  }

  Future<void> _start({bool skipQuality = false}) async {
    if (busy || pages.isEmpty) return;
    setState(() {
      busy = true;
      holdError = null;
      offerCleanup = false;
      status = '正在检查…';
    });
    try {
      var largest = 0;
      var total = 0;
      for (final p in pages) {
        total += p.bytes.length;
        if (p.bytes.length > largest) largest = p.bytes.length;
      }
      await widget.store.refreshStatus();
      var used = widget.store.status.storageUsed;
      var limit = widget.store.status.storageLimit;
      if (limit <= 0) limit = widget.store.isFamily ? 20 * 1024 * 1024 * 1024 : 1024 * 1024 * 1024;
      final remote = await widget.store.originalSpace(total <= 0 ? 1 : total);
      if (remote != null) {
        used = (remote['used'] as num?)?.toInt() ?? used;
        limit = (remote['limit'] as num?)?.toInt() ?? limit;
      }
      final phone = await _phoneFree();
      final blocked = uploadSpaceBlock(incomingBytes: total, usedBytes: used, limitBytes: limit, phoneFreeBytes: phone, largestFileBytes: largest);
      if (blocked != null) {
        setState(() {
          busy = false;
          holdError = blocked;
          offerCleanup = blocked.contains('云端');
        });
        return;
      }

      if (!skipQuality) {
        for (final p in pages) {
          if (p.pdf) {
            final pdf = inspectPdf(p.bytes);
            if (pdf == PdfIssue.damaged) throw StateError('所选文件不是有效的 PDF。请重新下载，或改用截图。');
            if (pdf == PdfIssue.password && mounted) {
              final go = await confirm(context, '这份 PDF 可能有密码', '如果打不开，请去掉密码后再选。也可以继续，识别不了时原件仍会留下。', ok: '继续');
              if (!go) {
                setState(() => busy = false);
                return;
              }
            }
            continue;
          }
          final issue = inspectPhoto(p.bytes);
          if (issue == null) continue;
          setState(() => busy = false);
          final fix = await _askFix(photoIssueText(issue), allowAccept: false);
          if (!mounted || fix == null || fix == _Fix.rotate) return;
          if (fix == _Fix.retake) {
            await _retake();
            return;
          }
          if (fix == _Fix.manual) {
            setState(() => busy = true);
            await _upload();
            await _finish(recognized: false, draft: _blank(), warning: photoIssueText(issue));
          }
          return;
        }
      }

      final hash = _hash();
      final dup = widget.store.of('doc').where((d) => d.data['source_hash'] == hash).firstOrNull;
      if (dup != null) {
        await _pop(CaptureReady.duplicate(dup.id));
        return;
      }

      await _upload();
      setState(() => status = '正在认是什么报告…');
      final res = await widget.store.client.functions.invoke('recognize', body: {'paths': [for (final p in pages) p.remotePath]});
      final map = Map<String, dynamic>.from(res.data as Map);
      if (map['error'] is String) throw FunctionException(status: 422, details: map);
      final failed = [for (final n in (map.remove('failed_pages') as List? ?? const [])) (n as num).toInt()];
      final quality = '${map.remove('quality') ?? 'ok'}';
      final truncated = map.remove('truncated') == true;
      map.remove('page_count');
      final notes = <String>[
        if (truncated) '页数比较多，先认了前 8 页。整份原件都会保存。',
        if (failed.isNotEmpty) '第 ${failed.join('、')} 页没认出来，其他页已经放在一起。原件都留着。',
      ];
      if (quality == 'dark' || quality == 'blur' || quality == 'skew') {
        final text = quality == 'dark'
            ? photoIssueText(PhotoIssue.dark)
            : quality == 'blur'
            ? photoIssueText(PhotoIssue.blur)
            : '这张照片有点歪，字对不齐。转一下再认，或重拍。';
        setState(() => busy = false);
        final fix = await _askFix(text, allowAccept: true);
        if (!mounted || fix == null || fix == _Fix.rotate) return;
        if (fix == _Fix.retake) {
          await _retake();
          return;
        }
        if (fix == _Fix.manual) {
          await _finish(recognized: false, draft: _blank(), warning: text);
          return;
        }
        notes.insert(0, text);
      }
      await _finish(recognized: true, draft: map, warning: notes.isEmpty ? null : notes.join('\n'));
    } on FunctionException catch (e) {
      await _onRecognizeError(e);
    } catch (e) {
      final text = humanError(e);
      final network = text.contains('网络') || text.contains('中断');
      if (mounted) {
        setState(() {
          busy = false;
          holdError = network ? '网络中断了。已经上传的原件还在，连上后可以继续。' : text;
          offerCleanup = text.contains('空间不足') || text.contains('云端原件');
        });
      }
    }
  }

  Future<void> _upload() async {
    for (var i = 0; i < pages.length; i++) {
      final page = pages[i];
      if (page.remotePath != null) continue;
      setState(() => status = '正在上传第 ${i + 1} 页…');
      page.remotePath = await widget.store.upload(
        originalsBucket,
        page.bytes,
        contentType: page.mime,
        ext: page.pdf ? 'pdf' : 'jpg',
      );
    }
  }

  Future<void> _onRecognizeError(FunctionException e) async {
    final code = _code(e);
    final text = _recognitionText(code);
    final quality = code == 'photo_dark' || code == 'photo_blur' || code == 'photo_skew';
    if (quality && mounted) {
      setState(() => busy = false);
      final fix = await _askFix(text, allowAccept: false);
      if (!mounted || fix == null || fix == _Fix.rotate) return;
      if (fix == _Fix.retake) {
        await _retake();
        return;
      }
      await _finish(recognized: false, draft: _blank(), warning: text);
      return;
    }
    final keep = code == 'quota' ||
        code == 'recognition_not_configured' ||
        code == 'pdf_password' ||
        code == 'pdf_damaged' ||
        code == 'pdf_render_unavailable' ||
        code == 'too_large' ||
        code == 'photo_too_large' ||
        code == 'rate_limit_unavailable' ||
        code == 'recognition_failed';
    if (keep && _files.isNotEmpty) {
      await _finish(recognized: false, draft: _blank(), warning: text);
      return;
    }
    if (mounted) {
      setState(() {
        busy = false;
        holdError = text.contains('网络') ? '网络中断了。已经上传的原件还在，连上后可以继续。' : text;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final page = current;
    return PopScope(
      canPop: allowPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !busy) _cancel();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(pages.isEmpty ? '看一下再上传' : '${index + 1} / ${pages.length}')),
        body: SafeArea(
          child: Column(children: [
            Expanded(
              child: pages.isEmpty
                  ? const Center(child: Text('还没有页面', style: TextStyle(color: muted)))
                  : PageView(
                      controller: pager,
                      onPageChanged: (i) => setState(() => index = i),
                      children: [for (final p in pages) _previewOf(p)],
                    ),
            ),
            if (busy)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: Row(children: [
                  const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4)),
                  const SizedBox(width: 12),
                  Expanded(child: Text(status, style: const TextStyle(fontSize: 16))),
                ]),
              ),
            if (holdError != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: Text(holdError!, style: const TextStyle(color: rose, height: 1.45)),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Column(children: [
                Row(children: [
                  _tool('左转', page != null && !page.pdf && !busy ? () => _rotate(270) : null),
                  _tool('右转', page != null && !page.pdf && !busy ? () => _rotate(90) : null),
                  _tool('重拍', !busy ? _retake : null),
                  _tool('删除', page != null && !busy ? _delete : null),
                  _tool('加一页', !busy ? _add : null),
                ]),
                if (offerCleanup)
                  TextButton(onPressed: busy ? null : _freeUp, child: const Text('删掉不需要的原件')),
                BigButton(
                  holdError != null ? '继续' : '开始识别',
                  onPressed: busy || pages.isEmpty ? null : () => _start(skipQuality: false),
                ),
                TextButton(onPressed: busy ? null : _cancel, child: const Text('先不传了', style: TextStyle(color: muted))),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _tool(String label, VoidCallback? onTap) => Expanded(
    child: TextButton(onPressed: onTap, child: Text(label, style: const TextStyle(fontSize: 15))),
  );

  Widget _previewOf(ShotPage page) {
    if (page.pdf) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.picture_as_pdf_outlined, color: rose, size: 72),
            const SizedBox(height: 12),
            Text(page.label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text('${byteSize(page.bytes.length)} · 上传后按页识别', style: const TextStyle(color: muted)),
          ]),
        ),
      );
    }
    return InteractiveViewer(
      child: Center(child: Image.memory(page.bytes, fit: BoxFit.contain)),
    );
  }
}

String? _code(FunctionException e) {
  final d = e.details;
  if (d is Map && d['error'] is String) return d['error'] as String;
  if (d is String) {
    try {
      final j = jsonDecode(d);
      if (j is Map && j['error'] is String) return j['error'] as String;
    } catch (_) {}
  }
  if (e.status == 429) return 'quota';
  if (e.status == 503) return 'recognition_not_configured';
  return null;
}

String _recognitionText(String? code) => switch (code) {
  'recognition_not_configured' => '识别服务还没配好。原件可以留下，稍后再认，或自己填。',
  'quota' => '本月识别次数用完了。原件可以留下，自己填一下，或开通家庭版。',
  'pdf_password' => '这份 PDF 有密码，打不开。请去掉密码后再选，或先把原件留下自己填。',
  'pdf_damaged' => '这份 PDF 损坏了，读不了。请重新下载，或改用截图。原件可以先留下。',
  'too_large' || 'photo_too_large' => '文件太大，识别不了。请换成 20 MB 以内的文件，或重新拍一张。',
  'photo_dark' => photoIssueText(PhotoIssue.dark),
  'photo_blur' => photoIssueText(PhotoIssue.blur),
  'photo_skew' => '这张照片有点歪，字对不齐。转一下再认，或重拍。',
  'pdf_render_unavailable' => '这份 PDF 暂时没法按页识别。原件可以留下，自己填，或改用截图。',
  'rate_limit_unavailable' => '识别服务暂时不可用。已经上传的原件还在，可以稍后再试。',
  _ => '没能自动认出来。已经上传的原件还在，可以自己填，或再试一次。',
};
