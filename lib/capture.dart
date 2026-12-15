import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:disk_space_plus/disk_space_plus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';

import 'domain.dart';
import 'pdf_sheets.dart';
import 'photo_edit.dart';
import 'photo_edit_ui.dart';
import 'photo_quality.dart';
import 'recognize_batch.dart';
import 'recognize_flow.dart';
import 'store.dart';
import 'ui_common.dart';

class ShotPage {
  ShotPage({
    required this.bytes,
    required this.mime,
    required this.label,
    this.groupId,
    this.sourcePdf,
    this.sourceId,
    this.sheetIndex = 0,
    this.sheetCount = 1,
    this.previewFailed = false,
    this.skipRecognize = false,
  });

  Uint8List bytes;
  String mime;
  String label;
  String? groupId;
  String? remotePath;
  String? archivePath;
  Uint8List? sourcePdf;
  String? sourceId;
  int sheetIndex;
  int sheetCount;
  bool previewFailed;
  bool skipRecognize;
  bool edited = false;

  bool get pdf => mime == 'application/pdf';
  bool get fromPdf => sourcePdf != null;
}

class CaptureReady {
  CaptureReady({
    required this.files,
    required this.draft,
    required this.recognized,
    required this.hash,
    this.previews = const [],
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
  final List<Uint8List> previews;
  final String? warning;
  final String? duplicateId;
}

/// 选完照片或 PDF 后先给用户看每一页，再上传、再识别。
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
  bool preparing = false;
  bool allowPop = false;
  String status = '';
  String? holdError;
  bool offerCleanup = false;

  @override
  void initState() {
    super.initState();
    if (pages.any((p) => p.pdf)) {
      preparing = true;
      _prepare();
    }
  }

  @override
  void dispose() {
    pager.dispose();
    super.dispose();
  }

  ShotPage? get current =>
      pages.isEmpty ? null : pages[index.clamp(0, pages.length - 1)];

  String? get previewNote {
    if (pages.any((p) => p.skipRecognize))
      return '预览能看全部页面。一次最多识别 $maxRecognizePaths 页，其余只保存原件。';
    if (pages.any((p) => p.previewFailed)) return '有的 PDF 页面没有画出来。可以重试，或改用截图。';
    return null;
  }

  Future<void> _pop([List<CaptureReady>? ready]) async {
    setState(() => allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context, ready);
    });
  }

  Future<List<ShotPage>> _expand(ShotPage page) async {
    if (!page.pdf || page.fromPdf) return [page];
    try {
      final sheets = await rasterPdfPages(page.bytes);
      if (sheets.isEmpty) {
        return [
          ShotPage(
            bytes: page.bytes,
            mime: page.mime,
            label: page.label,
            previewFailed: true,
          ),
        ];
      }
      final id =
          '${sha256.convert(page.bytes)}:${DateTime.now().microsecondsSinceEpoch}:${identityHashCode(page)}';
      return [
        for (var i = 0; i < sheets.length; i++)
          ShotPage(
            bytes: sheets[i],
            mime: 'image/jpeg',
            label: '第 ${i + 1} 页',
            groupId: page.groupId,
            sourcePdf: page.bytes,
            sourceId: id,
            sheetIndex: i,
            sheetCount: sheets.length,
          ),
      ];
    } catch (_) {
      return [
        ShotPage(
          bytes: page.bytes,
          mime: page.mime,
          label: page.label,
          previewFailed: true,
        ),
      ];
    }
  }

  void _applyBudget() {
    var left = maxRecognizePaths;
    for (final page in pages) {
      page.skipRecognize = left <= 0;
      if (left > 0) left--;
    }
  }

  Future<void> _prepare() async {
    final next = <ShotPage>[];
    for (final page in [...pages]) {
      next.addAll(await _expand(page));
    }
    if (!mounted) return;
    setState(() {
      pages
        ..clear()
        ..addAll(next);
      _applyBudget();
      index = 0;
      preparing = false;
    });
  }

  Future<void> _retryPreview() async {
    final page = current;
    if (page == null || !page.pdf || busy || preparing) return;
    setState(() => preparing = true);
    final expanded = await _expand(page);
    if (!mounted) return;
    setState(() {
      final at = index.clamp(0, pages.length);
      pages.replaceRange(at, at + 1, expanded);
      _applyBudget();
      preparing = false;
    });
  }

  Future<void> _cancel() async {
    if (busy) return;
    final paths = <String>{
      for (final p in pages) ...[?p.remotePath, ?p.archivePath],
    };
    for (final p in pages) {
      p.remotePath = null;
      p.archivePath = null;
    }
    if (paths.isNotEmpty) {
      try {
        await widget.store.removeFiles(originalsBucket, paths.toList());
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

  /// 相册多选时要立刻读出每一张的内容。只按路径压第一张时，后面的图会丢。
  Future<Uint8List?> _jpegBytes(XFile file) async {
    final raw = await file.readAsBytes();
    if (raw.isEmpty) return null;
    final b = await FlutterImageCompress.compressWithList(
      raw,
      minWidth: 2000,
      minHeight: 2000,
      quality: 85,
      format: CompressFormat.jpeg,
      keepExif: false,
    );
    if (b.isEmpty) return null;
    return Uint8List.fromList(b);
  }

  Future<void> _forgetRemote(ShotPage page) async {
    final old = page.remotePath;
    page.remotePath = null;
    if (old == null) return;
    try {
      await widget.store.removeFiles(originalsBucket, [old]);
    } catch (_) {}
  }

  bool _canAdjust(ShotPage? page) =>
      page != null && canFramePage(pdf: page.pdf) && !busy && !preparing;

  /// 裁完或调完的图替换这一页。后面的上传和识别都用这张。
  Future<void> _useEdited(ShotPage page, Uint8List bytes) async {
    if (identical(bytes, page.bytes)) return;
    if (bytes.length > maxOriginalBytes) {
      message(context, '这张照片超过 20 MB，请少留一点，或重拍。');
      return;
    }
    await _forgetRemote(page);
    if (!mounted) return;
    setState(() {
      page
        ..bytes = bytes
        ..mime = 'image/jpeg'
        ..edited = true;
    });
  }

  Future<void> _crop() async {
    final page = current;
    if (!_canAdjust(page)) return;
    final next = await Navigator.push<Uint8List>(
      context,
      MaterialPageRoute(builder: (_) => PhotoCropPage(bytes: page!.bytes)),
    );
    if (next == null || !mounted) return;
    await _useEdited(page!, next);
  }

  Future<void> _clarify() async {
    final page = current;
    if (!_canAdjust(page)) return;
    final next = await Navigator.push<Uint8List>(
      context,
      MaterialPageRoute(builder: (_) => PhotoClarityPage(bytes: page!.bytes)),
    );
    if (next == null || !mounted) return;
    await _useEdited(page!, next);
  }

  Future<void> _rotate(int degrees) async {
    final page = current;
    if (page == null || page.pdf || busy || preparing) return;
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
      await _forgetRemote(page);
      page
        ..bytes = Uint8List.fromList(out)
        ..mime = 'image/jpeg'
        ..edited = true;
    } catch (e) {
      if (mounted) message(context, humanError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _retake() async {
    if (busy || preparing) return;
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
      setState(
        () => pages.add(
          ShotPage(bytes: bytes, mime: 'image/jpeg', label: '第 1 页'),
        ),
      );
      return;
    }
    await _forgetRemote(page);
    setState(() {
      page
        ..bytes = bytes
        ..mime = 'image/jpeg'
        ..label = page.fromPdf ? page.label : page.label
        ..edited = true
        ..previewFailed = false
        ..skipRecognize = false;
      _applyBudget();
    });
  }

  Future<void> _add() async {
    if (busy || preparing || pages.length >= previewPageCap) {
      if (pages.length >= previewPageCap && mounted)
        message(context, '一次最多 $previewPageCap 页。');
      return;
    }
    final source = await showSheet<String>(
      context,
      Builder(
        builder: (c) => SheetFrame(
          title: '再加一页',
          children: [
            BigChoice(
              icon: Icons.photo_camera_outlined,
              title: '拍照',
              subtitle: '再拍一页',
              onTap: () => Navigator.pop(c, 'camera'),
            ),
            BigChoice(
              icon: Icons.photo_library_outlined,
              title: '从相册选',
              subtitle: '可以多选',
              onTap: () => Navigator.pop(c, 'gallery'),
            ),
            BigChoice(
              icon: Icons.picture_as_pdf_outlined,
              title: '加一份 PDF',
              subtitle: '每一页都会先显示出来',
              onTap: () => Navigator.pop(c, 'pdf'),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    try {
      if (source == 'pdf') {
        final picked = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['pdf'],
          withData: true,
          allowMultiple: true,
        );
        if (picked == null || picked.files.isEmpty) return;
        setState(() => preparing = true);
        final expanded = <ShotPage>[];
        for (final file in picked.files) {
          if (pages.length + expanded.length >= previewPageCap) break;
          final bytes = await readLocalBytes(bytes: file.bytes, path: file.path);
          if (bytes == null || bytes.isEmpty)
            throw StateError('有一份 PDF 读不出来，请重新选择。');
          if (bytes.length > maxOriginalBytes)
            throw StateError('有一份 PDF 超过 20 MB，请换成小一点的文件。');
          expanded.addAll(
            await _expand(
              ShotPage(
                bytes: Uint8List.fromList(bytes),
                mime: 'application/pdf',
                label: file.name.trim().isEmpty ? 'PDF' : file.name.trim(),
              ),
            ),
          );
        }
        if (!mounted) return;
        setState(() {
          pages.addAll(expanded);
          _applyBudget();
          preparing = false;
        });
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
          if (pages.length >= previewPageCap) break;
          final bytes = await _jpegBytes(x);
          if (bytes == null) throw StateError('有一张照片处理失败，请重新选择。');
          if (bytes.length > maxOriginalBytes)
            throw StateError('有一张照片超过 20 MB，请重新拍摄或选择较小的图片。');
          pages.add(
            ShotPage(
              bytes: bytes,
              mime: 'image/jpeg',
              label: '第 ${pages.length + 1} 页',
            ),
          );
        }
        setState(_applyBudget);
      }
    } catch (e) {
      if (mounted) {
        setState(() => preparing = false);
        message(context, humanError(e));
      }
    }
  }

  Future<void> _delete() async {
    final page = current;
    if (page == null || busy || preparing) return;
    final old = <String>[?page.remotePath];
    final archive = page.archivePath;
    final source = page.sourceId;
    setState(() {
      pages.removeAt(index);
      if (index >= pages.length) index = pages.isEmpty ? 0 : pages.length - 1;
      if (archive != null &&
          source != null &&
          !pages.any((p) => p.sourceId == source)) {
        old.add(archive);
        for (final p in pages) {
          if (p.archivePath == archive) p.archivePath = null;
        }
      }
      _applyBudget();
    });
    if (old.isNotEmpty) {
      try {
        await widget.store.removeFiles(originalsBucket, old);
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
          TextButton(
            onPressed: lightPress(() => Navigator.pop(c, _Fix.retake)),
            child: const Text('重拍'),
          ),
          TextButton(
            onPressed: lightPress(() => Navigator.pop(c, _Fix.rotate)),
            child: const Text('转一下'),
          ),
          TextButton(
            onPressed: lightPress(() => Navigator.pop(c, _Fix.manual)),
            child: const Text('自己填'),
          ),
          if (allowAccept)
            TextButton(
              onPressed: lightPress(() => Navigator.pop(c, _Fix.accept)),
              child: const Text('就用这次的'),
            ),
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
          final docs = widget.store
              .of('doc')
              .where((d) => filesOf(d).isNotEmpty)
              .toList();
          return SheetFrame(
            title: '删掉不需要的原件',
            children: [
              const Text('删的是照片和 PDF。认出来的文字还在。', style: TextStyle(height: 1.5)),
              if (docs.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('现在没有原件', style: TextStyle(color: muted)),
                ),
              for (final d in docs)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(reportTitle(d.data)),
                  subtitle: Text(monthDay(d.data['date'])),
                  trailing: TextButton(
                    onPressed: lightPress(() async {
                      try {
                        final paths = [
                          for (final f in filesOf(d)) '${f['path']}',
                        ];
                        await widget.store.removeFiles(originalsBucket, paths);
                        await widget.store.save('doc', {
                          ...d.data,
                          'files': <Json>[],
                        }, old: d);
                        await widget.store.refreshStatus();
                        if (c.mounted) message(c, '原件已删除');
                      } catch (e) {
                        if (c.mounted) message(c, humanError(e));
                      }
                    }),
                    child: const Text('删除原件', style: TextStyle(color: rose)),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  String _hashFor(List<ShotPage> group) {
    final chunks = <int>[];
    final seen = <String>{};
    for (final p in group) {
      if (p.sourcePdf != null && p.sourceId != null) {
        if (seen.add(p.sourceId!)) chunks.addAll(p.sourcePdf!);
        if (p.edited) chunks.addAll(p.bytes);
      } else {
        chunks.addAll(p.bytes);
      }
    }
    return sha256.convert(chunks).toString();
  }

  String _hash() => _hashFor(pages);

  Json _blank() => {
    'category': '其他',
    'title': '其他',
    'date': newDay(),
    'hospital': '',
    'items': <Json>[],
  };

  List<Uint8List> _previewsFor(List<ShotPage> group) => [
    for (final p in group)
      if (!p.pdf) p.bytes,
  ];

  List<Uint8List> get _previews => _previewsFor(pages);

  String _groupKey(ShotPage page) {
    final source = page.sourceId;
    if (source != null && source.isNotEmpty) return source;
    final group = page.groupId;
    if (group != null && group.isNotEmpty) return group;
    return 'solo-${identityHashCode(page)}';
  }

  List<List<ShotPage>> _pageGroups() {
    final order = <String>[];
    final grouped = <String, List<ShotPage>>{};
    for (final page in pages) {
      final key = _groupKey(page);
      grouped.putIfAbsent(key, () {
        order.add(key);
        return <ShotPage>[];
      }).add(page);
    }
    return [for (final key in order) grouped[key]!];
  }

  List<Json> _filesFor(List<ShotPage> group) {
    final out = <Json>[];
    final seen = <String>{};
    for (final p in group) {
      if (p.archivePath != null && seen.add(p.archivePath!)) {
        out.add({'path': p.archivePath, 'mime': 'application/pdf'});
      }
      if (!p.fromPdf && p.remotePath != null && seen.add(p.remotePath!)) {
        out.add({'path': p.remotePath, 'mime': p.mime});
      }
    }
    return out;
  }

  List<Json> get _files => _filesFor(pages);

  List<String> get _temps => [
    for (final p in pages)
      if (p.fromPdf && p.remotePath != null) p.remotePath!,
  ];

  List<String> get _recognizePaths => [
    for (final p in pages)
      if (!p.skipRecognize && p.remotePath != null) p.remotePath!,
  ];

  Future<void> _recognizeSeparately(List<List<ShotPage>> groups) async {
    final readies = <CaptureReady>[];
    for (var g = 0; g < groups.length; g++) {
      final group = groups[g];
      final hash = _hashFor(group);
      final dup = widget.store
          .of('doc')
          .where((d) => d.data['source_hash'] == hash)
          .firstOrNull;
      if (dup != null) {
        final uploaded = <String>{
          for (final page in group) ...[?page.remotePath, ?page.archivePath],
        };
        for (final page in group) {
          page.remotePath = null;
          page.archivePath = null;
        }
        if (uploaded.isNotEmpty) {
          try {
            await widget.store.removeFiles(originalsBucket, uploaded.toList());
          } catch (_) {}
        }
        readies.add(CaptureReady.duplicate(dup.id));
        continue;
      }
      final paths = [
        for (final page in group)
          if (!page.skipRecognize && page.remotePath != null) page.remotePath!,
      ];
      setState(() {
        status = groups.length == 1
            ? '正在逐页识别…'
            : '正在识别第 ${g + 1} 份，共 ${groups.length} 份';
      });
      if (paths.isEmpty) {
        readies.add(
          CaptureReady(
            files: _filesFor(group),
            draft: _blank(),
            recognized: false,
            hash: hash,
            previews: _previewsFor(group),
            warning: '这一份只保存原件。',
          ),
        );
        continue;
      }
      final recognized = await recognizePathsSeparately(widget.store, paths);
      final drafts = [
        for (final page in recognized)
          if (page.draft != null) page.draft!,
      ];
      final failed = <int>[
        for (var i = 0; i < recognized.length; i++)
          if (!recognized[i].ok) i + 1,
      ];
      final notes = <String>[
        if (group.any((page) => page.skipRecognize))
          '一次最多识别 $maxRecognizePaths 页，其余页面只保存在原件里。',
        if (failed.isNotEmpty)
          '第 ${failed.join('、')} 页没认出来，其他页已经放在一起。原件都留着。',
        for (final page in recognized) ...page.notes,
      ];
      if (drafts.isEmpty) {
        readies.add(
          CaptureReady(
            files: _filesFor(group),
            draft: _blank(),
            recognized: false,
            hash: hash,
            previews: _previewsFor(group),
            warning:
                recognized.map((page) => page.error).whereType<String>().firstOrNull ??
                '这份没能自动认出来。原件会留下。',
          ),
        );
        continue;
      }
      readies.add(
        CaptureReady(
          files: _filesFor(group),
          draft: mergeRecognizedPages(drafts),
          recognized: true,
          hash: hash,
          previews: _previewsFor(group),
          warning: notes.isEmpty ? null : notes.join('\n'),
        ),
      );
    }
    await _dropTemps();
    await _pop(readies);
  }

  Future<void> _dropTemps() async {
    final temps = _temps;
    for (final p in pages) {
      if (p.fromPdf) p.remotePath = null;
    }
    if (temps.isEmpty) return;
    try {
      await widget.store.removeFiles(originalsBucket, temps);
    } catch (_) {}
  }

  Future<void> _finish({
    required bool recognized,
    required Json draft,
    String? warning,
  }) async {
    if ('${draft['date'] ?? ''}'.isEmpty) draft['date'] = newDay();
    normalizeRecognizedReport(draft);
    final groups = _pageGroups();
    await _dropTemps();
    if (!recognized && groups.length > 1) {
      await _pop([
        for (final group in groups)
          CaptureReady(
            files: _filesFor(group),
            draft: _blank(),
            recognized: false,
            hash: _hashFor(group),
            previews: _previewsFor(group),
            warning: warning,
          ),
      ]);
      return;
    }
    await _pop([
      CaptureReady(
        files: _files,
        draft: draft,
        recognized: recognized,
        hash: _hash(),
        previews: _previews,
        warning: warning,
      ),
    ]);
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

  int _incomingBytes() {
    var total = 0;
    var largest = 0;
    final seen = <String>{};
    for (final p in pages) {
      if (p.sourcePdf != null && p.sourceId != null) {
        if (seen.add(p.sourceId!)) {
          total += p.sourcePdf!.length;
          if (p.sourcePdf!.length > largest) largest = p.sourcePdf!.length;
        }
        if (!p.skipRecognize) total += p.bytes.length;
      } else {
        total += p.bytes.length;
      }
      if (p.bytes.length > largest) largest = p.bytes.length;
    }
    return total;
  }

  int _largestBytes() {
    var largest = 0;
    final seen = <String>{};
    for (final p in pages) {
      if (p.sourcePdf != null && p.sourceId != null && seen.add(p.sourceId!)) {
        if (p.sourcePdf!.length > largest) largest = p.sourcePdf!.length;
      }
      if (p.bytes.length > largest) largest = p.bytes.length;
    }
    return largest;
  }

  Future<void> _start({bool skipQuality = false}) async {
    if (busy || preparing || pages.isEmpty) return;
    setState(() {
      busy = true;
      holdError = null;
      offerCleanup = false;
      status = '正在检查…';
    });
    try {
      final total = _incomingBytes();
      final largest = _largestBytes();
      await widget.store.refreshStatus();
      var used = widget.store.status.storageUsed;
      var limit = widget.store.status.storageLimit;
      if (limit <= 0)
        limit = widget.store.isFamily
            ? 20 * 1024 * 1024 * 1024
            : 1024 * 1024 * 1024;
      final remote = await widget.store.originalSpace(total <= 0 ? 1 : total);
      if (remote != null) {
        used = (remote['used'] as num?)?.toInt() ?? used;
        limit = (remote['limit'] as num?)?.toInt() ?? limit;
      }
      final phone = await _phoneFree();
      final blocked = uploadSpaceBlock(
        incomingBytes: total,
        usedBytes: used,
        limitBytes: limit,
        phoneFreeBytes: phone,
        largestFileBytes: largest,
      );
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
            if (pdf == PdfIssue.damaged)
              throw StateError('所选文件不是有效的 PDF。请重新下载，或改用截图。');
            if (pdf == PdfIssue.password && mounted) {
              final go = await confirm(
                context,
                '这份 PDF 可能有密码',
                '如果打不开，请去掉密码后再选。也可以继续，识别不了时可以再试。',
                ok: '继续',
              );
              if (!go) {
                setState(() => busy = false);
                return;
              }
            }
            continue;
          }
          if (p.fromPdf) continue;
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
            await _finish(
              recognized: false,
              draft: _blank(),
              warning: photoIssueText(issue),
            );
          }
          return;
        }
      }

      final groups = _pageGroups();
      final separate =
          groups.length > 1 || (groups.isNotEmpty && groups.first.length > 1);
      if (!separate) {
        final hash = _hash();
        final dup = widget.store
            .of('doc')
            .where((d) => d.data['source_hash'] == hash)
            .firstOrNull;
        if (dup != null) {
          await _pop([CaptureReady.duplicate(dup.id)]);
          return;
        }
      }

      await _upload();
      if (separate) {
        await _recognizeSeparately(groups);
        return;
      }
      setState(() => status = '正在逐项识别…');
      final result = await invokeRecognize(widget.store, _recognizePaths);
      final notes = [...result.notes];
      if (pages.any((p) => p.skipRecognize)) {
        notes.insert(0, '一次最多识别 $maxRecognizePaths 页，其余页面只保存在原件里。');
      }
      if (result.quality == 'dark' ||
          result.quality == 'blur' ||
          result.quality == 'skew') {
        final text = result.quality == 'dark'
            ? photoIssueText(PhotoIssue.dark)
            : result.quality == 'blur'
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
      await _finish(
        recognized: true,
        draft: result.draft,
        warning: notes.isEmpty ? null : notes.join('\n'),
      );
    } on RecognizeException catch (e) {
      await _dropTemps();
      if (!mounted) return;
      setState(() {
        busy = false;
        holdError = e.message;
        offerCleanup = false;
      });
    } catch (e) {
      await _dropTemps();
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
    final seen = <String>{};
    for (final page in pages) {
      if (page.sourcePdf == null ||
          page.sourceId == null ||
          !seen.add(page.sourceId!))
        continue;
      if (page.archivePath != null) continue;
      setState(() => status = '正在上传原件…');
      final path = await widget.store.upload(
        originalsBucket,
        page.sourcePdf!,
        contentType: 'application/pdf',
        ext: 'pdf',
      );
      for (final other in pages) {
        if (other.sourceId == page.sourceId) other.archivePath = path;
      }
    }
    final targets = [
      for (final p in pages)
        if (!p.skipRecognize) p,
    ];
    for (var i = 0; i < targets.length; i++) {
      final page = targets[i];
      if (page.remotePath != null) continue;
      setState(() => status = '正在上传第 ${i + 1} 页…');
      if (page.pdf) {
        page.remotePath =
            page.archivePath ??
            await widget.store.upload(
              originalsBucket,
              page.bytes,
              contentType: 'application/pdf',
              ext: 'pdf',
            );
        page.archivePath ??= page.remotePath;
      } else {
        page.remotePath = await widget.store.upload(
          originalsBucket,
          page.bytes,
          contentType: 'image/jpeg',
          ext: 'jpg',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final page = current;
    final note = previewNote;
    return PopScope(
      canPop: allowPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !busy) _cancel();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            pages.isEmpty ? '看一下再上传' : '${index + 1} / ${pages.length}',
          ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: preparing
                    ? const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(),
                            SizedBox(height: 12),
                            Text('正在打开每一页…', style: TextStyle(color: muted)),
                          ],
                        ),
                      )
                    : pages.isEmpty
                    ? const Center(
                        child: Text('还没有页面', style: TextStyle(color: muted)),
                      )
                    : PageView(
                        controller: pager,
                        onPageChanged: (i) => setState(() => index = i),
                        children: [for (final p in pages) _previewOf(p)],
                      ),
              ),
              if (busy)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: Row(
                    children: [
                      const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.4),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          status,
                          style: const TextStyle(fontSize: 16),
                        ),
                      ),
                    ],
                  ),
                ),
              if (holdError != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: Text(
                    holdError!,
                    style: const TextStyle(color: rose, height: 1.45),
                  ),
                ),
              if (note != null && holdError == null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: Text(
                    note,
                    style: const TextStyle(color: amber, height: 1.4),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                child: Column(
                  children: [
                    Row(
                      children: [
                        _tool(
                          '左转',
                          page != null && !page.pdf && !busy && !preparing
                              ? () => _rotate(270)
                              : null,
                          key: const Key('capture_rotate_left'),
                        ),
                        _tool(
                          '右转',
                          page != null && !page.pdf && !busy && !preparing
                              ? () => _rotate(90)
                              : null,
                          key: const Key('capture_rotate_right'),
                        ),
                        _tool(
                          '重拍',
                          !busy && !preparing ? _retake : null,
                          key: const Key('capture_retake'),
                        ),
                        _tool(
                          '删除',
                          page != null && !busy && !preparing ? _delete : null,
                          key: const Key('capture_delete'),
                        ),
                        _tool(
                          '加一页',
                          !busy && !preparing ? _add : null,
                          key: const Key('capture_add'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        _edit(
                          '裁剪',
                          _canAdjust(page) ? _crop : null,
                          key: const Key('capture_crop'),
                        ),
                        const SizedBox(width: 8),
                        _edit(
                          '调清楚',
                          _canAdjust(page) ? _clarify : null,
                          key: const Key('capture_clarify'),
                        ),
                      ],
                    ),
                    if (offerCleanup)
                      TextButton(
                        onPressed: lightPress(busy ? null : _freeUp),
                        child: const Text('删掉不需要的原件'),
                      ),
                    BigButton(
                      holdError != null ? '重新识别' : '开始识别',
                      onPressed: busy || preparing || pages.isEmpty
                          ? null
                          : () => _start(skipQuality: false),
                    ),
                    if (holdError != null)
                      TextButton(
                        onPressed: lightPress(busy
                            ? null
                            : () => _finish(
                                recognized: false,
                                draft: _blank(),
                                warning: holdError,
                              )),
                        child: const Text('先自己填，留下原件'),
                      ),
                    TextButton(
                      onPressed: lightPress(busy ? null : _cancel),
                      child: const Text('先不传了', style: TextStyle(color: muted)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tool(String label, VoidCallback? onTap, {Key? key}) => Expanded(
    child: TextButton(
      key: key,
      onPressed: lightPress(onTap),
      style: TextButton.styleFrom(
        foregroundColor: teal,
        disabledForegroundColor: const Color(0xffa7aeb8),
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 0, vertical: 8),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          label,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
      ),
    ),
  );

  Widget _edit(String label, VoidCallback? onTap, {Key? key}) => Expanded(
    child: SizedBox(
      height: 52,
      child: FilledButton.tonal(
        key: key,
        onPressed: lightPress(onTap),
        style: FilledButton.styleFrom(
          backgroundColor: tealSoft,
          foregroundColor: teal,
          disabledBackgroundColor: const Color(0xffeef0f2),
          disabledForegroundColor: const Color(0xffa7aeb8),
          textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ).copyWith(backgroundBuilder: plainButtonFace),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
        ),
      ),
    ),
  );

  Widget _previewOf(ShotPage page) {
    if (page.pdf) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.picture_as_pdf_outlined, color: rose, size: 56),
              const SizedBox(height: 12),
              Text(
                page.label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                '这一页的内容没有画出来。',
                textAlign: TextAlign.center,
                style: TextStyle(height: 1.45),
              ),
              TextButton(
                onPressed: lightPress(busy ? null : _retryPreview),
                child: const Text('重新打开预览'),
              ),
            ],
          ),
        ),
      );
    }
    return Column(
      children: [
        if (page.sheetCount > 1)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '第 ${page.sheetIndex + 1} 页，共 ${page.sheetCount} 页',
              style: const TextStyle(color: muted),
            ),
          ),
        Expanded(
          child: InteractiveViewer(
            minScale: 0.8,
            maxScale: 5,
            child: Center(
              child: Image.memory(
                page.bytes,
                key: ValueKey(identityHashCode(page.bytes)),
                fit: BoxFit.contain,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
