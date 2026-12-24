import 'package:flutter/material.dart';
import 'domain.dart';
import 'store.dart';
import 'ui_common.dart';
import 'v6.dart';

/// 记点什么：没有固定的问题，想到什么写什么。体温可以顺手记一下。
Future<void> openJournal(BuildContext context, RecordStore store, {Record? old}) =>
    Navigator.of(context).push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => JournalPage(store: store, old: old)));

class JournalPage extends StatefulWidget {
  const JournalPage({super.key, required this.store, this.old});
  final RecordStore store;
  final Record? old;

  @override
  State<JournalPage> createState() => _JournalPageState();
}

class _JournalPageState extends State<JournalPage> {
  late final TextEditingController text = TextEditingController(text: '${widget.old?.data['text'] ?? ''}');
  late final TextEditingController temp = TextEditingController(text: widget.old?.data['temp'] == null ? '' : '${widget.old!.data['temp']}');
  bool busy = false;

  @override
  void dispose() {
    text.dispose();
    temp.dispose();
    super.dispose();
  }

  Future<void> save() async {
    final raw = temp.text.trim();
    final t = numeric(raw);
    if (raw.isNotEmpty && (t == null || t < 34 || t > 43)) {
      message(context, '体温请填 34 到 43 之间的数字');
      return;
    }
    if (text.text.trim().isEmpty && raw.isEmpty) {
      message(context, '还没有写内容');
      return;
    }
    setState(() => busy = true);
    try {
      final now = DateTime.now();
      final data = <String, dynamic>{
        ...?widget.old?.data,
        'date': widget.old?.data['date'] ?? newDay(),
        'time': widget.old?.data['time'] ?? '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}',
        'text': text.text.trim(),
        'temp': t,
      };
      await widget.store.save('note', data, old: widget.old);
      if (!mounted) return;
      message(context, '记下了');
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) message(context, humanError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> remove() async {
    if (!await confirm(context, '删除这一笔？', '删除后不能恢复。', ok: '删除')) return;
    try {
      await widget.store.delete(widget.old!);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) message(context, humanError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final old = widget.old;
    return Scaffold(
      backgroundColor: v6Paper,
      appBar: AppBar(
        backgroundColor: v6Paper,
        title: Text(weekdayLabel(old?.data['date'] ?? newDay()), style: const TextStyle(fontSize: 16, color: muted)),
      ),
      body: PaperBackdrop(
        child: SafeArea(
        child: PageColumn(child: Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(25, 8, 25, 20), children: [
              Text(old == null ? (widget.store.current.isSelf ? '写随记' : '替${widget.store.current.name}记点什么？') : '这一笔', style: const TextStyle(fontSize: 26, color: v6Ink, letterSpacing: 1.3)),
              const SizedBox(height: 18),
              TextField(
                controller: text,
                autofocus: old == null,
                minLines: 8,
                maxLines: 16,
                style: const TextStyle(fontSize: 15, height: 1.9, color: v6Ink),
                decoration: const InputDecoration(
                  hintText: '想到什么就写什么。',
                  filled: false,
                  border: InputBorder.none,
                ),
              ),
              const SizedBox(height: 22),
              const Text('量了体温的话，可以记一下', style: TextStyle(color: v6Sub, fontSize: 13)),
              const SizedBox(height: 8),
              SizedBox(
                width: 220,
                child: TextField(
                  controller: temp,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    hintText: '不填也可以',
                    suffixText: '℃',
                    filled: false,
                    border: UnderlineInputBorder(),
                  ),
                ),
              ),
              if (old != null) Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: lightPress(busy ? null : remove), child: const Text('删除这一笔', style: TextStyle(color: rose)))),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: V6TextAction(
              label: busy ? '正在保存…' : '记下',
              primary: true,
              onTap: busy ? null : save,
            ),
          ),
        ])),
      ),
      ),
    );
  }
}

/// 这周记下的：一周写过的话按天排好，疗程的日子标出来。不打分、不分析。
Future<void> openWeek(BuildContext context, RecordStore store, DateTime start) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => WeekPage(store: store, start: start)));

class WeekPage extends StatefulWidget {
  const WeekPage({super.key, required this.store, required this.start});
  final RecordStore store;
  final DateTime start;

  @override
  State<WeekPage> createState() => _WeekPageState();
}

class _WeekPageState extends State<WeekPage> {
  late DateTime start = dateOnly(widget.start);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('这周记下的')),
      body: ListenableBuilder(
        listenable: widget.store,
        builder: (context, _) {
          final end = DateTime(start.year, start.month, start.day + 6);
          final rows = notesBetween(widget.store.of('note'), day(start), day(end));
          final courseDays = <String, String>{
            for (final e in courseGroups(widget.store.of('reminder')).entries)
              for (final r in e.value) '${r.data['date']}': e.key,
          };
          final days = [...{for (final r in rows) '${r.data['date']}'}];
          final t = maxTemp(rows);
          final current = weekStart(DateTime.now());
          return PageColumn(child: ListView(padding: const EdgeInsets.fromLTRB(18, 4, 18, 40), children: [
            CardBox(
              padding: const EdgeInsets.all(8),
              child: Row(children: [
                IconButton.filledTonal(onPressed: lightPress(() => setState(() => start = DateTime(start.year, start.month, start.day - 7))), icon: const Icon(Icons.chevron_left), tooltip: '上一周'),
                Expanded(child: Text('${monthDay(day(start))} 到 ${monthDay(day(end))}', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600))),
                IconButton.filledTonal(
                  onPressed: lightPress(start.isBefore(current) ? () => setState(() => start = DateTime(start.year, start.month, start.day + 7)) : null),
                  icon: const Icon(Icons.chevron_right),
                  tooltip: '下一周',
                ),
              ]),
            ),
            if (rows.isEmpty)
              const Padding(padding: EdgeInsets.all(32), child: Text('这一周还没有记东西。', textAlign: TextAlign.center, style: TextStyle(color: muted)))
            else ...[
              CardBox(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('这周记了 ${rows.length} 笔。', style: const TextStyle(fontSize: 17, height: 1.7)),
                  if (t != null) Text('记过的体温里，最高 $t℃。', style: const TextStyle(fontSize: 17, height: 1.7)),
                ]),
              ),
              for (final d in days) ...[
                SectionLabel('${weekdayLabel(d)}${courseDays[d] == null ? '' : '，${courseDays[d]}日'}'),
                Group(children: [
                  for (final r in rows.where((r) => r.data['date'] == d))
                    Tile(
                      title: '${r.data['text'] ?? ''}'.isEmpty ? '（只记了体温）' : '${r.data['text']}',
                      subtitle: '${r.data['time'] ?? ''}${r.data['temp'] != null ? '，体温 ${r.data['temp']}℃' : ''}',
                      onTap: () => openJournal(context, widget.store, old: r),
                    ),
                ]),
              ],
              const Padding(
                padding: EdgeInsets.all(6),
                child: Text('看病时点“给医生看”，最近记下的会一起带上。', style: TextStyle(color: muted, fontSize: 13)),
              ),
            ],
          ]));
        },
      ),
    );
  }
}
