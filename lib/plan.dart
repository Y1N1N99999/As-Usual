import 'package:flutter/material.dart';

import 'domain.dart';
import 'notifications.dart';
import 'schedule_form.dart';
import 'store.dart';
import 'today.dart';
import 'ui_common.dart';
import 'v6.dart';

class PlanTab extends StatefulWidget {
  const PlanTab({
    super.key,
    required this.store,
    this.lockedEventId,
    this.noticeError,
    this.focusDate,
  });
  final RecordStore store;
  final String? lockedEventId;
  final String? noticeError;
  final String? focusDate;

  @override
  State<PlanTab> createState() => _PlanTabState();
}

class _PlanTabState extends State<PlanTab> {
  bool all = false;
  late DateTime selected = DateTime.tryParse(widget.focusDate ?? '') ??
      DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);

  @override
  void didUpdateWidget(covariant PlanTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusDate != null && widget.focusDate != oldWidget.focusDate) {
      selected = DateTime.tryParse(widget.focusDate!) ?? selected;
    }
    _lockToEvent();
  }

  @override
  void initState() {
    super.initState();
    _lockToEvent();
  }

  void _lockToEvent() {
    final id = widget.lockedEventId;
    if (id == null) return;
    final event = widget.store.byId(id);
    final parsed = DateTime.tryParse('${event?.data['date'] ?? ''}');
    if (parsed != null) selected = parsed;
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    if (widget.noticeError != null) {
      return JournalScaffold(
        child: Center(child: Text(widget.noticeError!)),
      );
    }
    if (widget.lockedEventId != null &&
        widget.store.byId(widget.lockedEventId!) == null) {
      return const JournalScaffold(
        child: Center(child: Text('这条日程已删除或无法查看')),
      );
    }
    final showAll = all && store.isFamily;
    final list = showAll ? store.ofVisible('reminder') : store.of('reminder');
    final focused = day(selected);
    final dayList = list.where((r) => '${r.data['date']}' == focused).toList();
    final lateList = overdue(list),
        next = upcoming(list).where((r) => '${r.data['date']}' != focused);
    final months = <String, List<Record>>{};
    for (final r in next) {
      months.putIfAbsent('${r.data['date']}'.substring(0, 7), () => []).add(r);
    }
    Widget row(Record r) => ReminderRow(
      store: store,
      r: r,
      who: showAll ? store.memberById(r.memberId) : null,
      highlighted: r.id == widget.lockedEventId,
    );
    return JournalScaffold(
      child: SoftArrive(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 36),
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
            title: showAll ? '全家日程' : '日程',
            profileLabel: archiveLabel(
              self: store.current.isSelf && store.current.owner == store.uid,
              name: store.displayName(store.current),
            ),
            onProfile: () => openArchiveMenu(context, store),
          ),
          SizedBox(
            height: v6DateTop(
              MediaQuery.sizeOf(context).height,
              textScale: v6TextScale(context),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    children: [
                      Text(
                        '${selected.month}月${selected.day}日',
                        style: const TextStyle(fontSize: 18, color: v6Ink),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        v6Weekday(selected),
                        style: const TextStyle(fontSize: 15, color: v6Sub),
                      ),
                    ],
                  ),
                ),
              ),
              if (store.isFamily)
                TextButton(
                  onPressed: () => setState(() {
                    all = !all;
                    store.familyOverview = all && store.isFamily;
                  }),
                  child: Text(
                    showAll ? '只看当前档案' : '全家',
                    style: const TextStyle(color: v6Action),
                  ),
                ),
              if (!showAll && store.canEdit())
                TextButton(
                  onPressed: lightPress(() => openPlanEditor(context, store)),
                  child: const Text(
                    '加日程',
                    style: TextStyle(fontSize: 15, color: v6Action),
                  ),
                ),
            ],
          ),
          SizedBox(
            height: v6WeekTop(
              MediaQuery.sizeOf(context).height,
              textScale: v6TextScale(context),
            ),
          ),
          V6WeekStrip(
            selected: selected,
            onSelect: (value) => setState(() => selected = value),
          ),
          const SizedBox(height: 16),
          if (!showAll)
            for (final e in courseGroups(list).entries)
              CourseProgress(name: e.key, items: e.value),
          if (lateList.isNotEmpty) ...[
            const SectionLabel('过了日期还没勾的', color: rose),
            Group(children: [for (final r in lateList) row(r)]),
          ],
          if (dayList.where((r) => !isDone(r)).isEmpty)
            const EmptyMark(text: '这一天暂无待办。')
          else
            Group(
              children: [
                for (final r in dayList.where((r) => !isDone(r))) row(r),
              ],
            ),
          if (next.isNotEmpty)
            const SectionLabel('之后的安排'),
          for (final e in months.entries) ...[
            SectionLabel(
              '${int.parse(e.key.substring(5, 7))}月${e.key.substring(0, 4) != '${DateTime.now().year}' ? ' ${e.key.substring(0, 4)}' : ''}',
            ),
            Group(children: [for (final r in e.value) row(r)]),
          ],
          if (!showAll)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: lightPress(
                  () => pushPage<void>(
                    context,
                    '做完的',
                    (c) => ListenableBuilder(
                      listenable: store,
                      builder: (c, _) {
                        final done = store
                            .of('reminder')
                            .where(isDone)
                            .toList();
                        return ListView(
                          padding: const EdgeInsets.all(18),
                          children: [
                            if (done.isEmpty) const EmptyMark(text: '还没有'),
                            if (done.isNotEmpty)
                              Group(
                                children: [
                                  for (final r in done)
                                    ReminderRow(store: store, r: r),
                                ],
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
                child: const Text(
                  '看做完的',
                  style: TextStyle(fontSize: 15, color: v6Action),
                ),
              ),
            ),
        ],
      ),
          ),
        ),
      ),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  '$name进度',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  '已做 $done 次 · 待确认 ${coursePendingCount(items)} 次 · 待进行 ${courseUpcomingCount(items)} 次',
                  textAlign: TextAlign.end,
                  style: const TextStyle(color: muted),
                ),
              ),
            ],
          ),
          if (showTrack) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                for (var i = 0; i < items.length; i++)
                  Expanded(
                    child: Column(
                      children: [
                        SizedBox(
                          height: 22,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Container(
                                      height: 2,
                                      color: i == 0
                                          ? Colors.transparent
                                          : (courseDone(items[i]) || i == next
                                                ? teal
                                                : line),
                                    ),
                                  ),
                                  Expanded(
                                    child: Container(
                                      height: 2,
                                      color: i == items.length - 1
                                          ? Colors.transparent
                                          : (courseDone(items[i + 1]) ||
                                                    i + 1 == next
                                                ? teal
                                                : line),
                                    ),
                                  ),
                                ],
                              ),
                              Container(
                                width: 20,
                                height: 20,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: courseDone(items[i])
                                      ? teal
                                      : Colors.white,
                                  border: Border.all(
                                    color: courseDone(items[i]) || i == next
                                        ? teal
                                        : line,
                                    width: 2,
                                  ),
                                  boxShadow: i == next
                                      ? const [
                                          BoxShadow(
                                            color: tealSoft,
                                            spreadRadius: 4,
                                          ),
                                        ]
                                      : null,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${i + 1}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          _short('${items[i].data['date']}'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
          if (next >= 0)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                '下次：${weekdayLabel(items[next].data['date'])} ${clockText(items[next].data['time'])}',
                style: const TextStyle(color: muted),
              ),
            ),
        ],
      ),
    );
  }

  String _short(String d) {
    final p = DateTime.tryParse(d);
    return p == null ? '' : '${p.month}/${p.day}';
  }
}

class ReminderRow extends StatelessWidget {
  const ReminderRow({
    super.key,
    required this.store,
    required this.r,
    this.who,
    this.highlighted = false,
  });
  final RecordStore store;
  final Record r;

  /// 全家日程里显示这条是谁的。
  final Member? who;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final date = DateTime.tryParse('${r.data['date']}') ?? DateTime.now();
    final n = daysFromToday(r.data['date']) ?? 0;
    final isLate = !courseDone(r) && !courseMissed(r) && n < 0;
    final note = '${r.data['note'] ?? ''}'.trim();
    final place = '${r.data['place'] ?? ''}'.trim();
    final minutes = r.data['minutes'] is num
        ? (r.data['minutes'] as num).toInt()
        : int.tryParse('${r.data['minutes'] ?? ''}') ?? 0;
    final slots = medSlotsOf(r.data['slots']);
    final clock = slots.length > 1
        ? slots.map((slot) => clockText(slot.time)).join('、')
        : (clockText(r.data['time']).isEmpty
              ? '全天'
              : clockText(r.data['time']));
    final when = [
      if (courseMissed(r))
        '未去'
      else if (isLate)
        '已过日期'
      else if (!isDone(r) && n <= 2)
        daysText(n),
      clock,
      if (place.isNotEmpty) place,
      if (minutes > 0) durationLabel(minutes),
      if (note.isNotEmpty) note,
    ].join('，');
    final tile = Tile(
      leading: DateBlock(date),
      title: who == null
          ? '${r.data['title']}'
          : '${who!.name}：${r.data['title']}',
      subtitle: when,
      subtitleColor: isLate ? rose : null,
      onTap: () async {
        if (who != null) {
          await store.setCurrent(r.memberId);
          if (context.mounted) message(context, '现在看的是：${who!.name}');
          return;
        }
        if (store.canEdit(r.memberId)) {
          if (slots.length > 1) {
            _editSlots(context, store, r, slots);
          } else {
            openPlanEditor(context, store, old: r);
          }
        }
      },
      trailing: slots.length > 1
          ? Text(
              '已确认 ${slotDoneCount(r)}/${slots.length}',
              style: const TextStyle(color: muted, fontSize: 13),
            )
          : CheckCircle(
              checked: isDone(r),
              label: isDone(r) ? '改回没做' : '做完了',
              onTap: () async {
                if (!store.canEdit(r.memberId)) {
                  message(context, '你只能看，不能改');
                  return;
                }
                try {
                  await store.save('reminder', {
                    ...r.data,
                    'done': !isDone(r),
                  }, old: r);
                  if (context.mounted) {
                    message(context, isDone(r) ? '改回没做' : '做完了，真棒');
                  }
                } catch (e) {
                  if (context.mounted) message(context, humanError(e));
                }
              },
            ),
    );
    if (!highlighted && !(isLate && store.canEdit(r.memberId))) return tile;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            border: highlighted
                ? const Border(left: BorderSide(color: Color(0xFF944625), width: 3))
                : null,
          ),
          child: tile,
        ),
        if (isLate && store.canEdit(r.memberId))
          Padding(
            padding: const EdgeInsets.only(left: 8, bottom: 8),
            child: Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: () async {
                    await store.save('reminder', {
                      ...r.data,
                      'done': true,
                      'outcome': 'done',
                    }, old: r);
                  },
                  child: const Text('已完成'),
                ),
                TextButton(
                  onPressed: () async {
                    await store.save('reminder', {
                      ...r.data,
                      'done': false,
                      'outcome': 'missed',
                    }, old: r);
                  },
                  child: const Text('未去'),
                ),
                TextButton(
                  onPressed: () => openPlanEditor(context, store, old: r),
                  child: const Text('改期'),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

Future<void> _editSlots(
  BuildContext context,
  RecordStore store,
  Record r,
  List<MedSlot> slots,
) async {
  await showSheet<void>(
    context,
    SheetFrame(
      title: '${r.data['title']}',
      children: [
        for (final slot in slots)
          ListTile(
            title: Text(clockText(slot.time)),
            trailing: Text(slotDone(r, slotIdOf(r, slot)) ? '已确认' : '未确认'),
            onTap: () async {
              final id = slotIdOf(r, slot);
              final map = <String, dynamic>{
                ...?(r.data['slot_done'] as Map?)?.map(
                  (k, v) => MapEntry('$k', v),
                ),
              };
              map[id] = map[id] != true;
              final allDone = slots.every(
                (s) =>
                    (s.time == slot.time ? map[id] == true : slotDone(r, slotIdOf(r, s))),
              );
              try {
                await store.save('reminder', {
                  ...r.data,
                  'slot_done': map,
                  'done': allDone,
                }, old: r);
                if (context.mounted) Navigator.pop(context);
              } catch (e) {
                if (context.mounted) message(context, humanError(e));
              }
            },
          ),
        BigButton(
          '改时间和药',
          tone: BigTone.outline,
          onPressed: () {
            Navigator.pop(context);
            openPlanEditor(context, store, old: r);
          },
        ),
      ],
    ),
  );
}

/// 加日程或改日程。新建单条时返回新记录的 id（用于看病笔记关联）。
Future<String?> openPlanEditor(
  BuildContext context,
  RecordStore store, {
  Record? old,
  Json? preset,
}) => showSheet<String>(
  context,
  PlanEditor(store: store, old: old, preset: preset),
);

class PlanEditor extends StatefulWidget {
  const PlanEditor({super.key, required this.store, this.old, this.preset});
  final RecordStore store;
  final Record? old;
  final Json? preset;

  @override
  State<PlanEditor> createState() => _PlanEditorState();
}

class _PlanEditorState extends State<PlanEditor> {
  var templates = <ScheduleTemplate>[];
  var templatesDirty = false;

  @override
  void initState() {
    super.initState();
    widget.store
        .loadScheduleTemplates()
        .then((value) {
          if (!mounted || templatesDirty) return;
          setState(() => templates = value);
        })
        .catchError((_) {});
  }

  Future<void> save(ScheduleInput input) async {
    final previous = <String, dynamic>{...?widget.preset, ...?widget.old?.data};
    final rows = scheduleCopies(input, previous);
    String? id;
    if (widget.old == null && input.repeat) {
      await widget.store.insertMany('reminder', rows);
    } else {
      id = await widget.store.save('reminder', rows.first, old: widget.old);
    }
    if (!mounted) return;
    if (isClinicVisit(Record('new', 'reminder', rows.first, 0))) {
      await promptClinicNotifications(context);
      await notifications.sync(widget.store.remindersForThisPhone);
    }
    if (!mounted) return;
    message(context, '日程保存好了');
    Navigator.pop(context, id);
  }

  Future<void> persistTemplates(List<ScheduleTemplate> next) async {
    templatesDirty = true;
    await widget.store.saveScheduleTemplates(next);
    if (mounted) setState(() => templates = next);
  }

  @override
  Widget build(BuildContext context) {
    return ScheduleEditorBody(
      initial: <String, dynamic>{...?widget.preset, ...?widget.old?.data},
      editing: widget.old != null,
      templates: templates,
      onSave: save,
      onDelete: widget.old == null
          ? null
          : () => widget.store.delete(widget.old!),
      onTemplates: persistTemplates,
    );
  }
}
