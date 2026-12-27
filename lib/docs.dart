import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart' show Printing;
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';
import 'capture.dart';
import 'package:flutter/cupertino.dart'
    show CupertinoDatePicker, CupertinoDatePickerMode;
import 'compare.dart';
import 'compare_cards.dart';
import 'domain.dart';
import 'lab_judge.dart';
import 'paper.dart';
import 'first_report.dart';
import 'pdf_sheets.dart';
import 'plan.dart';
import 'recognize_batch.dart';
import 'recognize_flow.dart';
import 'rerecognize.dart';
import 'store.dart';
import 'ui_common.dart';
import 'today.dart';
import 'v6.dart';
import 'visit_pack.dart';
import 'visit.dart' show openQuestion;

// ───────────────────────── 报告列表 ─────────────────────────

class DocsTab extends StatefulWidget {
  const DocsTab({
    super.key,
    required this.store,
    this.picking = false,
    this.memberId,
  });
  final bool picking;
  final String? memberId;
  final RecordStore store;

  @override
  State<DocsTab> createState() => _DocsTabState();
}

class _ReportBrowseMemory {
  String query = '';
  String category = '检验';
  int period = 1;
  bool undated = false;
  DateTimeRange? custom;
  double scroll = 0;
}

final _pickingMemory = <String, _ReportBrowseMemory>{};

class _DocsTabState extends State<DocsTab> {
  String query = '', category = '检验';
  Timer? _searchTimer;
  var _searchGen = 0;
  List<String> _aliases = const [];
  List<String> _related = const [];
  final _searchCache = <String, ReportSearchExpansion>{};
  final _scroll = ScrollController();
  late final TextEditingController _search;

  String get _memoryKey =>
      '${widget.memberId ?? widget.store.current.id}|${widget.picking}';

  @override
  void initState() {
    super.initState();
    _search = TextEditingController();
    if (!widget.picking) return;
    final saved = _pickingMemory[_memoryKey];
    if (saved == null) return;
    query = saved.query;
    _search.text = saved.query;
    category = saved.category;
    period = saved.period;
    undated = saved.undated;
    custom = saved.custom;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(saved.scroll);
    });
  }

  void _rememberBrowse() {
    if (!widget.picking) return;
    _pickingMemory[_memoryKey] = _ReportBrowseMemory()
      ..query = query
      ..category = category
      ..period = period
      ..undated = undated
      ..custom = custom
      ..scroll = _scroll.hasClients ? _scroll.offset : 0;
  }

  @override
  void dispose() {
    _rememberBrowse();
    _searchTimer?.cancel();
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  bool match(Record d) {
    if (reportGroup(d.data) != category) return false;
    return reportFolderMatch(
      d.data,
      query,
      aliases: _aliases,
      relatedTitles: _related,
    );
  }

  void _setQuery(String value) {
    _searchTimer?.cancel();
    final key = foldSearch(value);
    final cached = key.length < 2 ? null : _searchCache[key];
    setState(() {
      query = value;
      _aliases = cached?.aliases ?? const [];
      _related = cached?.titles ?? const [];
    });
    if (widget.store.isPreview || key.length < 2 || cached != null) return;
    _searchTimer = Timer(const Duration(milliseconds: 450), () {
      _expand(value.trim(), key);
    });
  }

  Future<void> _expand(String raw, String key) async {
    final gen = ++_searchGen;
    final titles = <String>[];
    final seen = <String>{};
    for (final doc in widget.store.of('doc', member: widget.memberId)) {
      final title = reportTitle(doc.data);
      if (title.isEmpty || !seen.add(title)) continue;
      titles.add(title);
      if (titles.length >= 40) break;
    }
    if (titles.isEmpty || !mounted || gen != _searchGen) return;
    try {
      final res = await widget.store.client.functions.invoke(
        'visit',
        body: {
          'action': 'expand',
          'query': raw.runes.length > 40
              ? String.fromCharCodes(raw.runes.take(40))
              : raw,
          'titles': titles,
        },
      );
      if (!mounted || gen != _searchGen || foldSearch(query) != key) return;
      final accepted = acceptReportSearchExpansion(res.data, titles);
      _searchCache[key] = accepted;
      setState(() {
        _aliases = accepted.aliases;
        _related = accepted.titles;
      });
    } catch (_) {}
  }

  int period = 1;
  bool undated = false;
  DateTimeRange? custom;
  @override
  void didUpdateWidget(DocsTab old) {
    super.didUpdateWidget(old);
    if (old.memberId != widget.memberId) {
      _searchTimer?.cancel();
      _searchGen++;
      _searchCache.clear();
      query = '';
      _aliases = const [];
      _related = const [];
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final docs = store.of('doc', member: widget.memberId);
    final range = custom ?? recentRange(DateTime.now(), period);
    final filtered = docs.where(match).toList();
    final pending = filtered.where((r) => examDatePending(r.data)).length;
    final list = filtered.where((r) {
      if (examDatePending(r.data)) return undated;
      if (undated) return false;
      final d = DateTime.tryParse('${r.data["date"]}');
      return d != null && !d.isBefore(range.start) && !d.isAfter(range.end);
    }).toList();
    final side = v6Side(MediaQuery.sizeOf(context).width);
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.picking)
          V6Mast(
            title: '报告',
            profileLabel: archiveLabel(
              self: store.current.isSelf && store.current.owner == store.uid,
              name: store.displayName(store.current),
            ),
            onProfile: () => openArchiveMenu(context, store),
          ),
        const SizedBox(height: 16),
        DecoratedBox(
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: line)),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('reportSearch'),
                  controller: _search,
                  onChanged: _setQuery,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: '搜索报告',
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                  ),
                ),
              ),
              PopupMenuButton<String>(
                tooltip: '报告分类',
                initialValue: category,
                itemBuilder: (_) => [
                  for (final c in reportGroups)
                    PopupMenuItem(value: c, child: Text(c)),
                ],
                onSelected: (c) => setState(() => category = c),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    children: [
                      Text(category, style: const TextStyle(color: teal)),
                      const Icon(Icons.expand_more, color: teal),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final m in [1, 3, 12])
              TextButton(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  foregroundColor: !undated && custom == null && period == m
                      ? teal
                      : muted,
                ),
                onPressed: () => setState(() {
                  period = m;
                  custom = null;
                  undated = false;
                }),
                child: Text(
                  m == 12 ? '近1年' : '近$m个月',
                  style: TextStyle(
                    fontWeight: !undated && custom == null && period == m
                        ? FontWeight.w700
                        : FontWeight.normal,
                    decoration: !undated && custom == null && period == m
                        ? TextDecoration.underline
                        : TextDecoration.none,
                  ),
                ),
              ),
            IconButton(
              tooltip: '筛选时间',
              onPressed: () async {
                final result = await showSheet<DateTimeRange>(
                  context,
                  _ReportRange(range),
                );
                if (mounted && result != null)
                  setState(() {
                    final month = recentRange(DateTime.now(), 1);
                    custom = result == month ? null : result;
                    if (custom == null) period = 1;
                    undated = false;
                  });
              },
              icon: const Icon(Icons.calendar_month_outlined, color: teal),
            ),
          ],
        ),
        if (custom != null && !undated)
          Text(
            '${day(range.start)} 至 ${day(range.end)}',
            style: const TextStyle(color: teal),
          ),
        if (pending > 0 || undated)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => undated = !undated),
              child: Text(undated ? '返回按日期查看' : '日期待补  $pending'),
            ),
          ),
        const SizedBox(height: 14),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('${list.length} 份报告', style: const TextStyle(fontSize: 18)),
            if (!widget.picking)
              TextButton.icon(
                icon: const Icon(Icons.compare_arrows),
                label: const Text('血检对比'),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => ComparePage(store: store)),
                ),
              ),
          ],
        ),
        const Divider(),
        if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 36),
            child: Text(
              docs.isEmpty
                  ? '还没有报告'
                  : undated
                  ? '没有日期待补的报告'
                  : '这段时间没有匹配的报告',
              textAlign: TextAlign.center,
              style: const TextStyle(color: muted),
            ),
          ),
        if (docs.isEmpty && !widget.picking && store.canEdit())
          OutlinedButton(
            onPressed: () => openShoot(context, store),
            child: const Text('拍第一份报告'),
          ),
      ],
    );
    return RefreshIndicator(
      onRefresh: store.refresh,
      child: ListView.builder(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(side, 16, side, 32),
        itemCount: list.length + 1,
        itemBuilder: (context, i) {
          if (i == 0) return header;
          final d = list[i - 1];
          final packed = d.data['in_pack'] == true;
          return Column(
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  reportTitle(d.data),
                  style: const TextStyle(fontSize: 17),
                ),
                subtitle: Text(
                  [
                    if (undated) '日期待补' else '${d.data["date"]}',
                    if ('${d.data["hospital"] ?? ""}'.trim().isNotEmpty)
                      '${d.data["hospital"]}',
                    if (packed && !widget.picking) '已选入就诊',
                  ].join('  ·  '),
                ),
                onTap: () => widget.picking
                    ? openReportOriginal(context, store, d)
                    : openDoc(context, store, d.id),
                trailing: widget.picking && store.canEdit(d.memberId)
                    ? TextButton(
                        onPressed: () async {
                          try {
                            await store.save('doc', {
                              ...d.data,
                              'in_pack': !packed,
                            }, old: d);
                          } catch (_) {
                            if (context.mounted)
                              message(context, '未能更新，请刷新后再试');
                          }
                        },
                        child: Text(packed ? '移出本次就诊' : '添加到本次就诊'),
                      )
                    : const V6Chevron(),
              ),
              const Divider(),
            ],
          );
        },
      ),
    );
  }
}

const reportGroups = ['检验', '放射检查', '其他检查'];
String reportGroup(Json data) {
  final category = data['category'];
  if (labCategories.contains(category) || category == '检验')
    return reportGroups.first;
  if (category == '影像' || category == '放射检查') return reportGroups[1];
  return reportGroups.last;
}

DateTimeRange recentRange(DateTime now, int months) {
  final end = dateOnly(now);
  final first = DateTime(end.year, end.month - months);
  final last = DateTime(first.year, first.month + 1, 0);
  return DateTimeRange(
    start: DateTime(first.year, first.month, math.min(end.day, last.day)),
    end: end,
  );
}

Future<void> openReportOriginal(
  BuildContext context,
  RecordStore store,
  Record doc,
) async {
  final files = filesOf(doc);
  if (files.isEmpty) {
    await openDoc(context, store, doc.id);
    return;
  }
  await _showOriginal(context, store, files);
}

Future<void> _showOriginal(
  BuildContext context,
  RecordStore store,
  List<Json> files, {
  Future<Uint8List>? first,
}) async {
  await Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(title: const Text('原件')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
            children: [
              OriginalViewer(
                store: store,
                files: files,
                tall: true,
                first: first,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ReportRange extends StatefulWidget {
  const _ReportRange(this.range);
  final DateTimeRange range;
  @override
  State<_ReportRange> createState() => _ReportRangeState();
}

class _ReportRangeState extends State<_ReportRange> {
  late DateTime start = widget.range.start, end = widget.range.end;
  bool to = false;
  int reset = 0;
  @override
  Widget build(BuildContext context) => SheetFrame(
    title: '筛选时间',
    children: [
      Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final b in [false, true]) ...[
            if (b) const Text('至'),
            TextButton(
              onPressed: () => setState(() => to = b),
              child: Text(
                day(b ? end : start),
                style: TextStyle(
                  color: to == b ? teal : muted,
                  decoration: to == b ? TextDecoration.underline : null,
                ),
              ),
            ),
          ],
        ],
      ),
      SizedBox(
        height: 206,
        child: CupertinoDatePicker(
          key: ValueKey('$to-$reset'),
          mode: CupertinoDatePickerMode.date,
          initialDateTime: to ? end : start,
          minimumYear: 1900,
          maximumDate: DateTime.now(),
          onDateTimeChanged: (d) => setState(() {
            if (to) {
              end = dateOnly(d);
            } else {
              start = dateOnly(d);
            }
          }),
        ),
      ),
      if (end.isBefore(start))
        const Text('结束日期早于开始日期', style: TextStyle(color: rose)),
      Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => setState(() {
                final r = recentRange(DateTime.now(), 1);
                start = r.start;
                end = r.end;
                to = false;
                reset++;
              }),
              child: const Text('重置'),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: FilledButton(
              onPressed: end.isBefore(start)
                  ? null
                  : () => Navigator.pop(
                      context,
                      DateTimeRange(start: start, end: end),
                    ),
              child: const Text('确定'),
            ),
          ),
        ],
      ),
    ],
  );
}

const _secure = FlutterSecureStorage();

Future<bool> _originalsConsent(BuildContext context) async {
  if (await _secure.read(key: 'consent_originals') == '1') return true;
  if (!context.mounted) return false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('保存报告原件'),
      content: const Text(
        '报告的照片或 PDF 会保存在本项目使用的 Supabase 官方云（美国东部，AWS us-east-1），官方云对存储做静态加密。你登录后可以查看；你授权、并且权限仍有效的家人也能查看。\n\n'
        '识别报告时，图片会发给阿里云百炼，只用于识别。\n\n'
        '你可以随时在“设置”里删除全部原件。',
        style: TextStyle(height: 1.6),
      ),
      actions: [
        TextButton(
          onPressed: lightPress(() => Navigator.pop(c, false)),
          child: const Text('不同意'),
        ),
        FilledButton(
          onPressed: lightPress(() => Navigator.pop(c, true)),
          child: const Text('同意并继续'),
        ),
      ],
    ),
  );
  if (ok == true) await _secure.write(key: 'consent_originals', value: '1');
  return ok == true;
}

/// 拍完只问一句“对不对”。
Future<void> openShoot(
  BuildContext context,
  RecordStore store, {
  String? memberId,
}) async {
  if (store.isPreview) {
    message(context, '预览版不接收真实医疗资料');
    return;
  }
  final target = memberId ?? store.current.id;
  if (!store.canEdit(target)) {
    message(context, '你只能看${store.current.name}的资料，不能添加');
    return;
  }
  if (store.current.id != target) await store.setCurrent(target);
  final st = store.status;
  final quota = st.ocrLimit == null
      ? '识别额度暂时读不到'
      : '${st.family ? '家庭版' : '免费版'}：本月还可识别 ${(st.ocrLimit! - st.ocrUsed).clamp(0, st.ocrLimit!)} 页';
  final source = await showSheet<String>(
    context,
    Builder(
      builder: (c) => SheetFrame(
        title: '拍报告',
        children: [
          BigChoice(
            icon: Icons.photo_camera_outlined,
            title: '拍照',
            subtitle: '化验单、影像报告等',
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

  final chosen =
      <({Uint8List bytes, String label, bool pdf, String groupId})>[];
  try {
    if (source == 'pdf') {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
        withData: true,
        allowMultiple: true,
      );
      // 用户主动取消选择不算错误；选中了文件但读取不到内容才提示失败。
      if (picked == null || picked.files.isEmpty) return;
      for (var i = 0; i < picked.files.length; i++) {
        final file = picked.files[i];
        final bytes = await readLocalBytes(bytes: file.bytes, path: file.path);
        if (bytes == null || bytes.isEmpty)
          throw StateError('第 ${i + 1} 份 PDF 读不出来，请重新选择或从医院 App 重新下载。');
        if (bytes.length > 20 * 1024 * 1024)
          throw StateError('第 ${i + 1} 份 PDF 太大了，请控制在 20 MB 以内。');
        if (bytes.length < 5 ||
            String.fromCharCodes(bytes.take(5)) != '%PDF-') {
          throw StateError('第 ${i + 1} 份文件不是有效的 PDF。请重新下载报告，或使用截图上传。');
        }
        final name = file.name.trim();
        chosen.add((
          bytes: Uint8List.fromList(bytes),
          label: name.isEmpty ? 'PDF' : name,
          pdf: true,
          groupId: 'pdf-$i-${DateTime.now().microsecondsSinceEpoch}',
        ));
      }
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
      for (var i = 0; i < files.length; i++) {
        final x = files[i];
        // 立刻读出每一张，再压成 JPEG，并去掉照片里的定位等隐藏信息。
        final raw = await x.readAsBytes();
        if (raw.isEmpty) throw StateError('第 ${i + 1} 张照片读不出来，请重新选择或拍摄。');
        final b = await FlutterImageCompress.compressWithList(
          raw,
          minWidth: 2000,
          minHeight: 2000,
          quality: 85,
          format: CompressFormat.jpeg,
          keepExif: false,
        );
        if (b.isEmpty) throw StateError('第 ${i + 1} 张照片处理失败，请重新选择或拍摄。');
        if (b.length > 20 * 1024 * 1024)
          throw StateError('第 ${i + 1} 张照片处理后仍超过 20 MB，请重新拍摄或选择较小的图片。');
        chosen.add((
          bytes: Uint8List.fromList(b),
          label: '第 ${i + 1} 页',
          pdf: false,
          groupId: 'image-$i-${DateTime.now().microsecondsSinceEpoch}',
        ));
      }
      if (chosen.isEmpty) throw StateError('没有读取到可上传的照片，请重新选择。');
    }
  } catch (e) {
    if (context.mounted) message(context, humanError(e));
    return;
  }
  if (!context.mounted) return;

  final batch = await Navigator.of(context).push<List<CaptureReady>>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => CapturePage(
        store: store,
        pages: [
          for (final item in chosen)
            ShotPage(
              bytes: item.bytes,
              mime: item.pdf ? 'application/pdf' : 'image/jpeg',
              label: item.label,
              groupId: item.groupId,
            ),
        ],
      ),
    ),
  );
  if (batch == null || batch.isEmpty || !context.mounted) return;
  final duplicates = batch.where((item) => item.duplicateId != null).toList();
  final fresh = batch.where((item) => item.duplicateId == null).toList();
  if (fresh.isEmpty) {
    message(context, '这份报告已经存过了。如果上次没认出来，打开后可以重新识别。');
    openDoc(context, store, duplicates.first.duplicateId!);
    return;
  }
  if (fresh.length > 1) {
    await _saveRecognizedBatch(
      context,
      store,
      fresh,
      duplicates.length,
      memberId: target,
    );
    return;
  }
  final ready = fresh.first;
  if (ready.duplicateId != null) {
    message(context, '这份报告已经存过了。如果上次没认出来，打开后可以重新识别。');
    openDoc(context, store, ready.duplicateId!);
    return;
  }
  final files = ready.files;
  final recognized = ready.recognized;
  final data = <String, dynamic>{
    ...ready.draft,
    'files': files,
    'source_hash': ready.hash,
    'in_pack': false,
    'reviewed': recognized,
  };
  stampExamDate(data);
  normalizeRecognizedReport(data);

  final offer = recognized ? compareOffer(store.of('doc'), data) : null;
  final choice = await showSheet<String>(
    context,
    _ShootConfirm(
      data: data,
      previews: ready.previews,
      recognized: recognized,
      warning: ready.warning,
      offer: offer,
      memberName: store.displayName(store.memberById(target) ?? store.current),
    ),
  );
  // 点了「对，保存」之后，即使页面刚好被关掉，也要把报告留下。放弃或去修改时，页面没了就清掉临时原件。
  if (!context.mounted && choice != 'save' && choice != 'save_compare') {
    await _cleanupUploadedFiles(
      store,
      files.map((f) => '${f['path']}').toList(),
    );
    return;
  }
  final recordId = const Uuid().v4();
  final saveMemberId = target;
  final firstForMember =
      choice == 'save' || choice == 'save_compare' || choice == 'edit'
      ? store.of('doc', member: saveMemberId).isEmpty
      : false;
  var saved = false;
  var savedDirectly = false;
  var preserveFilesForUncertainSave = false;
  Json? savedData;
  try {
    if (choice == 'save' || choice == 'save_compare') {
      if (store.client.auth.currentUser == null ||
          !store.canEdit(saveMemberId)) {
        throw StateError('登录或权限已变化，请重新确认后再保存');
      }
      await store.save('doc', data, id: recordId, memberId: saveMemberId);
      saved = true;
      savedDirectly = choice == 'save';
      savedData = data;
    } else if (choice == 'edit') {
      final result = await showSheet<DocEditorResult>(
        context,
        DocEditor(
          store: store,
          initial: data,
          newRecordId: recordId,
          memberId: saveMemberId,
        ),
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
  if (choice == 'save_compare') {
    if (data['category'] == '影像') {
      await openDoc(context, store, recordId);
    } else {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ComparePage(store: store, anchorDocId: recordId),
        ),
      );
    }
    if (!context.mounted) return;
  }
  if (firstForMember && savedData != null && choice != 'save_compare') {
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
  final scheduleNext = await showNextCheckPrompt(context);
  if (!context.mounted) return;
  if (scheduleNext) {
    await openPlanEditor(context, store);
    return;
  }
  if (savedDirectly) {
    message(context, '已存入${store.memberById(saveMemberId)?.name ?? '当前家人'}的报告');
  }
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

Future<void> _saveRecognizedBatch(
  BuildContext context,
  RecordStore store,
  List<CaptureReady> items,
  int duplicates, {
  required String memberId,
}) async {
  final member = store.memberById(memberId);
  final memberName = member == null ? '当前家人' : store.displayName(member);
  final choice = await showSheet<String>(
    context,
    _BatchConfirm(items: items, memberName: memberName),
  );
  final paths = [
    for (final item in items)
      for (final file in item.files) '${file['path']}',
  ];
  if (choice != 'save') {
    await _cleanupUploadedFiles(store, paths);
    return;
  }
  if (store.client.auth.currentUser == null || !store.canEdit(memberId)) {
    message(context, '登录或权限已变化，请重新确认后再保存');
    return;
  }
  var saved = 0;
  final failed = <CaptureReady>[];
  for (final item in items) {
    final recordId = const Uuid().v4();
    final data = <String, dynamic>{
      ...item.draft,
      'files': item.files,
      'source_hash': item.hash,
      'in_pack': false,
      'reviewed': item.recognized,
    };
    stampExamDate(data);
    normalizeRecognizedReport(data);
    try {
      await store.save('doc', data, id: recordId, memberId: memberId);
      saved++;
    } on RecordSaveOutcomeUnknown {
      await store.rememberUploadCleanup(
        recordId: recordId,
        paths: item.files.map((file) => '${file['path']}').toList(),
      );
      failed.add(item);
      if (context.mounted)
        message(context, humanError(RecordSaveOutcomeUnknown(recordId)));
    } catch (e) {
      failed.add(item);
      if (context.mounted) message(context, humanError(e));
    }
  }
  if (!context.mounted) return;
  final extra = duplicates > 0 ? '有 $duplicates 份以前存过，没有重复保存。' : '';
  if (failed.isEmpty) {
    message(
      context,
      saved == 0 ? '这次没有存下来。$extra' : '已存入$memberName的报告 $saved 份。$extra',
    );
    return;
  }
  final retryId = await showSheet<String>(
    context,
    SheetFrame(
      title: '完整 $saved 份、失败 ${failed.length} 份',
      children: [
        Text(
          '只补失败的报告，不会重复上传已经存好的报告。$extra',
          style: const TextStyle(height: 1.45),
        ),
        for (var i = 0; i < failed.length; i++)
          ListTile(
            title: Text(reportTitle(failed[i].draft)),
            subtitle: const Text('只补这一份'),
            onTap: () => Navigator.pop(context, 'one:$i'),
          ),
        if (failed.length > 1)
          BigButton('补全部失败的', onPressed: () => Navigator.pop(context, 'all')),
        TextButton(
          onPressed: lightPress(() => Navigator.pop(context)),
          child: const Text('先不补了', style: TextStyle(color: muted)),
        ),
      ],
    ),
  );
  if (!context.mounted) return;
  if (retryId == 'all') {
    await _saveRecognizedBatch(context, store, failed, 0, memberId: memberId);
    return;
  }
  if (retryId != null && retryId.startsWith('one:')) {
    final index = int.tryParse(retryId.substring(4));
    if (index != null && index >= 0 && index < failed.length) {
      await _saveRecognizedBatch(
        context,
        store,
        [failed[index]],
        0,
        memberId: memberId,
      );
    }
  }
}

class _BatchConfirm extends StatelessWidget {
  const _BatchConfirm({required this.items, required this.memberName});
  final List<CaptureReady> items;
  final String memberName;

  @override
  Widget build(BuildContext context) {
    final declined = items
        .where((item) => item.draft['support'] == 'unsupported')
        .length;
    final recognized = items
        .where(
          (item) => item.recognized && item.draft['support'] != 'unsupported',
        )
        .length;
    final title = declined == items.length
        ? (items.length == 1 ? reportTitle(items.first.draft) : '原件可以留下')
        : recognized == 0
        ? '原件可以留下'
        : recognized == items.length
        ? '认出来 $recognized 份'
        : '认出来 $recognized 份，其余留下原件';
    return SheetFrame(
      title: '$memberName的报告',
      children: [
        Text(title, style: const TextStyle(color: muted, height: 1.4)),
        const SizedBox(height: 8),
        for (final item in items) ...[
          if (dateCandidateLines(item.draft).isNotEmpty)
            Text(
              '检查日期待核对：${dateCandidateLines(item.draft).join('；')}',
              style: const TextStyle(color: amber, height: 1.4),
            ),
          if (item.draft['support'] == 'unsupported')
            UnsupportedReportNotice(data: item.draft)
          else ...[
            Text(
              item.recognized
                  ? '${monthDay(item.draft['date'])}，${reportTitle(item.draft)}'
                  : '这份没能自动认出来，原件会留下',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                height: 1.4,
              ),
            ),
            for (final line in recognizedDetailLines(item.draft))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  line,
                  style: const TextStyle(fontSize: 15, height: 1.5),
                ),
              ),
          ],
          if (item.warning != null && item.warning!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                item.warning!,
                style: const TextStyle(color: amber, height: 1.45),
              ),
            ),
          const SizedBox(height: 14),
        ],
        BigButton(
          recognized == 0 ? '留下原件，存入$memberName的报告' : '存入$memberName的报告',
          onPressed: () => Navigator.pop(context, 'save'),
        ),
        TextButton(
          onPressed: lightPress(() => Navigator.pop(context)),
          child: const Text('先不存了', style: TextStyle(color: muted)),
        ),
      ],
    );
  }
}

class _ShootConfirm extends StatelessWidget {
  const _ShootConfirm({
    required this.data,
    required this.previews,
    required this.recognized,
    required this.memberName,
    this.warning,
    this.offer,
  });
  final Json data;
  final List<Uint8List> previews;
  final bool recognized;
  final String memberName;
  final String? warning;
  final String? offer;

  @override
  Widget build(BuildContext context) {
    if (data['support'] == 'unsupported') {
      return ReportDeclineSheet(
        data: data,
        previews: previews,
        onKeep: () => Navigator.pop(context, 'save'),
        onSkip: () => Navigator.pop(context),
      );
    }
    final items = (data['items'] as List?) ?? const [];
    final hospital = '${data['hospital'] ?? ''}'.trim();
    final imaging = data['category'] == '影像' ? imagingBlurb(data) : '';
    final compareLabel = offer == 'imaging_new' ? '保存并查看这次记下的内容' : '保存并看对比';
    return SheetFrame(
      title: recognized ? '$memberName的报告' : '还未保存，未能识别内容',
      children: [
        Text(
          '将存入$memberName的报告',
          style: const TextStyle(color: muted, height: 1.4),
        ),
        if (dateCandidateLines(data).isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '检查日期待核对：${dateCandidateLines(data).join('；')}',
              style: const TextStyle(color: amber, height: 1.4),
            ),
          ),
        if (previews.isNotEmpty)
          SizedBox(
            height: 260,
            child: PageView(
              children: [
                for (final page in previews)
                  InteractiveViewer(
                    minScale: 0.8,
                    maxScale: 4,
                    child: Image.memory(page, fit: BoxFit.contain),
                  ),
              ],
            ),
          ),
        if (previews.length > 1)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              '左右滑动查看每一页',
              textAlign: TextAlign.center,
              style: TextStyle(color: muted, fontSize: 13),
            ),
          ),
        if (warning != null && warning!.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(warning!, style: const TextStyle(color: amber, height: 1.5)),
        ],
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
                      '${reportDateShort(data['date'])}，${hospital.isEmpty ? '' : '$hospital的'}${data['category']}',
                      style: const TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.bold,
                        height: 1.5,
                      ),
                    ),
                    if (items.isNotEmpty)
                      Text(
                        '识别出 ${items.length} 项结果',
                        style: const TextStyle(color: muted),
                      ),
                    if (recognizedDetailLines(data).isNotEmpty) ...[
                      const SizedBox(height: 8),
                      for (final line in recognizedDetailLines(data))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            line,
                            style: const TextStyle(fontSize: 16, height: 1.5),
                          ),
                        ),
                    ] else if (imaging.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        imaging,
                        style: const TextStyle(fontSize: 16, height: 1.5),
                      ),
                    ],
                  ],
                )
              : const Text(
                  '还未保存。可以只存原件，或核对后保存。保存前关掉，这份不会进档案。',
                  style: TextStyle(fontSize: 17, height: 1.6),
                ),
        ),
        if (recognized) ...[
          if (offer != null)
            BigButton(
              compareLabel,
              onPressed: () => Navigator.pop(context, 'save_compare'),
            ),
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
                  '存入$memberName的报告',
                  tone: offer == null ? BigTone.primary : BigTone.outline,
                  onPressed: () => Navigator.pop(context, 'save'),
                ),
              ),
            ],
          ),
        ] else
          BigButton(
            '只存原件，存入$memberName的报告',
            onPressed: () => Navigator.pop(context, 'save'),
          ),
        BigButton(
          '核对后保存',
          tone: BigTone.outline,
          onPressed: () => Navigator.pop(context, 'edit'),
        ),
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
  late String date = '${widget.initial['date'] ?? ''}';
  late final title = TextEditingController(
    text: '${widget.initial['title'] ?? ''}'.trim().isEmpty
        ? ''
        : reportTitle(widget.initial),
  );
  late final hospital = TextEditingController(
    text: reportHospital(widget.initial),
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
  late String modality = canonicalModality(
    '${widget.initial['modality'] ?? ''}',
  );
  late final site = TextEditingController(
    text: '${widget.initial['site'] ?? ''}',
  );
  late final followUp = TextEditingController(
    text: '${widget.initial['follow_up'] ?? ''}',
  );
  late final changeWords = TextEditingController(
    text: '${widget.initial['change_words'] ?? ''}',
  );
  late final terms = TextEditingController(
    text: initialTermsText(widget.initial),
  );
  final rows = <_EditorRow>[];
  bool busy = false;

  @override
  void initState() {
    super.initState();
    for (final m in (widget.initial['items'] as List? ?? const [])) {
      rows.add(_row(Map<String, dynamic>.from(m as Map)));
    }
  }

  _EditorRow _row(Map<String, dynamic> m) => _EditorRow(
    original: Map<String, dynamic>.from(m),
    fields: {
      for (final k in fieldKeys)
        k: TextEditingController(text: m[k] == null ? '' : '${m[k]}'),
    },
  );

  void _disposeLater(_EditorRow row) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final c in row.fields.values) {
          c.dispose();
        }
      });

  @override
  void dispose() {
    for (final c in [
      title,
      hospital,
      findings,
      lesion,
      size1,
      size2,
      birads,
      site,
      followUp,
      changeWords,
      terms,
    ]) {
      c.dispose();
    }
    for (final r in rows) {
      for (final c in r.fields.values) {
        c.dispose();
      }
    }
    super.dispose();
  }

  Future<void> addCommon() async {
    final existing = <String>{
      for (final r in rows)
        if (canonicalId(r.fields['name']!.text) case final id?) id,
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
            // 新项目不沿用上一份报告的参考范围。
          }),
        );
      }
    });
  }

  List<Json> _editedLesions() {
    final existing = (widget.initial['lesions'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final primary = {
      'location': lesion.text.trim(),
      'size1': size1.text.trim(),
      'size2': size2.text.trim(),
      'terms': splitTerms(terms.text),
      'note': changeWords.text.trim(),
    };
    final any = primary.values.any(
      (v) => v is String ? v.isNotEmpty : (v as List).isNotEmpty,
    );
    if (existing.isEmpty) return any ? [primary] : <Json>[];
    existing[0] = {...existing[0], ...primary};
    return existing;
  }

  Future<void> save() async {
    if (date.trim().isNotEmpty && !isUsableExamDate(date)) {
      message(context, '请核对检查日期');
      return;
    }
    final memberId =
        widget.memberId ?? widget.old?.memberId ?? widget.store.current.id;
    if (widget.store.client.auth.currentUser == null ||
        !widget.store.canEdit(memberId)) {
      message(context, '登录或权限已变化，请重新确认后再保存');
      return;
    }
    final items = <Json>[];
    for (final r in rows) {
      if (!r.fields.values.any((c) => c.text.trim().isNotEmpty)) continue;
      final edited = {
        for (final e in r.fields.entries) e.key: e.value.text.trim(),
      };
      final base = Map<String, dynamic>.from(r.original);
      final merged = {...base, ...edited};
      final changed = fieldKeys.any(
        (k) => '${base[k] ?? ''}'.trim() != '${edited[k] ?? ''}'.trim(),
      );
      if (changed) merged['manual'] = true;
      if ('${base['low'] ?? ''}' != '${merged['low'] ?? ''}' ||
          '${base['high'] ?? ''}' != '${merged['high'] ?? ''}') {
        merged['range_confirmed'] = true;
        merged['reference_original'] =
            '${base['reference_original'] ?? base['reference'] ?? ''}';
      }
      items.add(merged);
    }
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
      'date': date.trim(),
      'date_status': date.trim().isEmpty ? 'pending' : 'confirmed',
      'hospital': hospital.text.trim(),
      'items': items,
      'findings': findings.text.trim(),
      'lesion': lesion.text.trim(),
      'size1': size1.text.trim(),
      'size2': size2.text.trim(),
      'birads': birads.text.trim(),
      'reviewed':
          items.isNotEmpty ||
          findings.text.trim().isNotEmpty ||
          widget.initial['reviewed'] == true,
    };
    if (category == '影像') {
      data.addAll({
        'modality': modality,
        'site': site.text.trim(),
        'follow_up': followUp.text.trim(),
        'change_words': changeWords.text.trim(),
        'terms': splitTerms(terms.text),
        'lesions': _editedLesions(),
      });
    }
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
      if (mounted)
        Navigator.pop(context, const DocEditorResult.outcomeUnknown());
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
        fillColor: sand,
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
            for (final c in docCategoryChoices(category))
              ChoiceChip(
                label: Text(c, style: const TextStyle(fontSize: 16)),
                selected: category == c,
                onSelected: (_) => setState(() => category = c),
              ),
          ],
        ),
        const SizedBox(height: 14),
        if (dateCandidateLines(widget.initial).isNotEmpty) ...[
          const Text('两页识别出不同检查日，请选择：'),
          for (final item
              in (widget.initial['date_candidates'] as List? ?? const []))
            if (item is Map)
              ListTile(
                title: Text('第${item['page'] ?? '?'}页：${item['date']}'),
                trailing: date == '${item['date']}'
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => setState(() => date = '${item['date']}'),
              ),
        ],
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(54),
          ),
          icon: const Icon(Icons.calendar_month),
          label: Text(
            date.trim().isEmpty ? '检查日期：待核对' : '检查日期：${weekdayLabel(date)}',
            style: const TextStyle(fontSize: 16),
          ),
          onPressed: lightPress(() async {
            final p = await showDatePicker(
              context: context,
              initialDate: DateTime.tryParse(date) ?? DateTime.now(),
              firstDate: DateTime(2000),
              lastDate: DateTime.now(),
            );
            if (p != null) setState(() => date = day(p));
          }),
        ),
        _f(hospital, '哪家医院'),
        _f(title, '标题（不填就用报告类型）'),
        if (category == '影像') ...[
          const SizedBox(height: 12),
          const Text('检查方式', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in imagingModalities)
                ChoiceChip(
                  label: Text(m, style: const TextStyle(fontSize: 16)),
                  selected: modality == m,
                  onSelected: (_) =>
                      setState(() => modality = modality == m ? '' : m),
                ),
            ],
          ),
          _f(site, '检查部位（如 胸部、甲状腺）'),
          _f(findings, '报告上写的检查所见或诊断意见', lines: 3),
          _f(lesion, '病灶位置（如 右肺上叶）'),
          Row(
            children: [
              Expanded(child: _f(size1, '长径 mm', number: true)),
              const SizedBox(width: 10),
              Expanded(child: _f(size2, '短径 mm', number: true)),
            ],
          ),
          _f(terms, '描述字眼，用顿号分开（如 结节、磨玻璃影、钙化）'),
          _f(changeWords, '报告里和以前比的原话（如 较前缩小）'),
          _f(followUp, '报告里的复查建议（如 3个月后）'),
          _f(birads, '分级（如 BI-RADS、TI-RADS，报告上有就填）'),
        ] else ...[
          const SizedBox(height: 16),
          const Text('报告上的各项结果', style: TextStyle(fontWeight: FontWeight.w600)),
          const Text(
            '参考范围按报告原文记下。',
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
    final id = canonicalId(r.fields['name']!.text);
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
                    controller: r.fields['name'],
                    decoration: const InputDecoration(
                      labelText: '项目名称',
                      isDense: true,
                      fillColor: sand,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                IconButton(
                  onPressed: lightPress(
                    () => setState(() => _disposeLater(rows.removeAt(i))),
                  ),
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
                      Expanded(flex: 3, child: _f(r.fields['value']!, '结果')),
                      const SizedBox(width: 10),
                      Expanded(flex: 2, child: _f(r.fields['unit']!, '单位')),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: _f(r.fields['low']!, '参考下限', number: true),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _f(r.fields['high']!, '参考上限', number: true),
                      ),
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

class _EditorRow {
  _EditorRow({required this.fields, required this.original});
  final Map<String, TextEditingController> fields;
  final Map<String, dynamic> original;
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

/// 不是化验单时的说明。原件仍可打开，不展示猜出来的项目。
class UnsupportedReportNotice extends StatelessWidget {
  const UnsupportedReportNotice({super.key, required this.data});

  final Json data;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: const BoxDecoration(
        border: Border(
          top: BorderSide(color: v6Line),
          bottom: BorderSide(color: v6Line),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            unsupportedReportExplanation(data),
            style: const TextStyle(fontSize: 16, height: 1.5, color: paperInk),
          ),
          const SizedBox(height: 8),
          const Text(
            unsupportedReportKinds,
            style: TextStyle(fontSize: 14, height: 1.45, color: paperMuted),
          ),
        ],
      ),
    );
  }
}

/// 识别后确认：这份不逐项识别，只问要不要留下原件。
class ReportDeclineSheet extends StatelessWidget {
  const ReportDeclineSheet({
    super.key,
    required this.data,
    this.previews = const [],
    required this.onKeep,
    required this.onSkip,
  });

  final Json data;
  final List<Uint8List> previews;
  final VoidCallback onKeep;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    return SheetFrame(
      title: reportTitle(data),
      children: [
        if (previews.isNotEmpty)
          SizedBox(
            height: 220,
            child: PageView(
              children: [
                for (final page in previews)
                  InteractiveViewer(
                    minScale: 0.8,
                    maxScale: 4,
                    child: Image.memory(page, fit: BoxFit.contain),
                  ),
              ],
            ),
          ),
        if (previews.isEmpty)
          Container(
            height: 120,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFFF3EFE6),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Text(
              '原件可以打开看',
              style: TextStyle(color: paperMuted, fontSize: 15),
            ),
          ),
        const SizedBox(height: 12),
        UnsupportedReportNotice(data: data),
        BigButton('留下原件', onPressed: onKeep),
        TextButton(
          onPressed: lightPress(onSkip),
          child: const Text('先不存了', style: TextStyle(color: muted)),
        ),
      ],
    );
  }
}

/// 化验单上的每一项。点开可以看历次记下的数字和参考范围。
class ReportItemTiles extends StatelessWidget {
  const ReportItemTiles({super.key, required this.items, required this.onOpen});

  final List<Json> items;
  final ValueChanged<Json> onOpen;

  @override
  Widget build(BuildContext context) {
    final openable = items.where(itemOpensComparison).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (openable > 0)
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text(
              '点开一项，看历次记下的数字和参考范围。',
              style: TextStyle(color: paperMuted, fontSize: 13, height: 1.4),
            ),
          ),
        Column(
          children: [
            for (var i = 0; i < items.length; i++)
              _ReportItemTile(
                item: items[i],
                onOpen: itemOpensComparison(items[i])
                    ? () => onOpen(items[i])
                    : null,
                showDivider: i < items.length - 1,
              ),
          ],
        ),
      ],
    );
  }
}

class _ReportItemTile extends StatelessWidget {
  const _ReportItemTile({
    required this.item,
    required this.onOpen,
    required this.showDivider,
  });

  final Json item;
  final VoidCallback? onOpen;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final flag = sourcePrintedMark(item);
    final opens = onOpen != null;
    final name = '${item['name']}';
    final unit = '${item['unit'] ?? ''}'.trim();
    final range = rangeText(item);
    final originalRange = '${item['reference_original'] ?? ''}'.trim();
    final value = '${item['value'] ?? ''}'.trim();
    final pending = itemNeedsReview(item);
    final pendingNote = pending ? judgeItem(item).note : '';
    final row = Container(
      decoration: BoxDecoration(
        border: showDivider
            ? const Border(bottom: BorderSide(color: v6Line))
            : null,
      ),
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  keepLabNameTogether(name),
                  style: const TextStyle(
                    fontSize: 16,
                    height: 1.35,
                    color: paperInk,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                flag.isEmpty ? value : '$value $flag',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: paperInk,
                ),
              ),
              if (opens) ...[
                const SizedBox(width: 2),
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: V6Chevron(),
                ),
              ],
            ],
          ),
          if (unit.isNotEmpty || range.isNotEmpty) ...[
            const SizedBox(height: 3),
            Row(
              children: [
                Expanded(
                  child: Text(
                    unit,
                    style: const TextStyle(
                      color: paperMuted,
                      fontSize: 13,
                      height: 1.35,
                    ),
                  ),
                ),
                if (range.isNotEmpty)
                  Text(
                    item['range_confirmed'] == true && originalRange.isNotEmpty
                        ? '已核对 $range'
                        : '参考 $range',
                    style: const TextStyle(
                      color: paperMuted,
                      fontSize: 13,
                      height: 1.35,
                    ),
                  ),
              ],
            ),
          ],
          if (item['range_confirmed'] == true && originalRange.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              '原单 $originalRange',
              style: const TextStyle(
                color: paperMuted,
                fontSize: 13,
                height: 1.35,
              ),
            ),
          ],
          if (pending) ...[
            const SizedBox(height: 3),
            Text(
              pendingNote.isEmpty ? '待核对' : '待核对 · $pendingNote',
              style: const TextStyle(
                color: paperMuted,
                fontSize: 13,
                height: 1.35,
              ),
            ),
          ],
        ],
      ),
    );
    if (!opens) {
      return Semantics(label: name, child: row);
    }
    return Semantics(
      button: true,
      label: '看$name的对比',
      child: InkWell(onTap: onOpen, child: row),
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
      backgroundColor: v6Paper,
      appBar: AppBar(
        backgroundColor: v6Paper,
        foregroundColor: v6Ink,
        elevation: 0,
        titleSpacing: 0,
        leadingWidth: 96,
        leading: TextButton(
          onPressed: () => Navigator.of(context).maybePop(),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              V6Chevron(color: v6Ink, back: true),
              SizedBox(width: 2),
              Text('返回', style: TextStyle(fontSize: 15, color: v6Ink)),
            ],
          ),
        ),
      ),
      body: JournalScaffold(
        child: ListenableBuilder(
          listenable: store,
          builder: (context, _) {
            final d = store.byId(id);
            if (d == null)
              return const Center(
                child: Text('这份报告已删除', style: TextStyle(color: muted)),
              );
            final docs = store.of('doc');
            final inPack = d.data['in_pack'] == true;
            final hospital = reportHospital(d.data);
            final items = itemsOf(d);
            final pendingCount = items.where(itemNeedsReview).length;
            final printedCount = items
                .where((m) => sourcePrintedMark(m).isNotEmpty)
                .length;
            final follow = d.data['category'] == '影像'
                ? _imagingFollowLine(d, docs)
                : labCategories.contains(d.data['category'])
                ? labFollowLine(d, docs)
                : '打开对比，看这位家人记下的报告';
            final side = v6Side(MediaQuery.sizeOf(context).width);
            return ListView(
              padding: EdgeInsets.fromLTRB(side, 4, side, 40),
              children: [
                const Text(
                  '报告详情',
                  style: TextStyle(fontSize: 15, color: v6Sub),
                ),
                const SizedBox(height: 8),
                Text(
                  keepLabNameTogether(
                    reportTitle(
                      d.data,
                    ).replaceAll('，', '，\u200B').replaceAll(',', ',\u200B'),
                  ),
                  style: const TextStyle(
                    fontSize: 26,
                    letterSpacing: 1.3,
                    height: 1.35,
                    color: v6Ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${reportDateLabel(d.data['date'])}${hospital.isEmpty ? '' : ' · $hospital'}',
                  style: const TextStyle(color: v6Sub, height: 1.4),
                ),
                if (items.isNotEmpty ||
                    printedCount > 0 ||
                    pendingCount > 0) ...[
                  const SizedBox(height: 8),
                  Text(
                    [
                      if (items.isNotEmpty) '记下 ${items.length} 项',
                      if (printedCount > 0) '原单标记 $printedCount',
                      if (pendingCount > 0) '待核对 $pendingCount',
                    ].join('  ·  '),
                    style: const TextStyle(color: v6Sub, fontSize: 13),
                  ),
                ],
                if (dateCandidateLines(d.data).isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const Text(
                    '两页识别出不同检查日，请选择后再比较。',
                    style: TextStyle(color: v6Sub, height: 1.4),
                  ),
                  for (final line in dateCandidateLines(d.data))
                    Text(
                      line,
                      style: const TextStyle(color: paperInk, height: 1.4),
                    ),
                ],
                if (recognizedDetailLines(d.data).isNotEmpty) ...[
                  const SizedBox(height: 16),
                  for (final line in recognizedDetailLines(d.data))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        line,
                        style: const TextStyle(
                          fontSize: 16,
                          height: 1.5,
                          color: paperInk,
                        ),
                      ),
                    ),
                ],
                const SizedBox(height: 12),
                if (filesOf(d).isNotEmpty)
                  OriginalEntry(store: store, files: filesOf(d)),
                if (d.data['support'] == 'unsupported')
                  UnsupportedReportNotice(data: d.data)
                else if (_nothingRecognized(d) && filesOf(d).isNotEmpty)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text(
                      '上次没有分条识别出来。可以点「重新识别」。',
                      style: TextStyle(color: remind, height: 1.45),
                    ),
                  ),
                if (store.canEdit(d.memberId) && items.isEmpty)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: lightPress(
                        () => showSheet<DocEditorResult>(
                          context,
                          DocEditor(store: store, initial: d.data, old: d),
                        ),
                      ),
                      child: const Text(
                        '改一下',
                        style: TextStyle(
                          color: pine,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                if (items.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
                    child: Row(
                      children: [
                        Text(
                          '识别出 ${items.length} 项',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: paperInk,
                          ),
                        ),
                        const Spacer(),
                        if (store.canEdit(d.memberId))
                          TextButton(
                            onPressed: lightPress(
                              () => showSheet<DocEditorResult>(
                                context,
                                DocEditor(
                                  store: store,
                                  initial: d.data,
                                  old: d,
                                ),
                              ),
                            ),
                            child: const Text(
                              '改一下',
                              style: TextStyle(
                                color: pine,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  ReportItemTiles(
                    items: items,
                    onOpen: (m) => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => TrendPage(
                          store: store,
                          metricKey: metricKey(m),
                          title: metricName(m),
                          anchorDocId: d.id,
                        ),
                      ),
                    ),
                  ),
                ],
                if (d.data['support'] == 'unsupported')
                  const SizedBox(height: 12)
                else ...[
                  const SizedBox(height: 8),
                  InkWell(
                    onTap: () async {
                      final sameDay = sameDayPreviousChoices(d, docs);
                      String? previousId;
                      if (sameDay.length > 1) {
                        previousId = await showSheet<String>(
                          context,
                          SheetFrame(
                            title: '同日有多份可比报告，请选择上次',
                            children: [
                              for (final other in sameDay)
                                ListTile(
                                  title: Text(reportTitle(other.data)),
                                  subtitle: Text(
                                    '${reportDateLabel(other.data['date'])}${reportHospital(other.data).isEmpty ? '' : ' · ${reportHospital(other.data)}'}',
                                  ),
                                  onTap: () => Navigator.pop(context, other.id),
                                ),
                            ],
                          ),
                        );
                        if (previousId == null || !context.mounted) return;
                      }
                      if (!context.mounted) return;
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => ComparePage(
                            store: store,
                            initialSegment: d.data['category'] == '影像' ? 2 : 0,
                            anchorDocId: d.id,
                            previousDocId: previousId,
                          ),
                        ),
                      );
                    },
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 56),
                      decoration: const BoxDecoration(
                        border: Border(
                          top: BorderSide(color: v6Line),
                          bottom: BorderSide(color: v6Line),
                        ),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  '和上次比',
                                  style: TextStyle(
                                    fontSize: 16,
                                    color: paperInk,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  follow,
                                  style: const TextStyle(
                                    color: paperMuted,
                                    height: 1.35,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const V6Chevron(),
                        ],
                      ),
                    ),
                  ),
                ],
                if ('${d.data['follow_up'] ?? ''}'.trim().isNotEmpty &&
                    store.canEdit(d.memberId))
                  TextButton(
                    onPressed: lightPress(() {
                      final text = '${d.data['follow_up']}'.trim();
                      final place =
                          '${d.data['site'] ?? d.data['lesion'] ?? '影像'}'
                              .trim();
                      final when = suggestFollowUpDate(
                        text,
                        '${d.data['date'] ?? ''}',
                      );
                      openPlanEditor(
                        context,
                        store,
                        preset: {
                          'type': '复查',
                          'title': '$place复查',
                          'date':
                              when ??
                              day(DateTime.now().add(const Duration(days: 90))),
                          'note': '报告里写的：$text',
                        },
                      );
                    }),
                    child: Text(
                      '按报告里的建议加复查日程：${d.data['follow_up']}',
                      style: const TextStyle(color: pine),
                    ),
                  ),
                if (store.canEdit(d.memberId))
                  TextButton(
                    onPressed: lightPress(() async {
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
                    }),
                    child: Text(
                      inPack ? '从就诊包拿出来' : '放进就诊包',
                      style: const TextStyle(color: pine),
                    ),
                  ),
                if (store.canEdit(d.memberId) && filesOf(d).isNotEmpty)
                  TextButton(
                    onPressed: lightPress(
                      () => rerecognizeDoc(context, store, d),
                    ),
                    child: const Text('重新识别', style: TextStyle(color: pine)),
                  ),
                if (store.canEdit(d.memberId) &&
                    d.data['previous_snapshot'] is Map)
                  TextButton(
                    onPressed: lightPress(() async {
                      final latest = store.byId(d.id) ?? d;
                      final snap = Map<String, dynamic>.from(
                        latest.data['previous_snapshot'] as Map,
                      );
                      try {
                        await store.save('doc', snap, old: latest);
                        if (context.mounted) message(context, '已恢复上一版');
                      } catch (e) {
                        if (context.mounted) message(context, humanError(e));
                      }
                    }),
                    child: const Text('恢复上一版', style: TextStyle(color: pine)),
                  ),
                if (store.canEdit(d.memberId))
                  TextButton(
                    onPressed: lightPress(() async {
                      if (!await confirm(
                        context,
                        '删除这份报告？',
                        '报告和云端原件都会删除，不能恢复。',
                        ok: '删除',
                      ))
                        return;
                      try {
                        await store.delete(d);
                        if (context.mounted) Navigator.pop(context);
                      } catch (e) {
                        if (context.mounted) message(context, humanError(e));
                      }
                    }),
                    child: const Text(
                      '删除这份报告',
                      style: TextStyle(color: rose, fontSize: 16),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

String _imagingFollowLine(Record current, List<Record> docs) {
  final paired = imagingCards(current, docs).where((c) => !c.baseline).toList();
  if (paired.isEmpty) return '这次记下了，下次同一部位会和这次比';
  final bits = <String>[
    for (final card in paired) ...[
      if (card.sizeChange.isNotEmpty) card.sizeChange,
      ...card.termChanges,
    ],
  ];
  return bits.isEmpty ? '和上次是同一部位' : bits.take(2).join(' · ');
}

class OriginalEntry extends StatefulWidget {
  const OriginalEntry({super.key, required this.store, required this.files});
  final RecordStore store;
  final List<Json> files;

  @override
  State<OriginalEntry> createState() => _OriginalEntryState();
}

class _OriginalEntryState extends State<OriginalEntry> {
  Uint8List? thumb;
  Future<Uint8List>? _first;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(OriginalEntry old) {
    super.didUpdateWidget(old);
    if (old.files.firstOrNull?['path'] != widget.files.firstOrNull?['path']) {
      _first = null;
      thumb = null;
      _load();
    }
  }

  Future<void> _load() async {
    final first = widget.files.firstOrNull;
    final path = '${first?['path'] ?? ''}';
    // Don't rasterize an entire PDF to build a 52px thumbnail.
    if (path.isEmpty ||
        first?['mime'] == 'application/pdf' ||
        path.toLowerCase().endsWith('.pdf'))
      return;
    final request = _first = widget.store.download(originalsBucket, path);
    try {
      final bytes = await request;
      if (mounted && request == _first) setState(() => thumb = bytes);
    } catch (_) {
      if (request == _first) _first = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    const label = '查看报告原件';
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: InkWell(
        onTap: () =>
            _showOriginal(context, widget.store, widget.files, first: _first),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: const BoxDecoration(
            border: Border(
              top: BorderSide(color: v6Line),
              bottom: BorderSide(color: v6Line),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 68,
                decoration: BoxDecoration(
                  color: v6Paper,
                  border: Border.all(color: v6Line),
                ),
                clipBehavior: Clip.antiAlias,
                child: thumb == null
                    ? const Center(
                        child: Text(
                          '原件',
                          style: TextStyle(color: v6Sub, fontSize: 12),
                        ),
                      )
                    : Image.memory(thumb!, fit: BoxFit.cover),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(color: paperInk, fontSize: 15),
                ),
              ),
              const V6Chevron(),
            ],
          ),
        ),
      ),
    );
  }
}

bool _nothingRecognized(Record d) {
  final lesions = d.data['lesions'];
  return itemsOf(d).isEmpty &&
      '${d.data['findings'] ?? ''}'.trim().isEmpty &&
      '${d.data['lesion'] ?? ''}'.trim().isEmpty &&
      (lesions is! List || lesions.isEmpty);
}

Future<void> rerecognizeDoc(
  BuildContext context,
  RecordStore store,
  Record doc,
) async {
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(
          children: [
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.4),
            ),
            SizedBox(width: 12),
            Expanded(child: Text('正在逐项识别…')),
          ],
        ),
      ),
    ),
  );
  var dialogOpen = true;
  try {
    final started = store.byId(doc.id) ?? doc;
    final startedRevision = started.revision;
    final snapshot = Map<String, dynamic>.from(started.data);
    final result = await recognizeStoredFiles(store, filesOf(doc));
    final fresh = store.byId(doc.id) ?? doc;
    if (fresh.revision != startedRevision) {
      throw StateError('这条记录已在另一台设备修改。请重新核对后再识别。');
    }
    if (context.mounted) {
      Navigator.of(context).pop();
      dialogOpen = false;
    }
    if (!context.mounted) return;
    final incoming = Map<String, dynamic>.from(result.draft);
    normalizeRecognizedReport(incoming);
    final diff = diffRecognized(
      snapshot,
      incoming,
      notes: result.notes,
      pageStatuses: result.pageStatuses,
    );
    final picked = await showSheet<Set<String>>(
      context,
      _RecognizePickSheet(diff: diff, notes: result.notes),
    );
    if (picked == null) return;
    final latest = store.byId(doc.id) ?? fresh;
    if (latest.revision != startedRevision) {
      throw StateError('这条记录已在另一台设备修改。请重新核对后再识别。');
    }
    final data = applyRecognizeSelection(
      original: snapshot,
      incoming: incoming,
      selectedKeys: picked,
    );
    data['previous_snapshot'] = snapshot;
    await store.save('doc', data, old: latest);
    if (context.mounted) message(context, '已按所选内容更新，未核对项仍待核');
  } catch (e) {
    if (context.mounted) {
      if (dialogOpen) Navigator.of(context).pop();
      message(context, e is RecognizeException ? e.message : humanError(e));
    }
  }
}

class _RecognizePickSheet extends StatefulWidget {
  const _RecognizePickSheet({required this.diff, required this.notes});
  final RecognizeDiff diff;
  final List<String> notes;

  @override
  State<_RecognizePickSheet> createState() => _RecognizePickSheetState();
}

class _RecognizePickSheetState extends State<_RecognizePickSheet> {
  final selected = <String>{};

  @override
  Widget build(BuildContext context) {
    return SheetFrame(
      title: widget.notes.isEmpty ? '重新识别结果' : '已识别部分页，其余保留原记录',
      children: [
        if (widget.diff.pageNotes.isNotEmpty)
          Text(
            widget.diff.pageNotes.join('\n'),
            style: const TextStyle(height: 1.5),
          )
        else if (widget.notes.isNotEmpty)
          Text(widget.notes.join('\n'), style: const TextStyle(height: 1.5)),
        const Text('默认保留原记录。只勾选要采用的新识别。'),
        for (final item in widget.diff.added)
          CheckboxListTile(
            value: selected.contains(recognizeItemKey(item)),
            title: Text('新增 ${item['name']} ${item['value']}'),
            onChanged: (v) => setState(() {
              if (v == true) {
                selected.add(recognizeItemKey(item));
              } else {
                selected.remove(recognizeItemKey(item));
              }
            }),
          ),
        for (final pair in widget.diff.changed)
          CheckboxListTile(
            value: selected.contains(recognizeItemKey(pair.$2)),
            title: Text(
              '${pair.$1['name']}：原 ${pair.$1['value']} / 新 ${pair.$2['value']}',
            ),
            onChanged: (v) => setState(() {
              if (v == true) {
                selected.add(recognizeItemKey(pair.$2));
              } else {
                selected.remove(recognizeItemKey(pair.$2));
              }
            }),
          ),
        for (final item in widget.diff.missing)
          Text('未再识别到 ${item['name']}，原记录保留'),
        BigButton(
          '保留原记录',
          tone: BigTone.outline,
          onPressed: () => Navigator.pop(context),
        ),
        BigButton('应用所选修改', onPressed: () => Navigator.pop(context, selected)),
      ],
    );
  }
}

/// 原件查看。PDF 会先按页画出来，可以翻页、放大。
class OriginalViewer extends StatefulWidget {
  const OriginalViewer({
    super.key,
    required this.store,
    required this.files,
    this.tall = false,
    this.first,
  });
  final Future<Uint8List>? first;
  final RecordStore store;
  final List<Json> files;
  final bool tall;

  @override
  State<OriginalViewer> createState() => _OriginalViewerState();
}

class _OriginalViewerState extends State<OriginalViewer> {
  int page = 0;
  List<Uint8List>? images;
  String? error;
  String? externalPdf;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final out = <Uint8List>[];
      void publish() {
        if (mounted) setState(() => images = List.of(out));
      }

      for (final (i, file) in widget.files.indexed) {
        final path = '${file['path'] ?? ''}';
        if (path.isEmpty) continue;
        final bytes =
            await ((i == 0 ? widget.first : null) ??
                widget.store.download(originalsBucket, path));
        if (!mounted) return;
        if (file['mime'] != 'application/pdf' &&
            !path.toLowerCase().endsWith('.pdf')) {
          out.add(bytes);
          publish();
          continue;
        }
        var count = 0;
        try {
          await for (final sheet in Printing.raster(bytes, dpi: 130)) {
            if (!mounted) return;
            if (count >= previewPageCap) {
              externalPdf = await widget.store.signedUrl(originalsBucket, path);
              break;
            }
            out.add(await sheet.toPng());
            count++;
            publish();
          }
        } catch (_) {
          externalPdf = await widget.store.signedUrl(originalsBucket, path);
        }
        if (count == 0)
          externalPdf ??= await widget.store.signedUrl(originalsBucket, path);
      }
      if (!mounted) return;
      setState(() {
        images = out;
        loading = false;
        if (out.isEmpty && externalPdf == null) error = '原件暂时打不开';
      });
    } catch (_) {
      if (mounted)
        setState(() {
          loading = false;
          error = '部分原件未能加载，请检查网络后重新打开';
        });
    }
  }

  bool loading = true;

  @override
  Widget build(BuildContext context) {
    final sheets = images;
    if (error != null && (sheets == null || sheets.isEmpty)) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          error!,
          textAlign: TextAlign.center,
          style: const TextStyle(color: muted),
        ),
      );
    }
    if (sheets == null) {
      return const SizedBox(
        height: 220,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (page >= sheets.length && sheets.isNotEmpty) page = 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          constraints: BoxConstraints(
            minHeight: 220,
            maxHeight: widget.tall ? 640 : 460,
          ),
          decoration: BoxDecoration(
            color: v6Paper,
            border: Border.all(color: v6Line),
          ),
          clipBehavior: Clip.antiAlias,
          child: sheets.isEmpty
              ? const Center(
                  child: Text('这一页没有画出来', style: TextStyle(color: muted)),
                )
              : InteractiveViewer(
                  maxScale: 5,
                  child: Image.memory(sheets[page], fit: BoxFit.contain),
                ),
        ),
        if (loading) const LinearProgressIndicator(),
        if (error != null) Text(error!, style: const TextStyle(color: rose)),
        if (sheets.length > 1)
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
                  '${page + 1} / ${sheets.length}',
                  style: const TextStyle(color: muted),
                ),
              ),
              Expanded(
                child: BigButton(
                  '下一页',
                  tone: BigTone.outline,
                  onPressed: page >= sheets.length - 1
                      ? null
                      : () => setState(() => page++),
                ),
              ),
            ],
          ),
        if (externalPdf != null)
          BigButton(
            '用其他应用打开 PDF',
            tone: BigTone.outline,
            onPressed: () => launchUrl(
              Uri.parse(externalPdf!),
              mode: LaunchMode.externalApplication,
            ),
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
      Paint()..color = teal,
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
    this.anchorDocId,
  });
  final RecordStore store;
  final String metricKey;
  final String title;
  final String? anchorDocId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final allDocs = store.of('doc');
          Record? anchor;
          if (anchorDocId != null && anchorDocId!.isNotEmpty) {
            anchor = store.byId(anchorDocId!);
            if (anchor == null) {
              return const Center(
                child: Text('这份报告已删除或无法查看', style: TextStyle(color: muted)),
              );
            }
          }
          final scoped = [
            for (final d in allDocs)
              if (!examDatePending(d.data) &&
                  (anchor == null ||
                      (d.memberId == anchor.memberId &&
                          '${d.data['date']}'.compareTo(
                                '${anchor.data['date']}',
                              ) <=
                              0)))
                d,
          ];
          final entries = metricEntries(scoped, metricKey);
          var comparableSeries = true;
          for (var i = 1; i < entries.length; i++) {
            if (!labsComparable(
              entries[i - 1].value,
              entries[i].value,
              docA: entries[i - 1].key.data,
              docB: entries[i].key.data,
            )) {
              comparableSeries = false;
              break;
            }
          }
          final pts = comparableSeries
              ? trendPoints(entries)
              : const <TrendPoint>[];
          final ref = comparableSeries
              ? entries
                    .where(
                      (e) =>
                          numeric(e.value['low']) != null ||
                          numeric(e.value['high']) != null,
                    )
                    .lastOrNull
                    ?.value
              : null;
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
              if (!comparableSeries && entries.isNotEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    '两次参考范围不同，或方法、来源待核对。下面只列出各次记下的数字。',
                    style: TextStyle(color: muted, height: 1.45),
                  ),
                )
              else if (pts.isEmpty)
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
                                color: paperInk,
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
                          '上次 ${_fmt(pts[pts.length - 2].value)}（${monthDay(day(pts[pts.length - 2].date))}），这次 ${_fmt(pts.last.value)}（${monthDay(day(pts.last.date))}）',
                          style: const TextStyle(color: muted),
                        ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 210,
                        width: double.infinity,
                        child: CustomPaint(painter: TrendPainter(pts, lo, hi)),
                      ),
                      Text(
                        lo != null || hi != null
                            ? '浅色带是这两次相同的参考范围，按实际日期排开。'
                            : '按实际日期排开。',
                        style: const TextStyle(color: muted, fontSize: 13),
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
                      trailing: sourcePrintedMark(e.value).isEmpty
                          ? null
                          : Text(
                              sourcePrintedMark(e.value),
                              style: const TextStyle(
                                color: paperMuted,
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
      const c = teal;
      canvas.drawCircle(o, 5, Paint()..color = v6Paper);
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
  const ComparePage({
    super.key,
    required this.store,
    this.initialSegment = 0,
    this.anchorDocId,
    this.previousDocId,
  });
  final RecordStore store;
  final int initialSegment;
  final String? anchorDocId;
  final String? previousDocId;

  @override
  State<ComparePage> createState() => _ComparePageState();
}

class _ComparePageState extends State<ComparePage> {
  late int segment = widget.initialSegment;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final docs = widget.store.of('doc');
        if (widget.anchorDocId != null &&
            widget.anchorDocId!.isNotEmpty &&
            widget.store.byId(widget.anchorDocId!) == null) {
          return Scaffold(
            backgroundColor: v6Paper,
            appBar: AppBar(
              backgroundColor: v6Paper,
              foregroundColor: v6Ink,
              elevation: 0,
              title: const Text('和上次比'),
            ),
            body: const Center(
              child: Text('这份报告已删除或无法查看', style: TextStyle(color: muted)),
            ),
          );
        }
        final labs = docs
            .where((d) => labCategories.contains(d.data['category']))
            .toList();
        final dates = {
          for (final d in labs)
            if ('${d.data['date']}'.isNotEmpty) '${d.data['date']}',
        };
        final all = labCompareCards(
          labs,
          dates,
          onlyAbnormal: true,
          anchorDocId: widget.anchorDocId,
          previousDocId: widget.previousDocId,
        );
        final imagingDocs = docs
            .where((d) => d.data['category'] == '影像')
            .toList();
        final imaging = <ImagingCard>[];
        final seen = <String>{};
        final imagingAnchor = widget.anchorDocId == null
            ? null
            : widget.store.byId(widget.anchorDocId!);
        for (final doc in imagingDocs) {
          if (imagingAnchor != null &&
              (doc.memberId != imagingAnchor.memberId ||
                  '${doc.data['date']}'.compareTo(
                        '${imagingAnchor.data['date']}',
                      ) >
                      0)) {
            continue;
          }
          final study = imagingStudyOf(doc);
          if (study == null) continue;
          final key =
              '${study.modality}|${study.siteId}|${study.lesions.map((l) => l.location).join('/')}';
          if (!seen.add(key)) continue;
          imaging.addAll(imagingCards(doc, imagingDocs));
        }
        final shown = labs.length < 2
            ? <LabCard>[]
            : all
                  .where(
                    (c) => c.points.map((p) => p.docId).toSet().length >= 2,
                  )
                  .toList();
        return Scaffold(
          backgroundColor: v6Paper,
          appBar: AppBar(
            backgroundColor: v6Paper,
            foregroundColor: v6Ink,
            elevation: 0,
            titleSpacing: 0,
            leadingWidth: 96,
            leading: TextButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  V6Chevron(color: v6Ink, back: true),
                  SizedBox(width: 2),
                  Text('返回', style: TextStyle(fontSize: 15, color: v6Ink)),
                ],
              ),
            ),
          ),
          body: JournalScaffold(
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                v6Side(MediaQuery.sizeOf(context).width),
                8,
                v6Side(MediaQuery.sizeOf(context).width),
                40,
              ),
              children: [
                Text(
                  segment == 2 ? '影像对比' : '血检对比',
                  style: const TextStyle(
                    fontSize: 26,
                    letterSpacing: 1.3,
                    color: v6Ink,
                  ),
                ),
                const SizedBox(height: 16),
                if (labs.length >= 2 || imagingDocs.isNotEmpty)
                  _Segments(
                    labels: [labs.length < 2 ? '检验' : '原单标记', '影像'],
                    index: segment == 2 ? 1 : 0,
                    onChanged: (i) => setState(() => segment = i == 1 ? 2 : 0),
                  ),
                const SizedBox(height: 14),
                if (segment != 2 && shown.isNotEmpty)
                  LayoutBuilder(
                    builder: (context, constraints) {
                      void open(String id) {
                        final doc = widget.store.byId(id);
                        if (doc == null) {
                          message(context, '这份原件已删除或无法查看');
                          return;
                        }
                        final files = filesOf(doc);
                        if (files.isEmpty) {
                          message(context, '这份报告没有原件');
                          return;
                        }
                        _showOriginal(context, widget.store, files);
                      }

                      if (labCompareNeedsVertical(
                        shown,
                        constraints.maxWidth,
                      )) {
                        return LabCompareView(cards: shown, onOpenDoc: open);
                      }
                      return LabCompareTable(cards: shown, onOpenDoc: open);
                    },
                  ),
                if (segment == 2)
                  imaging.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            '还没有影像报告',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: paperMuted),
                          ),
                        )
                      : ImagingCardList(cards: imaging)
                else if (shown.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      labs.isEmpty
                          ? '还没有化验报告'
                          : labs.length == 1
                          ? '仅有一份报告，无法对比'
                          : '没有原单标记且可比的项目',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: paperMuted, height: 1.5),
                    ),
                  ),
                const SizedBox(height: 8),
                const Text(
                  compareDisclaimer,
                  style: TextStyle(color: paperMuted, fontSize: 13),
                ),
                const SizedBox(height: 28),
                Row(
                  children: [
                    Expanded(
                      child: V6TextAction(
                        label: '记个问题',
                        onTap: () => openQuestion(context, widget.store),
                      ),
                    ),
                    Expanded(
                      child: V6TextAction(
                        label: '就诊',
                        primary: true,
                        onTap: () {
                          final open = openVisitPackPage;
                          if (open != null) {
                            open(context, widget.store);
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Segments extends StatelessWidget {
  const _Segments({
    required this.labels,
    required this.index,
    required this.onChanged,
  });
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < labels.length; i++)
          Padding(
            padding: const EdgeInsets.only(right: 18),
            child: GestureDetector(
              onTap: () => onChanged(i),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  labels[i],
                  style: TextStyle(
                    fontSize: 15,
                    color: index == i ? v6Ink : v6Sub,
                    decoration: index == i
                        ? TextDecoration.underline
                        : TextDecoration.none,
                    decorationColor: v6Underline,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
