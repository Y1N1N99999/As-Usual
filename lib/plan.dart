import 'dart:async';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import 'domain.dart';
import 'notifications.dart';
import 'schedule_form.dart';
import 'store.dart';
import 'rc_theme.dart';
import 'ui_common.dart';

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
    final date = DateTime.tryParse('${r.data['date']}') ?? appNow();
    final n = daysFromToday(r.data['date']) ?? 0;
    final isLate =
        !courseDone(r) && !courseMissed(r) && reminderIsPastDay(r);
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
    final width = MediaQuery.sizeOf(context).width;
    final narrow = rcNarrow(width);
    final side = slots.length > 1
        ? Text(
            '已确认 ${slotDoneCount(r)}/${slots.length}',
            style: rcRowMetaStyle(width),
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
          );
    final tile = InkWell(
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
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 89),
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  SizedBox(
                    width: 66,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: DateBlock(date),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        left: narrow ? 14 : 20,
                        right: 15 + (narrow ? 16 : 27),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            who == null
                                ? agendaTitle(r)
                                : '${who!.name}：${agendaTitle(r)}',
                            style: rcRowTitleStyle(width),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            when,
                            style: rcRowMetaStyle(width).copyWith(
                              color: isLate ? rose : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(
                    width: 15,
                    child: Icon(Icons.chevron_right, size: 14, color: rcMuted),
                  ),
                ],
              ),
            ),
            Positioned(
              top: 7,
              right: narrow ? 16 : 27,
              child: side,
            ),
            const Positioned(
              left: 84,
              right: 0,
              bottom: 0,
              child: ColoredBox(
                color: rcDivision,
                child: SizedBox(height: 0.6, width: double.infinity),
              ),
            ),
          ],
        ),
      ),
    );
    if (!highlighted && !(isLate && store.canEdit(r.memberId))) return tile;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            border: highlighted
                ? const Border(
                    left: BorderSide(color: rcRed, width: 3),
                  )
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
      title: agendaTitle(r),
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
                (s) => (s.time == slot.time
                    ? map[id] == true
                    : slotDone(r, slotIdOf(r, s))),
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
  late final String memberId = widget.old?.memberId ?? widget.store.current.id;
  var templates = <ScheduleTemplate>[];
  var templatesDirty = false;
  List<String>? _repeatIds;

  @override
  void initState() {
    super.initState();
    widget.store
        .loadScheduleTemplates(memberId)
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
      _repeatIds ??= [for (final _ in rows) const Uuid().v4()];
      if (_repeatIds!.length != rows.length) {
        _repeatIds = [for (final _ in rows) const Uuid().v4()];
      }
      await widget.store.insertMany(
        'reminder',
        rows,
        memberId: memberId,
        ids: _repeatIds,
      );
    } else {
      id = await widget.store.save(
        'reminder',
        rows.first,
        memberId: memberId,
        old: widget.old,
      );
    }
    if (!mounted) return;
    final host = Navigator.of(context).overlay!.context;
    message(context, '日程已保存');
    Navigator.pop(context, id);
    if (isClinicVisit(Record('new', 'reminder', rows.first, 0))) {
      final store = widget.store;
      unawaited(
        promptClinicNotifications(host)
            .then((changed) async {
              if (changed && host.mounted && store.hasListenersForReminders)
                await notifications.sync(store.remindersForThisPhone);
            })
            .catchError((_) {}),
      );
    }
  }

  Future<void> persistTemplates(List<ScheduleTemplate> next) async {
    templatesDirty = true;
    await widget.store.saveScheduleTemplates(next, memberId);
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
