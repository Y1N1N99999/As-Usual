import 'package:flutter/material.dart';

import 'domain.dart';
import 'paper.dart';
import 'ui_common.dart';

/// 就诊包里的「帮我准备这次看病」。
///
/// 事实来自已经记下的下次看病、疗程、就诊包里的报告、指标和上次可对照的结果、
/// 最近一次看病笔记里还没做完的事、以及就诊包里的药。不读取随手记里的身体感受，
/// 避免把感受写成严不严重。这里不诊断，也不把生成的句子写进「想问医生的问题」。

const prepSectionTitle = '帮我准备这次看病';
const prepDisclaimer = '只整理已经记下的内容，不做判断。';
const prepThinMessage = '记下的还不多。把下次看病、要带的报告或现在吃的药放进就诊包后，这里会按已有内容整理。不会编看病的内容。';
const prepNeedMoreMessage = '其他还没记下。有报告、药或上次的交代之后，才能按那些内容起草问题。';
const prepDraftHold = '这些还没写进上面的问题。你点了才会加上。';
const prepDraftEmpty = '这些材料还不够起草问题。上面是已经记下的，你可以自己写进想问的。';
const prepDraftFailed = '这次没能起草问题。上面仍是已经记下的内容。';

const recordingNoticeLead = '这段录音是给你自己回去回忆的。';
const recordingNoticeBody =
    '录音前可以先跟医生说一声。录别人说的话，有的情况下需要对方同意。请不要把医生或其他人的录音、转写公开或发到网上，除非对方允许。如常没有替任何人取得同意。';
const recordingNoticeDetail =
    '接下来会请你允许使用麦克风。录音会转成文字并整理成笔记，原始录音私下留给你，可以以后再听，不会在整理后删除。';
const recordingStartLabel = '开始录音';
const recordingDuringHint = '这段只给你自己回听。';
const recordingKeepPrivate =
    '转写和录音只留在这个账号里。邀请的家人若能看这篇笔记，也只能在 App 里看。不要在未经允许时，把医生或其他人的话公开或发到网上。';

const _maxQuestions = 3;
const _maxPrompts = 2;

final _draftForbidden = RegExp(
  r'诊断|严重|建议挂|挂.{0,8}科|哪家医院|推荐.{0,12}医院|你得了|这是癌|恶性|转移|'
  r'停药|停止治疗|减量|加量|换药|改成|调成|不要再吃|别再吃|'
  r'\d+\s*(?:mg|毫克|毫升|ml|μg|ug|片|粒|袋|支|单位)\b|'
  r'每天|每晚|每次|每日|一日|'
  r'一次[0-9一二两三]|'
  r'(?<!第)[0-9一二两三]次',
  caseSensitive: false,
);

final _doseInName = RegExp(r'\d|每天|每次|片|粒|mg|毫克', caseSensitive: false);

class PrepMaterial {
  const PrepMaterial({
    required this.id,
    required this.kind,
    required this.label,
    required this.text,
  });

  final String id;

  /// visit、course、report、note、med。visit 只表示下次看病的日期。
  final String kind;
  final String label;
  final String text;

  Map<String, String> toJson() => {
    'id': id,
    'kind': kind,
    'label': label,
    'text': text,
  };
}

class SourcedLine {
  const SourcedLine({required this.text, required this.sourceIds});

  final String text;
  final List<String> sourceIds;
}

class VisitPrep {
  const VisitPrep({
    required this.materials,
    required this.facts,
    required this.prompts,
    required this.canDraft,
    required this.thin,
    required this.visitSoon,
  });

  final List<PrepMaterial> materials;
  final List<SourcedLine> facts;
  final List<SourcedLine> prompts;
  final bool canDraft;
  final bool thin;
  final bool visitSoon;

  PrepMaterial? materialById(String id) {
    for (final m in materials) {
      if (m.id == id) return m;
    }
    return null;
  }
}

class DraftBatch {
  const DraftBatch({required this.questions, required this.prompts});

  final List<SourcedLine> questions;
  final List<SourcedLine> prompts;

  static const empty = DraftBatch(questions: [], prompts: []);
}

class _Shift {
  const _Shift({
    required this.later,
    required this.earlier,
    required this.laterItem,
    required this.earlierItem,
    required this.score,
  });

  final Record later;
  final Record earlier;
  final Json laterItem;
  final Json earlierItem;
  final double score;
}

/// 今天或明天要看病。过了日期、或还早于明天，都不算“马上要看”。
bool visitIsSoon(Record? next, String today) {
  if (next == null) return false;
  final away = dayDiff(today, '${next.data['date']}');
  return away != null && away >= 0 && away <= 1;
}

VisitPrep buildVisitPrep({
  required List<Record> reminders,
  required List<Record> docs,
  required List<Record> visits,
  required List<Record> meds,
  String? today,
  bool duringVisit = false,
}) {
  final dayText = today ?? newDay();
  final materials = <PrepMaterial>[];
  final facts = <SourcedLine>[];
  var n = 0;
  String nid() => 'm${++n}';

  final next = nextVisit(reminders);
  final soon = visitIsSoon(next, dayText);
  if (next != null) {
    final id = nid();
    final when =
        '${weekdayLabel(next.data['date'])} ${clockText(next.data['time'])}'
            .trim();
    final place = '${next.data['place'] ?? next.data['hospital'] ?? ''}'.trim();
    final text = place.isEmpty ? '下次看病是 $when。' : '下次看病是 $when，$place。';
    materials.add(
      PrepMaterial(id: id, kind: 'visit', label: '下次看病', text: text),
    );
    facts.add(SourcedLine(text: text, sourceIds: [id]));
  }

  final courseNames = courseGroups(reminders).keys.toList()..sort();
  for (final name in courseNames.take(2)) {
    final items = courseGroups(reminders)[name]!;
    final id = nid();
    final text = _courseText(name, items);
    materials.add(
      PrepMaterial(id: id, kind: 'course', label: '日程里的疗程「$name」', text: text),
    );
    facts.add(SourcedLine(text: text, sourceIds: [id]));
  }

  final pack = docs.where((d) => d.data['in_pack'] == true).toList()
    ..sort(byDateTime);
  final shifts = _indicatorShifts(pack, docs).take(4);
  for (final shift in shifts) {
    final id = nid();
    final text = _shiftText(shift);
    final label =
        '${monthDay(shift.later.data['date'])} ${reportTitle(shift.later.data)}，对照 ${monthDay(shift.earlier.data['date'])} ${reportTitle(shift.earlier.data)}';
    materials.add(
      PrepMaterial(id: id, kind: 'report', label: label, text: text),
    );
    facts.add(SourcedLine(text: text, sourceIds: [id]));
  }

  final note = _latestVisit(visits);
  final noteLine = note == null ? null : _noteLine(note, reminders);
  if (note != null && noteLine != null) {
    final id = nid();
    final title = '${note.data['title'] ?? ''}'.trim();
    final label =
        '${monthDay(note.data['date'])} 看病笔记${title.isEmpty || title == '看病笔记' ? '' : '「$title」'}';
    materials.add(
      PrepMaterial(id: id, kind: 'note', label: label, text: noteLine),
    );
    facts.add(SourcedLine(text: noteLine, sourceIds: [id]));
  }

  final medRows = meds
      .where((m) => '${m.data['text'] ?? ''}'.trim().isNotEmpty)
      .take(4)
      .toList();
  if (medRows.isNotEmpty) {
    final ids = <String>[];
    final shown = <String>[];
    for (final med in medRows) {
      final raw = '${med.data['text']}'.trim();
      final id = nid();
      ids.add(id);
      shown.add(raw);
      materials.add(
        PrepMaterial(
          id: id,
          kind: 'med',
          label: _medLabel(raw),
          text: _medForModel(raw),
        ),
      );
    }
    facts.add(SourcedLine(text: '现在记下的药：${shown.join('；')}。', sourceIds: ids));
  }

  final reportIds = <String>[];
  final reportNames = <String>[];
  for (final doc in pack.take(4)) {
    final id = nid();
    final name = '${monthDay(doc.data['date'])} ${reportTitle(doc.data)}'
        .trim();
    reportIds.add(id);
    reportNames.add(name);
    materials.add(
      PrepMaterial(
        id: id,
        kind: 'report',
        label: '就诊包里的报告',
        text: '要带的报告：$name。',
      ),
    );
  }
  if (reportNames.isNotEmpty) {
    final extra = pack.length - reportNames.length;
    final tail = extra > 0 ? '，还有 $extra 份。' : '。';
    facts.add(
      SourcedLine(
        text: '要带的报告：${reportNames.join('、')}$tail',
        sourceIds: reportIds,
      ),
    );
  }

  final prompts = <SourcedLine>[];
  if (soon || duringVisit) {
    final medIds = [
      for (final m in materials)
        if (m.kind == 'med') m.id,
    ];
    if (medIds.isNotEmpty) {
      prompts.add(
        SourcedLine(text: '可以问医生：记下的药怎么吃吗？剂量是什么意思吗？', sourceIds: medIds),
      );
    }
    final noteIds = [
      for (final m in materials)
        if (m.kind == 'note') m.id,
    ];
    if (noteIds.isNotEmpty) {
      prompts.add(
        SourcedLine(text: '可以问医生：上次记下的交代，还要不要做？', sourceIds: noteIds),
      );
    }
  }

  final canDraft = materials.any((m) => m.kind != 'visit');
  return VisitPrep(
    materials: materials,
    facts: facts,
    prompts: prompts,
    canDraft: canDraft,
    thin: materials.isEmpty,
    visitSoon: soon,
  );
}

/// 模型起草的句子必须能对上材料里的 id。对不上、或写出剂量和诊断口吻的，丢掉。
bool draftTextAllowed(String text) {
  final t = text.trim();
  if (t.isEmpty || t.runes.length > 80) return false;
  if (!t.contains('？') && !t.contains('?')) return false;
  if (t.contains('准备清单')) return false;
  if (_draftForbidden.hasMatch(t)) return false;
  return true;
}

DraftBatch filterDrafts(dynamic raw, List<PrepMaterial> materials) {
  if (raw is! Map) return DraftBatch.empty;
  final byId = {for (final m in materials) m.id: m};
  final questions = _takeLines(
    raw['questions'],
    byId,
    max: _maxQuestions,
    prompt: false,
  );
  final prompts = _takeLines(
    raw['prompts'],
    byId,
    max: _maxPrompts,
    prompt: true,
  ).where((p) => !questions.any((q) => q.text == p.text)).toList();
  return DraftBatch(questions: questions, prompts: prompts);
}

String sourceLabels(VisitPrep prep, List<String> ids) {
  final labels = <String>[];
  for (final id in ids) {
    final label = prep.materialById(id)?.label;
    if (label == null || label.isEmpty || labels.contains(label)) continue;
    labels.add(label);
  }
  return labels.isEmpty ? '已记下的内容' : labels.join('、');
}

List<SourcedLine> _takeLines(
  dynamic raw,
  Map<String, PrepMaterial> byId, {
  required int max,
  required bool prompt,
}) {
  if (raw is! List) return const [];
  final out = <SourcedLine>[];
  final seen = <String>{};
  for (final item in raw) {
    if (out.length >= max) break;
    if (item is! Map) continue;
    final text = '${item['text'] ?? ''}'.trim();
    if (!draftTextAllowed(text) || !seen.add(text)) continue;
    final sources = item['sources'];
    if (sources is! List || sources.isEmpty) continue;
    final ids = <String>[];
    var known = true;
    for (final source in sources) {
      final id = '$source'.trim();
      final material = byId[id];
      if (material == null) {
        known = false;
        break;
      }
      if (!ids.contains(id)) ids.add(id);
    }
    if (!known || ids.isEmpty) continue;
    final kinds = [for (final id in ids) byId[id]!.kind];
    if (prompt) {
      if (!kinds.any((k) => k == 'med' || k == 'note')) continue;
    } else if (!kinds.any((k) => k != 'visit')) {
      continue;
    }
    out.add(SourcedLine(text: text, sourceIds: ids));
  }
  return out;
}

String _courseText(String name, List<Record> items) {
  final done = items.where(courseDone).length;
  final total = items.length;
  final index = items.indexWhere((r) => !courseDone(r));
  if (index < 0) return '$name：已做 $done 次，共 $total 次。';
  final next = items[index];
  return '$name：已做 $done 次，共 $total 次。下次是第 ${index + 1} 次，${monthDay(next.data['date'])}。';
}

Record? _latestVisit(List<Record> visits) {
  if (visits.isEmpty) return null;
  final sorted = [...visits]..sort(byDateTime);
  return sorted.last;
}

String? _noteLine(Record visit, List<Record> reminders) {
  final todos = <String>[];
  final rawTodos = visit.data['todos'];
  if (rawTodos is List) {
    for (final raw in rawTodos) {
      if (raw is! Map) continue;
      final todo = Map<String, dynamic>.from(raw);
      if (todo['daily'] == true) continue;
      final text = '${todo['text'] ?? ''}'.trim();
      if (text.isEmpty) continue;
      final reminder = findReminder(todo, reminders);
      if (reminder != null && isDone(reminder)) continue;
      if (todos.length < 4) todos.add(text);
    }
  }
  final care = <String>[];
  final sum = visit.data['sum'];
  if (sum is Map) {
    final rawCare = sum['care'];
    if (rawCare is List) {
      for (final item in rawCare) {
        final text = '$item'.trim();
        if (text.isEmpty || care.contains(text)) continue;
        if (care.length < 4) care.add(text);
      }
    }
  }
  if (todos.isEmpty && care.isEmpty) return null;
  final parts = <String>[
    if (todos.isNotEmpty) '还没做完：${todos.join('；')}',
    if (care.isNotEmpty) '记下要注意：${care.join('；')}',
  ];
  return '${parts.join('。')}。';
}

String _medLabel(String text) {
  final cut = text.split(RegExp(r'[，,。；;\n]')).first.trim();
  if (cut.isEmpty || cut.runes.length > 12 || _doseInName.hasMatch(cut)) {
    return '就诊包里记下的药';
  }
  return '就诊包里的「$cut」';
}

/// 交给模型的用药材料不带剂量和用法，避免它把用法写进问句。
String _medForModel(String text) {
  final cut = text.split(RegExp(r'[，,。；;\n]')).first.trim();
  if (cut.isEmpty || _doseInName.hasMatch(cut)) {
    return '就诊包里有一条用药记录。具体怎么吃、剂量是什么意思，只能问医生。';
  }
  return '就诊包里记下了「$cut」。具体怎么吃、剂量是什么意思，只能问医生。';
}

List<_Shift> _indicatorShifts(List<Record> pack, List<Record> docs) {
  final packLabs =
      pack
          .where((d) => labCategories.contains('${d.data['category']}'))
          .toList()
        ..sort(byDateTime);
  final used = <String>{};
  final out = <_Shift>[];
  for (final doc in packLabs.reversed) {
    final date = '${doc.data['date']}';
    if (date.isEmpty) continue;
    for (final item in itemsOf(doc)) {
      final key = metricKey(item);
      if ('${item['name'] ?? ''}'.trim().isEmpty) continue;
      if (!used.add(key)) continue;
      final prev = _previousItem(docs, doc, key, date);
      if (prev == null || !_worthComparing(prev.$2, item)) continue;
      final delta = _absDelta(prev.$2, item);
      final flagged = itemFlag(item).isNotEmpty ? 1000.0 : 0.0;
      out.add(
        _Shift(
          later: doc,
          earlier: prev.$1,
          laterItem: item,
          earlierItem: prev.$2,
          score: flagged + (delta ?? 0),
        ),
      );
    }
  }
  out.sort((a, b) => b.score.compareTo(a.score));
  return out;
}

(Record, Json)? _previousItem(
  List<Record> docs,
  Record current,
  String key,
  String date,
) {
  Record? bestDoc;
  Json? bestItem;
  for (final other in docs) {
    if (other.id == current.id) continue;
    if (!labCategories.contains('${other.data['category']}')) continue;
    final otherDate = '${other.data['date']}';
    if (otherDate.isEmpty || otherDate.compareTo(date) >= 0) continue;
    if (bestDoc != null && otherDate.compareTo('${bestDoc.data['date']}') < 0) {
      continue;
    }
    for (final item in itemsOf(other)) {
      if (metricKey(item) != key) continue;
      bestDoc = other;
      bestItem = item;
      break;
    }
  }
  if (bestDoc == null || bestItem == null) return null;
  return (bestDoc, bestItem);
}

bool _worthComparing(Json earlier, Json later) {
  final a = numeric(earlier['value']);
  final b = numeric(later['value']);
  if (a != null && b != null && a != b) return true;
  final fa = itemFlag(earlier);
  final fb = itemFlag(later);
  if (fa != fb && (fa.isNotEmpty || fb.isNotEmpty)) return true;
  if (a == null &&
      b == null &&
      '${earlier['value'] ?? ''}'.trim().isNotEmpty &&
      '${earlier['value']}'.trim() != '${later['value']}'.trim()) {
    return true;
  }
  return false;
}

double? _absDelta(Json earlier, Json later) {
  final a = numeric(earlier['value']);
  final b = numeric(later['value']);
  if (a == null || b == null) return null;
  return (b - a).abs();
}

String _shiftText(_Shift shift) {
  final name = metricName(shift.laterItem);
  final laterUnit = '${shift.laterItem['unit'] ?? ''}'.trim();
  final earlierUnit = '${shift.earlierItem['unit'] ?? ''}'.trim();
  final laterValue =
      '${monthDay(shift.later.data['date'])} ${shift.laterItem['value']}${laterUnit.isEmpty ? '' : ' $laterUnit'}';
  final earlierValue =
      '${monthDay(shift.earlier.data['date'])} ${shift.earlierItem['value']}${earlierUnit.isEmpty ? '' : ' $earlierUnit'}';
  final extra = [
    _deltaPhrase(shift.earlierItem, shift.laterItem),
    _rangePhrase(shift.laterItem),
  ].where((s) => s.isNotEmpty).join('，');
  final body = extra.isEmpty
      ? '$laterValue，$earlierValue'
      : '$laterValue，$earlierValue，$extra';
  return '$name：$body。';
}

String _deltaPhrase(Json earlier, Json later) {
  final a = numeric(earlier['value']);
  final b = numeric(later['value']);
  if (a == null || b == null || a == b) return '';
  final unit = '${later['unit'] ?? ''}'.trim();
  final unitText = unit.isEmpty ? '' : ' $unit';
  final diff = _numText((b - a).abs());
  return b > a ? '比上次高了 $diff$unitText' : '比上次低了 $diff$unitText';
}

String _rangePhrase(Json item) {
  switch (itemFlag(item)) {
    case '↑':
      return '这次高于参考范围';
    case '↓':
      return '这次低于参考范围';
    case '+':
      return '这次不是阴性';
  }
  final (lo, hi) = boundsOf(item);
  if (lo != null || hi != null) return '这次在参考范围内';
  return '';
}

String _numText(double v) {
  if (v == v.roundToDouble()) return v.toInt().toString();
  final s = v < 10 ? v.toStringAsFixed(2) : v.toStringAsFixed(1);
  return s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
}

class RecordingNotice extends StatelessWidget {
  const RecordingNotice({super.key, required this.onStart});

  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          recordingNoticeLead,
          style: TextStyle(fontSize: 18, height: 1.7),
        ),
        const SizedBox(height: 6),
        const Text(
          recordingNoticeBody,
          style: TextStyle(color: muted, height: 1.6),
        ),
        const SizedBox(height: 6),
        const Text(
          recordingNoticeDetail,
          style: TextStyle(color: muted, height: 1.6),
        ),
        BigButton(recordingStartLabel, onPressed: onStart),
      ],
    );
  }
}

class VisitPrepPanel extends StatelessWidget {
  const VisitPrepPanel({
    super.key,
    required this.prep,
    required this.questionDrafts,
    required this.modelPrompts,
    required this.drafting,
    required this.draftMessage,
    required this.canEdit,
    required this.onDraft,
    required this.onAdd,
  });

  final VisitPrep prep;
  final List<SourcedLine> questionDrafts;
  final List<SourcedLine> modelPrompts;
  final bool drafting;
  final String? draftMessage;
  final bool canEdit;
  final VoidCallback? onDraft;
  final ValueChanged<String>? onAdd;

  @override
  Widget build(BuildContext context) {
    final prompts = modelPrompts.isNotEmpty ? modelPrompts : prep.prompts;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            prepSectionTitle,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: paperInk,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            prepDisclaimer,
            style: TextStyle(color: paperMuted, fontSize: 13, height: 1.5),
          ),
          const SizedBox(height: 10),
          if (prep.thin)
            const Text(
              prepThinMessage,
              style: TextStyle(color: paperInk, fontSize: 15, height: 1.6),
            )
          else
            for (final fact in prep.facts) ...[
              Text(
                fact.text,
                style: const TextStyle(
                  fontSize: 16,
                  height: 1.5,
                  color: paperInk,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '来自${sourceLabels(prep, fact.sourceIds)}',
                style: const TextStyle(
                  color: paperMuted,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 10),
            ],
          if (!prep.thin && !prep.canDraft)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                prepNeedMoreMessage,
                style: TextStyle(color: paperMuted, fontSize: 13, height: 1.5),
              ),
            ),
          for (final prompt in prompts) ...[
            Text(
              prompt.text,
              style: const TextStyle(
                color: prepFaint,
                fontSize: 15,
                height: 1.55,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '来自${sourceLabels(prep, prompt.sourceIds)}',
              style: const TextStyle(
                color: paperMuted,
                fontSize: 12,
                height: 1.4,
              ),
            ),
            if (canEdit && onAdd != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => onAdd!(prompt.text),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 0),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('加进想问的', style: TextStyle(color: pine)),
                ),
              ),
            const SizedBox(height: 8),
          ],
          if (canEdit && prep.canDraft)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: drafting ? null : onDraft,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 0),
                ),
                child: Text(
                  drafting ? '正在起草…' : '帮我起草问题',
                  style: const TextStyle(
                    color: pine,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          if (draftMessage != null) ...[
            const SizedBox(height: 4),
            Text(
              draftMessage!,
              style: const TextStyle(
                color: paperMuted,
                fontSize: 13,
                height: 1.5,
              ),
            ),
          ],
          if (questionDrafts.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text(
              prepDraftHold,
              style: TextStyle(color: paperMuted, fontSize: 13, height: 1.5),
            ),
            const SizedBox(height: 8),
            for (final q in questionDrafts) ...[
              Text(
                q.text,
                style: const TextStyle(
                  fontSize: 16,
                  height: 1.5,
                  color: paperInk,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '来自${sourceLabels(prep, q.sourceIds)}',
                style: const TextStyle(
                  color: paperMuted,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
              if (canEdit && onAdd != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => onAdd!(q.text),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 0),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('加进想问的', style: TextStyle(color: pine)),
                  ),
                ),
              const SizedBox(height: 8),
            ],
          ],
        ],
      ),
    );
  }
}

/// 给医生看的第一页底部。只放轻提示，不放起草。
class PrepPromptLines extends StatelessWidget {
  const PrepPromptLines({super.key, required this.prep, required this.prompts});

  final VisitPrep prep;
  final List<SourcedLine> prompts;

  @override
  Widget build(BuildContext context) {
    if (prompts.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final prompt in prompts) ...[
          Text(
            prompt.text,
            style: const TextStyle(
              color: prepFaint,
              fontSize: 15,
              height: 1.55,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '来自${sourceLabels(prep, prompt.sourceIds)}',
            style: const TextStyle(
              color: paperMuted,
              fontSize: 12,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}
