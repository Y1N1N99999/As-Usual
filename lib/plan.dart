import 'package:flutter/material.dart';
import 'domain.dart';
import 'family.dart';
import 'notifications.dart';
import 'store.dart';
import 'ui_common.dart';

class PlanTab extends StatefulWidget {
  const PlanTab({super.key, required this.store});
  final RecordStore store;

  @override
  State<PlanTab> createState() => _PlanTabState();
}

class _PlanTabState extends State<PlanTab> {
  bool all = false;

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final showAll = all && store.isFamily;
    final list = showAll ? store.ofVisible('reminder') : store.of('reminder');
    final lateList = overdue(list), next = upcoming(list);
    final months = <String, List<Record>>{};
    for (final r in next) {
      months.putIfAbsent('${r.data['date']}'.substring(0, 7), () => []).add(r);
    }
    Widget row(Record r) => ReminderRow(store: store, r: r, who: showAll ? store.memberById(r.memberId) : null);
    return RefreshIndicator(
      onRefresh: store.refresh,
      child: ListView(padding: const EdgeInsets.fromLTRB(18, 8, 18, 110), children: [
        MemberBar(store: store, allSelected: showAll, onAll: () => setState(() => all = !all)),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: Text(showAll ? '全家日程' : '日程', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold))),
          if (!showAll && store.canEdit())
            TextButton.icon(onPressed: () => openPlanEditor(context, store), icon: const Icon(Icons.add), label: const Text('加日程', style: TextStyle(fontSize: 16))),
        ]),
        if (showAll) const Text('一家人的安排排在一起，每条前面标着是谁的。', style: TextStyle(color: muted)),
        const SizedBox(height: 12),
        if (!showAll)
          for (final e in courseGroups(list).entries) CourseProgress(name: e.key, items: e.value),
        if (lateList.isNotEmpty) ...[
          const SectionLabel('过了日期还没勾的', color: rose),
          Group(children: [for (final r in lateList) row(r)]),
        ],
        if (next.isEmpty) const Padding(padding: EdgeInsets.all(32), child: Text('接下来没有安排', textAlign: TextAlign.center, style: TextStyle(color: muted))),
        for (final e in months.entries) ...[
          SectionLabel('${int.parse(e.key.substring(5, 7))}月${e.key.substring(0, 4) != '${DateTime.now().year}' ? ' ${e.key.substring(0, 4)}' : ''}'),
          Group(children: [for (final r in e.value) row(r)]),
        ],
        if (!showAll)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => pushPage<void>(context, '做完的', (c) => ListenableBuilder(
                    listenable: store,
                    builder: (c, _) {
                      final done = store.of('reminder').where(isDone).toList();
                      return ListView(padding: const EdgeInsets.all(18), children: [
                        if (done.isEmpty) const Padding(padding: EdgeInsets.all(32), child: Text('还没有', textAlign: TextAlign.center, style: TextStyle(color: muted))),
                        if (done.isNotEmpty) Group(children: [for (final r in done) ReminderRow(store: store, r: r)]),
                      ]);
                    },
                  )),
              child: const Text('看做完的', style: TextStyle(fontSize: 16)),
            ),
          ),
      ]),
    );
  }
}

/// 疗程进度：比如康复理疗、透析、化疗，做到第几次。
class CourseProgress extends StatelessWidget {
  const CourseProgress({super.key, required this.name, required this.items});
  final String name;
  final List<Record> items;

  @override
  Widget build(BuildContext context) {
    final done = items.where(courseDone).length;
    final next = items.indexWhere((r) => !courseDone(r));
    final showTrack = items.length <= 10;
    return CardBox(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('$name进度', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600))),
          Text('已做 $done 次，共 ${items.length} 次', style: const TextStyle(color: muted)),
        ]),
        if (showTrack) ...[
          const SizedBox(height: 14),
          Row(children: [
            for (var i = 0; i < items.length; i++)
              Expanded(
                child: Column(children: [
                  SizedBox(
                    height: 22,
                    child: Stack(alignment: Alignment.center, children: [
                      Row(children: [
                        Expanded(child: Container(height: 2, color: i == 0 ? Colors.transparent : (courseDone(items[i]) || i == next ? teal : line))),
                        Expanded(child: Container(height: 2, color: i == items.length - 1 ? Colors.transparent : (courseDone(items[i + 1]) || i + 1 == next ? teal : line))),
                      ]),
                      Container(
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: courseDone(items[i]) ? teal : Colors.white,
                          border: Border.all(color: courseDone(items[i]) || i == next ? teal : line, width: 2),
                          boxShadow: i == next ? const [BoxShadow(color: tealSoft, spreadRadius: 4)] : null,
                        ),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 4),
                  Text('${i + 1}', style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(_short('${items[i].data['date']}'), style: const TextStyle(color: muted, fontSize: 12)),
                ]),
              ),
          ]),
        ],
        if (next >= 0)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text('下次：${weekdayLabel(items[next].data['date'])} ${clockText(items[next].data['time'])}', style: const TextStyle(color: muted)),
          ),
      ]),
    );
  }

  String _short(String d) {
    final p = DateTime.tryParse(d);
    return p == null ? '' : '${p.month}/${p.day}';
  }
}

class ReminderRow extends StatelessWidget {
  const ReminderRow({super.key, required this.store, required this.r, this.who});
  final RecordStore store;
  final Record r;

  /// 全家日程里显示这条是谁的。
  final Member? who;

  @override
  Widget build(BuildContext context) {
    final date = DateTime.tryParse('${r.data['date']}') ?? DateTime.now();
    final n = daysFromToday(r.data['date']) ?? 0;
    final isLate = !isDone(r) && n < 0;
    final note = '${r.data['note'] ?? ''}'.trim();
    final when = [
      if (isLate) '已过日期' else if (!isDone(r) && n <= 2) daysText(n),
      clockText(r.data['time']).isEmpty ? '全天' : clockText(r.data['time']),
      if (note.isNotEmpty) note,
    ].join('，');
    return Tile(
      leading: DateBlock(date),
      title: who == null ? '${r.data['title']}' : '${who!.name}：${r.data['title']}',
      subtitle: when,
      subtitleColor: isLate ? rose : null,
      onTap: () async {
        if (who != null) {
          await store.setCurrent(r.memberId);
          if (context.mounted) message(context, '现在看的是：${who!.name}');
          return;
        }
        if (store.canEdit(r.memberId)) openPlanEditor(context, store, old: r);
      },
      trailing: CheckCircle(
        checked: isDone(r),
        label: isDone(r) ? '改回没做' : '做完了',
        onTap: () async {
          if (!store.canEdit(r.memberId)) {
            message(context, '你只能看，不能改');
            return;
          }
          try {
            await store.save('reminder', {...r.data, 'done': !isDone(r)}, old: r);
            if (context.mounted) message(context, isDone(r) ? '改回没做' : '做完了，真棒');
          } catch (e) {
            if (context.mounted) message(context, humanError(e));
          }
        },
      ),
    );
  }
}

/// 加日程或改日程。新建单条时返回新记录的 id（用于看病笔记关联）。
Future<String?> openPlanEditor(BuildContext context, RecordStore store, {Record? old, Json? preset}) =>
    showSheet<String>(context, PlanEditor(store: store, old: old, preset: preset));

class PlanEditor extends StatefulWidget {
  const PlanEditor({super.key, required this.store, this.old, this.preset});
  final RecordStore store;
  final Record? old;
  final Json? preset;

  @override
  State<PlanEditor> createState() => _PlanEditorState();
}

class _PlanEditorState extends State<PlanEditor> {
  late final Json v = {...?widget.preset, ...?widget.old?.data};
  late String type = reminderTypes.contains(v['type']) ? '${v['type']}' : '复查';
  late final title = TextEditingController(text: '${v['title'] ?? ''}');
  late final note = TextEditingController(text: '${v['note'] ?? ''}');
  late String date = '${v['date'] ?? day(DateTime.now().add(const Duration(days: 1)))}';
  late String time = '${v['time'] ?? '09:00'}';
  bool repeat = false, busy = false;
  final every = TextEditingController(text: '7'), count = TextEditingController(text: '8');
  final course = TextEditingController();

  @override
  void dispose() {
    for (final c in [title, note, every, count, course]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    if (title.text.trim().isEmpty) {
      message(context, '写几个字说明是什么事');
      return;
    }
    final base = <String, dynamic>{...v, 'type': type, 'title': title.text.trim(), 'date': date, 'time': time, 'note': note.text.trim(), 'done': v['done'] ?? false};
    setState(() => busy = true);
    try {
      String? id;
      if (widget.old == null && repeat) {
        final ev = int.tryParse(every.text) ?? 0, n = int.tryParse(count.text) ?? 0;
        final dates = batchDates(DateTime.parse(date), ev, n);
        await widget.store.insertMany('reminder', [
          for (var i = 0; i < dates.length; i++)
            {
              ...base,
              if (course.text.trim().isNotEmpty) 'course': course.text.trim(),
              'date': day(dates[i]),
              'title': dates.length > 1 ? '${base['title']}（第${i + 1}次）' : base['title'],
            },
        ]);
      } else {
        id = await widget.store.save('reminder', base, old: widget.old);
      }
      if (mounted && isClinicVisit(Record('new', 'reminder', base, 0))) {
        await promptClinicNotifications(context);
        await notifications.sync(widget.store.remindersForThisPhone);
      }
      if (mounted) {
        message(context, '日程保存好了');
        Navigator.pop(context, id);
      }
    } on ArgumentError {
      if (mounted) message(context, '请填好间隔天数（大于 0）和次数（1 到 24）');
    } catch (e) {
      if (mounted) message(context, humanError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = DateTime.tryParse(date) ?? DateTime.now();
    return EditorFrame(
      title: widget.old == null ? '加日程' : '改日程',
      busy: busy,
      onSave: save,
      deleteLabel: '删除这个日程',
      onDelete: widget.old == null ? null : () => widget.store.delete(widget.old!),
      children: [
        const Text('是什么事', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final t in reminderTypes)
            ChoiceChip(label: Text(t, style: const TextStyle(fontSize: 16)), selected: type == t, onSelected: (_) => setState(() => type = t)),
        ]),
        const SizedBox(height: 16),
        TextField(controller: title, decoration: InputDecoration(labelText: '写几个字', hintText: '例如 B超复查')),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(54)),
              icon: const Icon(Icons.calendar_month),
              label: Text(weekdayLabel(date), style: const TextStyle(fontSize: 16)),
              onPressed: () async {
                final p = await showDatePicker(context: context, initialDate: d, firstDate: DateTime(2000), lastDate: DateTime(2100));
                if (p != null) setState(() => date = day(p));
              },
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(54)),
              icon: const Icon(Icons.schedule),
              label: Text(clockText(time).isEmpty ? '选时间' : clockText(time), style: const TextStyle(fontSize: 16)),
              onPressed: () async {
                final parts = time.split(':');
                final p = await showTimePicker(context: context, initialTime: TimeOfDay(hour: int.tryParse(parts.first) ?? 9, minute: parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0));
                if (p != null) setState(() => time = '${p.hour.toString().padLeft(2, '0')}:${p.minute.toString().padLeft(2, '0')}');
              },
            ),
          ),
        ]),
        const SizedBox(height: 12),
        TextField(controller: note, decoration: InputDecoration(labelText: '要带什么、要注意什么（可以不填）')),
        if (widget.old == null) ...[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('这是一个疗程，要重复好几次'),
            subtitle: const Text('比如康复理疗、透析、化疗、放疗'),
            value: repeat,
            onChanged: (x) => setState(() => repeat = x),
          ),
          if (repeat) ...[
            TextField(controller: course, decoration: const InputDecoration(labelText: '疗程叫什么（会显示进度）', hintText: '例如 康复理疗')),
            const SizedBox(height: 10),
          ],
          if (repeat)
            Row(children: [
              Expanded(child: TextField(controller: every, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: '每隔几天'))),
              const SizedBox(width: 10),
              Expanded(child: TextField(controller: count, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: '一共几次'))),
            ]),
        ],
      ],
    );
  }
}
