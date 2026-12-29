import 'package:cross_file/cross_file.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart' as share_plus;
import 'account_data.dart';
import 'local_audio.dart';
import 'domain.dart';
import 'family.dart';
import 'notifications.dart';
import 'plan.dart';
import 'pro.dart';
import 'store.dart';
import 'ui_common.dart';
import 'v6.dart';

class TodayTab extends StatefulWidget {
  const TodayTab({
    super.key,
    required this.store,
    required this.onReschedule,
    this.headingKey,
    this.lockedEventId,
    this.noticeError,
    this.onDateChanged,
  });
  final RecordStore store;
  final Future<void> Function() onReschedule;
  final Key? headingKey;
  final String? lockedEventId, noticeError;
  final ValueChanged<String>? onDateChanged;
  @override
  State<TodayTab> createState() => _TodayTabState();
}

class _TodayTabState extends State<TodayTab> {
  DateTime? picked;
  bool all = false;
  @override
  void initState() {
    super.initState();
    _focus();
  }

  @override
  void didUpdateWidget(TodayTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.lockedEventId != oldWidget.lockedEventId) _focus();
    if (!widget.store.familyOverview) all = false;
  }

  void _focus() {
    final id = widget.lockedEventId;
    picked = id == null
        ? null
        : DateTime.tryParse('${widget.store.byId(id)?.data["date"]}');
    widget.onDateChanged?.call(day(picked ?? appNow()));
  }

  void _select(DateTime date) {
    setState(() => picked = day(date) == newDay() ? null : dateOnly(date));
    widget.onDateChanged?.call(day(date));
  }
  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final now = appNow();
    final selected = picked ?? dateOnly(now);
    final key = day(selected);
    final family = all && store.isFamily;
    final rows = (family ? store.ofVisible('reminder') : store.of('reminder'))
      ..sort(byDateTime);
    final today = day(now);
    final current = <Record>[],
        soon = <Record>[],
        later = <Record>[],
        past = <Record>[],
        missing = <Record>[];
    for (final r in rows) {
      final date = '${r.data["date"]}';
      final days = dayDiff(today, date);
      if (date == key) {
        current.add(r);
      } else if (days == null) {
        missing.add(r);
      } else if (reminderIsPastDay(r, now)) {
        past.add(r);
      } else if (days <= 7) {
        soon.add(r);
      } else {
        later.add(r);
      }
    }
    Widget row(Record r) => ReminderRow(
      store: store,
      r: r,
      who: family ? store.memberById(r.memberId) : null,
      highlighted: r.id == widget.lockedEventId,
    );
    Widget section(String title, List<Record> records) => ExpansionTile(
      key: PageStorageKey('$title-${store.current.id}'),
      tilePadding: EdgeInsets.zero,
      title: Text(
        '$title  ${records.length}',
        style: const TextStyle(fontSize: 16),
      ),
      children: [for (final r in records) row(r)],
    );
    final side = v6Side(MediaQuery.sizeOf(context).width);
    final label = picked == null ? '今天' : '${selected.month}月${selected.day}日';
    final courses = courseGroups(rows);
    return RefreshIndicator(
      onRefresh: store.refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(side, 16, side, 36),
        children: [
          V6Mast(
            profileLabel: archiveLabel(
              self: store.current.isSelf && store.current.owner == store.uid,
              name: store.displayName(store.current),
            ),
            onProfile: () => openArchiveMenu(
              context,
              store,
              onReschedule: widget.onReschedule,
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              InkWell(
                key: widget.headingKey,
                onTap: () async {
                  final result = await Navigator.push<DateTime>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => _FullYear(selected, rows),
                    ),
                  );
                  if (mounted && result != null) _select(result);
                },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${selected.year}年${selected.month}月',
                        style: const TextStyle(
                          fontSize: 18,
                          letterSpacing: 0.4,
                        ),
                      ),
                      const Icon(
                        Icons.expand_more,
                        semanticLabel: '全年日历',
                        color: teal,
                      ),
                    ],
                  ),
                ),
              ),
              if (picked != null)
                TextButton(
                  onPressed: () => _select(appNow()),
                  child: const Text('回到今天'),
                ),
              if (store.isFamily)
                TextButton(
                  onPressed: () => setState(() {
                    all = !all;
                    store.familyOverview = all;
                  }),
                  child: Text(family ? '看个人' : '看全家'),
                ),
            ],
          ),
          V6WeekStrip(selected: selected, onSelect: _select),
          const SizedBox(height: 12),
          const Divider(),
          const SizedBox(height: 22),
          if (widget.noticeError != null) Text(widget.noticeError!),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontFamily: v6Serif,
                  fontSize: 25,
                  height: 1.45,
                ),
              ),
              if (!family && store.canEdit())
                FilledButton.icon(
                  onPressed: () =>
                      openPlanEditor(context, store, preset: {'date': key}),
                  icon: const Icon(Icons.add, size: 19),
                  label: const Text('加日程'),
                ),
            ],
          ),
          if (current.isEmpty)
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 155),
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  if (MediaQuery.sizeOf(context).width >= 360 &&
                      MediaQuery.textScalerOf(context).scale(1) <= 1.25)
                    Align(
                      alignment: Alignment.centerRight,
                      child: Image.asset(
                        'assets/paper/landscape.png',
                        width: 205,
                        excludeFromSemantics: true,
                      ),
                    ),
                  const Align(
                    alignment: Alignment(-1, -.38),
                    child: Text(
                      '暂无安排',
                      style: TextStyle(fontSize: 17, color: muted),
                    ),
                  ),
                ],
              ),
            )
          else ...[
            const SizedBox(height: 8),
            for (final r in current) row(r),
          ],
          if (soon.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Divider(),
            const SectionLabel('近期安排'),
            for (final r in soon) row(r),
          ],
          if (later.isNotEmpty) section('之后的安排', later),
          if (missing.isNotEmpty) section('待定日期', missing),
          if (past.isNotEmpty) section('过往和已完成', past.reversed.toList()),
          if (!family && courses.isNotEmpty)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('疗程进度'),
              children: [
                for (final e in courses.entries)
                  CourseProgress(name: e.key, items: e.value),
              ],
            ),
        ],
      ),
    );
  }
}

class _FullYear extends StatefulWidget {
  const _FullYear(this.date, this.rows);
  final DateTime date;
  final List<Record> rows;
  @override
  State<_FullYear> createState() => _FullYearState();
}

class _FullYearState extends State<_FullYear> {
  late int year = widget.date.year;
  late final marked = widget.rows.map((r) => r.data['date']).toSet();
  late final ScrollController controller;
  bool initialized = false;
  @override
  void dispose() {
    if (initialized) controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final h =
        MediaQuery.textScalerOf(context).scale(16).clamp(16.0, 32.0) * 1.5 + 24;
    final height = 92 + h * 6;
    if (!initialized) {
      controller = ScrollController(
        initialScrollOffset: (widget.date.month - 1) * height,
      );
      initialized = true;
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('全年日历'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, appNow()),
            child: const Text('今天'),
          ),
        ],
      ),
      body: SafeArea(
        child: PageColumn(
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    tooltip: '上一年',
                    onPressed: year <= 1900
                        ? null
                        : () => setState(() => year--),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Text('$year 年', style: const TextStyle(fontSize: 21)),
                  IconButton(
                    tooltip: '下一年',
                    onPressed: year >= 2200
                        ? null
                        : () => setState(() => year++),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
              Expanded(
                child: ListView.builder(
                  key: ValueKey(year),
                  itemExtent: height,
                  controller: controller,
                  itemCount: 12,
                  itemBuilder: (c, i) {
                    final month = i + 1;
                    final offset = DateTime(year, month).weekday - 1;
                    final length = DateTime(year, month + 1, 0).day;
                    return Column(
                      children: [
                        SizedBox(
                          height: 44,
                          child: Center(
                            child: Text(
                              '$month 月',
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        SizedBox(
                          height: 40,
                          child: Row(
                            children: [
                              for (final d in '一二三四五六日'.split(''))
                                Expanded(
                                  child: Center(
                                    child: Text(
                                      d,
                                      style: const TextStyle(color: muted),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        for (int w = 0; w < 6; w++)
                          SizedBox(
                            height: h,
                            child: Row(
                              children: [
                                for (int j = 1; j <= 7; j++)
                                  Expanded(
                                    child: Builder(
                                      builder: (c) {
                                        final n = w * 7 + j - offset;
                                        if (n < 1 || n > length)
                                          return const SizedBox.shrink();
                                        final date = DateTime(year, month, n);
                                        final on =
                                            day(date) == day(widget.date);
                                        final has = marked.contains(day(date));
                                        return Semantics(
                                          button: true,
                                          selected: on,
                                          label:
                                              '$year年$month月$n日${has ? " 有安排" : ""}',
                                          excludeSemantics: true,
                                          child: InkWell(
                                            onTap: () =>
                                                Navigator.pop(context, date),
                                            child: DecoratedBox(
                                              decoration: BoxDecoration(
                                                color: on
                                                    ? teal
                                                    : Colors.transparent,
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                              ),
                                              child: Column(
                                                mainAxisAlignment:
                                                    MainAxisAlignment.center,
                                                children: [
                                                  FittedBox(
                                                    child: Text(
                                                      '$n',
                                                      style: TextStyle(
                                                        fontSize: 16,
                                                        color: on
                                                            ? pageBg
                                                            : ink,
                                                      ),
                                                    ),
                                                  ),
                                                  Container(
                                                    height: 5,
                                                    width: 5,
                                                    decoration: BoxDecoration(
                                                      shape: BoxShape.circle,
                                                      color: has
                                                          ? (on
                                                                ? pageBg
                                                                : v6Seal)
                                                          : Colors.transparent,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ],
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
  if (store.isPreview) {
    return showSheet<void>(
      context,
      const SheetFrame(
        title: '我的档案',
        children: [Text('这是独立预览版，退出后数据会清空。请勿填写真实资料。')],
      ),
    );
  }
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
                  : '免费版，开通后可以替家人管、一起看',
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
                for (final m in store.members.where(
                  (m) => m.owner == store.uid,
                ))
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
