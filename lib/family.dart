import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart' as share_plus;

import 'pro.dart';
import 'statements.dart';
import 'store.dart';
import 'ui_common.dart';
import 'visit_pack.dart';

/// 每个页面最上面的家人切换条。免费版只显示自己和一个“＋”。
class MemberBar extends StatelessWidget {
  const MemberBar({
    super.key,
    required this.store,
    this.allSelected = false,
    this.onAll,
  });
  final RecordStore store;
  final bool allSelected;
  final VoidCallback? onAll;

  @override
  Widget build(BuildContext context) {
    final ms = store.visibleMembers;
    return SizedBox(
      height: memberBarHeight(MediaQuery.textScalerOf(context)),
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final m in ms)
            _Chip(
              label: m.name,
              avatar: m.isSelf ? '' : m.name.characters.last,
              person: m.isSelf,
              selected: !allSelected && m.id == store.current.id,
              onTap: () async {
                final changed = m.id != store.current.id || allSelected;
                await store.setCurrent(m.id);
                if (allSelected) onAll?.call();
                if (changed && context.mounted)
                  message(context, '现在看的是：${m.name}');
              },
            ),
          if (onAll != null && store.isFamily && ms.length > 1)
            _Chip(
              label: '全家',
              avatar: '全',
              selected: allSelected,
              onTap: onAll!,
            ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ActionChip(
              label: const Text(
                '＋',
                style: TextStyle(
                  fontSize: 18,
                  color: teal,
                  fontWeight: FontWeight.w700,
                ),
              ),
              tooltip: '添加家人',
              backgroundColor: Colors.white,
              side: const BorderSide(color: line),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(controlRadius),
              ),
              onPressed: lightPress(() => openMemberEditor(context, store)),
            ),
          ),
        ],
      ),
    );
  }
}

/// 家人切换条的高度跟着系统字号变，芯片里的名字才不会被裁掉。
double memberBarHeight(TextScaler scaler) {
  final text = scaler.scale(14) * 1.5 + 28;
  return text < 48 ? 48 : text;
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.avatar,
    required this.selected,
    required this.onTap,
    this.person = false,
  });
  final String label, avatar;
  final bool selected;
  final bool person;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: ChoiceChip(
      avatar: person
          ? Icon(Icons.person, size: 18, color: selected ? pageBg : inkBrown)
          : Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: inkBrown,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                avatar,
                style: const TextStyle(
                  color: pageBg,
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
      label: Text(label),
      labelStyle: TextStyle(
        color: selected ? pageBg : ink,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
      ),
      selected: selected,
      showCheckmark: false,
      selectedColor: inkBrown,
      backgroundColor: sand,
      side: paperSide,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(controlRadius)),
      onSelected: lightSelect((_) => onTap()),
    ),
  );
}

// ───────── 管理家人 ─────────

const relations = ['本人', '母亲', '父亲', '配偶', '子女', '其他'];

class MembersPage extends StatelessWidget {
  const MembersPage({super.key, required this.store});
  final RecordStore store;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('管理家人')),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final mine =
              store.members
                  .where(
                    (m) => m.owner == store.uid && (m.isSelf || store.isFamily),
                  )
                  .toList()
                ..sort((a, b) => a.isSelf ? -1 : (b.isSelf ? 1 : 0));
          final shared = store.members
              .where((m) => m.owner != store.uid)
              .toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 40),
            children: [
              const Text(
                '一个账号可以替好几位家人管资料。每个人的报告、日程、笔记分开放，不会混在一起。',
                style: TextStyle(color: muted, height: 1.6),
              ),
              if (!store.isFamily)
                const Padding(
                  padding: EdgeInsets.only(top: 10),
                  child: Text(
                    '家庭版未开通或已到期时，这里只显示你自己。已经添加过的家人资料仍留在账号里，续费后才能再查看和管理。',
                    style: TextStyle(color: amber),
                  ),
                ),
              const SectionLabel('我管的'),
              Group(
                children: [
                  for (final m in mine)
                    Tile(
                      leading: Container(
                        width: 36,
                        height: 36,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: inkBrown,
                          borderRadius: BorderRadius.circular(controlRadius),
                        ),
                        child: Text(
                          m.name.characters.last,
                          style: const TextStyle(color: pageBg),
                        ),
                      ),
                      title: m.name,
                      subtitle: m.relation,
                      trailing: const Icon(Icons.chevron_right, color: muted),
                      onTap: () => openMemberEditor(context, store, member: m),
                    ),
                ],
              ),
              BigButton(
                '＋ 添加家人',
                tone: BigTone.soft,
                onPressed: () => openMemberEditor(context, store),
              ),
              if (shared.isNotEmpty) ...[
                const SectionLabel('家人邀请我一起看的'),
                Group(
                  children: [
                    for (final m in shared)
                      Tile(
                        leading: Container(
                          width: 36,
                          height: 36,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: inkBrown,
                            borderRadius: BorderRadius.circular(controlRadius),
                          ),
                          child: Text(
                            m.name.characters.last,
                            style: const TextStyle(color: pageBg),
                          ),
                        ),
                        title: m.name,
                        subtitle: store.canEdit(m.id) ? '可以帮忙改' : '只能看',
                      ),
                  ],
                ),
              ],
              const Padding(
                padding: EdgeInsets.only(top: 16),
                child: Text(
                  '替家人管理健康资料，请先征得本人同意；未成年人由监护人管理。',
                  style: TextStyle(color: muted, fontSize: 13),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

Future<void> openMemberEditor(
  BuildContext context,
  RecordStore store, {
  Member? member,
}) async {
  if (member == null && !store.isFamily) {
    await showUpsell(
      context,
      store,
      '免费版只管自己的资料。替家人管、一起看，需要开通家庭版，最多可以管 6 位家人。',
    );
    return;
  }
  if (member == null &&
      store.members.where((m) => m.owner == store.uid).length >= 6) {
    message(context, '最多可以管 6 位家人');
    return;
  }
  await showSheet<void>(context, _MemberEditor(store: store, member: member));
}

class _MemberEditor extends StatefulWidget {
  const _MemberEditor({required this.store, this.member});
  final RecordStore store;
  final Member? member;

  @override
  State<_MemberEditor> createState() => _MemberEditorState();
}

class _MemberEditorState extends State<_MemberEditor> {
  late final name = TextEditingController(text: widget.member?.name ?? '');
  late String relation = widget.member?.relation ?? '母亲';
  bool agreed = false, busy = false;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (name.text.trim().isEmpty) {
      message(context, '写一下怎么称呼');
      return;
    }
    if (widget.member == null && !agreed) {
      message(context, '请先确认已征得本人同意');
      return;
    }
    setState(() => busy = true);
    try {
      if (widget.member == null) {
        await widget.store.addMember(name.text.trim(), relation);
      } else {
        await widget.store.updateMember(
          widget.member!,
          name.text.trim(),
          relation,
        );
      }
      if (mounted) {
        message(
          context,
          widget.member == null ? '已添加：${name.text.trim()}' : '改好了',
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) message(context, humanError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.member;
    return EditorFrame(
      title: m == null ? '添加家人' : '改一下',
      busy: busy,
      onSave: save,
      deleteLabel: '删除这位家人和 Ta 的全部资料',
      onDelete: m == null || m.isSelf
          ? null
          : () => widget.store.deleteMember(m),
      children: [
        TextField(
          controller: name,
          maxLength: 20,
          decoration: const InputDecoration(
            labelText: '怎么称呼',
            hintText: '例如 妈妈、外婆、王阿姨',
          ),
        ),
        const Text('是你的', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final r in relations.where(
              (r) => m?.isSelf == true || r != '本人',
            ))
              ChoiceChip(
                label: Text(r, style: const TextStyle(fontSize: 16)),
                selected: relation == r,
                onSelected: m?.isSelf == true
                    ? null
                    : (_) => setState(() => relation = r),
              ),
          ],
        ),
        if (m == null)
          Container(
            margin: const EdgeInsets.only(top: 16),
            decoration: BoxDecoration(
              color: amberSoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: CheckboxListTile(
              value: agreed,
              onChanged: (v) => setState(() => agreed = v == true),
              title: const Text('已征得本人同意（未成年人由监护人管理）'),
              controlAffinity: ListTileControlAffinity.leading,
            ),
          ),
      ],
    );
  }
}

// ───────── 家人一起看 ─────────

class SharePage extends StatelessWidget {
  const SharePage({super.key, required this.store});
  final RecordStore store;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('家人一起看')),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final mine = store.shares
              .where((s) => s.owner == store.uid && s.status != 'revoked')
              .toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 40),
            children: [
              const CardBox(
                child: Text(
                  '让不在身边的家人，也能看到报告、日程和看病笔记。比如你替妈妈管，可以邀请姐姐一起看，或者一起帮忙管。',
                  style: TextStyle(fontSize: 16, height: 1.7),
                ),
              ),
              const SectionLabel('已邀请的家人'),
              Group(
                children: [
                  if (mine.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(20),
                      child: Text('还没有邀请家人', style: TextStyle(color: muted)),
                    ),
                  for (final s in mine)
                    Tile(
                      leading: CornerDismiss(
                        key: Key('share_cancel_${s.id}'),
                        label: '取消',
                        color: rose,
                        onPressed: () async {
                          if (!await confirm(
                            context,
                            '取消对${s.label}的邀请？',
                            '取消后对方马上就看不到了。',
                            ok: '取消邀请',
                          ))
                            return;
                          try {
                            await store.revokeShare(s);
                          } catch (e) {
                            if (context.mounted)
                              message(context, humanError(e));
                          }
                        },
                      ),
                      title: s.label,
                      subtitle:
                          '可以看：${store.memberById(s.memberId)?.name ?? ''}，${s.perm == 'edit' ? '可以帮忙改' : '只能看'}${s.status == 'pending' ? '，等待加入' : ''}',
                    ),
                ],
              ),
              BigButton(
                '邀请家人',
                onPressed: () => store.isFamily
                    ? showSheet<void>(context, _InviteSheet(store: store))
                    : showUpsell(context, store, '邀请家人一起看、一起帮忙管，是家庭版的功能。'),
              ),
              BigButton(
                '输入家人发来的邀请码',
                tone: BigTone.outline,
                onPressed: () => openAcceptInvite(context, store),
              ),
              _shareSwitch(
                context,
                store,
                field: 'notify',
                title: '有新报告、新看病笔记时，提醒一起看的家人',
                value: mine.isEmpty || mine.every((s) => s.notify),
              ),
              _shareSwitch(
                context,
                store,
                field: 'remind',
                title: '日程到时间，也提醒“可以帮忙改”的家人',
                value: mine.isEmpty || mine.every((s) => s.remind),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 16),
                child: Text(
                  '被邀请的人只能看到你选的那一位家人的资料，看不到其他人。随时可以取消，取消后对方马上就看不到了。上面两个开关对你发出的全部邀请一起生效。',
                  style: TextStyle(color: muted, fontSize: 13, height: 1.6),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

Widget _shareSwitch(
  BuildContext context,
  RecordStore store, {
  required String field,
  required String title,
  required bool value,
}) {
  final mine = store.shares
      .where((s) => s.owner == store.uid && s.status != 'revoked')
      .toList();
  return SwitchListTile(
    contentPadding: const EdgeInsets.only(top: 4),
    title: Text(title, style: const TextStyle(fontSize: 16, height: 1.4)),
    value: value,
    onChanged: mine.isEmpty
        ? null
        : (v) async {
            try {
              for (final s in mine) {
                final current = field == 'notify' ? s.notify : s.remind;
                if (current == v) continue;
                await store.setShareFlag(s, field, v);
              }
            } catch (e) {
              if (context.mounted) message(context, humanError(e));
            }
          },
  );
}

class _InviteSheet extends StatefulWidget {
  const _InviteSheet({required this.store});
  final RecordStore store;

  @override
  State<_InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends State<_InviteSheet> {
  late String who = widget.store.members
      .where((m) => m.owner == widget.store.uid)
      .firstWhere(
        (m) => m.id == widget.store.current.id,
        orElse: () => widget.store.self,
      )
      .id;
  String perm = 'view';
  final label = TextEditingController();
  String? code;
  bool busy = false;

  @override
  void dispose() {
    label.dispose();
    super.dispose();
  }

  Future<void> make() async {
    if (label.text.trim().isEmpty) {
      message(context, '写一下 Ta 是谁');
      return;
    }
    setState(() => busy = true);
    try {
      final c = await widget.store.createInvite(who, label.text.trim(), perm);
      setState(() => code = c);
    } catch (e) {
      if (mounted) message(context, humanError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mine = widget.store.members
        .where((m) => m.owner == widget.store.uid)
        .toList();
    final name = widget.store.memberById(who)?.name ?? '';
    return SheetFrame(
      title: '邀请家人',
      children: [
        const Text('让 Ta 看谁的资料', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final m in mine)
              ChoiceChip(
                label: Text(m.name, style: const TextStyle(fontSize: 16)),
                selected: who == m.id,
                onSelected: code == null
                    ? (_) => setState(() => who = m.id)
                    : null,
              ),
          ],
        ),
        const SizedBox(height: 14),
        TextField(
          controller: label,
          maxLength: 20,
          enabled: code == null,
          decoration: const InputDecoration(
            labelText: 'Ta 是谁',
            hintText: '例如 姐姐、表哥',
          ),
        ),
        const Text('可以做什么', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('只能看', style: TextStyle(fontSize: 16)),
              selected: perm == 'view',
              onSelected: code == null
                  ? (_) => setState(() => perm = 'view')
                  : null,
            ),
            ChoiceChip(
              label: const Text('可以帮忙改', style: TextStyle(fontSize: 16)),
              selected: perm == 'edit',
              onSelected: code == null
                  ? (_) => setState(() => perm = 'edit')
                  : null,
            ),
          ],
        ),
        if (code == null)
          BigButton(busy ? '请稍候…' : '生成邀请码', onPressed: busy ? null : make)
        else ...[
          Container(
            margin: const EdgeInsets.only(top: 16),
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: pageBg,
              borderRadius: BorderRadius.circular(cardRadius),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '把邀请码发给${label.text.trim()}',
                  style: const TextStyle(color: muted),
                ),
                Text(
                  code!,
                  style: const TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 6,
                  ),
                ),
                const Text(
                  'Ta 下载 App、登录后，在“设置 → 家人一起看”里输入这个码就能加入。邀请码 24 小时内有效。',
                  style: TextStyle(color: muted, height: 1.6),
                ),
              ],
            ),
          ),
          BigButton(
            '发给 Ta',
            tone: BigTone.soft,
            onPressed: () => share_plus.Share.share(
              '我在“如常”里邀请你一起看$name的看病资料。下载 App 登录后，在“设置 → 家人一起看”里输入邀请码：$code（24 小时内有效）',
            ),
          ),
        ],
      ],
    );
  }
}

Future<void> openAcceptInvite(BuildContext context, RecordStore store) async {
  final c = TextEditingController();
  await showSheet<void>(
    context,
    Builder(
      builder: (s) => SheetFrame(
        title: '输入邀请码',
        children: [
          TextField(
            controller: c,
            autofocus: true,
            keyboardType: TextInputType.number,
            maxLength: 6,
            style: const TextStyle(fontSize: 28, letterSpacing: 6),
            decoration: const InputDecoration(hintText: '6 位数字'),
          ),
          BigButton(
            '加入',
            onPressed: () async {
              try {
                final name = await store.acceptInvite(c.text);
                if (s.mounted) {
                  Navigator.pop(s);
                  message(s, '加入成功，现在可以看到$name的资料了');
                }
              } catch (e) {
                if (s.mounted) message(s, humanError(e));
              }
            },
          ),
        ],
      ),
    ),
  );
  c.dispose();
}

// ───────── 家人动态 ─────────

class ActivityPage extends StatefulWidget {
  const ActivityPage({super.key, required this.store});
  final RecordStore store;

  @override
  State<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends State<ActivityPage> {
  @override
  void initState() {
    super.initState();
    widget.store.markActivitySeen();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final items = store.activity.where(store.activityVisible).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('家人动态')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 40),
        children: [
          if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Text(
                '还没有动态',
                textAlign: TextAlign.center,
                style: TextStyle(color: muted),
              ),
            ),
          if (items.isNotEmpty)
            Group(
              children: [
                for (final a in items)
                  Tile(
                    title:
                        '${store.memberById(a.memberId)?.name ?? ''}：${a.kind == 'visit' ? '新的看病笔记' : '新的报告'}',
                    subtitle:
                        '${a.title}，${a.at.month}月${a.at.day}日 ${a.at.hour.toString().padLeft(2, '0')}:${a.at.minute.toString().padLeft(2, '0')}',
                    onTap: () async {
                      await store.setCurrent(a.memberId);
                      if (!context.mounted) return;
                      final id = a.recordId;
                      if (a.kind == 'doc' &&
                          id != null &&
                          openDocFromActivity != null) {
                        openDocFromActivity!(context, store, id);
                        return;
                      }
                      if (a.kind == 'visit' &&
                          id != null &&
                          openVisitFromActivity != null) {
                        openVisitFromActivity!(context, store, id);
                        return;
                      }
                      Navigator.pop(context);
                    },
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

// ───────── 我们的承诺 ─────────

class PromisePage extends StatelessWidget {
  const PromisePage({super.key});

  static const items = promiseItems;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('我们的承诺')),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 40),
      children: [
        for (var i = 0; i < items.length; i++)
          CardBox(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${i + 1}. ${items[i][0]}',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  items[i][1],
                  style: const TextStyle(fontSize: 16, height: 1.7),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}
