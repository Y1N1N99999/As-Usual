import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart' as share_plus;
import 'package:cross_file/cross_file.dart';
import 'domain.dart';
import 'lab_judge.dart';
import 'pro.dart';
import 'store.dart';
import 'ui_common.dart';

/// 整理理赔材料：选一段看病时间，勾选材料，生成带水印的 PDF，由用户自己发给保险公司。
class ClaimPage extends StatefulWidget {
  const ClaimPage({super.key, required this.store});
  final RecordStore store;

  @override
  State<ClaimPage> createState() => _ClaimPageState();
}

class _ClaimPageState extends State<ClaimPage> {
  late DateTime from, to;
  String label = '';
  final insurer = TextEditingController();
  Set<String>? selected;
  bool busy = false;

  ({DateTime from, DateTime to})? lastStay() {
    final docs = widget.store.of('doc');
    final out = docs.where((d) => d.data['category'] == '出院小结').firstOrNull;
    if (out == null) return null;
    final end = DateTime.tryParse('${out.data['date']}');
    if (end == null) return null;
    final adm = docs.where((d) => d.data['category'] == '病历' && '${d.data['title'] ?? ''}'.contains('入院') && '${d.data['date']}'.compareTo('${out.data['date']}') <= 0).firstOrNull;
    final start = DateTime.tryParse('${adm?.data['date'] ?? ''}');
    if (start == null) return null;
    return (from: start, to: end);
  }

  @override
  void initState() {
    super.initState();
    final s = lastStay();
    final now = dateOnly(DateTime.now());
    from = s?.from ?? now.subtract(const Duration(days: 30));
    to = s?.to ?? now;
    label = s == null ? '请确认看病时间' : '最近一次住院';
    selected = <String>{};
  }

  @override
  void dispose() {
    insurer.dispose();
    super.dispose();
  }

  List<Record> docsInRange() => widget.store.of('doc').where((d) {
        if (examDatePending(d.data)) return false;
        final x = '${d.data['date']}';
        return x.compareTo(day(from)) >= 0 && x.compareTo(day(to)) <= 0;
      }).toList()
        ..sort(byDateTime);

  List<Record> undatedDocs() => [
        for (final d in widget.store.of('doc'))
          if (examDatePending(d.data)) d,
      ];

  void setRange(DateTime f, DateTime t, String l) => setState(() {
        from = f;
        to = t;
        label = l;
        final keep = selected ?? <String>{};
        selected = {
          for (final d in docsInRange())
            if (keep.contains(d.id)) d.id,
        };
      });

  Future<void> generate(List<Record> docs) async {
    try {
      await widget.store.client.rpc('assert_claims_access');
    } catch (e) {
      if (!mounted) return;
      if ('$e'.toLowerCase().contains('family_required')) {
        await showUpsell(context, widget.store, '一键整理理赔材料是家庭版的功能。免费版可以先看看这段时间有哪些材料。');
        return;
      }
      message(context, humanError(e));
      return;
    }
    final chosen = docs.where((d) => selected!.contains(d.id)).toList();
    if (chosen.isEmpty) {
      message(context, '至少勾选一份');
      return;
    }
    if (busy) return;
    setState(() => busy = true);
    try {
      final files = await buildClaimPdf(widget.store, chosen, insurer.text.trim().isEmpty ? '保险公司' : insurer.text.trim(), from, to);
      final result = await share_plus.Share.shareXFiles(files.map((f) => XFile(f.path)).toList(), text: '理赔材料（${widget.store.current.name}，${monthDay(day(from))}到${monthDay(day(to))}）');
      final status = switch (result.status) {
        share_plus.ShareResultStatus.dismissed => '已取消分享',
        share_plus.ShareResultStatus.unavailable => '分享结果未知',
        share_plus.ShareResultStatus.success => '已调起分享，送达未确认',
      };
      await widget.store.save('claim', {
        'date': newDay(),
        'title': '理赔材料',
        'insurer': insurer.text.trim().isEmpty ? '保险公司' : insurer.text.trim(),
        'n': chosen.length,
        'from': day(from),
        'to': day(to),
        'share_status': status,
        'ids': [for (final d in chosen) d.id],
      });
      if (mounted) message(context, status);
    } catch (e) {
      if (mounted) message(context, e is FlutterError || e is StateError ? '$e'.replaceFirst('Bad state: ', '') : humanError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final docs = docsInRange();
    final undated = undatedDocs();
    selected ??= <String>{};
    final stay = lastStay();
    final now = dateOnly(DateTime.now());
    final groups = <String, bool Function(Record)>{
      '费用票据': (d) => d.data['category'] == '费用票据',
      '病历和出院小结': (d) => ['病历', '出院小结', '药单医嘱'].contains(d.data['category']),
      '检查报告': (d) => !['费用票据', '病历', '出院小结', '药单医嘱'].contains(d.data['category']),
    };
    final history = store.of('claim');
    Future<void> pick(bool isFrom) async {
      final d = await showDatePicker(context: context, initialDate: isFrom ? from : to, firstDate: DateTime(2000), lastDate: now);
      if (d == null) return;
      final nextFrom = isFrom ? d : from;
      final nextTo = isFrom ? to : d;
      if (nextFrom.isAfter(nextTo)) {
        message(context, '开始日期不能晚于结束日期');
        return;
      }
      setRange(nextFrom, nextTo, '');
    }

    return Scaffold(
      appBar: AppBar(title: const Text('整理理赔材料')),
      body: ListView(padding: const EdgeInsets.fromLTRB(18, 0, 18, 40), children: [
        Text('${store.current.name}的资料', style: const TextStyle(color: muted)),
        const SizedBox(height: 8),
        CardBox(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('报销哪段时间的看病？', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (stay != null) ChoiceChip(label: const Text('最近一次住院'), selected: label == '最近一次住院', onSelected: (_) => setRange(stay.from, stay.to, '最近一次住院')),
              ChoiceChip(label: const Text('最近 30 天'), selected: label == '最近 30 天', onSelected: (_) => setRange(now.subtract(const Duration(days: 30)), now, '最近 30 天')),
              ChoiceChip(label: const Text('最近 90 天'), selected: label == '最近 90 天', onSelected: (_) => setRange(now.subtract(const Duration(days: 90)), now, '最近 90 天')),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: lightPress(() => pick(true)), child: Text('从 ${monthDay(day(from))}'))),
              const SizedBox(width: 10),
              Expanded(child: OutlinedButton(onPressed: lightPress(() => pick(false)), child: Text('到 ${monthDay(day(to))}'))),
            ]),
          ]),
        ),
        if (from.isAfter(to))
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text('开始日期不能晚于结束日期', style: TextStyle(color: rose)),
          ),
        if (docs.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('这段时间没有报告和票据', textAlign: TextAlign.center, style: TextStyle(color: muted))),
        if (undated.isNotEmpty) ...[
          const SectionLabel('日期待补'),
          Group(children: [
            for (final d in undated)
              ListTile(
                title: Text(reportTitle(d.data)),
                subtitle: const Text('检查日期待核对，补日期后才能勾选'),
              ),
          ]),
        ],
        for (final g in groups.entries)
          if (docs.any(g.value)) ...[
            SectionLabel(g.key),
            Group(children: [
              for (final d in docs.where(g.value))
                CheckboxListTile(
                  value: selected!.contains(d.id),
                  onChanged: (v) => setState(() => v == true ? selected!.add(d.id) : selected!.remove(d.id)),
                  title: Text(reportTitle(d.data)),
                  subtitle: Text('${monthDay(d.data['date'])}，${reportHospital(d.data)}'),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
            ]),
          ],
        Container(
          padding: const EdgeInsets.all(14),
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(color: tealSoft, borderRadius: BorderRadius.circular(14)),
          child: const Text('随手记、看病录音和笔记不会放进理赔材料。只发你勾选的这几份。', style: TextStyle(color: teal)),
        ),
        TextField(controller: insurer, decoration: const InputDecoration(labelText: '交给哪家保险公司', fillColor: Colors.white)),
        BigButton(busy ? '正在生成…' : '生成理赔材料（${docs.where((d) => selected!.contains(d.id)).length} 份）', onPressed: busy || selected!.isEmpty ? null : () => generate(docs)),
        const SectionLabel('整理记录'),
        if (history.isEmpty)
          const Padding(padding: EdgeInsets.all(12), child: Text('还没有整理过', style: TextStyle(color: muted)))
        else
          Group(children: [
            for (final h in history)
              Tile(title: '${monthDay(h.data['date'])} ${h.data['share_status'] ?? '送达未知'}', subtitle: '${h.data['n']} 份材料，填写对象 ${h.data['insurer']}，看病时间 ${monthDay(h.data['from'])} 到 ${monthDay(h.data['to'])}'),
          ]),
      ]),
    );
  }
}

/// 生成理赔材料 PDF：第一页清单，后面每份材料一页；每页都有水印。PDF 原件另外附上。
Future<List<File>> buildClaimPdf(RecordStore store, List<Record> docs, String insurer, DateTime from, DateTime to) async {
  pw.Font font;
  try {
    final data = await rootBundle.load('assets/fonts/NotoSansSC-Regular.ttf');
    if (data.lengthInBytes < 100000) {
      throw StateError('本版本暂不能生成理赔材料，已存资料不受影响');
    }
    font = pw.Font.ttf(data);
    final probe = pw.Document(theme: pw.ThemeData.withFont(base: font, bold: font));
    probe.addPage(
      pw.Page(
        build: (_) => pw.Text(
          '如常理赔材料，姓名与标点。',
          style: pw.TextStyle(font: font, fontSize: 14),
        ),
      ),
    );
    final laidOut = await probe.save();
    if (laidOut.length < 200) {
      throw StateError('本版本暂不能生成理赔材料，已存资料不受影响');
    }
  } catch (_) {
    throw StateError('本版本暂不能生成理赔材料，已存资料不受影响');
  }
  final theme = pw.ThemeData.withFont(base: font, bold: font);
  final mark = '仅用于$insurer理赔，${monthDay(newDay())}生成';
  final pageTheme = pw.PageTheme(
    pageFormat: PdfPageFormat.a4,
    theme: theme,
    margin: const pw.EdgeInsets.all(36),
    buildForeground: (_) => pw.FullPage(
      ignoreMargins: true,
      child: pw.Watermark.text(mark, style: pw.TextStyle(font: font, color: PdfColor.fromInt(0x22B83C62), fontSize: 30)),
    ),
  );
  final name = store.current.name;
  final doc = pw.Document(theme: theme);
  final extra = <File>[];
  final dir = await getTemporaryDirectory();

  doc.addPage(pw.MultiPage(
    pageTheme: pageTheme,
    build: (_) => [
      pw.Center(child: pw.Text('理赔材料清单', style: pw.TextStyle(fontSize: 22))),
      pw.SizedBox(height: 4),
      pw.Center(child: pw.Text('由本人及家属整理并主动提交', style: const pw.TextStyle(fontSize: 11, color: PdfColors.grey700))),
      pw.SizedBox(height: 16),
      pw.Text('姓名：$name'),
      pw.Text('填写对象：$insurer'),
      pw.Text('看病时间：${day(from)} 到 ${day(to)}'),
      pw.Text('材料：${docs.length} 份'),
      pw.SizedBox(height: 10),
      for (var i = 0; i < docs.length; i++)
        pw.Text('${i + 1}. ${reportTitle(docs[i].data)}，${docs[i].data['date']}${filesOf(docs[i]).any((f) => f['mime'] == 'application/pdf') ? '（PDF 原件另附，未加本次水印）' : ''}'),
      pw.SizedBox(height: 16),
      pw.Text('本材料仅用于本次理赔，不得用于核保、定价或其他用途。', style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
    ],
  ));

  for (final d in docs) {
    final title = '${reportTitle(d.data)}  ${d.data['date']}  ${reportHospital(d.data)}';
    final images = <Uint8List>[];
    for (final f in filesOf(d)) {
      final bytes = await store.download(originalsBucket, '${f['path']}');
      if (f['mime'] == 'application/pdf') {
        final file = File('${dir.path}/${reportTitle(d.data)}_${d.data['date']}_${extra.length + 1}.pdf');
        await file.writeAsBytes(bytes);
        extra.add(file);
      } else {
        images.add(bytes);
      }
    }
    if (images.isNotEmpty) {
      for (final img in images) {
        doc.addPage(pw.Page(
          pageTheme: pageTheme,
          build: (_) => pw.Column(children: [
            pw.Text(title, style: const pw.TextStyle(fontSize: 11)),
            pw.SizedBox(height: 6),
            pw.Expanded(child: pw.Image(pw.MemoryImage(img), fit: pw.BoxFit.contain)),
          ]),
        ));
      }
    } else if (filesOf(d).isEmpty) {
      final items = itemsOf(d);
      doc.addPage(pw.MultiPage(
        pageTheme: pageTheme,
        build: (_) => [
          pw.Text(title, style: const pw.TextStyle(fontSize: 14)),
          pw.SizedBox(height: 10),
          if ('${d.data['findings'] ?? ''}'.isNotEmpty) pw.Text('${d.data['findings']}'),
          if (items.isNotEmpty)
            pw.TableHelper.fromTextArray(
              headers: ['项目', '结果', '单位', '参考'],
              data: [for (final m in items) ['${m['name'] ?? ''}', '${m['value'] ?? ''}', '${m['unit'] ?? ''}', rangeText(m)]],
              cellStyle: const pw.TextStyle(fontSize: 10),
              headerStyle: const pw.TextStyle(fontSize: 10),
            ),
          pw.SizedBox(height: 8),
          pw.Text('（根据报告整理，原件请以医院出具的为准）', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
        ],
      ));
    }
  }

  final out = File('${dir.path}/理赔材料_${name}_${newDay()}.pdf');
  await out.writeAsBytes(await doc.save());
  return [out, ...extra];
}
