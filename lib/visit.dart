import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show FunctionException, StorageException;
import 'package:uuid/uuid.dart';
import 'docs.dart';
import 'local_audio.dart';
import 'domain.dart';
import 'paper.dart';
import 'visit_note.dart';
import 'visit_prep.dart';
import 'notifications.dart';
import 'plan.dart';
import 'store.dart';
import 'today.dart';
import 'ui_common.dart';
import 'v6.dart';

class VisitTab extends StatefulWidget {
  const VisitTab({
    super.key,
    required this.store,
    this.lockedMemberId,
    this.lockedEventId,
    this.noticeError,
    this.focusQuestion = false,
  });
  final RecordStore store;
  final String? lockedMemberId;
  final String? lockedEventId;
  final String? noticeError;
  final bool focusQuestion;

  @override
  State<VisitTab> createState() => _VisitTabState();
}

class _VisitTabState extends State<VisitTab> {
  PendingAudio? pending;
  final changing = <String>{};
  @override
  void initState() {
    super.initState();
    if (!widget.store.isPreview) _loadDraft();
  }

  Future<void> _loadDraft() async {
    final p = await loadPendingAudio(widget.store.uid);
    if (!mounted) return;
    setState(
      () =>
          pending = p?.visitId != null && widget.store.byId(p!.visitId!) != null
          ? null
          : p,
    );
  }

  Future<void> _change(Record record, Json patch) async {
    if (!changing.add(record.id)) return;
    setState(() {});
    try {
      await widget.store.save(record.kind, {
        ...record.data,
        ...patch,
      }, old: record);
    } catch (e) {
      if (mounted) message(context, humanError(e));
    } finally {
      changing.remove(record.id);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final member = store.current.id;
    final edit = store.canEdit(member);
    final side = v6Side(MediaQuery.sizeOf(context).width);
    final locked = widget.lockedEventId == null
        ? null
        : store.byId(widget.lockedEventId!);
    final completed = store
        .of('visit')
        .map((v) => v.data['appointment_id'])
        .whereType<String>()
        .toSet();
    final next =
        locked != null &&
            locked.memberId == member &&
            locked.kind == 'reminder' &&
            !completed.contains(locked.id)
        ? locked
        : nextVisit(
            store
                .of('reminder')
                .where((e) => !completed.contains(e.id))
                .toList(),
          );
    final docs = store
        .of('doc')
        .where((d) => d.data['in_pack'] == true)
        .toList();
    final questions = store.of('question');
    final meds = store
        .of('med')
        .where(
          (r) =>
              medConfirmedActive(r) && '${r.data["source_id"] ?? ""}'.isEmpty,
        );
    Widget heading(String title, VoidCallback? add, {String label = '添加'}) =>
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              if (edit && add != null)
                TextButton(onPressed: add, child: Text(label)),
            ],
          ),
        );
    Widget empty(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 18, top: 4),
      child: Text(text, style: const TextStyle(color: muted)),
    );
    final suggestion = next != null && next.data['date'] == newDay()
        ? agendaTitle(next)
        : '';
    return RefreshIndicator(
      onRefresh: store.refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(side, 16, side, 40),
        children: [
          V6Mast(
            title: '就诊',
            profileLabel: archiveLabel(
              self: store.current.isSelf && store.current.owner == store.uid,
              name: store.displayName(store.current),
            ),
            onProfile: () => openArchiveMenu(context, store),
          ),
          if (widget.noticeError != null) Text(widget.noticeError!),
          heading(
            '下次就诊',
            () => openPlanEditor(
              context,
              store,
              old: next,
              preset: next == null ? {'type': '就诊'} : null,
            ),
            label: next == null ? '添加' : '编辑',
          ),
          if (next == null)
            empty('尚未安排')
          else
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                '${weekdayLabel(next.data['date'])}  ${clockText(next.data['time'])}',
                style: const TextStyle(fontSize: 22, color: teal),
              ),
              subtitle: Text(
                [
                  agendaTitle(next),
                  next.data['place'],
                  next.data['note'],
                ].whereType<String>().where((v) => v.isNotEmpty).join(' · '),
              ),
              onTap: edit
                  ? () => openPlanEditor(context, store, old: next)
                  : null,
            ),
          const Divider(),
          heading('我想问医生', () => openQuestion(context, store)),
          if (questions.isEmpty) empty('还没有问题'),
          for (final q in questions)
            CheckboxListTile(
              key: ValueKey(q.id),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(
                '${q.data["text"] ?? ""}',
                style: TextStyle(
                  color: isDone(q) ? muted : ink,
                  decoration: isDone(q) ? TextDecoration.lineThrough : null,
                ),
              ),
              value: q.data['done'] == true,
              onChanged: edit && !changing.contains(q.id)
                  ? (v) => _change(q, {'done': v == true})
                  : null,
              secondary: edit
                  ? IconButton(
                      tooltip: '编辑或删除问题',
                      icon: const Icon(Icons.edit_outlined, size: 20),
                      onPressed: () => openQuestion(context, store, old: q),
                    )
                  : null,
            ),
          const Divider(),
          heading(
            '报告',
            () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => Scaffold(
                  appBar: AppBar(title: const Text('添加报告')),
                  body: SafeArea(
                    child: ListenableBuilder(
                      listenable: store,
                      builder: (_, _) => store.current.id != member
                          ? const Center(child: Text('档案已切换，请返回'))
                          : DocsTab(
                              store: store,
                              memberId: member,
                              picking: true,
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (docs.isEmpty) empty('尚未选择报告'),
          for (final doc in docs)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(reportTitle(doc.data)),
              subtitle: Text('${doc.data["date"] ?? ""}'),
              onTap: () => openReportOriginal(context, store, doc),
              trailing: edit
                  ? IconButton(
                      tooltip: '从本次就诊移出',
                      icon: const Icon(Icons.remove_circle_outline),
                      onPressed: () => _change(doc, {'in_pack': false}),
                    )
                  : null,
            ),
          const Divider(),
          heading('当前用药', () => _openEntry(context, store, 'med')),
          if (meds.isEmpty) empty('还没有添加用药'),
          for (final m in meds)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${m.data["text"] ?? ""}'),
              trailing: edit ? const Icon(Icons.edit_outlined, size: 20) : null,
              onTap: edit
                  ? () => _openEntry(context, store, 'med', old: m)
                  : null,
            ),
          if (edit) ...[
            const SizedBox(height: 22),
            if (pending != null && pending?.memberId != member)
              empty('另一份档案有一段未整理的录音，请先切换档案处理。'),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: pending != null && pending?.memberId != member
                        ? null
                        : () async {
                            await openRecording(
                              context,
                              store,
                              resume: pending,
                            );
                            if (mounted) await _loadDraft();
                          },
                    icon: const Icon(Icons.mic_none),
                    label: Text(
                      pending == null ? '录音' : '继续整理',
                      style: const TextStyle(fontSize: 18),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _nameVisit(
                      context,
                      store,
                      member,
                      suggestion,
                      manual: true,
                      appointment: suggestion.isEmpty ? null : next?.id,
                    ),
                    child: const Text('已就诊', style: TextStyle(fontSize: 17)),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('就诊记录查询', style: TextStyle(fontSize: 17)),
            trailing: const V6Chevron(),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => _History(store, member)),
            ),
          ),
        ],
      ),
    );
  }
}

class _History extends StatefulWidget {
  const _History(this.store, this.member);
  final RecordStore store;
  final String member;
  @override
  State<_History> createState() => _HistoryState();
}

class _HistoryState extends State<_History> {
  String query = '';
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('就诊记录查询')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: widget.store,
        builder: (c, _) {
          if (widget.store.current.id != widget.member)
            return const Center(child: Text('档案已切换，请返回'));
          final rows = widget.store
              .of('visit', member: widget.member)
              .where(
                (v) => '${v.data['title']} ${v.data['date']}'.contains(query),
              )
              .toList();
          return ListView.builder(
            padding: const EdgeInsets.all(20),
            itemCount: rows.length + 1,
            itemBuilder: (c, i) {
              if (i == 0)
                return Column(
                  children: [
                    TextField(
                      decoration: const InputDecoration(
                        hintText: '搜索名称或日期',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (s) => setState(() => query = s.trim()),
                    ),
                    if (rows.isEmpty) const EmptyMark(text: '暂无匹配的就诊记录'),
                  ],
                );
              final v = rows[i - 1];
              return ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${v.data["title"] ?? "就诊记录"}'),
                subtitle: Text(
                  '${v.data["visit_date"] ?? v.data["date"] ?? ""}',
                ),
                trailing: const V6Chevron(),
                onTap: () => Navigator.push(
                  c,
                  MaterialPageRoute(
                    builder: (_) => NotePage(store: widget.store, id: v.id),
                  ),
                ),
              );
            },
          );
        },
      ),
    ),
  );
}

Future<void> openQuestion(
  BuildContext context,
  RecordStore store, {
  Record? old,
}) => _openEntry(context, store, 'question', old: old);
Future<void> _openEntry(
  BuildContext context,
  RecordStore store,
  String kind, {
  Record? old,
}) => showSheet<void>(
  context,
  _Entry(store, old?.memberId ?? store.current.id, kind, old),
);

class _Entry extends StatefulWidget {
  const _Entry(this.store, this.member, this.kind, this.old);
  final RecordStore store;
  final String member, kind;
  final Record? old;
  @override
  State<_Entry> createState() => _EntryState();
}

class _EntryState extends State<_Entry> {
  bool busy = false;
  late final med = widget.kind == 'med';
  late final text = TextEditingController(
    text: '${widget.old?.data["name"] ?? widget.old?.data["text"] ?? ""}',
  );
  late final dose = TextEditingController(
    text: '${widget.old?.data["dose"] ?? ""}',
  );
  late final unit = TextEditingController(
    text: '${widget.old?.data["unit"] ?? ""}',
  );
  final stableId = const Uuid().v4();
  @override
  void dispose() {
    text.dispose();
    dose.dispose();
    unit.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (busy) return;
    final name = text.text.trim(),
        amount = dose.text.trim(),
        u = unit.text.trim();
    if (name.isEmpty || med && (amount.isEmpty || u.isEmpty)) {
      message(context, med ? '请填写药名、用量和单位' : '请写下想问的问题');
      return;
    }
    if (!widget.store.canEdit(widget.member) ||
        widget.store.current.id != widget.member) {
      message(context, '档案已切换，请重新打开');
      return;
    }
    setState(() => busy = true);
    try {
      await widget.store.save(
        widget.kind,
        {
          ...?widget.old?.data,
          'date': widget.old?.data['date'] ?? newDay(),
          if (med) ...{
            'name': name,
            'dose': amount,
            'unit': u,
            'status': 'active',
            'text': '$name  $amount $u',
          } else ...{
            'text': name,
            'done': widget.old?.data['done'] == true,
          },
        },
        id: stableId,
        memberId: widget.member,
        old: widget.old,
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => busy = false);
        message(context, humanError(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) => EditorFrame(
    title: med ? '当前用药' : '我想问医生',
    busy: busy,
    onSave: save,
    onDelete: widget.old == null
        ? null
        : () => widget.store.delete(widget.old!),
    deleteLabel: med ? '删除这条用药' : '删除问题',
    children: [
      TextField(
        controller: text,
        autofocus: true,
        minLines: med ? 1 : 2,
        maxLines: med ? 1 : 6,
        decoration: InputDecoration(labelText: med ? '药名' : '问题'),
      ),
      if (med) ...[
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: dose,
                decoration: const InputDecoration(labelText: '用量'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: unit,
                decoration: const InputDecoration(labelText: '单位'),
              ),
            ),
          ],
        ),
      ],
    ],
  );
}

String? todayAppointmentId(RecordStore store, String member, String visitDate) {
  if (visitDate != newDay()) return null;
  final completed = store
      .of('visit', member: member)
      .map((v) => v.data['appointment_id'])
      .whereType<String>()
      .toSet();
  final next = nextVisit(
    store
        .of('reminder', member: member)
        .where((e) => !completed.contains(e.id))
        .toList(),
  );
  if (next == null || '${next.data['date']}' != visitDate) return null;
  return next.id;
}

Map<String, dynamic> visitArchiveLinks(RecordStore store, String member) {
  final docs = [
    for (final d in store.of('doc', member: member))
      if (d.data['in_pack'] == true) d,
  ];
  final questions = [
    for (final q in store.of('question', member: member))
      if (q.data['done'] != true) q,
  ];
  return {
    'doc_ids': [for (final d in docs) d.id],
    'question_ids': [for (final q in questions) q.id],
    'doc_snapshots': [
      for (final d in docs)
        {
          'id': d.id,
          'title': reportTitle(d.data),
          'date': '${d.data['date'] ?? ''}',
        },
    ],
    'question_snapshots': [
      for (final q in questions)
        {'id': q.id, 'text': '${q.data['text'] ?? ''}'},
    ],
  };
}

Future<String?> _nameVisit(
  BuildContext context,
  RecordStore store,
  String member,
  String initial, {
  bool manual = false,
  String? appointment,
}) async {
  String name = initial;
  bool busy = false;
  String? failure;
  final id = const Uuid().v4();
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (c) => StatefulBuilder(
      builder: (c, update) => PopScope(
        canPop: !busy,
        child: AlertDialog(
          title: const Text('命名此次就诊'),
          scrollable: true,
          content: TextFormField(
            initialValue: initial,
            autofocus: true,
            onChanged: (s) {
              name = s.trim();
              if (failure != null) update(() => failure = null);
            },
            decoration: InputDecoration(
              labelText: '就诊名称',
              hintText: '例如 耳鼻喉科复诊',
              errorText: failure,
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(c),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      if (name.isEmpty) {
                        update(() => failure = '请填写就诊名称');
                        return;
                      }
                      if (!store.canEdit(member) ||
                          store.current.id != member) {
                        update(() => failure = '档案已切换，请返回');
                        return;
                      }
                      if (manual) {
                        update(() => busy = true);
                        try {
                          await store.save(
                            'visit',
                            {
                              'title': name,
                              'date': newDay(),
                              'visit_date': newDay(),
                              'manual': true,
                              if (appointment != null)
                                'appointment_id': appointment,
                              ...visitArchiveLinks(store, member),
                            },
                            id: id,
                            memberId: member,
                          );
                        } catch (e) {
                          if (c.mounted)
                            update(() {
                              busy = false;
                              failure = humanError(e);
                            });
                          return;
                        }
                      }
                      if (c.mounted) Navigator.pop(c, name);
                    },
              child: Text(busy ? '正在保存…' : '保存'),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> openRecording(
  BuildContext context,
  RecordStore store, {
  PendingAudio? resume,
}) async {
  if (store.isPreview) {
    message(context, "预览版不采集录音");
    return;
  }
  if (!store.canEdit()) {
    message(context, '你只能看${store.current.name}的资料，不能录音');
    return;
  }
  if (resume != null) {
    await Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => RecordingPage(store: store, resume: resume),
      ),
    );
    return;
  }
  if (store.status.visitLimit > 0 &&
      store.status.visitUsed >= store.status.visitLimit) {
    message(context, '本月的看病录音整理次数已经用完了');
    return;
  }
  final member = store.current.id;
  final confirmed = await showSheet<bool>(
    context,
    Builder(
      builder: (s) => SheetFrame(
        title: '就诊录音',
        children: [RecordingNotice(onStart: () => Navigator.pop(s, true))],
      ),
    ),
  );
  if (confirmed != true || !context.mounted || member != store.current.id)
    return;
  await Navigator.of(context).push(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => RecordingPage(store: store),
    ),
  );
}

enum _Phase { starting, recording, working, failed }

class RecordingPage extends StatefulWidget {
  const RecordingPage({super.key, required this.store, this.resume});
  final RecordStore store;
  final PendingAudio? resume;

  @override
  State<RecordingPage> createState() => _RecordingPageState();
}

class _RecordingPageState extends State<RecordingPage> {
  late final String memberId =
      widget.resume != null && widget.resume!.memberId.isNotEmpty
      ? widget.resume!.memberId
      : widget.store.current.id;
  final recorder = AudioRecorder();
  final watch = Stopwatch();
  Timer? ticker;
  _Phase phase = _Phase.starting;
  int step = 0;
  String error = '';
  String? localPath, remotePath, taskId, visitId, visitName;
  List<Json>? lines;
  int duration = 0;
  late String visitDate = widget.resume == null
      ? newDay()
      : (widget.resume!.visitDate ?? '');
  bool visitDateNeedsConfirm = false;
  late String startedAt =
      widget.resume?.startedAt ?? DateTime.now().toIso8601String();
  late String timeZone = widget.resume?.timeZone ?? 'Asia/Shanghai';

  static const steps = ['上传录音', '把录音变成文字', '分出医生和自己说的话', '整理成笔记'];

  @override
  void initState() {
    super.initState();
    final resume = widget.resume;
    if (resume != null) {
      localPath = resume.localPath.isEmpty ? null : resume.localPath;
      remotePath = resume.remotePath;
      taskId = resume.taskId;
      visitId = resume.visitId;
      visitName =
          resume.visitName ??
          (visitId == null
              ? null
              : widget.store.byId(visitId!)?.data['title'] as String?);
      duration = resume.duration;
      lines = resume.lines;
      visitDate = resume.visitDate ?? visitDate;
      startedAt = resume.startedAt ?? startedAt;
      timeZone = resume.timeZone ?? timeZone;
      visitDateNeedsConfirm = visitDate.trim().isEmpty;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (visitDateNeedsConfirm) {
          setState(() => phase = _Phase.failed);
          error = '请确认这条录音的就诊日期。不能按整理当天补上。';
          return;
        }
        _process();
      });
      return;
    }
    _start();
  }

  Future<void> _start() async {
    try {
      if (notifications.ready && !await notifications.notificationsEnabled()) {
        await notifications.request();
      }
      if (!await recorder.hasPermission()) {
        setState(() {
          phase = _Phase.failed;
          error = '没有麦克风权限。请到手机设置里允许“如常”使用麦克风。';
        });
        return;
      }
      final folder = await accountRecordingsDir(widget.store.uid);
      localPath =
          '${folder.path}/visit_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await RecordingForeground.start();
      await recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          sampleRate: 16000,
          numChannels: 1,
          bitRate: 64000,
          audioInterruption: AudioInterruptionMode.none,
        ),
        path: localPath!,
      );
      watch.start();
      ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
      if (mounted) setState(() => phase = _Phase.recording);
    } catch (_) {
      await RecordingForeground.stop();
      if (mounted) {
        setState(() {
          phase = _Phase.failed;
          error = '录音没能开始，请重试。';
        });
      }
    }
  }

  @override
  void dispose() {
    ticker?.cancel();
    RecordingForeground.stop();
    recorder.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    if (phase != _Phase.recording) return;
    setState(() => phase = _Phase.working);
    ticker?.cancel();
    watch.stop();
    duration = watch.elapsed.inSeconds;
    try {
      final p = await recorder.stop();
      if (p != null) localPath = p;
    } catch (_) {}
    await RecordingForeground.stop();
    await _process();
  }

  /// 旧的未整理录音里可能还存着标记。新录音不再收集，整理时也不再交给模型。
  List<int> get _keptMarks => [
    for (final m in widget.resume?.marks ?? const <int>[])
      if (m >= 0) m,
  ];

  Map<String, dynamic> _payload({
    required String processing,
    String? title,
    Map<String, dynamic>? sum,
    List<Json>? spoken,
    List? todos,
  }) => {
    'date': visitDate,
    'visit_date': visitDate,
    'started_at': startedAt,
    'time_zone': timeZone,
    'processed_on': newDay(),
    'title': visitName ?? ((title == null || title.isEmpty) ? '就诊记录' : title),
    'dur': duration,
    'marks': _keptMarks,
    'lines': spoken ?? lines ?? <Json>[],
    'sum': sum ?? {'judge': <String>[], 'meds': <String>[], 'care': <String>[]},
    'todos': todos ?? <Json>[],
    'audio_path': remotePath,
    'audio_local': localPath,
    'audio_deleted': false,
    'processing': processing,
    'task_id': taskId,
    ...visitArchiveLinks(widget.store, memberId),
    if (todayAppointmentId(widget.store, memberId, visitDate) != null)
      'appointment_id': todayAppointmentId(widget.store, memberId, visitDate),
  };

  Future<void> _saveVisit(Map<String, dynamic> data) async {
    final store = widget.store;
    visitId ??= const Uuid().v4();
    final old = store.byId(visitId!);
    if (old == null) {
      visitId = await store.save(
        'visit',
        data,
        id: visitId,
        memberId: memberId,
      );
    } else {
      await store.save('visit', {...old.data, ...data}, old: old);
    }
    await clearPendingAudio(widget.store.uid);
  }

  Future<void> _keepLocal() async {
    if (localPath == null && (remotePath == null || remotePath!.isEmpty))
      return;
    await savePendingAudio(
      PendingAudio(
        owner: widget.store.uid,
        localPath: localPath ?? '',
        memberId: memberId,
        duration: duration,
        marks: _keptMarks,
        remotePath: remotePath,
        taskId: taskId,
        visitId: visitId,
        visitName: visitName,
        lines: lines,
        visitDate: visitDate,
        startedAt: startedAt,
        timeZone: timeZone,
      ),
    );
  }

  /// 失败后再试时，从失败的那一步接着做。录音文件不会因为整理失败被删掉。
  Future<void> _process() async {
    if (visitDate.trim().isEmpty) {
      setState(() {
        phase = _Phase.failed;
        visitDateNeedsConfirm = true;
        error = '请确认这条录音的就诊日期。不能按整理当天补上。';
      });
      return;
    }
    setState(() => phase = _Phase.working);
    final store = widget.store;
    try {
      if (visitName == null && visitId == null) {
        if (localPath != null &&
            !localPath!.endsWith('.enc') &&
            File(localPath!).existsSync()) {
          localPath = await sealRecordingFile(localPath!, store.uid);
        }
        await _keepLocal();
        if (!mounted) return;
        visitName = await _nameVisit(context, store, memberId, '');
        if (!mounted) return;
        if (visitName == null) {
          message(context, '录音暂存在本机，可在就诊页继续整理');
          Navigator.of(context).pop();
          return;
        }
        await _keepLocal();
      }
      if (remotePath == null || remotePath!.isEmpty) {
        if (localPath != null &&
            !localPath!.endsWith('.enc') &&
            File(localPath!).existsSync()) {
          localPath = await sealRecordingFile(localPath!, store.uid);
        }
        final file = localPath == null ? null : File(localPath!);
        if (file == null || !file.existsSync()) throw StateError('找不到这段录音了。');
        setState(() => step = 0);
        final bytes = localPath!.endsWith('.enc')
            ? await readRecording(localPath!, store.uid)
            : await file.readAsBytes();
        remotePath = await store.upload(
          recordingsBucket,
          bytes,
          contentType: 'audio/mp4',
          ext: 'm4a',
        );
      }
      await _saveVisit(_payload(processing: 'pending'));
      if (lines == null || lines!.isEmpty) {
        lines = null;
        setState(() => step = 1);
        if (taskId == null || taskId!.isEmpty) {
          final r = await store.client.functions.invoke(
            'visit',
            body: {'action': 'submit', 'path': remotePath},
          );
          taskId = '${(r.data as Map)['task_id']}';
          await _saveVisit(_payload(processing: 'pending'));
        }
        var busyStrikes = 0;
        for (var i = 0; i < 240; i++) {
          await Future<void>.delayed(const Duration(seconds: 3));
          final r = await store.client.functions.invoke(
            'visit',
            body: {'action': 'status', 'task_id': taskId},
          );
          final data = Map<String, dynamic>.from(r.data as Map);
          if (data['status'] == 'busy') {
            busyStrikes++;
            if (busyStrikes >= 3) {
              throw StateError('转文字服务暂时比较忙。录音已经留下，可以稍后再试。');
            }
            await Future<void>.delayed(Duration(seconds: 2 * busyStrikes));
            continue;
          }
          busyStrikes = 0;
          if (data['status'] == 'done') {
            lines = (data['lines'] as List)
                .map((e) => Map<String, dynamic>.from(e as Map))
                .toList();
            break;
          }
          if (data['status'] == 'failed') {
            taskId = null;
            throw StateError('录音没能转成文字。录音已经留下，可以再试一次。');
          }
          if (i == 1 && mounted) setState(() => step = 2);
        }
        if (lines == null) throw StateError('转文字时间太长了。录音已经留下，可以稍后再试。');
        if (lines!.isEmpty) {
          taskId = null;
          await _saveVisit(_payload(processing: 'failed'));
          throw StateError('没有听清录音里的说话内容。录音已经留下，可以再试一次。');
        }
      }
      setState(() => step = 3);
      final r = await store.client.functions.invoke(
        'visit',
        body: {'action': 'summarize', 'lines': lines, 'date': visitDate},
      );
      final sum = Map<String, dynamic>.from(r.data as Map);
      final roles = Map<String, dynamic>.from(sum['roles'] as Map? ?? const {});
      final spoken = [
        for (final l in lines!)
          {...l, 'who': roles['${l['speaker']}'] ?? '说话人'},
      ];
      final id = visitId!;
      await _saveVisit(
        _payload(
          processing: 'done',
          title: '${sum['title'] ?? ''}',
          sum: {
            'judge': sum['judge'] ?? [],
            'meds': sum['meds'] ?? [],
            'care': sum['care'] ?? [],
          },
          spoken: spoken,
          todos: (sum['todos'] as List?)
              ?.map((e) => Map<String, dynamic>.from(e as Map))
              .toList(),
        ),
      );
      unawaited(store.refreshStatus());
      if (!mounted) return;
      message(context, '笔记整理好了，请看一下对不对');
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => NotePage(store: store, id: id),
        ),
      );
    } catch (e) {
      try {
        if (remotePath != null && remotePath!.isNotEmpty) {
          await _saveVisit(_payload(processing: 'failed'));
        } else {
          await _keepLocal();
        }
      } catch (_) {
        await _keepLocal();
      }
      if (mounted) {
        setState(() {
          phase = _Phase.failed;
          error = _visitError(e);
        });
      }
    }
  }

  Future<void> _abandon() async {
    if (!await confirm(context, '不整理了？', '这次的录音会被删除。', ok: '删除')) return;
    try {
      await recorder.stop();
    } catch (_) {}
    await RecordingForeground.stop();
    if (remotePath != null && remotePath!.isNotEmpty)
      await widget.store.removeFiles(recordingsBucket, [remotePath!]);
    if (localPath != null) {
      try {
        await File(localPath!).delete();
      } catch (_) {}
    }
    final id = visitId;
    if (id != null) {
      final old = widget.store.byId(id);
      if (old != null) {
        try {
          await widget.store.delete(old);
        } catch (_) {}
      }
    }
    await clearPendingAudio(widget.store.uid);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final big = Theme.of(context).textTheme;
    Widget body = const SizedBox.shrink();
    switch (phase) {
      case _Phase.starting:
        body = const Center(child: CircularProgressIndicator());
      case _Phase.recording:
        body = Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text(
              '正在录音',
              style: TextStyle(
                color: rose,
                fontWeight: FontWeight.bold,
                fontSize: 18,
              ),
            ),
            Text(
              mmss(watch.elapsed.inSeconds),
              style: big.displayMedium?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              recordingDuringHint,
              style: TextStyle(color: prepFaint, fontSize: 15, height: 1.5),
            ),
            const SizedBox(height: 24),
            BigButton('结束录音', onPressed: _finish),
            const SizedBox(height: 12),
            const Text('锁屏后会继续录音。', style: TextStyle(color: muted)),
          ],
        );
      case _Phase.working:
        body = Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '正在整理，请稍等',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 18),
            for (var i = 0; i < steps.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    SizedBox(
                      width: 26,
                      height: 26,
                      child: i < step
                          ? const Icon(Icons.check_circle, color: teal)
                          : i == step
                          ? const CircularProgressIndicator(strokeWidth: 3)
                          : const Icon(
                              Icons.radio_button_unchecked,
                              color: line,
                            ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      steps[i],
                      style: TextStyle(
                        fontSize: 17,
                        color: i <= step ? ink : muted,
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            const Text(
              '录音越长，整理越久。可以放下手机，整理好会自动打开笔记。',
              style: TextStyle(color: muted, height: 1.6),
            ),
          ],
        );
      case _Phase.failed:
        body = Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(error, style: const TextStyle(fontSize: 18, height: 1.6)),
            if (visitDateNeedsConfirm)
              BigButton(
                '确认就诊日期',
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: DateTime.now(),
                    firstDate: DateTime(2000),
                    lastDate: DateTime.now(),
                  );
                  if (picked == null) return;
                  setState(() {
                    visitDate = day(picked);
                    visitDateNeedsConfirm = false;
                    error = '';
                  });
                  await _process();
                },
              ),
            if (!visitDateNeedsConfirm &&
                (localPath != null ||
                    (remotePath != null && remotePath!.isNotEmpty)))
              BigButton('再试一次', onPressed: _process),
            BigButton(
              duration > 0 ? '不整理了' : '关闭',
              tone: BigTone.outline,
              onPressed: duration > 0 ? _abandon : () => Navigator.pop(context),
            ),
          ],
        );
    }
    return PopScope(
      canPop: phase == _Phase.failed || phase == _Phase.starting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && phase == _Phase.recording) _abandon();
      },
      child: Scaffold(
        appBar: AppBar(automaticallyImplyLeading: phase != _Phase.working),
        body: SafeArea(
          child: Padding(padding: const EdgeInsets.all(24), child: body),
        ),
      ),
    );
  }
}

// ───────────────────────── 看病笔记 ─────────────────────────

class NotePage extends StatelessWidget {
  const NotePage({super.key, required this.store, required this.id});
  final RecordStore store;
  final String id;

  Future<void> addTodo(BuildContext context, Record v, int i) async {
    final todos = visitTodos(v.data['todos']);
    if (i < 0 || i >= todos.length) return;
    final t = todos[i];
    final rid = await openPlanEditor(
      context,
      store,
      preset: {
        'type': reminderTypes.contains(t['type']) ? t['type'] : '其他',
        'title': t['title'] ?? t['text'],
        'date': '${t['date'] ?? ''}',
        'time': '${t['time'] ?? ''}',
        'from_note': true,
        'note': '看病时医生交代的',
      },
    );
    if (rid == null) return;
    todos[i] = {...t, 'reminder_id': rid};
    final fresh = store.byId(v.id) ?? v;
    try {
      await store.save('visit', {...fresh.data, 'todos': todos}, old: fresh);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('就诊记录')),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final v = store.byId(id);
          if (v == null)
            return const Center(
              child: Text('这条笔记已删除', style: TextStyle(color: muted)),
            );
          if (v.memberId != store.current.id)
            return const Center(child: Text('档案已切换，请返回'));
          if (v.data['manual'] == true) {
            final docSnaps = [
              for (final row in (v.data['doc_snapshots'] as List? ?? const []))
                if (row is Map) Map<String, dynamic>.from(row),
            ];
            final questionSnaps = [
              for (final row
                  in (v.data['question_snapshots'] as List? ?? const []))
                if (row is Map) Map<String, dynamic>.from(row),
            ];
            final ids = <String>{
              for (final k in ['doc_ids', 'question_ids'])
                ...((v.data[k] as List?) ?? []).whereType<String>(),
            };
            return ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Text(
                  '${v.data['title']}',
                  style: const TextStyle(fontSize: 23),
                ),
                Text('${v.data['date']}', style: const TextStyle(color: muted)),
                const SizedBox(height: 20),
                if (docSnaps.isNotEmpty ||
                    questionSnaps.isNotEmpty ||
                    ids.isNotEmpty)
                  const Text('关联资料（保存当时的内容）'),
                if (docSnaps.isNotEmpty)
                  for (final snap in docSnaps)
                    ListTile(
                      title: Text('${snap['title'] ?? '报告'}'),
                      subtitle: Text('${snap['date'] ?? ''}'),
                      trailing: const V6Chevron(),
                      onTap: () {
                        final item = store.byId('${snap['id']}');
                        if (item == null || item.memberId != v.memberId) {
                          message(context, '这份原件已删除或无法查看');
                          return;
                        }
                        openReportOriginal(context, store, item);
                      },
                    )
                else
                  for (final item in store.records.where(
                    (r) =>
                        ids.contains(r.id) &&
                        r.memberId == v.memberId &&
                        r.kind == 'doc',
                  ))
                    ListTile(
                      title: Text(reportTitle(item.data)),
                      trailing: const V6Chevron(),
                      onTap: () => openReportOriginal(context, store, item),
                    ),
                if (questionSnaps.isNotEmpty)
                  for (final snap in questionSnaps)
                    ListTile(title: Text('${snap['text'] ?? ''}'))
                else
                  for (final item in store.records.where(
                    (r) =>
                        ids.contains(r.id) &&
                        r.memberId == v.memberId &&
                        r.kind == 'question',
                  ))
                    ListTile(title: Text('${item.data['text']}')),
              ],
            );
          }
          final todos = visitTodos(v.data['todos']);
          final lines = [
            for (final l in (v.data['lines'] as List? ?? const []))
              if (l is Map) Map<String, dynamic>.from(l),
          ];
          final brief = briefOf(v.data);
          final reminders = store.of('reminder');
          final layout = layoutVisitNote(
            brief: brief,
            todos: todos,
            reminders: reminders,
          );
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 40),
            children: [
              Text(
                '${v.data["title"] ?? "就诊记录"}',
                style: const TextStyle(fontSize: 22),
              ),
              VisitNoteOrganized(
                layout: layout,
                meta: [
                  '就诊于 ${weekdayLabel(v.data['visit_date'] ?? v.data['date'])}',
                  if ('${v.data['processed_on'] ?? ''}'.trim().isNotEmpty)
                    '${monthDay(v.data['processed_on'])}整理',
                  '录音 ${((numeric(v.data['dur']) ?? 0) / 60).ceil()} 分钟',
                ].join(' · '),
                todoAction: (i) {
                  if (i < 0 || i >= todos.length) return null;
                  final t = todos[i];
                  final r = findReminder(t, reminders);
                  final daily = t['daily'] == true;
                  if (daily) return null;
                  if (r != null) {
                    return const Padding(
                      padding: EdgeInsets.only(top: 2, bottom: 6),
                      child: Text(
                        '已在日程里',
                        style: TextStyle(
                          color: teal,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    );
                  }
                  return TextButton(
                    onPressed: lightPress(() => addTodo(context, v, i)),
                    child: const Text('加进日程'),
                  );
                },
              ),
              if (lines.isNotEmpty)
                CardBox(
                  padding: EdgeInsets.zero,
                  child: ExpansionTile(
                    shape: const Border(),
                    title: const Text(
                      '看原来的对话',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text('${lines.length} 段'),
                    childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                    children: [
                      for (var i = 0; i < lines.length; i++)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(top: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: pageBg,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${lines[i]['who'] ?? '说话人'} ${mmss(numeric(lines[i]['start']) ?? 0)}',
                                style: const TextStyle(
                                  color: muted,
                                  fontSize: 13,
                                ),
                              ),
                              Text(
                                '${lines[i]['text']}',
                                style: const TextStyle(
                                  fontSize: 16,
                                  height: 1.6,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              if (_canPlayVisitAudio(store, v)) ...[
                _VisitPlayer(
                  store: store,
                  path: '${v.data['audio_path'] ?? ''}',
                  localPath: '${v.data['audio_local'] ?? ''}',
                ),
                const Text(
                  '录音保存在你的账号里，只有你能听。',
                  style: TextStyle(color: muted, fontSize: 13),
                ),
              ] else if (v.data['audio_deleted'] == true)
                const Text(
                  '这条没有留下录音。',
                  style: TextStyle(color: muted, fontSize: 13),
                )
              else if ('${v.data['audio_path'] ?? ''}'.isNotEmpty)
                const Text(
                  '这段录音只留给录音的人。',
                  style: TextStyle(color: muted, fontSize: 13),
                ),
              if (_canRetryVisit(store, v))
                BigButton(
                  '再整理一次',
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        fullscreenDialog: true,
                        builder: (_) => RecordingPage(
                          store: store,
                          resume: PendingAudio(
                            owner: store.uid,
                            localPath: '${v.data['audio_local'] ?? ''}',
                            memberId: v.memberId,
                            duration: (numeric(v.data['dur']) ?? 0).round(),
                            marks: [
                              for (final m
                                  in (v.data['marks'] as List? ?? const []))
                                if (m is num) m.toInt(),
                            ],
                            remotePath: '${v.data['audio_path'] ?? ''}'.isEmpty
                                ? null
                                : '${v.data['audio_path']}',
                            taskId: '${v.data['task_id'] ?? ''}'.isEmpty
                                ? null
                                : '${v.data['task_id']}',
                            visitId: v.id,
                            lines: lines.isEmpty ? null : lines,
                            visitDate:
                                '${v.data['visit_date'] ?? v.data['date'] ?? ''}'
                                    .trim()
                                    .isEmpty
                                ? null
                                : '${v.data['visit_date'] ?? v.data['date']}',
                            startedAt:
                                '${v.data['started_at'] ?? ''}'.trim().isEmpty
                                ? null
                                : '${v.data['started_at']}',
                            timeZone:
                                '${v.data['time_zone'] ?? ''}'.trim().isEmpty
                                ? null
                                : '${v.data['time_zone']}',
                          ),
                        ),
                      ),
                    );
                  },
                ),
              TextButton(
                onPressed: lightPress(() async {
                  if (!await confirm(
                    context,
                    '删除这条笔记？',
                    '笔记和录音都会删除，不能恢复。',
                    ok: '删除',
                  ))
                    return;
                  try {
                    final path = '${v.data['audio_path'] ?? ''}';
                    if (path.isNotEmpty)
                      await store.removeFiles(recordingsBucket, [path]);
                    final local = '${v.data['audio_local'] ?? ''}';
                    if (local.isNotEmpty) {
                      try {
                        await File(local).delete();
                      } catch (_) {}
                    }
                    await store.delete(v);
                    if (context.mounted) Navigator.pop(context);
                  } catch (e) {
                    if (context.mounted) message(context, humanError(e));
                  }
                }),
                child: const Text('删除这条笔记', style: TextStyle(color: rose)),
              ),
            ],
          );
        },
      ),
    );
  }
}

class PendingAudio {
  PendingAudio({
    required this.owner,
    required this.localPath,
    required this.memberId,
    required this.duration,
    required this.marks,
    this.remotePath,
    this.taskId,
    this.visitId,
    this.visitName,
    this.lines,
    this.visitDate,
    this.startedAt,
    this.timeZone,
  });

  final String owner;
  final String localPath;
  final String memberId;
  final int duration;
  final List<int> marks;
  final String? remotePath;
  final String? taskId;
  final String? visitId, visitName;
  final List<Json>? lines;
  final String? visitDate;
  final String? startedAt;
  final String? timeZone;

  Map<String, dynamic> toJson() => {
    'owner': owner,
    'local': localPath,
    'member': memberId,
    'duration': duration,
    'marks': marks,
    'remote': remotePath,
    'task': taskId,
    'visit': visitId,
    'name': visitName,
    'lines': lines,
    'visitDate': visitDate,
    'startedAt': startedAt,
    'timeZone': timeZone,
  };

  static PendingAudio fromJson(Map<String, dynamic> j) {
    final local = '${j['local'] ?? ''}';
    return PendingAudio(
      owner: '${j['owner'] ?? ''}',
      localPath: local,
      memberId: '${j['member'] ?? ''}',
      duration: (j['duration'] as num?)?.toInt() ?? 0,
      marks: [
        for (final m in (j['marks'] as List? ?? const [])) (m as num).toInt(),
      ],
      remotePath: j['remote'] == null || '${j['remote']}'.isEmpty
          ? null
          : '${j['remote']}',
      taskId: j['task'] == null || '${j['task']}'.isEmpty
          ? null
          : '${j['task']}',
      visitName: j['name'] as String?,
      visitId: j['visit'] == null || '${j['visit']}'.isEmpty
          ? null
          : '${j['visit']}',
      lines: j['lines'] is List
          ? [
              for (final l in j['lines'] as List)
                Map<String, dynamic>.from(l as Map),
            ]
          : null,
      visitDate: '${j['visitDate'] ?? ''}'.trim().isEmpty
          ? null
          : '${j['visitDate']}',
      startedAt: '${j['startedAt'] ?? ''}'.trim().isEmpty
          ? null
          : '${j['startedAt']}',
      timeZone: '${j['timeZone'] ?? ''}'.trim().isEmpty
          ? null
          : '${j['timeZone']}',
    );
  }
}

Future<File> _pendingFile(String userId) async {
  final dir = await getApplicationDocumentsDirectory();
  return File('${dir.path}/${pendingFileName(userId)}');
}

Future<void> savePendingAudio(PendingAudio audio) async {
  if (!pendingOwnedBy(audio.toJson(), audio.owner)) return;
  final file = await _pendingFile(audio.owner);
  await file.writeAsString(jsonEncode(audio.toJson()));
}

Future<void> clearPendingAudio(String userId) async {
  final file = await _pendingFile(userId);
  if (file.existsSync()) {
    try {
      await file.delete();
    } catch (_) {}
  }
}

Future<PendingAudio?> loadPendingAudio(String userId) async {
  try {
    final file = await _pendingFile(userId);
    if (!file.existsSync()) return null;
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! Map ||
        !pendingOwnedBy(Map<String, dynamic>.from(decoded), userId)) {
      await clearPendingAudio(userId);
      return null;
    }
    final audio = PendingAudio.fromJson(Map<String, dynamic>.from(decoded));
    final localOk =
        audio.localPath.isNotEmpty &&
        localRecordingOwnedBy(audio.localPath, userId) &&
        File(audio.localPath).existsSync();
    final remoteOk =
        audio.remotePath != null &&
        audio.remotePath!.isNotEmpty &&
        audio.remotePath!.startsWith('$userId/');
    if (!localOk && !remoteOk) return null;
    return audio;
  } catch (_) {
    return null;
  }
}

class RecordingForeground {
  static const _channel = MethodChannel('as_usual/recording');

  static Future<void> start() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('start');
    } catch (_) {}
  }

  static Future<void> stop() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('stop');
    } catch (_) {}
  }
}

bool _canPlayVisitAudio(RecordStore store, Record v) {
  if (v.data['audio_deleted'] == true) return false;
  final local = '${v.data['audio_local'] ?? ''}';
  if (localRecordingOwnedBy(local, store.uid) && File(local).existsSync()) {
    return true;
  }
  final path = '${v.data['audio_path'] ?? ''}';
  return path.startsWith('${store.uid}/');
}

bool _canRetryVisit(RecordStore store, Record v) {
  final processing = '${v.data['processing'] ?? ''}';
  if (processing != 'pending' && processing != 'failed') return false;
  final path = '${v.data['audio_path'] ?? ''}';
  return path.startsWith('${store.uid}/') || _canPlayVisitAudio(store, v);
}

String _visitError(Object e) {
  if (e is FunctionException) {
    final details = e.details;
    final code = details is Map
        ? '${details['error'] ?? ''}'
        : details is String && details.contains('capacity')
        ? 'capacity'
        : details is String && details.contains('quota')
        ? 'quota'
        : '';
    if (code == 'asr_not_configured' ||
        code == 'note_not_configured' ||
        e.status == 503) {
      return '录音转文字还没配好。录音已经留下，可以稍后再整理。';
    }
    if (code == 'capacity') {
      return '整理服务暂时比较忙，请过一会儿再试。录音已经留下。';
    }
    if (code == 'quota' || e.status == 429)
      return '本月的看病录音整理次数已经用完了。录音已经留下，以后可以再整理。';
    if (code == 'empty') return '没有听清录音里的说话内容。录音已经留下，可以再试一次。';
  }
  if (e is StateError) return e.message;
  if (_visitUploadTooLarge(e)) {
    return '整理没完成，因数据库超限，但录音还在您的手机上';
  }
  final text = humanError(e);
  if (text.contains('网络') || text.contains('中断')) return '网络中断了。录音还在，连上后可以再整理。';
  return '整理没完成。录音还在，可以再试一次。';
}

bool _visitUploadTooLarge(Object e) {
  if (e is! StorageException) return false;
  if ('${e.statusCode}' == '413') return true;
  final detail = '${e.message} ${e.error ?? ''} $e'.toLowerCase();
  return detail.contains('payload too large') ||
      detail.contains('file size limit') ||
      detail.contains('entity too large') ||
      detail.contains('entitytoolarge') ||
      detail.contains('exceeded the maximum allowed size');
}

class _VisitPlayer extends StatefulWidget {
  const _VisitPlayer({
    required this.store,
    required this.path,
    required this.localPath,
  });
  final RecordStore store;
  final String path;
  final String localPath;

  @override
  State<_VisitPlayer> createState() => _VisitPlayerState();
}

class _VisitPlayerState extends State<_VisitPlayer> {
  final player = AudioPlayer();
  late final StreamSubscription<PlayerState> sub;
  bool ready = false;
  bool playing = false;
  String? problem;
  String? tempPlay;

  @override
  void initState() {
    super.initState();
    sub = player.playerStateStream.listen((s) {
      if (mounted) setState(() => playing = s.playing);
    });
    _open();
  }

  Future<void> _open() async {
    try {
      if (widget.localPath.isNotEmpty &&
          localRecordingOwnedBy(widget.localPath, widget.store.uid) &&
          File(widget.localPath).existsSync()) {
        final play = await playableRecording(
          widget.localPath,
          widget.store.uid,
        );
        if (play != widget.localPath) tempPlay = play;
        await player.setFilePath(play);
      } else {
        final url = await widget.store.signedUrl(
          recordingsBucket,
          widget.path,
          seconds: 3600,
        );
        await player.setUrl(url);
      }
      if (mounted) setState(() => ready = true);
    } catch (_) {
      if (mounted) setState(() => problem = '录音暂时打不开，请检查网络后再听。');
    }
  }

  @override
  void dispose() {
    sub.cancel();
    player.dispose();
    final temp = tempPlay;
    if (temp != null) {
      try {
        File(temp).deleteSync();
      } catch (_) {}
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (problem != null)
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(problem!, style: const TextStyle(color: muted)),
      );
    return Row(
      children: [
        IconButton(
          onPressed: lightPress(
            !ready
                ? null
                : () {
                    if (playing) {
                      player.pause();
                    } else {
                      player.play();
                    }
                  },
          ),
          icon: Icon(
            playing ? Icons.pause_circle_filled : Icons.play_circle_fill,
            color: teal,
            size: 42,
          ),
          tooltip: playing ? '暂停' : '听录音',
        ),
        const Expanded(child: Text('听这次的录音', style: TextStyle(fontSize: 17))),
      ],
    );
  }
}
