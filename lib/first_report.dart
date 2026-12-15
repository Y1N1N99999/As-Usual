import 'package:flutter/material.dart';
import 'domain.dart';
import 'store.dart';
import 'ui_common.dart';

/// 第一份报告存好之后，底部面板让用户选的下一步。
enum FirstReportNext { shoot, schedule, pack, later }

/// 把刚保存的报告放进就诊包。找不到记录时抛出 [StateError]，面板保持打开。
Future<void> markDocInPack(RecordStore store, String recordId) async {
  final doc = store.records.where((r) => r.id == recordId && r.kind == 'doc').firstOrNull;
  if (doc == null) {
    throw StateError('还没找到这份报告，可以在「就诊」的就诊包里再放一次');
  }
  if (doc.data['in_pack'] == true) return;
  await store.save('doc', {...doc.data, 'in_pack': true}, old: doc);
}

/// 报告存好之后，默认的下一步是记下下次复查。第一份报告还有别的选项，见 [showFirstReportSaved]。
Future<bool> showNextCheckPrompt(BuildContext context) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: ivory,
    barrierColor: const Color.fromRGBO(20, 30, 35, 0.38),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(cardRadius))),
    builder: (sheet) => NextCheckSheet(
      onSchedule: () => Navigator.pop(sheet, true),
      onLater: () => Navigator.pop(sheet, false),
    ),
  ).then((value) => value ?? false);
}

class NextCheckSheet extends StatelessWidget {
  const NextCheckSheet({super.key, required this.onSchedule, required this.onLater});
  final VoidCallback onSchedule;
  final VoidCallback onLater;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Center(
          child: Container(
            width: 44,
            height: 5,
            decoration: BoxDecoration(color: const Color(0xffd5dadd), borderRadius: BorderRadius.circular(3)),
          ),
        ),
        const SizedBox(height: 14),
        const Text('报告存好了', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        const Text('接下来可以记下下次复查的时间，到时候提醒你。', style: TextStyle(color: muted, height: 1.5)),
        BigButton('记下下次复查的时间', onPressed: onSchedule),
        TextButton(onPressed: lightPress(onLater), child: const Text('先这样', style: TextStyle(color: muted, fontSize: 15))),
      ]),
    );
  }
}

/// 只在这位家人的第一份报告保存成功后调用。
Future<FirstReportNext> showFirstReportSaved(
  BuildContext context, {
  required Json data,
  required Future<void> Function() onPack,
}) {
  return showModalBottomSheet<FirstReportNext>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: ivory,
    barrierColor: const Color.fromRGBO(20, 30, 35, 0.38),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(cardRadius))),
    builder: (sheet) => FirstReportSavedSheet(
      data: data,
      onShoot: () => Navigator.pop(sheet, FirstReportNext.shoot),
      onSchedule: () => Navigator.pop(sheet, FirstReportNext.schedule),
      onPack: onPack,
      onPacked: () => Navigator.pop(sheet, FirstReportNext.pack),
      onLater: () => Navigator.pop(sheet, FirstReportNext.later),
    ),
  ).then((value) => value ?? FirstReportNext.later);
}

class FirstReportSavedSheet extends StatefulWidget {
  const FirstReportSavedSheet({
    super.key,
    required this.data,
    required this.onShoot,
    required this.onSchedule,
    required this.onPack,
    required this.onPacked,
    required this.onLater,
  });

  final Json data;
  final VoidCallback onShoot;
  final VoidCallback onSchedule;
  final Future<void> Function() onPack;
  final VoidCallback onPacked;
  final VoidCallback onLater;

  @override
  State<FirstReportSavedSheet> createState() => _FirstReportSavedSheetState();
}

class _FirstReportSavedSheetState extends State<FirstReportSavedSheet> {
  bool busy = false;

  Future<void> pack() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await widget.onPack();
      if (mounted) widget.onPacked();
    } catch (e) {
      if (mounted) message(context, humanError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final headline = recognizedHeadline(widget.data);
    final count = recognizedItemCount(widget.data);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 30),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Center(
          child: Container(
            width: 44,
            height: 5,
            decoration: BoxDecoration(color: const Color(0xffd5dadd), borderRadius: BorderRadius.circular(3)),
          ),
        ),
        const SizedBox(height: 14),
        const Text('第一份报告存好了', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
        if (headline != null || count != null) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: tealSoft, borderRadius: BorderRadius.circular(cardRadius)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (headline != null) ...[
                const Text('认出来是', style: TextStyle(color: teal, fontSize: 14, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(headline, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, height: 1.35)),
              ],
              if (count != null)
                Padding(
                  padding: EdgeInsets.only(top: headline != null ? 4 : 0),
                  child: Text('识别出 $count 项结果', style: const TextStyle(color: muted, fontSize: 14)),
                ),
            ]),
          ),
        ],
        const Padding(
          padding: EdgeInsets.only(top: 18),
          child: Text('接下来可以', style: TextStyle(fontSize: 15, color: muted)),
        ),
        _step(
          icon: Icons.schedule_outlined,
          title: '记下下次复查的时间',
          subtitle: '到时候提醒你，并提前准备要带的报告',
          onTap: busy ? null : widget.onSchedule,
        ),
        _step(
          icon: Icons.add,
          title: shootEarlierTitle(widget.data),
          subtitle: '有两份同类报告，就能看到变化',
          onTap: busy ? null : widget.onShoot,
        ),
        _step(
          icon: Icons.folder_outlined,
          title: '放进就诊包',
          subtitle: '看病时一次给医生看',
          onTap: busy ? null : pack,
        ),
        TextButton(
          onPressed: lightPress(busy ? null : widget.onLater),
          child: const Text('先这样', style: TextStyle(color: muted, fontSize: 15)),
        ),
      ]),
    );
  }

  Widget _step({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback? onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Material(
        color: Colors.white,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(controlRadius),
          side: const BorderSide(color: line),
        ),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: tealSoft, borderRadius: BorderRadius.circular(12)),
                child: Icon(icon, color: teal, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700, height: 1.3)),
                  Text(subtitle, style: const TextStyle(fontSize: 13.5, color: muted, height: 1.4)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
