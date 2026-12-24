import 'dart:math' as math;

import 'package:cross_file/cross_file.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart' as share_plus;
import 'account_data.dart';
import 'docs.dart';
import 'local_audio.dart';
import 'domain.dart';
import 'family.dart';
import 'journal.dart';
import 'notifications.dart';
import 'plan.dart';
import 'pro.dart';
import 'store.dart';
import 'ui_common.dart';
import 'v6.dart';
import 'visit_pack.dart';

class TodayTab extends StatefulWidget {
  const TodayTab({
    super.key,
    required this.store,
    required this.onReschedule,
    this.headingKey,
    this.onOpenPlan,
    this.onOpenVisit,
  });
  final RecordStore store;
  final Future<void> Function() onReschedule;
  final Key? headingKey;
  final void Function({String? date})? onOpenPlan;
  final VoidCallback? onOpenVisit;

  @override
  State<TodayTab> createState() => _TodayTabState();
}

class _TodayTabState extends State<TodayTab> {
  late DateTime selected = dateOnly(DateTime.now());
  final _idleContentKey = GlobalKey();
  double? _idleContentHeight;
  Size? _idleLayoutSize;
  double? _idleLayoutScale;

  void _schedule() {
    final store = widget.store;
    if (!store.canEdit()) {
      message(context, '你只能看${store.current.name}的资料，不能添加。可以先在顶部切换到自己。');
      return;
    }
    openPlanEditor(context, store);
  }

  bool _isFollowUp(Record r) {
    final title = '${r.data['title'] ?? ''}';
    return r.data['type'] == '复查' ||
        r.data['type'] == '检查' ||
        RegExp('门诊|复诊|复查').hasMatch(title);
  }

  List<Record> _dayItems(List<Record> reminders, String date) {
    final list =
        reminders
            .where((r) => '${r.data['date']}' == date && !isDone(r))
            .toList()
          ..sort((a, b) {
            final t = '${a.data['time']}'.compareTo('${b.data['time']}');
            return t != 0 ? t : a.id.compareTo(b.id);
          });
    return list;
  }

  Record? _nextPlan(List<Record> reminders, String date) {
    final future =
        reminders
            .where((r) => !isDone(r) && '${r.data['date']}'.compareTo(date) > 0)
            .toList()
          ..sort(byDateTime);
    if (future.isEmpty) return null;
    final firstDay = '${future.first.data['date']}';
    final same = future.where((r) => '${r.data['date']}' == firstDay);
    return same.where(_isFollowUp).firstOrNull ?? same.first;
  }

  Future<void> _openProfile() =>
      openArchiveMenu(context, widget.store, onReschedule: widget.onReschedule);

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final side = v6Side(MediaQuery.sizeOf(context).width);
    final date = day(selected);
    final today = newDay();
    final reminders = store.of('reminder');
    final items = _dayItems(reminders, date);
    final upcomingPlan = items.isEmpty ? _nextPlan(reminders, date) : null;
    final idle = items.isEmpty && upcomingPlan == null && !store.loading;
    final notes = store.of('note').toList()..sort(byDateTime);
    final latestNote = notes.isEmpty ? null : notes.last;
    final labs = store
        .of('doc')
        .where((d) => d.data['category'] == '血常规')
        .length;
    final size = MediaQuery.sizeOf(context);
    final scale = v6TextScale(context);
    final navPad = v6NavReserve(context);
    final mastTop = v6MastTop(size.height, textScale: scale);
    final topGap = items.isNotEmpty
        ? v6AgendaTop(size.height, count: items.length, textScale: scale)
        : upcomingPlan != null
        ? v6CountdownTop(size.height, textScale: scale)
        : v6EmptyTop(size.height, idle: idle, textScale: scale);
    final header = <Widget>[
      V6Mast(
        profileLabel: archiveLabel(
          self: store.current.isSelf && store.current.owner == store.uid,
          name: store.displayName(store.current),
        ),
        onProfile: _openProfile,
      ),
      SizedBox(height: v6DateTop(size.height, textScale: scale)),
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
                    style: const TextStyle(
                      fontFamily: v6Sans,
                      fontSize: 18,
                      color: v6Ink,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    v6Weekday(selected),
                    style: const TextStyle(
                      fontFamily: v6Sans,
                      fontSize: 15,
                      color: v6Sub,
                    ),
                  ),
                ],
              ),
            ),
          ),
          TextButton(
            onPressed: () => widget.onOpenPlan?.call(date: date),
            style: TextButton.styleFrom(
              foregroundColor: v6Sub,
              padding: const EdgeInsets.fromLTRB(12, 8, 2, 8),
            ),
            child: const Row(
              children: [
                Text('日程', style: TextStyle(color: v6Sub, fontSize: 15)),
                SizedBox(width: 4),
                V6Chevron(),
              ],
            ),
          ),
        ],
      ),
      SizedBox(height: v6WeekTop(size.height, textScale: scale)),
      V6WeekStrip(
        selected: selected,
        onSelect: (day) => setState(() => selected = day),
      ),
      SizedBox(height: topGap),
      if (store.loading)
        const Text('正在同步', style: TextStyle(color: v6Sub))
      else if (store.error != null)
        Text(store.error!, style: const TextStyle(color: v6Alert))
      else if (items.isNotEmpty) ...[
        for (final r in items.take(3))
          _AgendaRow(
            reminder: r,
            onTap: () =>
                store.canEdit() ? openPlanEditor(context, store, old: r) : null,
          ),
        if (items.length > 3)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => widget.onOpenPlan?.call(date: date),
              style: TextButton.styleFrom(
                foregroundColor: v6Sub,
                padding: const EdgeInsets.fromLTRB(0, 8, 12, 8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '还有 ${items.length - 3} 项',
                    style: const TextStyle(color: v6Sub, fontSize: 13),
                  ),
                  const SizedBox(width: 4),
                  const V6Chevron(),
                ],
              ),
            ),
          ),
      ] else if (upcomingPlan != null)
        _CountdownBlock(
          selected: selected,
          today: today,
          plan: upcomingPlan,
          followUp: _isFollowUp(upcomingPlan),
          onOpen: () => store.canEdit()
              ? openPlanEditor(context, store, old: upcomingPlan)
              : null,
          onAdd: _schedule,
        )
      else
        Row(
          children: [
            Expanded(
              child: Text(
                date == today
                    ? (reminders.any(
                            (r) => '${r.data['date']}' == date && isDone(r),
                          )
                          ? '今天的安排已完成'
                          : '今天没有安排')
                    : '当天没有安排',
                style: const TextStyle(
                  color: v6Sub,
                  fontSize: 15,
                  letterSpacing: 0.7,
                ),
              ),
            ),
            TextButton(
              onPressed: _schedule,
              child: const Text(
                '加日程',
                style: TextStyle(color: v6Action, fontSize: 15),
              ),
            ),
          ],
        ),
    ];
    final lower = <Widget>[
      SizedBox(
        height: v6ListTop(size.height, idle: idle, textScale: scale),
      ),
      Row(
        children: [
          Expanded(
            child: TextButton(
              onPressed: () => openJournal(context, store),
              child: const Text(
                '写随记',
                style: TextStyle(
                  fontSize: 15,
                  letterSpacing: 1.6,
                  color: v6Ink,
                ),
              ),
            ),
          ),
          Container(width: 1, height: 22, color: const Color(0x455A3F1F)),
          Expanded(
            child: TextButton(
              onPressed: () {
                widget.onOpenVisit?.call();
              },
              child: const Text(
                '想问医生',
                style: TextStyle(
                  fontSize: 15,
                  letterSpacing: 1.6,
                  color: v6Ink,
                ),
              ),
            ),
          ),
        ],
      ),
      const Divider(color: v6Line, height: 1),
      _LinkRow(
        title: '血检对比',
        subtitle: labs == 0 ? '暂无' : '近${labs > 3 ? 3 : labs}次血常规',
        onTap: () => Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => ComparePage(store: store))),
      ),
      const Divider(color: v6Line, height: 1),
      _LinkRow(
        title: '给医生看',
        subtitle: '先核对范围',
        onTap: () {
          final open = openVisitPackPage;
          if (open != null) {
            open(context, store);
          } else {
            widget.onOpenVisit?.call();
          }
        },
      ),
      if (latestNote != null)
        Padding(
          padding: EdgeInsets.only(
            top: scale > 1.25
                ? 8
                : size.height >= 851
                ? 16
                : 10,
          ),
          child: InkWell(
            onTap: () => openJournal(context, store, old: latestNote),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  const Text(
                    '最近随记',
                    style: TextStyle(
                      fontSize: 13,
                      color: v6NoteLabel,
                      letterSpacing: 0.3,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '${latestNote.data['text'] ?? ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15, color: v6Ink),
                    ),
                  ),
                ],
              ),
            ),
          ),
        )
      else
        const SizedBox(height: 12),
    ];
    return JournalScaffold(
      child: RefreshIndicator(
        onRefresh: store.refresh,
        child: idle
            ? LayoutBuilder(
                builder: (context, box) {
                  final layoutSize = Size(box.maxWidth, box.maxHeight);
                  if (_idleLayoutSize != layoutSize ||
                      _idleLayoutScale != scale) {
                    _idleLayoutSize = layoutSize;
                    _idleLayoutScale = scale;
                    _idleContentHeight = null;
                  }
                  final gap = v6IdleFlowerGap(size.height);
                  final contentH = _idleContentHeight;
                  final needed = contentH == null
                      ? null
                      : mastTop + contentH + 8;
                  // 空间不够时先缩小花，再让上半区滚动，避免「最近随记」被花盖住。
                  final flowerH = needed == null
                      ? math.min(
                          box.maxWidth * 0.42,
                          math.max(navPad, box.maxHeight * 0.28),
                        )
                      : math.max(
                          0.0,
                          math.min(
                            box.maxWidth * 0.69 + gap,
                            box.maxHeight - needed - gap,
                          ),
                        );
                  final listH = math.max(0.0, box.maxHeight - flowerH);
                  final listBottom = flowerH < navPad ? navPad + 8 : 8.0;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    final measured =
                        _idleContentKey.currentContext?.size?.height;
                    if (!mounted || measured == null) return;
                    if (_idleContentHeight == null ||
                        (measured - _idleContentHeight!).abs() > 0.5) {
                      setState(() => _idleContentHeight = measured);
                    }
                  });
                  return Column(
                    children: [
                      SizedBox(
                        height: listH,
                        child: ClipRect(
                          child: ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: EdgeInsets.fromLTRB(
                              side,
                              mastTop,
                              side,
                              listBottom,
                            ),
                            children: [
                              KeyedSubtree(
                                key: _idleContentKey,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [...header, ...lower],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      SizedBox(
                        height: flowerH,
                        child: const ClipRect(child: HalfFlowerBloom()),
                      ),
                    ],
                  );
                },
              )
            : Padding(
                padding: EdgeInsets.fromLTRB(side, mastTop, side, navPad),
                child: Column(
                  children: [
                    Expanded(
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: header,
                      ),
                    ),
                    ...lower,
                  ],
                ),
              ),
      ),
    );
  }
}

class _AgendaRow extends StatelessWidget {
  const _AgendaRow({required this.reminder, required this.onTap});
  final Record reminder;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final note = [
      '${reminder.data['place'] ?? ''}'.trim(),
      '${reminder.data['note'] ?? ''}'.trim(),
    ].where((s) => s.isNotEmpty).join(' · ');
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 66,
              child: Text(
                clockText(reminder.data['time']).isEmpty
                    ? '${reminder.data['time'] ?? ''}'
                    : '${reminder.data['time']}',
                style: const TextStyle(fontSize: 16, color: v6Ink),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${reminder.data['title']}',
                    style: const TextStyle(fontSize: 15, color: v6Ink),
                  ),
                  if (note.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(
                        children: [
                          Container(width: 2, height: 14, color: v6Mark),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              note,
                              style: const TextStyle(
                                fontSize: 13,
                                color: v6Sub,
                              ),
                            ),
                          ),
                        ],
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

class _CountdownBlock extends StatelessWidget {
  const _CountdownBlock({
    required this.selected,
    required this.today,
    required this.plan,
    required this.followUp,
    required this.onOpen,
    required this.onAdd,
  });
  final DateTime selected;
  final String today;
  final Record plan;
  final bool followUp;
  final VoidCallback onOpen;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final days = dayDiff(day(selected), '${plan.data['date']}') ?? 0;
    final viewingToday = day(selected) == today;
    final title = followUp ? '复查' : '${plan.data['title']}';
    final headline = days == 1 && viewingToday
        ? '明天$title'
        : followUp
        ? '距复查还有 '
        : '$title · $days 天后';
    final place = '${plan.data['place'] ?? ''}'.trim();
    final note = '${plan.data['note'] ?? ''}'.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: onOpen,
                child: followUp && !(days == 1 && viewingToday)
                    ? Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: headline,
                              style: const TextStyle(
                                fontSize: 19,
                                letterSpacing: 0.8,
                                color: v6Ink,
                              ),
                            ),
                            TextSpan(
                              text: '$days',
                              style: const TextStyle(
                                fontSize: 24,
                                color: v6Ink,
                              ),
                            ),
                            const TextSpan(
                              text: ' 天',
                              style: TextStyle(fontSize: 19, color: v6Ink),
                            ),
                          ],
                        ),
                      )
                    : Text(
                        headline,
                        style: const TextStyle(fontSize: 19, color: v6Ink),
                      ),
              ),
            ),
            TextButton(
              onPressed: onAdd,
              child: const Text('加日程', style: TextStyle(color: v6Action)),
            ),
          ],
        ),
        InkWell(
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${monthDay(plan.data['date'])}  ${plan.data['time'] ?? ''}  ${plan.data['title']}${place.isEmpty ? '' : '  $place'}',
                    style: const TextStyle(fontSize: 15, color: v6Ink),
                  ),
                ),
                const V6Chevron(),
              ],
            ),
          ),
        ),
        if (note.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                Container(width: 2, height: 14, color: v6Mark),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    note,
                    style: const TextStyle(fontSize: 13, color: v6Sub),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: SizedBox(
        height: 56,
        child: Row(
          children: [
            Text(title, style: const TextStyle(fontSize: 15, color: v6Ink)),
            const Spacer(),
            Text(subtitle, style: const TextStyle(fontSize: 13, color: v6Sub)),
            const SizedBox(width: 8),
            const V6Chevron(),
          ],
        ),
      ),
    );
  }
}

/// 还没有报告时的主卡片。自己用「先拍一张报告」，其他家人用「给妈妈拍一张报告」。
class FirstReportHero extends StatelessWidget {
  const FirstReportHero({
    super.key,
    required this.self,
    required this.name,
    required this.onShoot,
    required this.onSchedule,
  });
  final bool self;
  final String name;
  final VoidCallback onShoot;
  final VoidCallback onSchedule;

  @override
  Widget build(BuildContext context) {
    return _PinePanel(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${firstReportTitle(self: self, name: name)}\n$firstReportSecondLine',
              style: const TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w600,
                height: 1.4,
                color: ink,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              firstReportSubtitle,
              style: const TextStyle(fontSize: 15.5, height: 1.6, color: muted),
            ),
            _TealHeroButton(
              label: firstReportButton(self: self, name: name),
              filled: true,
              onPressed: onShoot,
            ),
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: InkWell(
                onTap: onSchedule,
                child: const Text(
                  firstReportScheduleLink,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: teal,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    decoration: TextDecoration.underline,
                    decorationColor: teal,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 已有报告、还没有任何日程时，顺着最近一份报告往下走。
class LatestReportHero extends StatelessWidget {
  const LatestReportHero({
    super.key,
    required this.title,
    required this.body,
    required this.onSchedule,
    required this.onOpen,
  });
  final String title, body;
  final VoidCallback onSchedule, onOpen;

  @override
  Widget build(BuildContext context) {
    return _PinePanel(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: ivory.withValues(alpha: .78),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Text(
                  '最近一份报告',
                  style: TextStyle(
                    color: teal,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              title,
              style: const TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w600,
                height: 1.4,
                color: ink,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              body,
              style: const TextStyle(fontSize: 15.5, height: 1.6, color: muted),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(
                children: [
                  Expanded(
                    child: _TealHeroButton(
                      label: '记下复查时间',
                      filled: true,
                      onPressed: onSchedule,
                      topGap: false,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _TealHeroButton(
                      label: '看这份报告',
                      filled: false,
                      onPressed: onOpen,
                      topGap: false,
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

class _TealHeroButton extends StatelessWidget {
  const _TealHeroButton({
    required this.label,
    required this.filled,
    required this.onPressed,
    this.topGap = true,
  });
  final String label;
  final bool filled;
  final VoidCallback onPressed;
  final bool topGap;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
    );
    final inherited = DefaultTextStyle.of(context).style;
    final style = FilledButton.styleFrom(
      backgroundColor: filled ? teal : ivory,
      foregroundColor: filled ? Colors.white : teal,
      minimumSize: const Size.fromHeight(54),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
      shape: shape,
      side: BorderSide.none,
      textStyle: TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w700,
        fontFamily: inherited.fontFamily,
        fontFamilyFallback: [
          ...?inherited.fontFamilyFallback,
          'Noto Sans SC',
          'PingFang SC',
        ],
      ),
    );
    return Padding(
      padding: EdgeInsets.only(top: topGap ? 12 : 0),
      child: FilledButton(
        onPressed: lightPress(onPressed),
        style: style,
        child: Text(label, textAlign: TextAlign.center),
      ),
    );
  }
}

class _PinePanel extends StatelessWidget {
  const _PinePanel({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          boxShadow: const [
            BoxShadow(
              color: Color(0x244A3428),
              blurRadius: 32,
              offset: Offset(0, 16),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(24),
          clipBehavior: Clip.antiAlias,
          child: Ink(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xffFBF6EF),
                  Color(0xffF6E3D4),
                  Color(0xffE7F1EA),
                ],
                stops: [0, 0.62, 1],
              ),
            ),
            child: InkWell(
              child: Stack(
                children: [
                  const Positioned(
                    right: -36,
                    top: -48,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(0x33F6DDD0),
                        ),
                        child: SizedBox(width: 160, height: 160),
                      ),
                    ),
                  ),
                  child,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> openArchiveMenu(
  BuildContext context,
  RecordStore store, {
  Future<void> Function()? onReschedule,
}) {
  return showSheet<void>(
    context,
    SheetFrame(
      title: '我的档案',
      children: [
        for (final m in store.visibleMembers)
          ListTile(
            title: Text(store.displayName(m)),
            trailing: m.id == store.current.id
                ? const Icon(Icons.check, color: teal)
                : null,
            onTap: () async {
              await store.setCurrent(m.id);
              if (context.mounted) Navigator.pop(context);
            },
          ),
        ListTile(
          title: const Text('家人管理'),
          onTap: () {
            Navigator.pop(context);
            Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => MembersPage(store: store)),
            );
          },
        ),
        ListTile(
          title: const Text('设置'),
          onTap: () {
            Navigator.pop(context);
            openSettings(context, store, onReschedule ?? () async {});
          },
        ),
      ],
    ),
  );
}

void openSettings(
  BuildContext context,
  RecordStore store,
  Future<void> Function() reschedule,
) {
  showSheet<void>(
    context,
    Builder(
      builder: (c) => SheetFrame(
        title: '设置',
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Row(
              children: [
                const Text('家庭版', style: TextStyle(fontSize: 17)),
                if (store.isFamily)
                  const Tag('已开通', color: teal, background: tealSoft),
              ],
            ),
            subtitle: Text(
              store.isFamily && store.status.until != null
                  ? '全家共用，有效期至 ${store.status.until!.year}年${store.status.until!.month}月${store.status.until!.day}日'
                  : '免费版，开通后可以替家人管、一起看、整理理赔',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.pop(c);
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => FamilyPlanPage(store: store)),
              );
            },
          ),
          const Divider(color: line),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Row(
              children: [
                const Text('管理家人', style: TextStyle(fontSize: 17)),
                if (!store.isFamily) const Tag('家庭版'),
              ],
            ),
            subtitle: Text(store.visibleMembers.map((m) => m.name).join('、')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.pop(c);
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => MembersPage(store: store)),
              );
            },
          ),
          const Divider(color: line),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Row(
              children: [
                const Text('家人一起看', style: TextStyle(fontSize: 17)),
                if (!store.isFamily) const Tag('家庭版'),
              ],
            ),
            subtitle: const Text('让不在身边的家人也能看到、帮忙管；也在这里输入家人发来的邀请码'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.pop(c);
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => SharePage(store: store)),
              );
            },
          ),
          const Divider(color: line),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('我们的承诺', style: TextStyle(fontSize: 17)),
            subtitle: const Text('资料只属于你，不卖、不给、不放广告'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.pop(c);
              Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const PromisePage()));
            },
          ),
          const Divider(color: line),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('开启日程提醒', style: TextStyle(fontSize: 17)),
            subtitle: Text(
              notifications.ready ? '到时间手机会提醒你' : '通知没有准备好，请重启 App',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              if (!notifications.ready) return;
              final ok = await notifications.request();
              var extra = '';
              if (ok) {
                final exact = await notifications.exactAlarmsAllowed();
                if (exact == false && c.mounted) {
                  final go = await confirm(
                    c,
                    '准点提醒',
                    '手机可能会把提醒往后推。允许“闹钟和提醒”后，看病提醒会尽量准点。不允也可以，提醒仍会响，只是可能晚一点。',
                    ok: '去允许',
                  );
                  if (go) {
                    final granted = await notifications.requestExactAlarms();
                    extra = granted ? '，会尽量准点响' : '。没有准点权限时，提醒可能晚一点';
                  } else {
                    extra = '。没有准点权限时，提醒可能晚一点';
                  }
                }
              }
              await reschedule();
              if (c.mounted)
                message(c, ok ? '提醒已开启$extra' : '请到手机设置里允许“如常”发送通知');
            },
          ),
          const Divider(color: line),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('删除全部报告原件', style: TextStyle(fontSize: 17)),
            subtitle: const Text('照片和 PDF 会从云端删除，识别出的文字和数字保留'),
            onTap: () async {
              final stats = store.ownedOriginalStats();
              final names = [
                for (final m in store.members.where((m) => m.owner == store.uid))
                  store.displayName(m),
              ].join('、');
              if (!await confirm(
                c,
                '删除全部报告原件？',
                '将处理自管档案：$names。共 ${stats.files} 件原件。照片和 PDF 会从云端删除，不能恢复。识别出的文字和数字会保留。受邀档案不会改动。',
                ok: '删除',
              ))
                return;
              try {
                final result = await store.deleteAllOriginals();
                if (c.mounted) {
                  message(
                    c,
                    '已删除 ${result.deleted} 件 · 失败 ${result.failed} 件 · 待同步 ${result.pending} 件',
                  );
                }
              } catch (e) {
                if (c.mounted) message(c, humanError(e));
              }
            },
          ),
          const Divider(color: line),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('导出全部资料', style: TextStyle(fontSize: 17)),
            subtitle: const Text('报告、笔记、录音、原件和这台手机上的日程模板'),
            onTap: () async {
              if (!await confirm(
                c,
                '导出全部资料？',
                '会准备一份文件，包含这个账号里的报告、笔记、录音和原件。录音和转写里可能有别人的话，请不要在未经允许时公开或发到网上。',
                ok: '导出',
              )) {
                return;
              }
              try {
                var bundle = await exportAccountBundle(store);
                if (!c.mounted) return;
                while (bundle.failed.isNotEmpty) {
                  final retry = await confirm(
                    c,
                    '已备好 ${bundle.got}/${bundle.expected} 件，${bundle.failed.length} 件未完成',
                    '${bundle.failed.join('\n')}\n可先补取失败项，或仅分享已备好的文件。',
                    ok: '补取失败项',
                  );
                  if (retry) {
                    bundle = await exportAccountBundle(
                      store,
                      onlyKeys: bundle.failedKeys.toSet(),
                      previous: bundle,
                    );
                    if (!c.mounted) return;
                    continue;
                  }
                  final sharePartial = await confirm(
                    c,
                    '仅分享已备好的 ${bundle.got} 件？',
                    '这不是完整备份。',
                    ok: '仅分享已备好的文件',
                  );
                  if (!sharePartial) {
                    await cleanupExportFolder(bundle.folder);
                    return;
                  }
                  break;
                }
                await share_plus.Share.shareXFiles([
                  for (final file in bundle.files) XFile(file.path),
                ]);
                await cleanupExportFolder(bundle.folder);
              } catch (e) {
                if (c.mounted) message(c, humanError(e));
              }
            },
          ),
          const Divider(color: line),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              '删除账号和全部资料',
              style: TextStyle(fontSize: 17, color: rose),
            ),
            subtitle: const Text('删除记录、原件、录音、家人、共享和订单，然后退出。不能恢复。'),
            onTap: () async {
              if (!await confirm(
                c,
                '删除账号？',
                '这个账号里的报告、笔记、录音、家人、共享和订单会从云端删除，这台手机上的录音和日程模板也会删掉。不能恢复。',
                ok: '删除账号',
              )) {
                return;
              }
              try {
                await notifications.clear();
                await deleteAccountAndLocal(store);
                if (c.mounted) Navigator.pop(c);
              } catch (e) {
                if (c.mounted) message(c, humanError(e));
              }
            },
          ),
          const Divider(color: line),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              '退出登录',
              style: TextStyle(fontSize: 17, color: rose),
            ),
            onTap: () async {
              final uid = store.client.auth.currentUser?.id ?? '';
              await notifications.clear();
              if (uid.isNotEmpty) await wipeLocalAccount(uid);
              await store.client.auth.signOut();
              if (c.mounted) Navigator.pop(c);
            },
          ),
          const SizedBox(height: 12),
          Text(
            '${store.client.auth.currentUser?.email ?? ''}\n这里只帮你整理和提醒，不替代医生的判断。',
            style: const TextStyle(color: muted, fontSize: 13, height: 1.6),
          ),
        ],
      ),
    ),
  );
}
