import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'docs.dart';
import 'family.dart';
import 'pro.dart';
import 'domain.dart';
import 'journal.dart';
import 'plan.dart';
import 'store.dart';
import 'ui_common.dart';

class VisitTab extends StatelessWidget {
  const VisitTab({super.key, required this.store});
  final RecordStore store;

  @override
  Widget build(BuildContext context) {
    final next = nextVisit(store.of('reminder'));
    final pack = store.of('doc').where((d) => d.data['in_pack'] == true).length;
    final asks = store.of('question').where((q) => q.data['done'] != true).length;
    final visits = store.of('visit');
    return RefreshIndicator(
      onRefresh: store.refresh,
      child: ListView(padding: const EdgeInsets.fromLTRB(18, 8, 18, 110), children: [
        MemberBar(store: store),
        const SizedBox(height: 8),
        const Text('就诊', style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
        const SizedBox(height: 14),
        CardBox(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('下次看病', style: TextStyle(color: muted)),
            Text(next == null ? '还没有安排' : '${weekdayLabel(next.data['date'])} ${clockText(next.data['time'])}', style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
            if (next != null) Text('${next.data['title']}', style: const TextStyle(fontSize: 16)),
            BigButton('给医生看', onPressed: () => openDoctorView(context, store)),
            BigButton('准备清单：报告 $pack 份，问题 $asks 个', tone: BigTone.outline, onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PrepPage(store: store)))),
          ]),
        ),
        CardBox(
          onTap: () => openRecording(context, store),
          child: Row(children: [
            Container(
              width: 64,
              height: 64,
              decoration: const BoxDecoration(color: rose, shape: BoxShape.circle),
              child: const Icon(Icons.mic_none, color: Colors.white, size: 30),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('看病录音', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600)),
                const Text('录下医生说的话，自动整理成笔记', style: TextStyle(color: muted)),
                Text(
                  store.isFamily ? '家庭版：本月还可整理 ${(store.status.visitLimit - store.status.visitUsed).clamp(0, store.status.visitLimit)} 次' : '家庭版功能',
                  style: const TextStyle(color: teal, fontWeight: FontWeight.w600, fontSize: 13),
                ),
              ]),
            ),
          ]),
        ),
        const SectionLabel('以前的看病笔记'),
        if (visits.isEmpty)
          const Padding(padding: EdgeInsets.all(24), child: Text('还没有看病笔记', textAlign: TextAlign.center, style: TextStyle(color: muted)))
        else
          Group(children: [
            for (final v in visits)
              Tile(
                leading: DateBlock(DateTime.tryParse('${v.data['date']}') ?? DateTime.now()),
                title: '${v.data['title'] ?? '看病笔记'}',
                subtitle: (((v.data['sum'] as Map?)?['judge'] as List?)?.firstOrNull ?? '').toString(),
                trailing: const Icon(Icons.chevron_right, color: muted),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => NotePage(store: store, id: v.id))),
              ),
          ]),
      ]),
    );
  }
}

// ───────────────────────── 准备清单 ─────────────────────────


void openQuestion(BuildContext context, RecordStore store) {
  showSheet<void>(
    context,
    _QuestionSheet(store: store),
  );
}

// 专门管理「想问医生什么」的输入和保存
class _QuestionSheet extends StatefulWidget {
  const _QuestionSheet({required this.store});

  final RecordStore store;

  @override
  State<_QuestionSheet> createState() => _QuestionSheetState();
}

class _QuestionSheetState extends State<_QuestionSheet> {
  final TextEditingController _controller = TextEditingController();

  // 防止重复点击
  bool saving = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    // 正在保存时，后续点击全部忽略
    if (saving) return;

    final text = _controller.text.trim();
    if (text.isEmpty) return;

    // 点击后立即锁定按钮
    setState(() {
      saving = true;
    });

    print('[ASUSUAL][QUESTION] SAVE_TAP');

    try {
      print('[ASUSUAL][QUESTION] STORE_SAVE_BEGIN');

      final id = await widget.store.save('question', {
        'text': text,
        'done': false,
        'date': newDay(),
      });

      print('[ASUSUAL][QUESTION] STORE_SAVE_RETURN id=$id');

      // 如果用户已经手动关闭弹窗，就不再操作弹窗
      if (!mounted) return;

      // 必须先显示消息，再关闭弹窗
      message(context, '记下了，看病时会提醒你');

      Navigator.of(context).pop();

    } catch (e, st) {
      print('[ASUSUAL][QUESTION] SAVE_ERROR error=$e');
      print(st);

      if (!mounted) return;

      // 保存失败，恢复按钮，允许重新尝试
      setState(() {
        saving = false;
      });

      message(context, humanError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return SheetFrame(
      title: '想问医生什么？',
      children: [
        TextField(
          controller: _controller,
          autofocus: true,
          minLines: 3,
          maxLines: 6,
          decoration: const InputDecoration(
            hintText: '想到什么写什么',
          ),
        ),

        BigButton(
          saving ? '正在保存…' : '记下',
          onPressed: saving ? null : _save,
        ),
      ],
    );
  }
}

class PrepPage extends StatefulWidget {
  const PrepPage({super.key, required this.store});
  final RecordStore store;

  @override
  State<PrepPage> createState() => _PrepPageState();
}

class _PrepPageState extends State<PrepPage> {
  final question = TextEditingController(), med = TextEditingController();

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

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    return Scaffold(
      appBar: AppBar(title: const Text('准备清单')),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final pack = store.of('doc').where((d) => d.data['in_pack'] == true).toList()..sort(byDateTime);
          final qs = store.of('question').reversed.toList();
          final meds = store.of('med').reversed.toList();
          return ListView(padding: const EdgeInsets.fromLTRB(18, 0, 18, 40), children: [
            const SectionLabel('带给医生看的报告'),
            Group(children: [
              if (pack.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('还没有放报告', style: TextStyle(color: muted))),
              for (final d in pack)
                Tile(
                  title: '${d.data['title'] ?? d.data['category']}',
                  subtitle: monthDay(d.data['date']),
                  onTap: () => openDoc(context, store, d.id),
                  trailing: TextButton(onPressed: () => run(() => store.save('doc', {...d.data, 'in_pack': false}, old: d)), child: const Text('拿出', style: TextStyle(color: rose))),
                ),
            ]),
            Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: () => _pick(context), icon: const Icon(Icons.add), label: const Text('从报告里挑', style: TextStyle(fontSize: 16)))),
            const SectionLabel('想问医生的问题'),
            Group(children: [
              if (qs.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('想到什么就记下来', style: TextStyle(color: muted))),
              for (final q in qs)
                Tile(
                  leading: CheckCircle(
                    checked: q.data['done'] == true,
                    label: q.data['done'] == true ? '改回没问' : '问过了',
                    onTap: () => run(() => store.save('question', {...q.data, 'done': q.data['done'] != true}, old: q)),
                  ),
                  title: '${q.data['text']}',
                  trailing: IconButton(onPressed: () => run(() => store.delete(q)), icon: const Icon(Icons.close, color: muted), tooltip: '删除'),
                ),
            ]),
            _addRow(question, '记一个问题', () => store.save('question', {'text': question.text.trim(), 'done': false, 'date': newDay()})),
            const SectionLabel('现在吃的药'),
            Group(children: [
              if (meds.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('还没有记', style: TextStyle(color: muted))),
              for (final m in meds)
                Tile(title: '${m.data['text']}', trailing: IconButton(onPressed: () => run(() => store.delete(m)), icon: const Icon(Icons.close, color: muted), tooltip: '删除')),
            ]),
            _addRow(med, '例如：降压药，每天早上一次', () => store.save('med', {'text': med.text.trim(), 'date': newDay()})),
          ]);
        },
      ),
    );
  }

  Widget _addRow(TextEditingController c, String hint, Future<String> Function() save) => Row(children: [
        Expanded(child: TextField(controller: c, decoration: InputDecoration(hintText: hint, fillColor: Colors.white, suffixIcon: voiceHint(context)))),
        const SizedBox(width: 10),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(72, 54)),
          onPressed: () async {
            if (c.text.trim().isEmpty) return;
            await run(() async {
              await save();
              c.clear();
            });
          },
          child: const Text('记下'),
        ),
      ]);

  void _pick(BuildContext context) {
    final store = widget.store;
    showSheet<void>(
      context,
      ListenableBuilder(
        listenable: store,
        builder: (c, _) => SheetFrame(title: '挑要带的报告', children: [
          Group(children: [
            for (final d in store.of('doc'))
              CheckboxListTile(
                value: d.data['in_pack'] == true,
                title: Text('${d.data['title'] ?? d.data['category']}'),
                subtitle: Text(monthDay(d.data['date'])),
                onChanged: (v) => run(() => store.save('doc', {...d.data, 'in_pack': v == true}, old: d)),
              ),
          ]),
          BigButton('好了', onPressed: () => Navigator.pop(c)),
        ]),
      ),
    );
  }
}

// ───────────────────────── 给医生看 ─────────────────────────

Future<void> openDoctorView(BuildContext context, RecordStore store) =>
    Navigator.of(context).push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => DoctorView(store: store)));

class DoctorView extends StatefulWidget {
  const DoctorView({super.key, required this.store});
  final RecordStore store;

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
        decoration: BoxDecoration(color: const Color(0xfffbfbf8), borderRadius: BorderRadius.circular(12), boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 6)]),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final docs = store.of('doc').where((d) => d.data['in_pack'] == true).toList()..sort(byDateTime);
    final summary = doctorSummary(
      reminders: store.of('reminder'),
      docs: store.of('doc'),
      notes: store.of('note'),
      meds: store.of('med'),
      questions: store.of('question'),
    );
    final pages = <Widget>[
      SingleChildScrollView(
        child: paper([
          const Text('近况摘要', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          const Text('患者自己记录整理，仅供参考', textAlign: TextAlign.center, style: TextStyle(color: muted)),
          const SizedBox(height: 10),
          for (final e in summary)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: line))),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 92, child: Text(e.key, style: const TextStyle(color: muted, fontWeight: FontWeight.w600, fontSize: 17))),
                Expanded(child: Text(e.value, style: const TextStyle(fontSize: 18, height: 1.55))),
              ]),
            ),
        ]),
      ),
      for (final d in docs)
        SingleChildScrollView(
          child: paper([
            Text('${d.data['title'] ?? d.data['category']}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
            Text('${weekdayLabel(d.data['date'])}  ${d.data['hospital'] ?? ''}', textAlign: TextAlign.center, style: const TextStyle(color: muted)),
            const SizedBox(height: 10),
            if (filesOf(d).isNotEmpty)
              OriginalViewer(store: store, files: filesOf(d), tall: true)
            else ...[
              if ('${d.data['findings'] ?? ''}'.isNotEmpty) Text('${d.data['findings']}', style: const TextStyle(fontSize: 18, height: 1.6)),
              for (final m in itemsOf(d))
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: line))),
                  child: Row(children: [
                    Expanded(flex: 3, child: Text('${m['name']}', style: const TextStyle(fontSize: 17))),
                    Expanded(flex: 2, child: Text('${m['value']} ${m['unit'] ?? ''}', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: flagColor(itemFlag(m))))),
                    Expanded(flex: 2, child: Text(rangeText(m), style: const TextStyle(color: muted))),
                  ]),
                ),
            ],
          ]),
        ),
    ];
    return Scaffold(
      backgroundColor: const Color(0xffe9ebee),
      appBar: AppBar(
        backgroundColor: const Color(0xffe9ebee),
        title: Text('${page + 1} / ${pages.length}', style: const TextStyle(fontSize: 16)),
      ),
      body: SafeArea(
        child: Column(children: [
          Expanded(child: PageView(controller: controller, onPageChanged: (i) => setState(() => page = i), children: pages)),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(children: [
              Expanded(child: BigButton('上一页', tone: BigTone.outline, onPressed: page == 0 ? null : () => controller.previousPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut))),
              const SizedBox(width: 10),
              Expanded(child: BigButton('下一页', tone: BigTone.outline, onPressed: page >= pages.length - 1 ? null : () => controller.nextPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut))),
            ]),
          ),
        ]),
      ),
    );
  }
}

// ───────────────────────── 看病录音 ─────────────────────────

void openRecording(BuildContext context, RecordStore store) {
  if (!store.isFamily) {
    showUpsell(context, store, '看病录音、自动整理成笔记，是家庭版的功能。');
    return;
  }
  if (!store.canEdit()) {
    message(context, '你只能看${store.current.name}的资料，不能录音');
    return;
  }
  if (store.status.visitUsed >= store.status.visitLimit) {
    message(context, '本月的看病录音整理次数已经用完了');
    return;
  }
  showSheet<void>(
    context,
    Builder(
      builder: (s) => SheetFrame(title: '看病录音', children: [
        const Text('录音前，请先问一句医生：\n“我录一下音，回去好记住，可以吗？”', style: TextStyle(fontSize: 18, height: 1.7)),
        const SizedBox(height: 6),
        const Text('录音会转成文字并整理成笔记，整理完原始录音会删除，只留下文字。', style: TextStyle(color: muted, height: 1.6)),
        BigButton('医生同意了，开始录音', onPressed: () {
          Navigator.pop(s);
          Navigator.of(context).push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => RecordingPage(store: store)));
        }),
      ]),
    ),
  );
}

enum _Phase { starting, recording, working, failed }

class RecordingPage extends StatefulWidget {
  const RecordingPage({super.key, required this.store});
  final RecordStore store;

  @override
  State<RecordingPage> createState() => _RecordingPageState();
}

class _RecordingPageState extends State<RecordingPage> {
  late final String memberId = widget.store.current.id;
  final recorder = AudioRecorder();
  final watch = Stopwatch();
  final marks = <int>[];
  Timer? ticker;
  _Phase phase = _Phase.starting;
  int step = 0;
  String error = '';
  String? localPath, remotePath, taskId;
  List<Json>? lines;
  int duration = 0;

  static const steps = ['上传录音', '把录音变成文字', '分出医生和自己说的话', '整理成笔记'];

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      if (!await recorder.hasPermission()) {
        setState(() {
          phase = _Phase.failed;
          error = '没有麦克风权限。请到手机设置里允许“病程记录”使用麦克风。';
        });
        return;
      }
      final dir = await getTemporaryDirectory();
      localPath = '${dir.path}/visit_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await recorder.start(const RecordConfig(encoder: AudioEncoder.aacLc, sampleRate: 16000, numChannels: 1, bitRate: 64000), path: localPath!);
      watch.start();
      ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
      if (mounted) setState(() => phase = _Phase.recording);
    } catch (_) {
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
    await _process();
  }

  /// 失败后再试时，从失败的那一步接着做。
  Future<void> _process() async {
    setState(() => phase = _Phase.working);
    final store = widget.store;
    try {
      if (remotePath == null) {
        setState(() => step = 0);
        final bytes = await File(localPath!).readAsBytes();
        remotePath = await store.upload(recordingsBucket, bytes, contentType: 'audio/mp4', ext: 'm4a');
      }
      if (lines == null) {
        setState(() => step = 1);
        if (taskId == null) {
          final r = await store.client.functions.invoke('visit', body: {'action': 'submit', 'path': remotePath});
          taskId = '${(r.data as Map)['task_id']}';
        }
        for (var i = 0; i < 240; i++) {
          await Future<void>.delayed(const Duration(seconds: 3));
          final r = await store.client.functions.invoke('visit', body: {'action': 'status', 'task_id': taskId});
          final data = Map<String, dynamic>.from(r.data as Map);
          if (data['status'] == 'done') {
            lines = (data['lines'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
            break;
          }
          if (data['status'] == 'failed') {
            taskId = null;
            throw StateError('录音没能转成文字，请再试一次。');
          }
          if (i == 1 && mounted) setState(() => step = 2);
        }
        if (lines == null) throw StateError('转文字时间太长了，请稍后再试。');
        if (lines!.isEmpty) throw StateError('没有听清录音里的说话内容。');
      }
      setState(() => step = 3);
      final r = await store.client.functions.invoke('visit', body: {'action': 'summarize', 'lines': lines, 'date': newDay()});
      final sum = Map<String, dynamic>.from(r.data as Map);
      final roles = Map<String, dynamic>.from(sum['roles'] as Map? ?? const {});
      final data = <String, dynamic>{
        'date': newDay(),
        'title': '${sum['title'] ?? ''}'.isEmpty ? '看病笔记' : sum['title'],
        'dur': duration,
        'marks': marks,
        'lines': [for (final l in lines!) {...l, 'who': roles['${l['speaker']}'] ?? '说话人'}],
        'sum': {'judge': sum['judge'] ?? [], 'meds': sum['meds'] ?? [], 'care': sum['care'] ?? []},
        'todos': sum['todos'] ?? [],
        'audio_deleted': true,
      };
      final id = await store.save('visit', data, memberId: memberId);
      await store.refreshStatus();
      await store.removeFiles(recordingsBucket, [remotePath!]);
      try {
        await File(localPath!).delete();
      } catch (_) {}
      if (!mounted) return;
      message(context, '笔记整理好了，请看一下对不对');
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => NotePage(store: store, id: id)));
    } catch (e) {
      if (mounted) {
        setState(() {
          phase = _Phase.failed;
          error = humanError(e);
        });
      }
    }
  }

  Future<void> _abandon() async {
    if (!await confirm(context, '不整理了？', '这次的录音会被删除。', ok: '删除')) return;
    try {
      await recorder.stop();
    } catch (_) {}
    if (remotePath != null) await widget.store.removeFiles(recordingsBucket, [remotePath!]);
    if (localPath != null) {
      try {
        await File(localPath!).delete();
      } catch (_) {}
    }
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
        body = Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          const Text('正在录音', style: TextStyle(color: rose, fontWeight: FontWeight.bold, fontSize: 18)),
          Text(mmss(watch.elapsed.inSeconds), style: big.displayMedium?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text(marks.isEmpty ? '医生说到重要的地方，点一下“这句重要”' : '已标了 ${marks.length} 处', style: const TextStyle(color: muted, fontSize: 16)),
          const SizedBox(height: 24),
          Row(children: [
            Expanded(
              child: BigButton('这句重要', tone: BigTone.outline, onPressed: () {
                setState(() => marks.add(watch.elapsed.inSeconds));
                message(context, '标好了');
              }),
            ),
            const SizedBox(width: 12),
            Expanded(child: BigButton('看完了', tone: BigTone.danger, onPressed: _finish)),
          ]),
          const SizedBox(height: 12),
          const Text('锁屏后会继续录音。', style: TextStyle(color: muted)),
        ]);
      case _Phase.working:
        body = Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('正在整理，请稍等', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 18),
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(children: [
                SizedBox(
                  width: 26,
                  height: 26,
                  child: i < step
                      ? const Icon(Icons.check_circle, color: teal)
                      : i == step
                          ? const CircularProgressIndicator(strokeWidth: 3)
                          : const Icon(Icons.radio_button_unchecked, color: line),
                ),
                const SizedBox(width: 12),
                Text(steps[i], style: TextStyle(fontSize: 17, color: i <= step ? ink : muted)),
              ]),
            ),
          const SizedBox(height: 12),
          const Text('录音越长，整理越久。可以放下手机，整理好会自动打开笔记。', style: TextStyle(color: muted, height: 1.6)),
        ]);
      case _Phase.failed:
        body = Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(error, style: const TextStyle(fontSize: 18, height: 1.6)),
          if (localPath != null && duration > 0) BigButton('再试一次', onPressed: _process),
          BigButton(duration > 0 ? '不整理了' : '关闭', tone: BigTone.outline, onPressed: duration > 0 ? _abandon : () => Navigator.pop(context)),
        ]);
    }
    return PopScope(
      canPop: phase == _Phase.failed || phase == _Phase.starting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && phase == _Phase.recording) _abandon();
      },
      child: Scaffold(appBar: AppBar(automaticallyImplyLeading: phase != _Phase.working), body: SafeArea(child: Padding(padding: const EdgeInsets.all(24), child: body))),
    );
  }
}

// ───────────────────────── 看病笔记 ─────────────────────────

class NotePage extends StatelessWidget {
  const NotePage({super.key, required this.store, required this.id});
  final RecordStore store;
  final String id;

  Future<void> addTodo(BuildContext context, Record v, int i) async {
    final todos = [for (final t in (v.data['todos'] as List? ?? const [])) Map<String, dynamic>.from(t as Map)];
    final t = todos[i];
    final rid = await openPlanEditor(context, store, preset: {
      'type': reminderTypes.contains(t['type']) ? t['type'] : '其他',
      'title': t['title'] ?? t['text'],
      'date': '${t['date'] ?? ''}'.isEmpty ? day(DateTime.now().add(const Duration(days: 1))) : t['date'],
      'time': '09:00',
      'note': '看病时医生交代的',
    });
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
          if (v == null) return const Center(child: Text('这条笔记已删除', style: TextStyle(color: muted)));
          final sum = Map<String, dynamic>.from(v.data['sum'] as Map? ?? const {});
          final todos = [for (final t in (v.data['todos'] as List? ?? const [])) Map<String, dynamic>.from(t as Map)];
          final lines = [for (final l in (v.data['lines'] as List? ?? const [])) Map<String, dynamic>.from(l as Map)];
          final marks = [for (final m in (v.data['marks'] as List? ?? const [])) (m as num).toInt()];
          final near = <int>{
            for (final m in marks)
              if (lines.isNotEmpty)
                List.generate(lines.length, (i) => i).reduce((a, b) => ((numeric(lines[a]['start']) ?? 0) - m).abs() <= ((numeric(lines[b]['start']) ?? 0) - m).abs() ? a : b),
          };
          final reminders = store.of('reminder');
          Widget section(String title, List items) => items.isEmpty
              ? const SizedBox.shrink()
              : CardBox(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    for (final s in items) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('$s', style: const TextStyle(fontSize: 17, height: 1.7))),
                  ]),
                );
          return ListView(padding: const EdgeInsets.fromLTRB(18, 0, 18, 40), children: [
            Text('${weekdayLabel(v.data['date'])}，录音 ${((numeric(v.data['dur']) ?? 0) / 60).ceil()} 分钟', style: const TextStyle(color: muted)),
            Text('${v.data['title'] ?? '看病笔记'}', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(color: amberSoft, borderRadius: BorderRadius.circular(14)),
              child: const Text('这是 AI 整理的，可能有错。以医生说的和病历为准。', style: TextStyle(color: amber)),
            ),
            section('医生怎么说', sum['judge'] as List? ?? const []),
            section('用药', sum['meds'] as List? ?? const []),
            section('要注意', sum['care'] as List? ?? const []),
            if (todos.isNotEmpty) ...[
              const SectionLabel('要做的事'),
              Group(children: [
                for (var i = 0; i < todos.length; i++)
                  Builder(builder: (c) {
                    final t = todos[i];
                    final r = findReminder(t, reminders);
                    final daily = t['daily'] == true;
                    return Tile(
                      title: '${t['text']}',
                      trailing: daily
                          ? TextButton(onPressed: () => openJournal(context, store), child: const Text('去记一笔'))
                          : r != null
                              ? const Text('已在日程里', style: TextStyle(color: teal, fontWeight: FontWeight.w600))
                              : TextButton(onPressed: () => addTodo(context, v, i), child: const Text('加进日程')),
                    );
                  }),
              ]),
            ],
            if (lines.isNotEmpty)
              CardBox(
                padding: EdgeInsets.zero,
                child: ExpansionTile(
                  shape: const Border(),
                  title: const Text('看原来的对话', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('${lines.length} 段'),
                  childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  children: [
                    for (var i = 0; i < lines.length; i++)
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(top: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: near.contains(i) ? amberSoft : pageBg, borderRadius: BorderRadius.circular(12)),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${lines[i]['who'] ?? '说话人'} ${mmss(numeric(lines[i]['start']) ?? 0)}${near.contains(i) ? '　你标的重点' : ''}', style: const TextStyle(color: muted, fontSize: 13)),
                          Text('${lines[i]['text']}', style: const TextStyle(fontSize: 16, height: 1.6)),
                        ]),
                      ),
                  ],
                ),
              ),
            const Text('录音转成文字后已删除，只留下文字。', style: TextStyle(color: muted, fontSize: 13)),
            TextButton(
              onPressed: () async {
                if (!await confirm(context, '删除这条笔记？', '删除后不能恢复。', ok: '删除')) return;
                try {
                  await store.delete(v);
                  if (context.mounted) Navigator.pop(context);
                } catch (e) {
                  if (context.mounted) message(context, humanError(e));
                }
              },
              child: const Text('删除这条笔记', style: TextStyle(color: rose)),
            ),
          ]);
        },
      ),
    );
  }
}
