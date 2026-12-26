import 'dart:math' as math;

import 'package:flutter/material.dart';

const v6Paper = Color(0xFFFAF8F2);
const v6Ink = Color(0xFF232B28);
const v6Sub = Color(0xFF61675E);
const v6Action = Color(0xFF225E52);
const v6Seal = Color(0xFF9D462F);
const v6Underline = Color(0xFF9D462F);
const v6Mark = Color(0xFFAD6645);
const v6Alert = Color(0xFF944625);
const v6Line = Color(0xFFDCDED3);
const v6Day = Color(0xFF655D50);
const v6DayOn = Color(0xFF332D23);
const v6WeekdayOn = Color(0xFF874C35);
const v6NoteLabel = Color(0xFF807260);
const v6Logo = Color(0xFF232B28);

const v6Serif = 'Ruchang Serif';
const v6Sans = 'Noto Sans SC';

double v6Side(double width) {
  if (width <= 345) return 12;
  if (width <= 371) return 16;
  return 25;
}

/// 状态栏由系统占位。这里是状态栏下面到「如常」的留白，避免标题和安印顶格。
double v6MastTop(double height, {double textScale = 1}) {
  final tight = textScale > 1.25;
  if (height >= 851) return tight ? 12 : 16;
  if (height >= 810) return tight ? 10 : 12;
  if (height >= 720) return tight ? 10 : 12;
  return tight ? 10 : 12;
}

double v6TextScale(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(1);

class PaperBackdrop extends StatelessWidget {
  const PaperBackdrop({super.key, required this.child, this.flower = false});
  final Widget child;
  final bool flower;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(color: v6Paper, child: child);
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
      size: const Size(14, 14),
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
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path();
    if (down) {
      path.moveTo(2.5, 5);
      path.lineTo(7, 9.5);
      path.lineTo(11.5, 5);
    } else if (back) {
      path.moveTo(9, 2.5);
      path.lineTo(4.5, 7);
      path.lineTo(9, 11.5);
    } else {
      path.moveTo(5, 2.5);
      path.lineTo(9.5, 7);
      path.lineTo(5, 11.5);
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
    return Padding(
      padding: const EdgeInsets.only(top: 8, left: 5),
      child: ClipPath(
        clipper: const _SealClipper(),
        child: Container(
          width: 16,
          height: 19,
          alignment: Alignment.center,
          color: v6Seal,
          child: const Text(
            '安',
            style: TextStyle(
              fontFamily: v6Sans,
              fontSize: 12,
              height: 1,
              color: Color(0xFFF6EBD5),
            ),
          ),
        ),
      ),
    );
  }
}

class _SealClipper extends CustomClipper<Path> {
  const _SealClipper();

  @override
  Path getClip(Size size) {
    final w = size.width, h = size.height;
    return Path()
      ..moveTo(w * 0.08, h * 0.04)
      ..lineTo(w * 0.92, h * 0.02)
      ..lineTo(w * 0.99, h * 0.12)
      ..lineTo(w * 0.97, h * 0.88)
      ..lineTo(w * 0.90, h * 0.98)
      ..lineTo(w * 0.10, h * 0.97)
      ..lineTo(w * 0.02, h * 0.88)
      ..lineTo(w * 0.01, h * 0.14)
      ..close();
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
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
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: home ? 54 : 48),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            fit: FlexFit.loose,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: home
                  ? const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '如常',
                          style: TextStyle(
                            fontFamily: v6Serif,
                            fontSize: 40,
                            height: 1.32,
                            letterSpacing: 2.4,
                            color: v6Logo,
                          ),
                        ),
                        V6SealMark(),
                      ],
                    )
                  : Text(
                      title,
                      style: const TextStyle(
                        fontFamily: v6Serif,
                        fontSize: 30,
                        letterSpacing: 1.3,
                        height: 1.45,
                        color: v6Ink,
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: onProfile,
                style: TextButton.styleFrom(
                  foregroundColor: v6Sub,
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
                        style: const TextStyle(
                          fontFamily: v6Sans,
                          fontSize: 15,
                          color: v6Sub,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    const V6Chevron(down: true),
                  ],
                ),
              ),
            ),
          ),
        ],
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
    final baseDay = width <= 345 ? 26.0 : (width <= 371 ? 28.0 : 32.0);
    final daySize = math.min(baseDay, (cell - 10) / math.max(scale, 1) * 0.72);
    final weekSize = math.min(13.0, (cell - 8) / math.max(scale, 1) * 0.8);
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
                            style: TextStyle(
                              fontSize: weekSize,
                              color: on ? v6WeekdayOn : v6Sub,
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
                              style: TextStyle(
                                fontSize: daySize,
                                height: 40 / 32,
                                fontWeight: on
                                    ? FontWeight.w400
                                    : FontWeight.w300,
                                letterSpacing: 0,
                                color: on ? v6DayOn : v6Day,
                              ),
                            ),
                          ),
                        ),
                        Container(
                          width: 21,
                          height: 1.5,
                          color: on ? v6Seal : Colors.transparent,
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
        foregroundColor: primary ? const Color(0xFF372F24) : v6Action,
        minimumSize: const Size(44, 52),
        textStyle: const TextStyle(
          fontFamily: v6Sans,
          fontSize: 15,
          letterSpacing: 0.9,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          decoration: primary ? TextDecoration.underline : TextDecoration.none,
          decorationColor: const Color(0x66734E2C),
          decorationThickness: 1,
        ),
      ),
    );
  }
}

String archiveLabel({required bool self, required String name}) =>
    self ? '我的档案' : '$name的档案';
