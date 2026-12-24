import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FunctionException;
import 'package:uuid/uuid.dart';
import 'docs.dart';
import 'local_audio.dart';
import 'domain.dart';
import 'paper.dart';
import 'visit_note.dart';
import 'visit_prep.dart';
import 'journal.dart';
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
  final question = TextEditingController();
  final med = TextEditingController();
  bool addDoc = false, addQuestion = false, addMed = false;
  PendingAudio? pending;
  bool drafting = false;
  String? draftMessage;
  String? _prepMember;
  String _prepSignature = '';
  List<SourcedLine> questionDrafts = [];
  List<SourcedLine> modelPrompts = [];

  @override
  void initState() {
    super.initState();
    if (widget.focusQuestion) addQuestion = true;
    loadPendingAudio(widget.store.uid).then((p) {
      if (!mounted || p == null) return;
      if (p.visitId != null && widget.store.byId(p.visitId!) != null) return;
      setState(() => pending = p);
    });
  }

  @override
  void dispose() {
    question.dispose();
    med.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() f) async {
    try {
      await f();
    } catch (e) {
      if (mounted) message(context, humanError(e));
    }
  }

  void _syncPrep(VisitPrep prep) {
    final id = widget.store.current.id;
    final signature = prep.materials
        .map((m) => '${m.kind}\t${m.text}')
        .join('\n');
    if (_prepMember == id && _prepSignature == signature) return;
    final first = _prepMember == null;
    _prepMember = id;
    _prepSignature = signature;
    if (first) return;
    drafting = false;
    draftMessage = null;
    questionDrafts = [];
    modelPrompts = [];
  }

  Future<void> _draftQuestions(VisitPrep prep) async {
    final signature = prep.materials
        .map((m) => '${m.kind}\t${m.text}')
        .join('\n');
    setState(() {
      drafting = true;
      draftMessage = null;
    });
    try {
      final response = await widget.store.client.functions.invoke(
        'visit',
        body: {
          'action': 'prepare',
          'materials': [for (final m in prep.materials) m.toJson()],
        },
      );
      final batch = filterDrafts(response.data, prep.materials);
      if (!mounted || signature != _prepSignature) return;
      setState(() {
        drafting = false;
        questionDrafts = batch.questions;
        modelPrompts = batch.prompts;
        draftMessage = batch.questions.isEmpty ? prepDraftEmpty : null;
      });
    } on FunctionException catch (e) {
      if (!mounted || signature != _prepSignature) return;
      setState(() {
        drafting = false;
        draftMessage = e.status == 429
            ? '这次起草的次数用完了。上面仍是已经记下的内容。'
            : prepDraftFailed;
      });
    } catch (_) {
      if (!mounted || signature != _prepSignature) return;
      setState(() {
        drafting = false;
        draftMessage = prepDraftFailed;
      });
    }
  }

  Future<void> _addPrepQuestion(String text) async {
    final t = text.trim();
    if (t.isEmpty) return;
    if (widget.store
        .of('question')
        .any((q) => '${q.data['text']}'.trim() == t)) {
      message(context, '这个问题已经在上面了');
      return;
    }
    try {
      await widget.store.save('question', {
        'text': t,
        'done': false,
        'date': newDay(),
      });
      if (mounted) message(context, '已加进想问医生的问题');
    } catch (e) {
      if (mounted) message(context, humanError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    if (widget.noticeError != null) {
      return JournalScaffold(
        child: Center(child: Text(widget.noticeError!)),
      );
    }
    if (widget.lockedMemberId != null &&
        store.current.id != widget.lockedMemberId) {
      return const JournalScaffold(
        child: Center(child: Text('正在核对这条日程')),
      );
    }
    if (widget.lockedEventId != null) {
      final locked = store.byId(widget.lockedEventId!);
      if (locked == null ||
          locked.kind != 'reminder' ||
          locked.memberId != store.current.id) {
        return const JournalScaffold(
          child: Center(child: Text('这条日程已删除或无法查看')),
        );
      }
    }
    final locked = widget.lockedEventId == null
        ? null
        : store.byId(widget.lockedEventId!);
    final next = widget.lockedEventId == null
        ? nextVisit(store.of('reminder'))
        : locked;
    final pack =
        store.of('doc').where((d) => d.data['in_pack'] == true).toList()
          ..sort(byDateTime);
    final qs = store.of('question').toList();
    final medicines = visitMedicines(
      reminders: store.of('reminder'),
      meds: store.of('med'),
    );
    final confirmedMeds = confirmedVisitMedicines(
      store.of('med'),
      reminders: store.of('reminder'),
    );
    final stoppedMeds = stoppedVisitMedicines(
      store.of('med'),
      reminders: store.of('reminder'),
    );
    final notStartedMeds = notStartedVisitMedicines(
      store.of('med'),
      reminders: store.of('reminder'),
    );
    final pendingScheduled = pendingScheduleMedicines(
      reminders: store.of('reminder'),
      meds: store.of('med'),
    );
    final visits = store.of('visit');
    final canEdit = store.canEdit();
    final prep = buildVisitPrep(
      reminders: store.of('reminder'),
      docs: store.of('doc'),
      visits: visits,
      lockedEventId: widget.lockedEventId,
      meds: [
        for (var i = 0; i < medicines.length; i++)
          medicines[i].manual ??
              Record('schedule-med-$i', 'med', {'text': medicines[i].text}, 0),
      ],
    );
    _syncPrep(prep);
    final when = next == null
        ? null
        : DateTime.tryParse('${next.data['date']}');
    final away = when == null
        ? null
        : when
              .difference(
                DateTime(
                  DateTime.now().year,
                  DateTime.now().month,
                  DateTime.now().day,
                ),
              )
              .inDays;
    final awayText = away == null
        ? ''
        : away < 0
        ? '已过 ${-away} 天'
        : daysText(away);
    final place = next == null
        ? ''
        : '${next.data['place'] ?? next.data['hospital'] ?? next.data['title'] ?? ''}'
              .trim();
    return JournalScaffold(
      child: SoftArrive(
        child: Column(
        children: [
          Expanded(
            child: RefreshIndicator(
              onRefresh: store.refresh,
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  v6Side(MediaQuery.sizeOf(context).width),
                  v6MastTop(
                    MediaQuery.sizeOf(context).height,
                    textScale: v6TextScale(context),
                  ),
                  v6Side(MediaQuery.sizeOf(context).width),
                  28,
                ),
                children: [
                  V6Mast(
                    title: '就诊',
                    profileLabel: archiveLabel(
                      self: store.current.isSelf && store.current.owner == store.uid,
                      name: store.displayName(store.current),
                    ),
                    onProfile: () => openArchiveMenu(context, store),
                  ),
                  Container(
                    decoration: const BoxDecoration(),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        InkWell(
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(24),
                          ),
                          onTap: canEdit
                              ? () => openPlanEditor(
                                  context,
                                  store,
                                  old: next,
                                  preset: next == null
                                      ? {'type': '复查', 'title': '复查'}
                                      : null,
                                )
                              : null,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
                            child: next == null
                                ? const Text(
                                    nextVisitPrompt,
                                    style: TextStyle(
                                      fontSize: 20,
                                      color: v6Ink,
                                    ),
                                  )
                                : Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '下次看病 · $awayText',
                                        style: const TextStyle(
                                          color: remind,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        '${weekdayLabel(next.data['date'])} ${clockText(next.data['time'])}'
                                            .trim(),
                                        style: const TextStyle(
                                          fontSize: 26,
                                          fontWeight: FontWeight.w700,
                                          color: paperInk,
                                          height: 1.25,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        [
                                          if (place.isNotEmpty) place,
                                          store.displayName(store.current),
                                        ].join(' · '),
                                        style: const TextStyle(
                                          color: paperMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                        const Divider(height: 1, color: paperLine),
                        _sheetHead(
                          '带给医生的报告',
                          canEdit
                              ? () => setState(() => addDoc = !addDoc)
                              : null,
                        ),
                        if (pack.isEmpty)
                          const Padding(
                            padding: EdgeInsets.fromLTRB(18, 0, 18, 12),
                            child: Text(
                              '还没有放报告',
                              style: TextStyle(color: paperMuted),
                            ),
                          ),
                        for (final d in pack)
                          _sheetRow(
                            checked: true,
                            title:
                                '${monthDay(d.data['date'])} ${reportTitle(d.data)}',
                            onOpen: () => openDoc(context, store, d.id),
                            onCheck: canEdit
                                ? () => run(
                                    () => store.save('doc', {
                                      ...d.data,
                                      'in_pack': false,
                                    }, old: d),
                                  )
                                : null,
                          ),
                        if (addDoc && canEdit) ...[
                          for (final d
                              in store
                                  .of('doc')
                                  .where((d) => d.data['in_pack'] != true))
                            _sheetRow(
                              checked: false,
                              title:
                                  '${monthDay(d.data['date'])} ${reportTitle(d.data)}',
                              onOpen: () => openDoc(context, store, d.id),
                              onCheck: () => run(
                                () => store.save('doc', {
                                  ...d.data,
                                  'in_pack': true,
                                }, old: d),
                              ),
                            ),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton(
                              onPressed: lightPress(
                                () => openShoot(context, store),
                              ),
                              child: const Text(
                                '去拍一份新的',
                                style: TextStyle(color: pine),
                              ),
                            ),
                          ),
                        ],
                        const Divider(height: 1, color: paperLine),
                        _sheetHead(
                          '想问医生的问题',
                          canEdit
                              ? () => setState(() => addQuestion = !addQuestion)
                              : null,
                        ),
                        if (qs.isEmpty)
                          const Padding(
                            padding: EdgeInsets.fromLTRB(18, 0, 18, 12),
                            child: Text(
                              '想到什么就记下来',
                              style: TextStyle(color: paperMuted),
                            ),
                          ),
                        for (final q in qs)
                          _sheetRow(
                            checked: q.data['done'] == true,
                            title: '${q.data['text']}',
                            onCheck: canEdit
                                ? () => run(
                                    () => store.save('question', {
                                      ...q.data,
                                      'done': q.data['done'] != true,
                                    }, old: q),
                                  )
                                : null,
                          ),
                        if (addQuestion && canEdit)
                          _adder(
                            question,
                            '想到什么写什么',
                            () => store.save('question', {
                              'text': question.text.trim(),
                              'done': false,
                              'date': newDay(),
                            }),
                            () => addQuestion = false,
                          ),
                        const Divider(height: 1, color: paperLine),
                        _sheetHead(
                          '已确认在用',
                          canEdit
                              ? () => setState(() => addMed = !addMed)
                              : null,
                        ),
                        if (confirmedMeds.isEmpty)
                          const Padding(
                            padding: EdgeInsets.fromLTRB(18, 0, 18, 12),
                            child: Text(
                              '尚未核对',
                              style: TextStyle(color: paperMuted),
                            ),
                          ),
                        for (final medicine in confirmedMeds)
                          _medStatusRow(
                            store: store,
                            medicine: medicine,
                            status: 'active',
                            canEdit: canEdit,
                            medicines: medicines,
                          ),
                        if (medicines.any(
                          (m) =>
                              m.manual != null &&
                              medicines.any(
                                (other) =>
                                    other.text != m.text &&
                                    medicineTextsConflict(m.text, other.text),
                              ),
                        ))
                          const Padding(
                            padding: EdgeInsets.fromLTRB(18, 0, 18, 12),
                            child: Text(
                              '有用药说明互相冲突，请核对后再确认在用。',
                              style: TextStyle(color: paperMuted, height: 1.4),
                            ),
                          ),
                        _sheetHead('日程中的药，待核对', null),
                        for (final medicine in pendingScheduled)
                          _medStatusRow(
                            store: store,
                            medicine: medicine,
                            status: 'pending',
                            canEdit: canEdit,
                            medicines: medicines,
                          ),
                        for (final medicine in [
                          ...medicines.where(
                            (m) => m.manual != null && medNeedsReview(m.manual!),
                          ),
                          for (final med in store.of('med'))
                            if (medRegimenChanged(med, store.of('reminder')) &&
                                (medConfirmedActive(med) ||
                                    medStopped(med) ||
                                    medNotStarted(med)) &&
                                !pendingScheduled.any(
                                  (row) =>
                                      row.reminder?.id ==
                                          '${med.data['source_id'] ?? ''}' &&
                                      medicineNameOf(row.text) ==
                                          medSourceName(med),
                                ))
                              VisitMedicine(
                                text: '${med.data['text']}'.trim(),
                                manual: med,
                              ),
                        ])
                          _medStatusRow(
                            store: store,
                            medicine: medicine,
                            status: 'pending',
                            canEdit: canEdit,
                            medicines: medicines,
                          ),
                        if (notStartedMeds.isNotEmpty) ...[
                          _sheetHead('未开始', null),
                          for (final medicine in notStartedMeds)
                            _medStatusRow(
                              store: store,
                              medicine: medicine,
                              status: 'not_started',
                              canEdit: canEdit,
                              medicines: medicines,
                            ),
                        ],
                        if (stoppedMeds.isNotEmpty) ...[
                          _sheetHead('已停用药', null),
                          for (final medicine in stoppedMeds)
                            _medStatusRow(
                              store: store,
                              medicine: medicine,
                              status: 'stopped',
                              canEdit: canEdit,
                              medicines: medicines,
                            ),
                        ],
                        if (addMed && canEdit)
                          _adder(
                            med,
                            '例如：降压药，每天早上一次',
                            () => store.save('med', {
                              'text': med.text.trim(),
                              'date': newDay(),
                              'status': 'pending',
                            }),
                            () => addMed = false,
                          ),
                        const Divider(height: 1, color: paperLine),
                        VisitPrepPanel(
                          prep: prep,
                          questionDrafts: questionDrafts,
                          modelPrompts: modelPrompts,
                          drafting: drafting,
                          draftMessage: draftMessage,
                          canEdit: canEdit,
                          onDraft: () => _draftQuestions(prep),
                          onAdd: _addPrepQuestion,
                        ),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),
                  if (pending != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Material(
                        color: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: const BorderSide(color: line),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          onTap: () =>
                              openRecording(context, store, resume: pending),
                          leading: const Icon(Icons.mic_none, color: high),
                          title: const Text('有一段录音还没整理完'),
                          trailing: const Text(
                            '继续',
                            style: TextStyle(
                              color: pine,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                  const SizedBox.shrink(),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(4, 16, 4, 8),
                    child: Text(
                      '以前的看病',
                      style: TextStyle(
                        color: paperMuted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (visits.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text(
                        '还没有看病记录',
                        style: TextStyle(color: paperMuted),
                      ),
                    )
                  else
                    Column(
                      children: [
                        for (final v in visits)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              briefOf(v.data).title,
                              style: const TextStyle(color: paperInk),
                            ),
                            subtitle: Text(
                              [
                                monthDay(v.data['date']),
                                if ('${v.data['audio_path'] ?? ''}'
                                        .isNotEmpty &&
                                    v.data['audio_deleted'] != true)
                                  '有录音',
                              ].join(' · '),
                              style: const TextStyle(color: paperMuted),
                            ),
                            trailing: const V6Chevron(),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) =>
                                    NotePage(store: store, id: v.id),
                              ),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(
              children: [
                Expanded(
                  child: V6TextAction(
                    label: '录音',
                    onTap: lightPress(() => openRecording(context, store)),
                  ),
                ),
                Expanded(
                  child: V6TextAction(
                    label: '给医生看',
                    primary: true,
                    onTap: lightPress(
                      () => openDoctorView(
                        context,
                        store,
                        lockedEventId: widget.lockedEventId,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
        ),
    );
  }

  Widget _sheetHead(String title, VoidCallback? onAdd) => Padding(
    padding: const EdgeInsets.fromLTRB(18, 12, 8, 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: paperInk,
            ),
          ),
        ),
        if (onAdd != null)
          TextButton(
            onPressed: lightPress(onAdd),
            child: const Text(
              '+ 添加',
              style: TextStyle(
                color: pine,
                fontWeight: FontWeight.w700,
                fontSize: 15,
              ),
            ),
          ),
      ],
    ),
  );

  Widget _sheetRow({
    required bool checked,
    required String title,
    VoidCallback? onOpen,
    VoidCallback? onCheck,
  }) => InkWell(
    onTap: onOpen,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Row(
        children: [
          InkResponse(
            onTap: onCheck,
            radius: 22,
            child: Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: checked ? good : Colors.transparent,
                border: Border.all(
                  color: checked ? good : paperLine,
                  width: 1.6,
                ),
              ),
              child: checked
                  ? const Icon(Icons.check, size: 16, color: Colors.white)
                  : null,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 16,
                color: paperInk,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _adder(
    TextEditingController c,
    String hint,
    Future<String> Function() save,
    VoidCallback close,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        Expanded(
          child: TextField(
            controller: c,
            decoration: InputDecoration(
              hintText: hint,
              fillColor: Colors.white,
            ),
          ),
        ),
        const SizedBox(width: 10),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(72, 54)),
          onPressed: lightPress(() async {
            if (c.text.trim().isEmpty) return;
            await run(() async {
              await save();
              c.clear();
              if (mounted) setState(close);
            });
          }),
          child: const Text('记下'),
        ),
      ],
    ),
  );

  Widget _medStatusRow({
    required RecordStore store,
    required VisitMedicine medicine,
    required String status,
    required bool canEdit,
    required List<VisitMedicine> medicines,
  }) {
    final confirmed = medicine.manual?.data['confirmed_on'];
    final label = switch (status) {
      'active' => '在用',
      'stopped' => '已停',
      'not_started' => '未开始',
      _ => '待核对',
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            medicine.text,
            style: const TextStyle(fontSize: 16, height: 1.4),
          ),
          Text(
            '$label${confirmed == null ? '' : ' · 核对于 ${monthDay(confirmed)}'}',
            style: const TextStyle(color: paperMuted, fontSize: 13, height: 1.4),
          ),
          if (canEdit)
            Wrap(
              spacing: 8,
              children: [
                for (final choice in const [
                  ('active', '在用'),
                  ('stopped', '已停'),
                  ('not_started', '未开始'),
                ])
                  TextButton(
                    onPressed: status == choice.$1
                        ? null
                        : () async {
                            if (choice.$1 == 'active') {
                              final conflict = medicines.any(
                                (other) =>
                                    other.text != medicine.text &&
                                    medicineTextsConflict(
                                      medicine.text,
                                      other.text,
                                    ),
                              );
                              if (conflict) {
                                message(context, '有用药说明互相冲突，请先核对');
                                return;
                              }
                            }
                            final linked =
                                medicine.manual ??
                                (medicine.reminder == null
                                    ? null
                                    : medLinkedToSource(
                                        medicine.reminder!.id,
                                        store.of('med'),
                                        medicineName: medicineNameOf(
                                          medicine.text,
                                        ),
                                      ));
                            final data = {
                              ...?linked?.data,
                              'text': medicine.text,
                              'status': choice.$1,
                              'confirmed_on': newDay(),
                              'date': linked?.data['date'] ?? newDay(),
                              if (medicine.reminder != null)
                                'source_id': medicine.reminder!.id,
                              if (medicine.reminder != null)
                                'source_name': medicineNameOf(medicine.text),
                              if (medicine.reminder != null)
                                'source_text': medicine.text,
                            };
                            await store.save(
                              'med',
                              data,
                              old: linked,
                            );
                          },
                    child: Text(choice.$2),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

// ───────────────────────── 给医生看 ─────────────────────────

Future<void> openDoctorView(
  BuildContext context,
  RecordStore store, {
  String? lockedEventId,
}) =>
    Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => DoctorView(store: store, lockedEventId: lockedEventId),
      ),
    );

class DoctorView extends StatefulWidget {
  const DoctorView({super.key, required this.store, this.lockedEventId});
  final RecordStore store;
  final String? lockedEventId;

  @override
  State<DoctorView> createState() => _DoctorViewState();
}

class _DoctorViewState extends State<DoctorView> {
  final controller = PageController();
  int page = 0;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Widget paper(List<Widget> children) => Container(
    margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: const Color(0xfffbfbf8),
      borderRadius: BorderRadius.circular(12),
      boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 6)],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final docs =
        store.of('doc').where((d) => d.data['in_pack'] == true).toList()
          ..sort(byDateTime);
    final qs = store
        .of('question')
        .where((q) => q.data['done'] != true)
        .toList();
    final medicines = confirmedVisitMedicines(
      store.of('med'),
      reminders: store.of('reminder'),
    );
    if (widget.lockedEventId != null) {
      final locked = store.byId(widget.lockedEventId!);
      if (locked == null || locked.kind != 'reminder') {
        return const Scaffold(
          body: Center(child: Text('这条日程已删除或无法查看')),
        );
      }
    }
    final prep = buildVisitPrep(
      reminders: store.of('reminder'),
      docs: store.of('doc'),
      visits: store.of('visit'),
      lockedEventId: widget.lockedEventId,
      meds: [
        for (var i = 0; i < medicines.length; i++)
          medicines[i].manual ??
              Record('schedule-med-$i', 'med', {'text': medicines[i].text}, 0),
      ],
      duringVisit: true,
    );
    final next = widget.lockedEventId == null
        ? nextVisit(store.of('reminder'))
        : store.byId(widget.lockedEventId!);
    final pages = <Widget>[
      SingleChildScrollView(
        child: paper([
          const Text(
            '就诊包',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
          Text(
            store.displayName(store.current),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          Text(
            next == null
                ? nextVisitMissing
                : '${weekdayLabel(next.data['date'])} ${clockText(next.data['time'])}'
                      .trim(),
            textAlign: TextAlign.center,
            style: const TextStyle(color: muted),
          ),
          const SizedBox(height: 16),
          const Text(
            '带给医生的报告',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          if (docs.isEmpty)
            const Text('还没有放报告', style: TextStyle(color: muted, height: 1.6)),
          for (final d in docs)
            Text(
              '${monthDay(d.data['date'])}  ${reportTitle(d.data)}',
              style: const TextStyle(fontSize: 18, height: 1.7),
            ),
          const SizedBox(height: 14),
          const Text(
            '想问医生的问题',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          if (qs.isEmpty)
            const Text('还没有问题', style: TextStyle(color: muted, height: 1.6)),
          for (final q in qs)
            Text(
              '${q.data['text']}',
              style: const TextStyle(fontSize: 18, height: 1.7),
            ),
          const SizedBox(height: 14),
          const Text(
            '在用药',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          if (medicines.isEmpty)
            const Text('尚未核对', style: TextStyle(color: muted, height: 1.6)),
          for (final medicine in medicines)
            Text(
              '${medicine.text}${medicine.manual?.data['confirmed_on'] == null ? '' : ' · 核对于 ${monthDay(medicine.manual!.data['confirmed_on'])}'}',
              style: const TextStyle(fontSize: 18, height: 1.7),
            ),
          if (prep.prompts.isNotEmpty) ...[
            const SizedBox(height: 16),
            PrepPromptLines(prep: prep, prompts: prep.prompts),
          ],
        ]),
      ),
      for (final d in docs)
        SingleChildScrollView(
          child: paper([
            Text(
              reportTitle(d.data),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
            ),
            Text(
              '${weekdayLabel(d.data['date'])}  ${reportHospital(d.data)}',
              textAlign: TextAlign.center,
              style: const TextStyle(color: muted),
            ),
            const SizedBox(height: 10),
            if (filesOf(d).isNotEmpty)
              OriginalViewer(store: store, files: filesOf(d), tall: true)
            else ...[
              if ('${d.data['findings'] ?? ''}'.isNotEmpty)
                Text(
                  '${d.data['findings']}',
                  style: const TextStyle(fontSize: 18, height: 1.6),
                ),
              for (final m in itemsOf(d))
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: line)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Text(
                          '${m['name']}',
                          style: const TextStyle(fontSize: 17),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(
                          '${m['value']} ${m['unit'] ?? ''}',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            color: ink,
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(
                          rangeText(m),
                          style: const TextStyle(color: muted),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ]),
        ),
    ];
    return Scaffold(
      backgroundColor: const Color(0xffe9ebee),
      appBar: AppBar(
        backgroundColor: const Color(0xffe9ebee),
        title: Text(
          '${page + 1} / ${pages.length}',
          style: const TextStyle(fontSize: 16),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: PageView(
                controller: controller,
                onPageChanged: (i) => setState(() => page = i),
                children: pages,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: BigButton(
                      '上一页',
                      tone: BigTone.outline,
                      onPressed: page == 0
                          ? null
                          : () => controller.previousPage(
                              duration: const Duration(milliseconds: 250),
                              curve: Curves.easeOut,
                            ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: BigButton(
                      '下一页',
                      tone: BigTone.outline,
                      onPressed: page >= pages.length - 1
                          ? null
                          : () => controller.nextPage(
                              duration: const Duration(milliseconds: 250),
                              curve: Curves.easeOut,
                            ),
                    ),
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

// ───────────────────────── 看病录音 ─────────────────────────

void openRecording(
  BuildContext context,
  RecordStore store, {
  PendingAudio? resume,
}) {
  if (!store.canEdit()) {
    message(context, '你只能看${store.current.name}的资料，不能录音');
    return;
  }
  if (resume != null) {
    Navigator.of(context).push(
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
  showSheet<void>(
    context,
    Builder(
      builder: (s) => SheetFrame(
        title: '看病录音',
        children: [
          RecordingNotice(
            onStart: () {
              Navigator.pop(s);
              Navigator.of(context).push(
                MaterialPageRoute(
                  fullscreenDialog: true,
                  builder: (_) => RecordingPage(store: store),
                ),
              );
            },
          ),
        ],
      ),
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
  String? localPath, remotePath, taskId, visitId;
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
    'title': (title == null || title.isEmpty) ? '看病笔记' : title,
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
        localPath: localPath!,
        memberId: memberId,
        duration: duration,
        marks: _keptMarks,
        remotePath: remotePath,
        taskId: taskId,
        visitId: visitId,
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
      await store.refreshStatus();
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
            BigButton('看完了', tone: BigTone.danger, onPressed: _finish),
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
      appBar: AppBar(title: const Text('看病笔记')),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final v = store.byId(id);
          if (v == null)
            return const Center(
              child: Text('这条笔记已删除', style: TextStyle(color: muted)),
            );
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
                  if (daily) {
                    return TextButton(
                      onPressed: lightPress(() => openJournal(context, store)),
                      child: const Text('去记一笔'),
                    );
                  }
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
                            visitDate: '${v.data['visit_date'] ?? v.data['date'] ?? ''}'.trim().isEmpty
                                ? null
                                : '${v.data['visit_date'] ?? v.data['date']}',
                            startedAt: '${v.data['started_at'] ?? ''}'.trim().isEmpty
                                ? null
                                : '${v.data['started_at']}',
                            timeZone: '${v.data['time_zone'] ?? ''}'.trim().isEmpty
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
  final String? visitId;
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
  final text = humanError(e);
  if (text.contains('网络') || text.contains('中断')) return '网络中断了。录音还在，连上后可以再整理。';
  return '整理没完成。录音还在，可以再试一次。';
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
