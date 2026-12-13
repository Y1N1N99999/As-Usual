import 'package:cross_file/cross_file.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:share_plus/share_plus.dart' as share_plus;
import 'account_data.dart';
import 'docs.dart';
import 'local_audio.dart';
import 'domain.dart';
import 'family.dart';
import 'journal.dart';
import 'main.dart' show RainbowPainter;
import 'notifications.dart';
import 'plan.dart';
import 'pro.dart';
import 'store.dart';
import 'ui_common.dart';

class TodayTab extends StatefulWidget {
  const TodayTab({super.key, required this.store, required this.onReschedule});
  final RecordStore store;
  final Future<void> Function() onReschedule;

  @override
  State<TodayTab> createState() => _TodayTabState();
}

class _TodayTabState extends State<TodayTab> {
  int quoteOffset = 0;

  void _schedule() {
    final store = widget.store;
    if (!store.canEdit()) {
      message(context, '你只能看${store.current.name}的资料，不能添加。可以先在顶部切换到自己。');
      return;
    }
    openPlanEditor(context, store);
  }

  Widget _quote(DateTime now, {required bool inCard}) {
    final line = Text(
      quotes[quoteIndex(now, quoteOffset)],
      style: TextStyle(fontSize: inCard ? 17 : 18, height: 1.6),
    );
    final row = Row(
      children: [
        const SizedBox(
          width: 44,
          height: 24,
          child: CustomPaint(painter: RainbowPainter(soft: true)),
        ),
        const SizedBox(width: 12),
        Expanded(child: line),
      ],
    );
    void next() => setState(() => quoteOffset++);
    if (inCard) {
      return Semantics(
        button: true,
        label: '换一句',
        child: CardBox(onTap: next, child: row),
      );
    }
    return Semantics(
      button: true,
      label: '换一句',
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: next,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: row,
        ),
      ),
    );
  }

  Widget _mainCard(TodayCard card, Record? next, List<Record> docs) {
    final store = widget.store;
    switch (card) {
      case TodayCard.nextUp:
        return _Hero(
          reminder: next!,
          onTap: () => store.canEdit()
              ? openPlanEditor(context, store, old: next)
              : null,
        );
      case TodayCard.firstReport:
        final member = store.current;
        return FirstReportHero(
          self: member.isSelf,
          name: member.name,
          onShoot: () => openShoot(context, store),
          onSchedule: _schedule,
        );
      case TodayCard.latestReport:
        final doc = docs.first;
        return LatestReportHero(
          title: latestReportTitle(doc.data),
          body: latestReportBody(doc.data),
          onSchedule: _schedule,
          onOpen: () => openDoc(context, store, doc.id),
        );
      case TodayCard.unchanged:
        if (next != null) {
          return _Hero(
            reminder: next,
            onTap: () => store.canEdit()
                ? openPlanEditor(context, store, old: next)
                : null,
          );
        }
        return CardBox(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                '最近没有安排',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
              ),
              if (store.canEdit())
                BigButton('加一个日程', tone: BigTone.soft, onPressed: _schedule),
            ],
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final now = DateTime.now();
    final greet = now.hour < 11
        ? '早上好'
        : now.hour < 14
        ? '中午好'
        : now.hour < 18
        ? '下午好'
        : '晚上好';
    final reminders = store.of('reminder');
    final docs = store.of('doc');
    final next = upcoming(reminders).firstOrNull;
    final card = todayCardFor(reminders: reminders, docs: docs, now: now);
    // 自己还没有报告时，安慰短句改到日记卡片下面（稿①）。
    // 替家人拍、以及「最近一份报告」按稿不放这句。有下一件事或沿用旧版时，短句仍在上方。
    final quoteAtTop = card == TodayCard.nextUp || card == TodayCard.unchanged;
    final quoteBelow = card == TodayCard.firstReport && store.current.isSelf;
    final today =
        store.of('note').where((n) => n.data['date'] == newDay()).toList()
          ..sort(byDateTime);
    return RefreshIndicator(
      onRefresh: store.refresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 110),
        children: [
          MemberBar(store: store),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      weekdayLabel(newDay()),
                      style: const TextStyle(color: muted, fontSize: 15),
                    ),
                    Text(
                      greet,
                      style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton.filledTonal(
                onPressed: lightPress(() => openSettings(context, store, widget.onReschedule)),
                icon: const Icon(Icons.settings_outlined),
                tooltip: '设置',
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white,
                  minimumSize: const Size(48, 48),
                ),
              ),
            ],
          ),
          if (quoteAtTop) ...[
            const SizedBox(height: 18),
            _quote(now, inCard: false),
            const SizedBox(height: 18),
          ] else
            const SizedBox(height: 16),
          if (store.unseenActivity > 0)
            CardBox(
              color: amberSoft,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => ActivityPage(store: store)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.notifications_active_outlined, color: amber),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '家人有 ${store.unseenActivity} 条新动态：新的报告或看病笔记',
                      style: const TextStyle(
                        color: amber,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: amber),
                ],
              ),
            ),
          _mainCard(card, next, docs),
          CardBox(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  store.current.isSelf
                      ? '今天想记点什么？'
                      : '替${store.current.name}记点什么？',
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (today.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text(
                      '想到什么就写什么，也可以直接说。',
                      style: TextStyle(color: muted),
                    ),
                  )
                else
                  for (final n in today)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Material(
                        color: pageBg,
                        borderRadius: BorderRadius.circular(14),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => openJournal(context, store, old: n),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${n.data['time'] ?? ''}',
                                  style: const TextStyle(
                                    color: muted,
                                    fontSize: 13,
                                  ),
                                ),
                                if ('${n.data['text'] ?? ''}'.isNotEmpty)
                                  Text(
                                    '${n.data['text']}',
                                    style: const TextStyle(
                                      fontSize: 16,
                                      height: 1.6,
                                    ),
                                  ),
                                if (n.data['temp'] != null)
                                  Text(
                                    '体温 ${n.data['temp']}℃',
                                    style: const TextStyle(
                                      color: muted,
                                      fontSize: 13,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                if (store.canEdit())
                  BigButton(
                    today.isEmpty ? '写一写' : '再记一笔',
                    onPressed: () => openJournal(context, store),
                  ),
                BigButton(
                  '这周记下的',
                  tone: BigTone.outline,
                  onPressed: () =>
                      openWeek(context, store, weekStart(DateTime.now())),
                ),
              ],
            ),
          ),
          if (quoteBelow) _quote(now, inCard: true),
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Text(
              '这里只帮你整理和提醒，不替代医生的判断。',
              style: TextStyle(color: muted, fontSize: 13),
            ),
          ),
        ],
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
    final white = const TextStyle(color: Colors.white);
    return _PinePanel(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${firstReportTitle(self: self, name: name)}\n$firstReportSecondLine',
              style: white.copyWith(
                fontSize: 23,
                fontWeight: FontWeight.w700,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              firstReportSubtitle,
              style: white.copyWith(
                fontSize: 15.5,
                height: 1.6,
                color: Colors.white.withValues(alpha: .92),
              ),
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
                    color: Colors.white,
                    fontSize: 15,
                    decoration: TextDecoration.underline,
                    decorationColor: Colors.white,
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
    final white = const TextStyle(color: Colors.white);
    return _PinePanel(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .18),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Text(
                  '最近一份报告',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              title,
              style: white.copyWith(
                fontSize: 23,
                fontWeight: FontWeight.w700,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              body,
              style: white.copyWith(
                fontSize: 15.5,
                height: 1.6,
                color: Colors.white.withValues(alpha: .92),
              ),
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
    final style = FilledButton.styleFrom(
      backgroundColor: filled
          ? Colors.white
          : Colors.white.withValues(alpha: .16),
      foregroundColor: filled ? teal : Colors.white,
      minimumSize: const Size.fromHeight(54),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
      shape: shape,
      side: filled
          ? null
          : BorderSide(color: Colors.white.withValues(alpha: .5), width: 1.5),
      textStyle: const TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w700,
        fontFamilyFallback: ['Noto Sans SC', 'PingFang SC'],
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

class _Hero extends StatelessWidget {
  const _Hero({required this.reminder, required this.onTap});
  final Record reminder;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final n = daysFromToday(reminder.data['date']) ?? 0;
    final note = '${reminder.data['note'] ?? ''}'.trim();
    const white = TextStyle(color: Colors.white);
    return _PinePanel(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: n <= 2 ? daysText(n) : '$n',
                    style: white.copyWith(
                      fontSize: 46,
                      fontWeight: FontWeight.bold,
                      height: 1,
                    ),
                  ),
                  if (n > 2)
                    TextSpan(
                      text: ' 天后',
                      style: white.copyWith(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text(
              '${reminder.data['title']}',
              style: white.copyWith(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${weekdayLabel(reminder.data['date'])} ${clockText(reminder.data['time'])}',
              style: white.copyWith(
                fontSize: 16,
                color: Colors.white.withValues(alpha: .9),
              ),
            ),
            if (note.isNotEmpty) ...[
              const SizedBox(height: 10),
              Divider(color: Colors.white.withValues(alpha: .25), height: 1),
              const SizedBox(height: 10),
              Text(
                note,
                style: white.copyWith(
                  fontSize: 15,
                  color: Colors.white.withValues(alpha: .92),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PinePanel extends StatelessWidget {
  const _PinePanel({required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          boxShadow: const [
            BoxShadow(
              color: Color(0x1A0F4C54),
              blurRadius: 18,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(28),
          clipBehavior: Clip.antiAlias,
          child: Ink(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xff0f4c54), Color(0xff176b72)],
              ),
            ),
            child: InkWell(
              onTap: onTap,
              child: Stack(
                children: [
                  const Positioned(
                    right: -36,
                    top: -48,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(0x14FFFFFF),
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

void openSettings(
  BuildContext context,
  RecordStore store,
  Future<void> Function() reschedule,
) {
  showSheet<void>(
    context,
    StatefulBuilder(
      builder: (c, setSheet) => SheetFrame(
        title: '设置',
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('大字模式', style: TextStyle(fontSize: 17)),
            value: bigText.value,
            onChanged: (v) async {
              bigText.value = v;
              setSheet(() {});
              await const FlutterSecureStorage().write(
                key: 'big_text',
                value: v ? '1' : '0',
              );
            },
          ),
          const Divider(color: line),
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
              if (!await confirm(
                c,
                '删除全部报告原件？',
                '照片和 PDF 会从云端删除，不能恢复。识别出的文字和数字会保留。',
                ok: '删除',
              ))
                return;
              try {
                final n = await store.deleteAllOriginals();
                if (c.mounted) message(c, '已删除 $n 个原件');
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
                final files = await exportAccountBundle(store);
                if (!c.mounted) return;
                await share_plus.Share.shareXFiles(
                  [for (final file in files) XFile(file.path)],
                );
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
