import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'compare.dart';
import 'domain.dart';
import 'ui_common.dart';

class ChangePill extends StatelessWidget {
  const ChangePill(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) {
    final (color, background) = switch (label) {
      '好转' || '恢复正常' || '长径变小' || '已记下' => (teal, tealSoft),
      '加重' || '长径变大' => (rose, roseSoft),
      '仍异常' || '新出现' => (amber, amberSoft),
      _ => (muted, pageBg),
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

class LabCompareView extends StatelessWidget {
  const LabCompareView({super.key, required this.cards});
  final List<LabCard> cards;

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
      children: [for (final card in cards) LabCompareCardView(card)],
    );
  }
}

class LabCompareCardView extends StatelessWidget {
  const LabCompareCardView(this.card, {super.key});
  final LabCard card;

  @override
  Widget build(BuildContext context) {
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
                  card.name,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (card.change.isNotEmpty) ChangePill(card.change),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            card.subtitle,
            style: const TextStyle(color: muted, fontSize: 13),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < card.points.length; i++) ...[
            if (i == card.points.length - 1 && card.points.length > 1)
              const _FollowUpRule(),
            _Reading(
              date: card.points[i].date,
              value: card.points[i].value,
              mark: card.points[i].mark,
              emphasize: i == card.points.length - 1,
            ),
          ],
          if (card.trend.length >= 2) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 52,
              width: double.infinity,
              child: CustomPaint(painter: _TrendPainter(card.trend)),
            ),
          ],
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
                      onPressed: onSchedule,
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
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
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
          const SizedBox(height: 12),
          if (!card.baseline) ...[
            _Reading(
              date: card.earlierDate,
              value: card.earlierSize,
              mark: card.earlierTerms,
              emphasize: false,
            ),
            const _FollowUpRule(),
          ],
          _Reading(
            date: card.currentDate,
            value: card.currentSize,
            mark: card.currentTerms,
            emphasize: true,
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

class _FollowUpRule extends StatelessWidget {
  const _FollowUpRule();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(child: Divider(color: line, height: 1)),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 8),
            child: Text('复查', style: TextStyle(color: muted, fontSize: 12)),
          ),
          Expanded(child: Divider(color: line, height: 1)),
        ],
      ),
    );
  }
}

class _Reading extends StatelessWidget {
  const _Reading({
    required this.date,
    required this.value,
    required this.mark,
    required this.emphasize,
  });
  final String date;
  final String value;
  final String mark;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    final color = switch (mark) {
      '高了' || '不是阴性' => rose,
      '低了' => blue,
      '范围内' => teal,
      _ => ink,
    };
    final when = date.isEmpty ? '日期没写' : monthDay(date);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(when, style: const TextStyle(color: muted, fontSize: 13)),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: emphasize ? 26 : 20,
                    fontWeight: FontWeight.w700,
                    color: color,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
          if (mark.isNotEmpty)
            Flexible(
              child: Text(
                mark,
                textAlign: TextAlign.right,
                style: TextStyle(
                  color: mark == '高了' || mark == '低了' || mark == '不是阴性'
                      ? color
                      : muted,
                  fontWeight: FontWeight.w600,
                  height: 1.35,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TrendPainter extends CustomPainter {
  _TrendPainter(this.points);
  final List<TrendPoint> points;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    final values = points.map((p) => p.value).toList();
    var low = values.reduce(math.min);
    var high = values.reduce(math.max);
    if (high == low) {
      high += 1;
      low -= 1;
    }
    double x(int i) => 8 + i * (size.width - 16) / (points.length - 1);
    double y(double v) =>
        8 + (1 - (v - low) / (high - low)) * (size.height - 16);
    final path = Path()..moveTo(x(0), y(points[0].value));
    for (var i = 1; i < points.length; i++) {
      path.lineTo(x(i), y(points[i].value));
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = teal
        ..strokeWidth = 2.4
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );
    for (var i = 0; i < points.length; i++) {
      final abnormalPoint = points[i].flag.isNotEmpty;
      canvas.drawCircle(
        Offset(x(i), y(points[i].value)),
        i == points.length - 1 ? 4.5 : 3,
        Paint()..color = abnormalPoint ? rose : teal,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TrendPainter oldDelegate) => true;
}
