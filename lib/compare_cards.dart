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
    final color = switch (label) {
      '待核对' || '两次参考范围不同' => v6Alert,
      _ => paperMuted,
    };
    return Text(
      label,
      style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 13),
    );
  }
}

typedef _LabColumn = ({String date, String docId});

List<_LabColumn> _recentColumns(List<LabCard> cards) {
  // Two different tests on one day must not share a value or an original.
  final cols =
      {
        for (final card in cards)
          for (final p in card.points) (date: p.date, docId: p.docId),
      }.toList()..sort((a, b) {
        final order = a.date.compareTo(b.date);
        return order == 0 ? a.docId.compareTo(b.docId) : order;
      });
  return cols.length > 3 ? cols.sublist(cols.length - 3) : cols;
}

bool labCompareNeedsVertical(List<LabCard> cards, double width) {
  if (width < 360) return true;
  for (final group in groupLabCards(cards)) {
    final recent = {
      for (final col in _recentColumns(group.value)) '${col.date}|${col.docId}',
    };
    for (final card in group.value) {
      for (final point in card.points) {
        if (point.printedFlag.isEmpty) continue;
        if (!recent.contains('${point.date}|${point.docId}')) return true;
      }
    }
  }
  return false;
}

String _columnLabel(_LabColumn col, List<_LabColumn> columns) {
  final sameDay = columns.where((c) => c.date == col.date).toList();
  final d = DateTime.tryParse(col.date);
  final year = d != null && d.year != DateTime.now().year ? '${d.year}年\n' : '';
  final suffix = sameDay.length > 1 ? ' · ${sameDay.indexOf(col) + 1}' : '';
  return '$year${monthDay(col.date)}$suffix';
}

class LabCompareTable extends StatelessWidget {
  const LabCompareTable({super.key, required this.cards, this.onOpenDoc});
  final List<LabCard> cards;
  final void Function(String docId)? onOpenDoc;

  @override
  Widget build(BuildContext context) {
    final groups = groupLabCards(cards);
    final byGroup = [for (final group in groups) _recentColumns(group.value)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var g = 0; g < groups.length; g++) ...[
          if (g > 0) const SizedBox(height: 22),
          Text(
            groups[g].key,
            style: const TextStyle(fontSize: 17, color: paperInk),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const Expanded(
                child: Text('项目', style: TextStyle(color: paperMuted)),
              ),
              for (final d in byGroup[g])
                SizedBox(
                  width: byGroup[g].length == 1 ? 88 : 72,
                  child: InkWell(
                    onTap: d.docId.isEmpty || onOpenDoc == null
                        ? null
                        : () => onOpenDoc!(d.docId),
                    child: Text(
                      _columnLabel(d, byGroup[g]),
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        color: paperMuted,
                        decoration: TextDecoration.underline,
                        decorationColor: v6Underline,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          for (final card in groups[g].value) ...[
            const Divider(color: v6Line, height: 18),
            _LabCompareRow(card: card, dates: byGroup[g], onOpenDoc: onOpenDoc),
          ],
        ],
        const SizedBox(height: 10),
        const Text(
          '每组列出最近三份。更早的原单标记写在对应项目下方，点日期查看原件。',
          style: TextStyle(fontSize: 13, color: paperMuted),
        ),
      ],
    );
  }
}

class _LabCompareRow extends StatelessWidget {
  const _LabCompareRow({
    required this.card,
    required this.dates,
    this.onOpenDoc,
  });
  final LabCard card;
  final List<_LabColumn> dates;
  final void Function(String docId)? onOpenDoc;

  @override
  Widget build(BuildContext context) {
    final range = card.reference.isNotEmpty
        ? card.reference
        : (card.points.isEmpty ? '' : card.points.last.reference);
    final meta = [
      if (card.unit.isNotEmpty) card.unit,
      if (range.isNotEmpty) '参考 $range',
    ].join('  ·  ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                keepLabNameTogether(card.name),
                style: const TextStyle(
                  fontSize: 16,
                  height: 1.35,
                  color: paperInk,
                ),
              ),
            ),
            for (final d in dates)
              SizedBox(
                width: dates.length == 1 ? 88 : 72,
                child: Text(
                  () {
                    final point = card.points
                        .where((p) => p.date == d.date && p.docId == d.docId)
                        .firstOrNull;
                    if (point == null) return '—';
                    final mark = point.printedFlag;
                    return mark.isEmpty ? point.value : '${point.value} $mark';
                  }(),
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: paperInk,
                  ),
                ),
              ),
          ],
        ),
        if (meta.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(
            meta,
            style: const TextStyle(
              fontSize: 13,
              height: 1.35,
              color: paperMuted,
            ),
          ),
        ],
        for (final p in card.points.where(
          (p) => p.printedFlag.isNotEmpty || p.mark == '待核对',
        ))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${monthDay(p.date)} · ${card.name} ${p.value}${card.unit.isEmpty ? '' : ' ${card.unit}'}${p.reference.isEmpty ? '' : '，参考 ${p.reference}'}${p.printedFlag.isEmpty ? '' : '，原单标记 ${p.printedFlag}'}${p.mark == '待核对' ? '，待核对' : ''}',
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: v6Sub,
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: p.docId.isEmpty || onOpenDoc == null
                        ? null
                        : () => onOpenDoc!(p.docId),
                    style: TextButton.styleFrom(
                      foregroundColor: v6Ink,
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      minimumSize: const Size(44, 36),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('查看原报告'),
                        SizedBox(width: 4),
                        V6Chevron(color: v6Ink),
                      ],
                    ),
                  ),
                ),
              ],
            ),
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
          '这几次记下的化验项目会列在这里。',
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
      padding: const EdgeInsets.fromLTRB(0, 12, 0, 12),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: v6Line)),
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
            padding: const EdgeInsets.fromLTRB(0, 12, 0, 8),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: v6Line)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '报告里写的复查建议',
                  style: TextStyle(color: paperMuted, fontSize: 13),
                ),
                const SizedBox(height: 4),
                Text(
                  follow,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: paperInk,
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
    final pill = card.baseline ? '已记下' : '';
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(0, 12, 0, 12),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: v6Line)),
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
    final face = point.printedFlag.isNotEmpty
        ? '原单标记 ${point.printedFlag}'
        : markFace(point.mark);
    const color = paperInk;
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
        if (face.isNotEmpty)
          Text(
            face,
            style: const TextStyle(
              color: paperMuted,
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
        Paint()..color = const Color(0x33225E52),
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
