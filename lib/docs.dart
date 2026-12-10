import 'dart:math' as math;
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FunctionException;
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';
import 'claims.dart';
import 'domain.dart';
import 'family.dart';
import 'first_report.dart';
import 'plan.dart';
import 'store.dart';
import 'ui_common.dart';
import 'visit_pack.dart';

// ───────────────────────── 报告列表 ─────────────────────────

class DocsTab extends StatefulWidget {
  const DocsTab({super.key, required this.store});
  final RecordStore store;

  @override
  State<DocsTab> createState() => _DocsTabState();
}

class _DocsTabState extends State<DocsTab> {
  String query = '', category = '全部';

  bool match(Record d) {
    if (category != '全部' && d.data['category'] != category) return false;
    final q = query.toLowerCase().replaceAll(RegExp(r'\s'), '');
    if (q.isEmpty) return true;
    final hay =
        [
              d.data['title'],
              d.data['category'],
              d.data['hospital'],
              d.data['date'],
              monthDay(d.data['date']),
              d.data['findings'],
              for (final m in itemsOf(d)) ...[m['name'], m['value']],
            ]
            .map(
              (x) => '${x ?? ''}'.toLowerCase().replaceAll(RegExp(r'\s'), ''),
            )
            .join('|');
    return hay.contains(q);
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final docs = store.of('doc');
    final cats = [
      '全部',
      ...docCategories.where((c) => docs.any((d) => d.data['category'] == c)),
    ];
    if (!cats.contains(category)) category = '全部';
    final list = docs.where(match).toList();
    final months = <String, List<Record>>{};
    for (final d in list) {
      final k = '${d.data['date']}';
      months
          .putIfAbsent(k.length >= 7 ? k.substring(0, 7) : k, () => [])
          .add(d);
    }
    return RefreshIndicator(
      onRefresh: store.refresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 110),
        children: [
          MemberBar(store: store),
          const SizedBox(height: 8),
          Row(
            children: [
              const Expanded(
                child: Text(
                  '报告',
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => ComparePage(store: store)),
                ),
                child: const Text('化验对比', style: TextStyle(fontSize: 16)),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => ClaimPage(store: store)),
                ),
                child: const Text('理赔材料', style: TextStyle(fontSize: 16)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  decoration: const InputDecoration(
                    hintText: '找报告，比如 尿常规',
                    prefixIcon: Icon(Icons.search),
                    fillColor: Colors.white,
                  ),
                  onChanged: (v) => setState(() => query = v),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: DropdownButtonFormField<String>(
                  initialValue: category,
                  isExpanded: true,
                  decoration: const InputDecoration(fillColor: Colors.white),
                  items: [
                    for (final c in cats)
                      DropdownMenuItem(value: c, child: Text(c)),
                  ],
                  onChanged: (v) => setState(() => category = v ?? '全部'),
                ),
              ),
            ],
          ),
          if (docs.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 40),
              child: Column(
                children: [
                  const Text(
                    '还没有报告',
                    style: TextStyle(color: muted, fontSize: 17),
                  ),
                  if (store.canEdit())
                    BigButton(
                      '拍第一份报告',
                      tone: BigTone.soft,
                      onPressed: () => openShoot(context, store),
                    ),
                ],
              ),
            )
          else if (list.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Text(
                '没有找到报告',
                textAlign: TextAlign.center,
                style: TextStyle(color: muted),
              ),
            )
          else
            for (final e in months.entries) ...[
              SectionLabel(_monthLabel(e.key)),
              Group(
                children: [
                  for (final d in e.value)
                    Tile(
                      leading: _DocIcon(doc: d),
                      title: '${d.data['title'] ?? d.data['category'] ?? '报告'}',
                      subtitle: [
                        monthDay(d.data['date']),
                        if (docFlags(d).isNotEmpty)
                          '${docFlags(d).length} 项要留意',
                        if (d.data['in_pack'] == true) '已放进就诊包',
                      ].join('，'),
                      trailing: const Icon(Icons.chevron_right, color: muted),
                      onTap: () => openDoc(context, store, d.id),
                    ),
                ],
              ),
            ],
        ],
      ),
    );
  }

  String _monthLabel(String k) {
    if (k.length < 7) return k;
    final y = k.substring(0, 4), m = int.tryParse(k.substring(5, 7)) ?? 0;
    return '$m月${y != '${DateTime.now().year}' ? ' $y' : ''}';
  }
}

class _DocIcon extends StatelessWidget {
  const _DocIcon({required this.doc});
  final Record doc;

  @override
  Widget build(BuildContext context) {
    final pdf = filesOf(doc).any((f) => f['mime'] == 'application/pdf');
    return Container(
      width: 40,
      height: 50,
      decoration: BoxDecoration(
        color: const Color(0xfffbfbf8),
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Icon(
        pdf ? Icons.picture_as_pdf_outlined : Icons.description_outlined,
        color: pdf ? rose : muted,
        size: 22,
      ),
    );
  }
}

// ───────────────────────── 拍报告 ─────────────────────────

const _secure = FlutterSecureStorage();

Future<bool> _originalsConsent(BuildContext context) async {
  if (await _secure.read(key: 'consent_originals') == '1') return true;
  if (!context.mounted) return false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('保存报告原件'),
      content: const Text(
        '报告的照片或 PDF 会加密保存在云端，只有你登录后才能看到，方便换手机、看病时随时拿出来。\n\n'
        '识别报告时，图片会发给阿里云的识别服务，只用于识别。\n\n'
        '你可以随时在“设置”里删除全部原件。',
        style: TextStyle(height: 1.6),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('不同意'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(c, true),
          child: const Text('同意并继续'),
        ),
      ],
    ),
  );
  if (ok == true) await _secure.write(key: 'consent_originals', value: '1');
  return ok == true;
}

/// 拍完只问一句“对不对”。
Future<void> openShoot(BuildContext context, RecordStore store) async {
  if (!store.canEdit()) {
    message(context, '你只能看${store.current.name}的资料，不能添加');
    return;
  }
  final st = store.status;
  final quota = st.family || st.ocrLimit == null
      ? '家庭版：识别不限次数'
      : '免费版：本月还可识别 ${(st.ocrLimit! - st.ocrUsed).clamp(0, st.ocrLimit!)} 份';
  final source = await showSheet<String>(
    context,
    Builder(
      builder: (c) => SheetFrame(
        title: '拍报告',
        children: [
          BigChoice(
            icon: Icons.photo_camera_outlined,
            title: '拍照',
            subtitle: '化验单、片子报告、出院小结都可以',
            onTap: () => Navigator.pop(c, 'camera'),
          ),
          BigChoice(
            icon: Icons.photo_library_outlined,
            title: '从相册选',
            subtitle: '截图或照片，可以一次选好几页',
            onTap: () => Navigator.pop(c, 'gallery'),
          ),
          BigChoice(
            icon: Icons.picture_as_pdf_outlined,
            title: '选 PDF 文件',
            subtitle: '医院公众号或 App 下载的报告',
            onTap: () => Navigator.pop(c, 'pdf'),
          ),
          Text(
            quota,
            style: const TextStyle(color: teal, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    ),
  );
  if (source == null || !context.mounted) return;
  if (!await _originalsConsent(context) || !context.mounted) return;

  final pages = <Uint8List>[];
  var pdf = false;
  try {
    if (source == 'pdf') {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
        withData: true,
      );
      // 用户主动取消选择不算错误；选中了文件但读取不到内容才提示失败。
      if (picked == null || picked.files.isEmpty) return;
      final bytes = picked.files.first.bytes;
      if (bytes == null || bytes.isEmpty)
        throw StateError('无法读取所选 PDF 文件，请重新选择或从医院 App 重新下载。');
      if (bytes.length > 20 * 1024 * 1024)
        throw StateError('PDF 太大了，请控制在 20 MB 以内。');
      if (bytes.length < 5 || String.fromCharCodes(bytes.take(5)) != '%PDF-') {
        throw StateError('所选文件内容不是有效的 PDF。请重新下载报告，或使用截图上传。');
      }
      pages.add(bytes);
      pdf = true;
    } else {
      final picker = ImagePicker();
      final files = source == 'camera'
          ? [
              if (await picker.pickImage(source: ImageSource.camera)
                  case final x?)
                x,
            ]
          : await picker.pickMultiImage();
      if (files.isEmpty) return;
    if (files.length > 10) {
      throw StateError('一次最多上传 10 张照片，请减少选择数量后重试。');
    }
    final selected = files;
      for (var i = 0; i < selected.length; i++) {
        final x = selected[i];
        // 重新压缩成 JPEG，同时去掉照片里的定位等隐藏信息。
        final b = await FlutterImageCompress.compressWithFile(
          x.path,
          minWidth: 2000,
          minHeight: 2000,
          quality: 85,
          format: CompressFormat.jpeg,
          keepExif: false,
        );
        if (b == null || b.isEmpty)
          throw StateError('第 ${i + 1} 张照片处理失败，请重新选择或拍摄。');
        if (b.length > 20 * 1024 * 1024)
          throw StateError('第 ${i + 1} 张照片处理后仍超过 20 MB，请重新拍摄或选择较小的图片。');
        pages.add(b);
      }
      if (pages.isEmpty) throw StateError('没有读取到可上传的照片，请重新选择。');
    }
  } catch (e) {
    if (context.mounted) message(context, humanError(e));
    return;
  }
  if (!context.mounted) return;

  final hash = sha256.convert(pages.first).toString();
  final dup = store
      .of('doc')
      .where((d) => d.data['source_hash'] == hash)
      .firstOrNull;
  if (dup != null) {
    message(context, '这份报告已经存过了');
    openDoc(context, store, dup.id);
    return;
  }

  final status = ValueNotifier<String>('正在上传…');
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 20),
            Expanded(
              child: ValueListenableBuilder<String>(
                valueListenable: status,
                builder: (_, s, __) =>
                    Text(s, style: const TextStyle(fontSize: 17)),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  final files = <Json>[];
  Json draft = {
    'category': '其他',
    'title': '其他',
    'date': newDay(),
    'hospital': '',
    'items': <Json>[],
  };
  var recognized = false, overQuota = false;
  Object? failure;
  try {
    for (final b in pages) {
      final path = await store.upload(
        originalsBucket,
        b,
        contentType: pdf ? 'application/pdf' : 'image/jpeg',
        ext: pdf ? 'pdf' : 'jpg',
      );
      files.add({'path': path, 'mime': pdf ? 'application/pdf' : 'image/jpeg'});
    }
    if (!pdf) {
      status.value = '正在认是什么报告…';
      try {
        final res = await store.client.functions.invoke(
          'recognize',
          body: {'path': files.first['path']},
        );
        draft = {...draft, ...Map<String, dynamic>.from(res.data as Map)};
        recognized = true;
      } on FunctionException catch (e) {
        overQuota = e.status == 429;
      } catch (_) {
        // 识别失败也能保存，只是需要自己填一下类型和日期。
      }
    }
  } catch (e) {
    failure = e;
    if (e is UploadCleanupPending) {
      files.add({
        'path': e.path,
        'mime': pdf ? 'application/pdf' : 'image/jpeg',
      });
    }
  }
  if (context.mounted) Navigator.of(context).pop();
  if (failure != null) {
    final cleaned = await _cleanupUploadedFiles(
      store,
      files.map((f) => '${f['path']}').toList(),
    );
    if (context.mounted) {
      final detail = humanError(failure);
      message(context, cleaned ? detail : '$detail 已上传的部分文件未能清理，请保持网络连接后重试清理。');
    }
    return;
  }
  if (!context.mounted) {
    await _cleanupUploadedFiles(
      store,
      files.map((f) => '${f['path']}').toList(),
    );
    return;
  }
  if (overQuota)
    message(
      context,
      store.isFamily ? '这一小时识别得太多了，请自己填一下或稍后再试' : '本月免费识别次数用完了，可以自己填一下，或开通家庭版',
    );
  await store.refreshStatus();
  if (!context.mounted) {
    await _cleanupUploadedFiles(
      store,
      files.map((f) => '${f['path']}').toList(),
    );
    return;
  }
  if ('${draft['date']}'.isEmpty) draft['date'] = newDay();
  if ('${draft['title'] ?? ''}'.isEmpty) draft['title'] = draft['category'];
  final data = <String, dynamic>{
    ...draft,
    'files': files,
    'source_hash': hash,
    'in_pack': false,
    'reviewed': true,
  };

  final choice = await showSheet<String>(
    context,
    _ShootConfirm(
      data: data,
      preview: pdf ? null : pages.first,
      recognized: recognized,
    ),
  );
  // 点了「对，保存」之后，即使页面刚好被关掉，也要把报告留下。放弃或去修改时，页面没了就清掉临时原件。
  if (!context.mounted && choice != 'save') {
    await _cleanupUploadedFiles(store, files.map((f) => '${f['path']}').toList());
    return;
  }
  final recordId = const Uuid().v4();
  final memberId = store.current.id;
  final firstForMember = choice == 'save' || choice == 'edit'
      ? store.of('doc', member: memberId).isEmpty
      : false;
  var saved = false;
  var savedDirectly = false;
  var preserveFilesForUncertainSave = false;
  Json? savedData;
  try {
    if (choice == 'save') {
      await store.save('doc', data, id: recordId, memberId: memberId);
      saved = true;
      savedDirectly = true;
      savedData = data;
    } else if (choice == 'edit') {
      final result = await showSheet<DocEditorResult>(
        context,
        DocEditor(store: store, initial: data, newRecordId: recordId, memberId: memberId),
      );
      saved = result?.saved ?? false;
      preserveFilesForUncertainSave = result?.outcomeUnknown ?? false;
      if (result?.saved == true) savedData = result!.data;
      if (preserveFilesForUncertainSave) {
        await store.rememberUploadCleanup(
          recordId: recordId,
          paths: files.map((f) => '${f['path']}').toList(),
        );
        if (context.mounted)
          message(context, humanError(RecordSaveOutcomeUnknown(recordId)));
      }
    }
  } catch (e) {
    if (e is RecordSaveOutcomeUnknown) {
      preserveFilesForUncertainSave = true;
      await store.rememberUploadCleanup(
        recordId: recordId,
        paths: files.map((f) => '${f['path']}').toList(),
      );
    }
    if (context.mounted) message(context, humanError(e));
  }
  if (!saved && !preserveFilesForUncertainSave) {
    final cleaned = await _cleanupUploadedFiles(
      store,
      files.map((f) => '${f['path']}').toList(),
      recordId: recordId,
    );
    if (!cleaned && context.mounted)
      message(context, '报告记录未保存，但云端临时原件清理失败。请保持网络连接后重试。');
    return;
  }
  if (!saved || !context.mounted) return;
  if (firstForMember && savedData != null) {
    final next = await showFirstReportSaved(
      context,
      data: savedData,
      onPack: () => markDocInPack(store, recordId),
    );
    if (!context.mounted) return;
    switch (next) {
      case FirstReportNext.shoot:
        await openShoot(context, store);
      case FirstReportNext.schedule:
        await openPlanEditor(context, store);
      case FirstReportNext.pack:
        final open = openVisitPackPage;
        if (open != null) {
          open(context, store);
        } else {
          message(context, '已放进就诊包');
        }
      case FirstReportNext.later:
        break;
    }
    return;
  }
  if (savedDirectly) message(context, '已放进报告');
}

/// 上传流程专用的严格回滚。清理失败不能静默吞掉。
Future<bool> _cleanupUploadedFiles(
  RecordStore store,
  List<String> paths, {
  String? recordId,
}) async {
  if (paths.isEmpty) return true;
  try {
    await store.removeFilesChecked(originalsBucket, paths);
    return true;
  } catch (e, st) {
    debugPrint(
      '[ASUSUAL][UPLOAD] CLEANUP_FAILED paths=${paths.length} error=$e',
    );
    debugPrintStack(stackTrace: st);
    await store.rememberUploadCleanup(recordId: recordId, paths: paths);
    return false;
  }
}

class _ShootConfirm extends StatelessWidget {
  const _ShootConfirm({
    required this.data,
    required this.preview,
    required this.recognized,
  });
  final Json data;
  final Uint8List? preview;
  final bool recognized;

  @override
  Widget build(BuildContext context) {
    final items = (data['items'] as List?)?.length ?? 0;
    final hospital = '${data['hospital'] ?? ''}'.trim();
    return SheetFrame(
      title: recognized ? '认出来了' : '已经存好原件',
      children: [
        if (preview != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.memory(preview!, height: 200, fit: BoxFit.contain),
          ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: pageBg,
            borderRadius: BorderRadius.circular(18),
          ),
          child: recognized
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('认出来是', style: TextStyle(color: muted)),
                    const SizedBox(height: 4),
                    Text(
                      '${monthDay(data['date'])}，${hospital.isEmpty ? '' : '$hospital的'}${data['category']}',
                      style: const TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.bold,
                        height: 1.5,
                      ),
                    ),
                    if (items > 0)
                      Text(
                        '识别出 $items 项结果',
                        style: const TextStyle(color: muted),
                      ),
                  ],
                )
              : const Text(
                  '没能自动认出来。请点“填一下”，告诉我是什么报告、哪天检查的。',
                  style: TextStyle(fontSize: 17, height: 1.6),
                ),
        ),
        if (recognized)
          Row(
            children: [
              Expanded(
                child: BigButton(
                  '改一下',
                  tone: BigTone.outline,
                  onPressed: () => Navigator.pop(context, 'edit'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: BigButton(
                  '对，保存',
                  onPressed: () => Navigator.pop(context, 'save'),
                ),
              ),
            ],
          )
        else
          BigButton('填一下', onPressed: () => Navigator.pop(context, 'edit')),
      ],
    );
  }
}

// ───────────────────────── 改报告 ─────────────────────────

class DocEditorResult {
  const DocEditorResult.saved(this.data) : outcomeUnknown = false;
  const DocEditorResult.outcomeUnknown() : data = null, outcomeUnknown = true;

  final Json? data;
  final bool outcomeUnknown;
  bool get saved => data != null;
}

class DocEditor extends StatefulWidget {
  const DocEditor({
    super.key,
    required this.store,
    required this.initial,
    this.old,
    this.newRecordId,
    this.memberId,
  });
  final RecordStore store;
  final Json initial;
  final Record? old;
  final String? newRecordId;

  /// 新建时写入的家人。不传则用保存那一刻的当前家人。
  final String? memberId;

  @override
  State<DocEditor> createState() => _DocEditorState();
}

class _DocEditorState extends State<DocEditor> {
  static const fieldKeys = [
    'name',
    'value',
    'unit',
    'low',
    'high',
    'reference',
    'flag',
  ];
  late String category = docCategories.contains(widget.initial['category'])
      ? '${widget.initial['category']}'
      : '其他';
  late String date = '${widget.initial['date'] ?? newDay()}';
  late final title = TextEditingController(
    text: '${widget.initial['title'] ?? ''}',
  );
  late final hospital = TextEditingController(
    text: '${widget.initial['hospital'] ?? ''}',
  );
  late final findings = TextEditingController(
    text: '${widget.initial['findings'] ?? ''}',
  );
  late final lesion = TextEditingController(
    text: '${widget.initial['lesion'] ?? ''}',
  );
  late final size1 = TextEditingController(
    text: '${widget.initial['size1'] ?? ''}',
  );
  late final size2 = TextEditingController(
    text: '${widget.initial['size2'] ?? ''}',
  );
  late final birads = TextEditingController(
    text: '${widget.initial['birads'] ?? ''}',
  );
  final rows = <Map<String, TextEditingController>>[];
  bool busy = false;

  @override
  void initState() {
    super.initState();
    for (final m in (widget.initial['items'] as List? ?? const [])) {
      rows.add(_row(Map<String, dynamic>.from(m as Map)));
    }
  }

  Map<String, TextEditingController> _row(Map<String, dynamic> m) => {
    for (final k in fieldKeys)
      k: TextEditingController(text: m[k] == null ? '' : '${m[k]}'),
  };

  void _disposeLater(Map<String, TextEditingController> row) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final c in row.values) {
          c.dispose();
        }
      });

  @override
  void dispose() {
    for (final c in [title, hospital, findings, lesion, size1, size2, birads]) {
      c.dispose();
    }
    for (final r in rows) {
      for (final c in r.values) {
        c.dispose();
      }
    }
    super.dispose();
  }

  Map<String, String>? _lastRange(String name, String unit) {
    final key = metricKey({'name': name, 'unit': unit});
    for (final r in widget.store.of('doc')) {
      for (final m in itemsOf(r)) {
        final lo = '${m['low'] ?? ''}'.trim(), hi = '${m['high'] ?? ''}'.trim();
        if (metricKey(m) == key && (lo.isNotEmpty || hi.isNotEmpty))
          return {
            'low': lo,
            'high': hi,
            'reference': '${m['reference'] ?? ''}'.trim(),
          };
      }
    }
    return null;
  }

  Future<void> addCommon() async {
    final existing = <String>{
      for (final r in rows)
        if (canonicalId(r['name']!.text) case final id?) id,
    };
    final chosen = await showSheet<Set<String>>(
      context,
      MetricPicker(existing: existing),
    );
    if (chosen == null || chosen.isEmpty || !mounted) return;
    setState(() {
      for (final d in metricCatalog.where((d) => chosen.contains(d.id))) {
        rows.add(
          _row({
            'name': d.name,
            'unit': d.unit,
            ...?_lastRange(d.name, d.unit),
          }),
        );
      }
    });
  }

  Future<void> save() async {
    if (DateTime.tryParse(date) == null) {
      message(context, '请选检查日期');
      return;
    }
    final items = rows
        .where((r) => r.values.any((c) => c.text.trim().isNotEmpty))
        .map((r) => {for (final e in r.entries) e.key: e.value.text.trim()})
        .toList();
    if (items.any((m) => m['name']!.isEmpty || m['value']!.isEmpty)) {
      message(context, '每一项都需要名称和结果');
      return;
    }
    for (final m in items) {
      final lo = numeric(m['low']), hi = numeric(m['high']);
      if ((m['low']!.isNotEmpty && lo == null) ||
          (m['high']!.isNotEmpty && hi == null) ||
          (lo != null && hi != null && lo > hi)) {
        message(context, '「${m['name']}」的参考上下限须为数字，且下限不大于上限');
        return;
      }
    }
    for (final s in [size1, size2]) {
      if (s.text.trim().isNotEmpty && (numeric(s.text) ?? 0) <= 0) {
        message(context, '病灶大小请填大于 0 的数字');
        return;
      }
    }
    final data = <String, dynamic>{
      ...widget.initial,
      'category': category,
      'title': title.text.trim().isEmpty ? category : title.text.trim(),
      'date': date,
      'hospital': hospital.text.trim(),
      'items': items,
      'findings': findings.text.trim(),
      'lesion': lesion.text.trim(),
      'size1': size1.text.trim(),
      'size2': size2.text.trim(),
      'birads': birads.text.trim(),
      'reviewed': true,
    };
    setState(() => busy = true);
    try {
      await widget.store.save(
        'doc',
        data,
        old: widget.old,
        id: widget.newRecordId,
        memberId: widget.memberId,
      );
      if (mounted) Navigator.pop(context, DocEditorResult.saved(data));
    } on RecordSaveOutcomeUnknown {
      if (mounted) Navigator.pop(context, const DocEditorResult.outcomeUnknown());
    } catch (e) {
      if (mounted) message(context, humanError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _f(
    TextEditingController c,
    String label, {
    bool number = false,
    int lines = 1,
  }) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: TextField(
      controller: c,
      minLines: lines,
      maxLines: lines == 1 ? 1 : lines + 4,
      keyboardType: number
          ? const TextInputType.numberWithOptions(decimal: true, signed: true)
          : null,
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        fillColor: Colors.white,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return EditorFrame(
      title: widget.old == null ? '填一下报告' : '改一下',
      busy: busy,
      onSave: save,
      deleteLabel: '删除这份报告',
      onDelete: widget.old == null
          ? null
          : () => widget.store.delete(widget.old!),
      children: [
        const Text('什么报告', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in docCategories)
              ChoiceChip(
                label: Text(c, style: const TextStyle(fontSize: 16)),
                selected: category == c,
                onSelected: (_) => setState(() => category = c),
              ),
          ],
        ),
        const SizedBox(height: 14),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(54),
          ),
          icon: const Icon(Icons.calendar_month),
          label: Text(
            '检查日期：${weekdayLabel(date)}',
            style: const TextStyle(fontSize: 16),
          ),
          onPressed: () async {
            final p = await showDatePicker(
              context: context,
              initialDate: DateTime.tryParse(date) ?? DateTime.now(),
              firstDate: DateTime(2000),
              lastDate: DateTime.now(),
            );
            if (p != null) setState(() => date = day(p));
          },
        ),
        _f(hospital, '哪家医院'),
        _f(title, '标题（不填就用报告类型）'),
        if (category == '影像') ...[
          _f(findings, '报告上写的检查所见或诊断意见', lines: 3),
          _f(lesion, '病灶位置（如 左乳外上象限）'),
          Row(
            children: [
              Expanded(child: _f(size1, '长径 mm', number: true)),
              const SizedBox(width: 10),
              Expanded(child: _f(size2, '短径 mm', number: true)),
            ],
          ),
          _f(birads, '分级（如 BI-RADS、TI-RADS，报告上有就填）'),
        ] else ...[
          const SizedBox(height: 16),
          const Text('报告上的各项结果', style: TextStyle(fontWeight: FontWeight.w600)),
          const Text(
            '参考范围空着时，不会判断高低。',
            style: TextStyle(color: muted, fontSize: 13),
          ),
          for (var i = 0; i < rows.length; i++) _rowCard(i),
          Row(
            children: [
              Expanded(
                child: BigButton(
                  '添加常用指标',
                  tone: BigTone.soft,
                  onPressed: busy ? null : addCommon,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: BigButton(
                  '其他项目',
                  tone: BigTone.outline,
                  onPressed: busy
                      ? null
                      : () => setState(() => rows.add(_row(const {}))),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _rowCard(int i) {
    final r = rows[i];
    final id = canonicalId(r['name']!.text);
    final def = id == null ? null : metricById(id);
    return Card(
      key: ObjectKey(r),
      color: pageBg,
      elevation: 0,
      margin: const EdgeInsets.only(top: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 2, 4, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: r['name'],
                    decoration: const InputDecoration(
                      labelText: '项目名称',
                      isDense: true,
                      fillColor: Colors.white,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                IconButton(
                  onPressed: () =>
                      setState(() => _disposeLater(rows.removeAt(i))),
                  icon: const Icon(Icons.delete_outline),
                  tooltip: '删除这一项',
                ),
              ],
            ),
            if (def != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '会和以前的「${def.name}」放在一起比',
                  style: const TextStyle(fontSize: 12, color: teal),
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(flex: 3, child: _f(r['value']!, '结果')),
                      const SizedBox(width: 10),
                      Expanded(flex: 2, child: _f(r['unit']!, '单位')),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(child: _f(r['low']!, '参考下限', number: true)),
                      const SizedBox(width: 10),
                      Expanded(child: _f(r['high']!, '参考上限', number: true)),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class MetricPicker extends StatefulWidget {
  const MetricPicker({super.key, required this.existing});
  final Set<String> existing;

  @override
  State<MetricPicker> createState() => _MetricPickerState();
}

class _MetricPickerState extends State<MetricPicker> {
  final picked = <String>{};

  @override
  Widget build(BuildContext context) {
    return SheetFrame(
      title: '添加常用指标',
      children: [
        const Text('选好后自动填上名称和单位，结果照着报告填。', style: TextStyle(color: muted)),
        for (final g in metricGroups.where(
          (g) => metricCatalog.any((d) => d.group == g),
        )) ...[
          SectionLabel(g, color: teal),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final d in metricCatalog.where((d) => d.group == g))
                FilterChip(
                  label: Text(d.name),
                  selected:
                      picked.contains(d.id) || widget.existing.contains(d.id),
                  onSelected: widget.existing.contains(d.id)
                      ? null
                      : (v) => setState(() {
                          if (v) {
                            picked.add(d.id);
                          } else {
                            picked.remove(d.id);
                          }
                        }),
                ),
            ],
          ),
        ],
        BigButton(
          picked.isEmpty ? '请选择指标' : '添加 ${picked.length} 项',
          onPressed: picked.isEmpty
              ? null
              : () => Navigator.pop(context, picked),
        ),
      ],
    );
  }
}

// ───────────────────────── 看一份报告 ─────────────────────────

Future<void> openDoc(BuildContext context, RecordStore store, String id) =>
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DocPage(store: store, id: id),
      ),
    );

class DocPage extends StatelessWidget {
  const DocPage({super.key, required this.store, required this.id});
  final RecordStore store;
  final String id;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('报告')),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final d = store.byId(id);
          if (d == null)
            return const Center(
              child: Text('这份报告已删除', style: TextStyle(color: muted)),
            );
          final docs = store.of('doc');
          final inPack = d.data['in_pack'] == true;
          final trend = itemsOf(d).where(trendable).toList();
          final hospital = '${d.data['hospital'] ?? ''}';
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 40),
            children: [
              Text(
                '${weekdayLabel(d.data['date'])}${hospital.isEmpty ? '' : '，$hospital'}',
                style: const TextStyle(color: muted),
              ),
              Text(
                '${d.data['title'] ?? d.data['category']}',
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 14),
              CardBox(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final s in plainSummary(d))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(
                          s,
                          style: TextStyle(
                            fontSize: 17,
                            height: 1.7,
                            color: s.contains('低于')
                                ? blue
                                : (s.contains('高于') || s.contains('不是阴性')
                                      ? rose
                                      : (s.startsWith('具体') ? muted : ink)),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (trend.isNotEmpty) ...[
                const SectionLabel('和以前比'),
                Group(
                  children: [
                    for (final m in trend)
                      Builder(
                        builder: (c) {
                          final key = metricKey(m);
                          final pts = trendPoints(metricEntries(docs, key));
                          return Tile(
                            title: metricName(m),
                            subtitle: '${pts.length} 次记录',
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (pts.length >= 2)
                                  SizedBox(
                                    width: 96,
                                    height: 32,
                                    child: CustomPaint(
                                      painter: SparkPainter(
                                        pts,
                                        numeric(m['low']),
                                        numeric(m['high']),
                                      ),
                                    ),
                                  ),
                                const SizedBox(width: 10),
                                Text(
                                  '${m['value']}',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 17,
                                    color: flagColor(abnormal(m)),
                                  ),
                                ),
                                const Icon(Icons.chevron_right, color: muted),
                              ],
                            ),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => TrendPage(
                                  store: store,
                                  metricKey: key,
                                  title: metricName(m),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ],
              if (d.data['category'] == '影像')
                _ImagingCompare(doc: d, docs: docs),
              if (filesOf(d).isNotEmpty) ...[
                const SectionLabel('原件'),
                OriginalViewer(store: store, files: filesOf(d)),
              ],
              if (store.canEdit(d.memberId))
                BigButton(
                  inPack ? '从就诊包拿出来' : '放进就诊包，看病时给医生看',
                  tone: inPack ? BigTone.outline : BigTone.soft,
                  onPressed: () async {
                    try {
                      await store.save('doc', {
                        ...d.data,
                        'in_pack': !inPack,
                      }, old: d);
                      if (context.mounted)
                        message(context, inPack ? '已从就诊包拿出' : '已放进就诊包');
                    } catch (e) {
                      if (context.mounted) message(context, humanError(e));
                    }
                  },
                ),
              if (store.canEdit(d.memberId))
                BigButton(
                  '改一下',
                  tone: BigTone.outline,
                  onPressed: () => showSheet<DocEditorResult>(
                    context,
                    DocEditor(store: store, initial: d.data, old: d),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _ImagingCompare extends StatelessWidget {
  const _ImagingCompare({required this.doc, required this.docs});
  final Record doc;
  final List<Record> docs;

  double? _max(Record r) {
    final a = numeric(r.data['size1']), b = numeric(r.data['size2']);
    if (a == null) return null;
    return b == null ? a : math.max(a, b);
  }

  @override
  Widget build(BuildContext context) {
    final lesion = '${doc.data['lesion'] ?? ''}';
    final same =
        docs
            .where(
              (r) =>
                  r.data['category'] == '影像' &&
                  _max(r) != null &&
                  '${r.data['lesion'] ?? ''}' == lesion,
            )
            .toList()
          ..sort(byDateTime);
    if (same.length < 2 || _max(doc) == null) return const SizedBox.shrink();
    final i = same.indexWhere((r) => r.id == doc.id);
    String f(double v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel('和以前比'),
        CardBox(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '病灶最大径${lesion.isEmpty ? '' : '（$lesion）'}',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 17,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${same.map((r) => f(_max(r)!)).join(' → ')} mm',
                style: const TextStyle(color: muted),
              ),
              if (i > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    '比上次（${monthDay(same[i - 1].data['date'])}）${f(_max(same[i - 1])!)} mm 变为 ${f(_max(doc)!)} mm。',
                    style: const TextStyle(fontSize: 16, height: 1.6),
                  ),
                ),
              const Text(
                '只作记录对比，具体请问医生。',
                style: TextStyle(color: muted, fontSize: 13),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 原件查看：链接临时生成，几分钟后失效。
class OriginalViewer extends StatefulWidget {
  const OriginalViewer({
    super.key,
    required this.store,
    required this.files,
    this.tall = false,
  });
  final RecordStore store;
  final List<Json> files;
  final bool tall;

  @override
  State<OriginalViewer> createState() => _OriginalViewerState();
}

class _OriginalViewerState extends State<OriginalViewer> {
  int page = 0;
  final urls = <String, Future<String>>{};

  Future<String> url(String path) => urls.putIfAbsent(
    path,
    () => widget.store.signedUrl(originalsBucket, path),
  );

  @override
  Widget build(BuildContext context) {
    final files = widget.files;
    if (page >= files.length) page = 0;
    final f = files[page];
    final path = '${f['path']}';
    final pdf = f['mime'] == 'application/pdf';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          constraints: BoxConstraints(
            minHeight: 200,
            maxHeight: widget.tall ? 640 : 460,
          ),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: line),
          ),
          clipBehavior: Clip.antiAlias,
          child: FutureBuilder<String>(
            future: url(path),
            builder: (c, s) {
              if (s.hasError)
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('原件打不开，请检查网络', style: TextStyle(color: muted)),
                  ),
                );
              if (!s.hasData)
                return const Center(child: CircularProgressIndicator());
              if (pdf) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.picture_as_pdf_outlined,
                          color: rose,
                          size: 48,
                        ),
                        BigButton(
                          '打开 PDF',
                          onPressed: () => launchUrl(
                            Uri.parse(s.data!),
                            mode: LaunchMode.externalApplication,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }
              return InteractiveViewer(
                maxScale: 4,
                child: Image.network(
                  s.data!,
                  fit: BoxFit.contain,
                  loadingBuilder: (c, child, p) => p == null
                      ? child
                      : const Center(child: CircularProgressIndicator()),
                  errorBuilder: (c, e, st) => const Center(
                    child: Text('原件打不开，请检查网络', style: TextStyle(color: muted)),
                  ),
                ),
              );
            },
          ),
        ),
        if (files.length > 1)
          Row(
            children: [
              Expanded(
                child: BigButton(
                  '上一页',
                  tone: BigTone.outline,
                  onPressed: page == 0 ? null : () => setState(() => page--),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                child: Text(
                  '${page + 1} / ${files.length}',
                  style: const TextStyle(color: muted),
                ),
              ),
              Expanded(
                child: BigButton(
                  '下一页',
                  tone: BigTone.outline,
                  onPressed: page >= files.length - 1
                      ? null
                      : () => setState(() => page++),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class SparkPainter extends CustomPainter {
  SparkPainter(this.points, this.low, this.high);
  final List<TrendPoint> points;
  final double? low, high;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    final vs = points.map((p) => p.value).toList();
    var y0 = vs.reduce(math.min), y1 = vs.reduce(math.max);
    final lo = low, hi = high;
    if (lo != null) y0 = math.min(y0, lo);
    if (hi != null) y1 = math.max(y1, hi);
    if (y1 == y0) {
      y1 += 1;
      y0 -= 1;
    }
    final a = y0, b = y1;
    double x(int i) => 3 + i * (size.width - 6) / (points.length - 1);
    double y(double v) => 3 + (1 - (v - a) / (b - a)) * (size.height - 6);
    if (lo != null && hi != null)
      canvas.drawRect(
        Rect.fromLTRB(0, y(hi), size.width, y(lo)),
        Paint()..color = tealSoft,
      );
    final path = Path()..moveTo(x(0), y(points[0].value));
    for (var i = 1; i < points.length; i++) {
      path.lineTo(x(i), y(points[i].value));
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = teal
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke,
    );
    final last = points.last;
    canvas.drawCircle(
      Offset(x(points.length - 1), y(last.value)),
      3.5,
      Paint()..color = last.flag.isEmpty ? teal : rose,
    );
  }

  @override
  bool shouldRepaint(covariant SparkPainter old) => true;
}

// ───────────────────────── 一项指标的变化 ─────────────────────────

String _fmt(double v) {
  if (v == v.roundToDouble()) return v.toInt().toString();
  return v
      .toStringAsFixed(v.abs() < 10 ? 2 : 1)
      .replaceFirst(RegExp(r'0+$'), '');
}

class TrendPage extends StatelessWidget {
  const TrendPage({
    super.key,
    required this.store,
    required this.metricKey,
    required this.title,
  });
  final RecordStore store;
  final String metricKey;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final entries = metricEntries(store.of('doc'), metricKey);
          final pts = trendPoints(entries);
          final ref = entries
              .where(
                (e) =>
                    numeric(e.value['low']) != null ||
                    numeric(e.value['high']) != null,
              )
              .lastOrNull
              ?.value;
          final lo = ref == null ? null : numeric(ref['low']),
              hi = ref == null ? null : numeric(ref['high']);
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 40),
            children: [
              if (ref != null)
                Text(
                  '参考范围 ${rangeText(ref)} ${ref['unit'] ?? ''}',
                  style: const TextStyle(color: muted),
                ),
              const SizedBox(height: 10),
              if (pts.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('没有数字结果，画不出变化。', style: TextStyle(color: muted)),
                )
              else
                CardBox(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: _fmt(pts.last.value),
                              style: TextStyle(
                                fontSize: 36,
                                fontWeight: FontWeight.bold,
                                color: flagColor(pts.last.flag),
                              ),
                            ),
                            TextSpan(
                              text: '  ${monthDay(day(pts.last.date))}',
                              style: const TextStyle(color: muted),
                            ),
                          ],
                        ),
                      ),
                      if (pts.length >= 2)
                        Text(
                          '上次 ${_fmt(pts[pts.length - 2].value)}（${monthDay(day(pts[pts.length - 2].date))}），${pts.last.value > pts[pts.length - 2].value
                              ? '这次高一些'
                              : pts.last.value < pts[pts.length - 2].value
                              ? '这次低一些'
                              : '一样'}',
                          style: const TextStyle(color: muted),
                        ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 210,
                        width: double.infinity,
                        child: CustomPaint(painter: TrendPainter(pts, lo, hi)),
                      ),
                      const Text(
                        '浅色带是参考范围，按实际日期排开。',
                        style: TextStyle(color: muted, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              Group(
                children: [
                  for (final e in entries.reversed)
                    Tile(
                      title: '${e.value['value']} ${e.value['unit'] ?? ''}',
                      subtitle:
                          '${weekdayLabel(e.key.data['date'])}${rangeText(e.value).isEmpty ? '' : '，参考 ${rangeText(e.value)}'}',
                      trailing: abnormal(e.value).isEmpty
                          ? null
                          : Text(
                              abnormal(e.value),
                              style: TextStyle(
                                color: flagColor(abnormal(e.value)),
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                      onTap: () => openDoc(context, store, e.key.id),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class TrendPainter extends CustomPainter {
  TrendPainter(this.points, this.low, this.high);
  final List<TrendPoint> points;
  final double? low, high;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    const left = 40.0, right = 18.0, top = 24.0, bottom = 24.0;
    final w = size.width - left - right, h = size.height - top - bottom;
    final lo = low, hi = high;
    var t0 = points.first.date.millisecondsSinceEpoch.toDouble(),
        t1 = points.last.date.millisecondsSinceEpoch.toDouble();
    if (t1 <= t0) {
      t0 -= 864e5 * 7;
      t1 += 864e5 * 7;
    }
    final vs = points.map((p) => p.value).toList();
    var y0 = vs.reduce(math.min), y1 = vs.reduce(math.max);
    if (lo != null) y0 = math.min(y0, lo);
    if (hi != null) y1 = math.max(y1, hi);
    final pad = y1 == y0 ? 1.0 : (y1 - y0) * 0.18;
    y0 = math.max(0.0, y0 - pad);
    y1 = y1 + pad;
    final yMin = y0, yMax = y1;
    double x(DateTime d) =>
        left + (d.millisecondsSinceEpoch - t0) / (t1 - t0) * w;
    double y(double v) => top + (1 - (v - yMin) / (yMax - yMin)) * h;
    if (lo != null || hi != null) {
      canvas.drawRect(
        Rect.fromLTRB(left, y(hi ?? yMax), left + w, y(lo ?? yMin)),
        Paint()..color = tealSoft,
      );
      if (hi != null)
        _label(canvas, _fmt(hi), Offset(left - 6, y(hi)), alignRight: true);
      if (lo != null)
        _label(canvas, _fmt(lo), Offset(left - 6, y(lo)), alignRight: true);
    }
    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final o = Offset(x(points[i].date), y(points[i].value));
      if (i == 0) {
        path.moveTo(o.dx, o.dy);
      } else {
        path.lineTo(o.dx, o.dy);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = teal
        ..strokeWidth = 2.4
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      final o = Offset(x(p.date), y(p.value));
      final c = flagColor(p.flag) == ink ? teal : flagColor(p.flag);
      canvas.drawCircle(o, 5, Paint()..color = Colors.white);
      canvas.drawCircle(
        o,
        5,
        Paint()
          ..color = c
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6,
      );
      final last = i == points.length - 1;
      if (points.length <= 8 || last)
        _label(
          canvas,
          _fmt(p.value),
          Offset(o.dx, o.dy - 20),
          color: c,
          center: true,
          bold: true,
        );
      if (points.length <= 6 || i == 0 || last)
        _label(
          canvas,
          '${p.date.month}/${p.date.day}',
          Offset(o.dx, size.height - 16),
          center: true,
        );
    }
  }

  void _label(
    Canvas canvas,
    String s,
    Offset at, {
    Color color = muted,
    bool center = false,
    bool alignRight = false,
    bool bold = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: bold ? FontWeight.w700 : FontWeight.normal,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    var dx = at.dx;
    if (center) dx -= tp.width / 2;
    if (alignRight) dx -= tp.width;
    tp.paint(canvas, Offset(dx, alignRight ? at.dy - tp.height / 2 : at.dy));
  }

  @override
  bool shouldRepaint(covariant TrendPainter old) => true;
}

// ───────────────────────── 化验对比 ─────────────────────────

class ComparePage extends StatefulWidget {
  const ComparePage({super.key, required this.store});
  final RecordStore store;

  @override
  State<ComparePage> createState() => _ComparePageState();
}

class _ComparePageState extends State<ComparePage> {
  Set<String>? chosen;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('化验对比')),
      body: ListenableBuilder(
        listenable: widget.store,
        builder: (context, _) {
          final labs = widget.store
              .of('doc')
              .where((d) => labCategories.contains(d.data['category']))
              .toList();
          final byDate = <String, List<Json>>{};
          for (final d in labs) {
            byDate
                .putIfAbsent('${d.data['date']}', () => [])
                .addAll(itemsOf(d));
          }
          final dates = byDate.keys.toList()..sort();
          chosen ??= dates.reversed.take(3).toSet();
          final cols = dates.where(chosen!.contains).toList();
          final keys = <String, Json>{};
          for (final dt in cols) {
            for (final m in byDate[dt]!) {
              keys.putIfAbsent(metricKey(m), () => m);
            }
          }
          final ordered = keys.keys.toList()
            ..sort(
              (a, b) => metricOrder(keys[a]!).compareTo(metricOrder(keys[b]!)),
            );
          Json? find(String dt, String k) =>
              byDate[dt]!.where((m) => metricKey(m) == k).firstOrNull;
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 40),
            children: [
              const Text('选几次化验并排看，最后一列是变化。', style: TextStyle(color: muted)),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final dt in dates)
                    FilterChip(
                      label: Text(
                        monthDay(dt),
                        style: const TextStyle(fontSize: 15),
                      ),
                      selected: chosen!.contains(dt),
                      onSelected: (v) => setState(() {
                        if (v) {
                          chosen!.add(dt);
                        } else if (chosen!.length > 1) {
                          chosen!.remove(dt);
                        }
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (cols.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    '还没有化验报告',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: muted),
                  ),
                )
              else
                CardBox(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columnSpacing: 18,
                      horizontalMargin: 14,
                      headingRowHeight: 42,
                      dataRowMinHeight: 46,
                      dataRowMaxHeight: 60,
                      columns: [
                        const DataColumn(label: Text('')),
                        for (final dt in cols)
                          DataColumn(numeric: true, label: Text(_short(dt))),
                        if (cols.length > 1)
                          const DataColumn(numeric: true, label: Text('变化')),
                      ],
                      rows: [
                        for (final k in ordered)
                          DataRow(
                            cells: [
                              DataCell(
                                Text(
                                  metricName(keys[k]!),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              for (final dt in cols)
                                DataCell(
                                  Builder(
                                    builder: (_) {
                                      final m = find(dt, k);
                                      final f = m == null ? '' : itemFlag(m);
                                      return Text(
                                        m == null
                                            ? '—'
                                            : '${m['value']}${f == '+' ? '' : f}',
                                        style: TextStyle(
                                          color: m == null
                                              ? muted
                                              : flagColor(f),
                                          fontWeight: f.isEmpty
                                              ? FontWeight.normal
                                              : FontWeight.bold,
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              if (cols.length > 1)
                                DataCell(
                                  Builder(
                                    builder: (_) {
                                      final a = numeric(
                                            find(cols.first, k)?['value'],
                                          ),
                                          b = numeric(
                                            find(cols.last, k)?['value'],
                                          );
                                      if (a == null || b == null)
                                        return const Text('');
                                      final d = b - a;
                                      return Text(
                                        '${d > 0 ? '+' : ''}${_fmt(d)}',
                                        style: const TextStyle(color: muted),
                                      );
                                    },
                                  ),
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              const Text(
                '↑ 高于、↓ 低于那次报告写的参考范围。',
                style: TextStyle(color: muted, fontSize: 13),
              ),
            ],
          );
        },
      ),
    );
  }

  String _short(String d) {
    final p = DateTime.tryParse(d);
    return p == null ? d : '${p.month}/${p.day}';
  }
}
