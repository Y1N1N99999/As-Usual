import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'compare.dart';
import 'domain.dart';
import 'paper.dart';
import 'ui_common.dart';
import 'v6.dart';

class ChangePill extends StatelessWidget {
  const ChangePill(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) {
    final (color, background) = switch (label) {
      '数值相同' || '长径变小' || '已记下' => (good, goodSoft),
      '数值增加' || '仍偏高' || '新出现' || '待核对' || '两次参考范围不同' => (
        remind,
        remindSoft,
      ),
      '数值减少' || '加重' || '长径变大' => (high, highSoft),
      '仍偏低' => (lowBlue, lowSoft),
      _ => (paperMuted, paper),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w700,
          fontSize: 13,
        ),
      ),
    );
  }
}

class LabCompareTable extends StatelessWidget {
  const LabCompareTable({
    super.key,
    required this.cards,
    this.onOpenDoc,
  });
  final List<LabCard> cards;
  final void Function(String docId)? onOpenDoc;

  @override
  Widget build(BuildContext context) {
    final dates = <String>{};
    final docByDate = <String, String>{};
    for (final card in cards) {
      for (final p in card.points) {
        dates.add(p.date);
        if (p.docId.isNotEmpty) docByDate[p.date] = p.docId;
      }
    }
    final cols = dates.toList()..sort();
    final recent = cols.length > 3 ? cols.sublist(cols.length - 3) : cols;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('血常规', style: TextStyle(fontSize: 17, color: paperInk)),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const SizedBox(
                    width: 108,
                    child: Text('项目', style: TextStyle(color: paperMuted)),
                  ),
                  for (final d in recent)
                    SizedBox(
                      width: 72,
                      child: InkWell(
                        onTap: docByDate[d] == null || onOpenDoc == null
                            ? null
                            : () => onOpenDoc!(docByDate[d]!),
                        child: Text(
                          d.length >= 10 ? d.substring(5).replaceAll('-', '.') : d,
                          textAlign: TextAlign.right,
                          style: const TextStyle(
                            color: paperMuted,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              for (final card in cards) ...[
                const Divider(color: paperLine),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 108,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(card.name, style: const TextStyle(color: paperInk)),
                          Text(
                            card.unit,
                            style: const TextStyle(
                              fontSize: 12,
                              color: paperMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    for (final d in recent)
                      SizedBox(
                        width: 72,
                        child: Text(
                          () {
                            final point = card.points
                                .where((p) => p.date == d)
                                .firstOrNull;
                            if (point == null) return '—';
                            return '${point.value}${point.printedFlag}';
                          }(),
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            color: card.points.any(
                                  (p) =>
                                      p.date == d &&
                                      (p.mark == '高了' ||
                                          p.mark == '低了' ||
                                          p.mark == '待核对'),
                                )
                                ? v6Alert
                                : paperInk,
                          ),
                        ),
                      ),
                  ],
                ),
                for (final p in card.points.where(
                  (p) => p.mark == '高了' || p.mark == '低了' || p.mark == '待核对',
                ))
                  Padding(
                    padding: const EdgeInsets.only(top: 6, bottom: 4),
                    child: Row(
                      children: [
                        Text(
                          '${p.date.length >= 10 ? '${p.date.substring(5, 7).replaceFirst(RegExp(r'^0'), '')}月${p.date.substring(8).replaceFirst(RegExp(r'^0'), '')}日' : p.date} · ${card.name}${p.mark == '待核对' ? '待核对' : p.mark == '低了' ? '偏低' : '偏高'}',
                          style: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFF765440),
                          ),
                        ),
                        const SizedBox(width: 12),
                        TextButton(
                          onPressed: p.docId.isEmpty || onOpenDoc == null
                              ? null
                              : () => onOpenDoc!(p.docId),
                          style: TextButton.styleFrom(foregroundColor: v6Ink),
                          child: const Row(
                            children: [
                              Text('查看原报告'),
                              SizedBox(width: 4),
                              V6Chevron(color: v6Ink),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          '箭头沿用原报告标记。点日期也能直接查看原件。',
          style: TextStyle(fontSize: 13, color: paperMuted),
        ),
      ],
    );
  }
}

class LabCompareView extends StatelessWidget {
  const LabCompareView({super.key, required this.cards, this.onOpenDoc});
  final List<LabCard> cards;
  final void Function(String docId)? onOpenDoc;

  @override
  Widget build(BuildContext context) {
    if (cards.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 28),
        child: Text(
          '这几次里没有超出参考范围的项目。\n参考范围空着的，不会算成异常。',
          textAlign: TextAlign.center,
          style: TextStyle(color: muted, height: 1.5),
        ),
      );
    }
    return Column(
      children: [
        for (final card in cards)
          LabCompareCardView(card, onOpenDoc: onOpenDoc),
      ],
    );
  }
}

class LabCompareCardView extends StatelessWidget {
  const LabCompareCardView(this.card, {super.key, this.onOpenDoc});
  final LabCard card;
  final void Function(String docId)? onOpenDoc;

  @override
  Widget build(BuildContext context) {
    final status = designStatus(card);
    final earlier = card.points.length >= 2
        ? card.points[card.points.length - 2]
        : null;
    final later = card.points.isEmpty ? null : card.points.last;
    final showRange =
        card.comparable &&
        earlier?.number != null &&
        later?.number != null &&
        (card.low != null || card.high != null) &&
        card.trend.length < 3;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  card.name,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: paperInk,
                  ),
                ),
              ),
              if (status.isNotEmpty) ChangePill(status),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (earlier != null)
                Expanded(
                  child: InkWell(
                    onTap: earlier.docId.isEmpty || onOpenDoc == null
                        ? null
                        : () => onOpenDoc!(earlier.docId),
                    child: _PairColumn(
                      label: '上次',
                      point: earlier,
                      unit: card.unit,
                    ),
                  ),
                ),
              if (earlier != null)
                const Padding(
                  padding: EdgeInsets.only(top: 28, left: 4, right: 4),
                  child: Icon(Icons.arrow_forward, size: 16, color: paperMuted),
                ),
              if (later != null)
                Expanded(
                  child: InkWell(
                    onTap: later.docId.isEmpty || onOpenDoc == null
                        ? null
                        : () => onOpenDoc!(later.docId),
                    child: _PairColumn(
                      label: earlier == null ? '这次' : '这次',
                      point: later,
                      unit: card.unit,
                    ),
                  ),
                ),
            ],
          ),
          if (showRange) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 36,
              width: double.infinity,
              child: CustomPaint(
                painter: _RangePainter(
                  low: card.low,
                  high: card.high,
                  previous: earlier!.number!,
                  current: later!.number!,
                ),
              ),
            ),
            if (card.low != null && card.high != null)
              Text(
                '绿带是参考范围  ${card.reference}',
                style: const TextStyle(color: paperMuted, fontSize: 12),
              ),
          ] else if (card.trend.length >= 2) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 48,
              width: double.infinity,
              child: CustomPaint(painter: _TrendPainter(card.trend)),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            compareSentence(card),
            style: const TextStyle(
              color: paperMuted,
              height: 1.45,
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }
}

class ImagingCardList extends StatelessWidget {
  const ImagingCardList({super.key, required this.cards, this.onSchedule});
  final List<ImagingCard> cards;
  final VoidCallback? onSchedule;

  @override
  Widget build(BuildContext context) {
    if (cards.isEmpty) return const SizedBox.shrink();
    final follow = cards
        .map((c) => c.followUp)
        .firstWhere((s) => s.isNotEmpty, orElse: () => '');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel('下次复查对比'),
        for (final card in cards) ImagingCompareCardView(card),
        if (follow.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '报告里写的复查建议',
                  style: TextStyle(color: muted, fontSize: 13),
                ),
                const SizedBox(height: 4),
                Text(
                  follow,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (onSchedule != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: FilledButton.tonal(
                      onPressed: lightPress(onSchedule),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(54),
                        backgroundColor: tealSoft,
                        foregroundColor: teal,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: const Text(
                        '按报告里的建议加复查日程',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text(
            compareDisclaimer,
            style: TextStyle(color: muted, fontSize: 13),
          ),
        ),
      ],
    );
  }
}

class ImagingCompareCardView extends StatelessWidget {
  const ImagingCompareCardView(this.card, {super.key});
  final ImagingCard card;

  @override
  Widget build(BuildContext context) {
    final pill = card.baseline
        ? '已记下'
        : (card.sizeChange.isNotEmpty
              ? card.sizeChange
              : (card.termChanges.any((t) => t.startsWith('新出现'))
                    ? '新出现'
                    : ''));
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  card.title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    height: 1.35,
                  ),
                ),
              ),
              if (pill.isNotEmpty) ChangePill(pill),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!card.baseline)
                Expanded(
                  child: _ImageColumn(
                    label: '上次',
                    date: card.earlierDate,
                    size: card.earlierSize,
                    terms: card.earlierTerms,
                  ),
                ),
              if (!card.baseline)
                const Padding(
                  padding: EdgeInsets.only(top: 28, left: 4, right: 4),
                  child: Icon(Icons.arrow_forward, size: 16, color: paperMuted),
                ),
              Expanded(
                child: _ImageColumn(
                  label: card.baseline ? '这次' : '这次',
                  date: card.currentDate,
                  size: card.currentSize,
                  terms: card.currentTerms,
                ),
              ),
            ],
          ),
          for (final line in card.termChanges)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                line,
                style: const TextStyle(fontSize: 15, height: 1.45, color: ink),
              ),
            ),
          if (card.reportWords.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '报告原文：${card.reportWords}',
                style: const TextStyle(color: muted, height: 1.45),
              ),
            ),
          if (card.baseline)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: Text(
                '这次的大小和描述已记下。下次再上传同一部位的影像报告，会和这次比。',
                style: TextStyle(color: muted, height: 1.45),
              ),
            ),
        ],
      ),
    );
  }
}

class _PairColumn extends StatelessWidget {
  const _PairColumn({
    required this.label,
    required this.point,
    required this.unit,
  });
  final String label;
  final LabPoint point;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final face = markFace(point.mark);
    final color = switch (point.mark) {
      '高了' || '不是阴性' => high,
      '低了' => lowBlue,
      '范围内' => paperInk,
      '待核对' => remind,
      _ => paperInk,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$label ${point.date.isEmpty ? '' : point.date}'.trim(),
          style: const TextStyle(color: paperMuted, fontSize: 12),
        ),
        if (point.hospital.isNotEmpty)
          Text(
            point.hospital,
            style: const TextStyle(color: paperMuted, fontSize: 12),
          ),
        if (point.reference.isNotEmpty)
          Text(
            '参考 ${point.reference}',
            style: const TextStyle(color: paperMuted, fontSize: 12),
          ),
        const SizedBox(height: 6),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: point.value,
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                  color: color,
                  height: 1.1,
                ),
              ),
              if (unit.isNotEmpty)
                TextSpan(
                  text: ' $unit',
                  style: const TextStyle(fontSize: 13, color: paperMuted),
                ),
            ],
          ),
        ),
        const SizedBox(height: 2),
        Text(
          face,
          style: TextStyle(
            color: color,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _ImageColumn extends StatelessWidget {
  const _ImageColumn({
    required this.label,
    required this.date,
    required this.size,
    required this.terms,
  });
  final String label;
  final String date;
  final String size;
  final String terms;

  @override
  Widget build(BuildContext context) {
    final when = date.isEmpty ? '日期没写' : monthDay(date);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$label $when',
          style: const TextStyle(color: paperMuted, fontSize: 12),
        ),
        const SizedBox(height: 6),
        Text(
          size,
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            color: paperInk,
            height: 1.2,
          ),
        ),
        if (terms.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            terms,
            style: const TextStyle(
              color: paperMuted,
              fontSize: 13,
              height: 1.35,
            ),
          ),
        ],
      ],
    );
  }
}

class _RangePainter extends CustomPainter {
  _RangePainter({
    required this.low,
    required this.high,
    required this.previous,
    required this.current,
  });
  final double? low;
  final double? high;
  final double previous;
  final double current;

  @override
  void paint(Canvas canvas, Size size) {
    final values = [previous, current, ?low, ?high];
    var minV = values.reduce(math.min);
    var maxV = values.reduce(math.max);
    if (minV == maxV) {
      minV -= 1;
      maxV += 1;
    }
    final pad = (maxV - minV) * 0.12;
    minV -= pad;
    maxV += pad;
    double x(double v) => 8 + (v - minV) / (maxV - minV) * (size.width - 16);
    final y = size.height / 2;
    if (low != null && high != null) {
      canvas.drawRRect(
        RRect.fromLTRBR(
          x(low!),
          y - 5,
          x(high!),
          y + 5,
          const Radius.circular(5),
        ),
        Paint()..color = goodSoft,
      );
    }
    canvas.drawLine(
      Offset(8, y),
      Offset(size.width - 8, y),
      Paint()
        ..color = paperLine
        ..strokeWidth = 2,
    );
    canvas.drawCircle(Offset(x(previous), y), 5, Paint()..color = lowBlue);
    canvas.drawCircle(Offset(x(current), y), 6, Paint()..color = good);
  }

  @override
  bool shouldRepaint(covariant _RangePainter oldDelegate) => true;
}

class _TrendPainter extends CustomPainter {
  _TrendPainter(this.points);
  final List<TrendPoint> points;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    final values = points.map((p) => p.value).toList();
    var bottom = values.reduce(math.min);
    var top = values.reduce(math.max);
    if (top == bottom) {
      top += 1;
      bottom -= 1;
    }
    double x(int i) => 8 + i * (size.width - 16) / (points.length - 1);
    double y(double v) =>
        8 + (1 - (v - bottom) / (top - bottom)) * (size.height - 16);
    final path = Path()..moveTo(x(0), y(points[0].value));
    for (var i = 1; i < points.length; i++) {
      path.lineTo(x(i), y(points[i].value));
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = good
        ..strokeWidth = 2.4
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );
    for (var i = 0; i < points.length; i++) {
      final abnormalPoint = points[i].flag.isNotEmpty;
      canvas.drawCircle(
        Offset(x(i), y(points[i].value)),
        i == points.length - 1 ? 4.5 : 3,
        Paint()..color = abnormalPoint ? high : good,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TrendPainter oldDelegate) => true;
}
