import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'rc_theme.dart';

const v6Paper = rcPaper;
const v6Ink = rcInk;
const v6Sub = rcSoft;
const v6Action = rcPine;
const v6Seal = rcRed;
const v6Underline = rcRed;
const v6Mark = rcRed;
const v6Alert = rcRed;
const v6Line = rcRule;
const v6Day = rcDate;
const v6DayOn = rcBrand;
const v6WeekdayOn = rcPine;
const v6NoteLabel = rcSoft;
const v6Logo = rcBrand;

const v6Serif = rcSong;
const v6Sans = rcData;

double v6Side(double width) => rcPad(width);

/// 状态栏由系统占位。页首上留白由主题页首自己计算。
double v6MastTop(double height, {double textScale = 1}) {
  return 0;
}

double v6TextScale(BuildContext context) => rcTextScale(context);

class PaperBackdrop extends StatelessWidget {
  const PaperBackdrop({
    super.key,
    required this.child,
    this.flower = false,
    this.surface = RcSurface.inner,
  });
  final Widget child;
  final bool flower;
  final RcSurface surface;

  @override
  Widget build(BuildContext context) {
    return RcPaper(surface: flower ? RcSurface.home : surface, child: child);
  }
}

class V6Chevron extends StatelessWidget {
  const V6Chevron({
    super.key,
    this.color = v6Sub,
    this.down = false,
    this.back = false,
  });
  final Color color;
  final bool down;
  final bool back;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(back ? 16 : 14, back ? 16 : 14),
      painter: _ChevronPainter(color: color, down: down, back: back),
    );
  }
}

class _ChevronPainter extends CustomPainter {
  const _ChevronPainter({
    required this.color,
    required this.down,
    required this.back,
  });
  final Color color;
  final bool down;
  final bool back;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.55
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path();
    if (down) {
      path.moveTo(size.width * 0.22, size.height * 0.38);
      path.lineTo(size.width * 0.50, size.height * 0.66);
      path.lineTo(size.width * 0.78, size.height * 0.38);
    } else if (back) {
      path.moveTo(size.width * 0.62, size.height * 0.22);
      path.lineTo(size.width * 0.34, size.height * 0.50);
      path.lineTo(size.width * 0.62, size.height * 0.78);
    } else {
      path.moveTo(size.width * 0.38, size.height * 0.22);
      path.lineTo(size.width * 0.66, size.height * 0.50);
      path.lineTo(size.width * 0.38, size.height * 0.78);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _ChevronPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.down != down ||
      oldDelegate.back != back;
}

class V6SealMark extends StatelessWidget {
  const V6SealMark({super.key});

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(left: 5),
      child: RcSeal(),
    );
  }
}

class V6Mast extends StatelessWidget {
  const V6Mast({
    super.key,
    required this.profileLabel,
    required this.onProfile,
    this.title = '如常',
  });
  final String title;
  final String profileLabel;
  final VoidCallback onProfile;

  @override
  Widget build(BuildContext context) {
    final home = title == '如常';
    return RcInnerHead(
      title: home ? '' : title,
      trailing: TextButton(
        onPressed: onProfile,
        style: TextButton.styleFrom(
          foregroundColor: rcSoft,
          padding: const EdgeInsets.fromLTRB(12, 12, 2, 12),
          minimumSize: const Size(44, 44),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                profileLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: rcBylineStyle(MediaQuery.sizeOf(context).width),
              ),
            ),
            const SizedBox(width: 4),
            const V6Chevron(down: true),
          ],
        ),
      ),
    );
  }
}

class V6WeekStrip extends StatelessWidget {
  const V6WeekStrip({
    super.key,
    required this.selected,
    required this.onSelect,
  });
  final DateTime selected;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final weekStart = selected.subtract(Duration(days: selected.weekday - 1));
    const names = ['一', '二', '三', '四', '五', '六', '日'];
    final width = MediaQuery.sizeOf(context).width;
    final scale = v6TextScale(context);
    final side = v6Side(width);
    final cell = (width - side * 2) / 7;
    final daySize = math.min(22.0, (cell - 10) / math.max(scale, 1) * 0.72);
    final weekSize = math.min(12.0, (cell - 8) / math.max(scale, 1) * 0.8);
    return Row(
      children: [
        for (var i = 0; i < 7; i++)
          Expanded(
            child: InkWell(
              onTap: () => onSelect(weekStart.add(Duration(days: i))),
              child: Builder(
                builder: (context) {
                  final day = weekStart.add(Duration(days: i));
                  final on =
                      day.year == selected.year &&
                      day.month == selected.month &&
                      day.day == selected.day;
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Column(
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            names[i],
                            style: rcSongStyle(
                              size: weekSize,
                              height: 1.4,
                              trackingEm: 0.08,
                              color: on ? rcPine : rcSoft,
                              weight: on ? FontWeight.w700 : FontWeight.w400,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        SizedBox(
                          width: double.infinity,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '${day.day}',
                              style: rcDateMajorStyle().copyWith(
                                fontSize: daySize,
                                color: on ? rcBrand : rcDate,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Transform.rotate(
                          angle: math.pi / 4,
                          child: Container(
                            width: 4,
                            height: 4,
                            color: on ? rcPine : Colors.transparent,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }
}

class V6TextAction extends StatelessWidget {
  const V6TextAction({
    super.key,
    required this.label,
    required this.onTap,
    this.primary = false,
  });
  final String label;
  final VoidCallback? onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: primary ? rcPine : rcSoft,
        minimumSize: const Size(44, 44),
        textStyle: rcSongStyle(
          size: 14,
          weight: primary ? FontWeight.w600 : FontWeight.w400,
          height: 1.5,
          trackingEm: 0.06,
          color: primary ? rcPine : rcSoft,
        ),
      ),
      child: Text(label),
    );
  }
}

String archiveLabel({required bool self, required String name}) =>
    self ? '我的档案' : '$name的档案';
