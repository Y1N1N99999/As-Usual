import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// 解析随包 SVG 的 path，按原件绘制，不重绘印章或图标。
class RcSvgArt {
  RcSvgArt._(this.viewBox, this.paths);

  final Rect viewBox;
  final List<RcSvgPath> paths;

  static final _cache = <String, RcSvgArt>{};

  static RcSvgArt? cached(String asset) => _cache[asset];

  static Future<RcSvgArt> load(String asset) async {
    final hit = _cache[asset];
    if (hit != null) return hit;
    final raw = await rootBundle.loadString(asset);
    final art = parse(raw);
    _cache[asset] = art;
    return art;
  }

  static RcSvgArt parse(String raw) {
    final view = RegExp(
      r'viewBox="\s*([-\d.]+)\s+([-\d.]+)\s+([-\d.]+)\s+([-\d.]+)\s*"',
    ).firstMatch(raw);
    final box = view == null
        ? const Rect.fromLTWH(0, 0, 24, 24)
        : Rect.fromLTWH(
            double.parse(view[1]!),
            double.parse(view[2]!),
            double.parse(view[3]!),
            double.parse(view[4]!),
          );
    final paths = <RcSvgPath>[];
    for (final match in RegExp(r'<path\b([^>]*)/?>').allMatches(raw)) {
      final attrs = match[1]!;
      final d = RegExp(r'\bd="([^"]+)"').firstMatch(attrs)?[1];
      if (d == null || d.isEmpty) continue;
      paths.add(
        RcSvgPath(
          path: parseSvgPath(d),
          fill: _attr(attrs, 'fill'),
          stroke: _attr(attrs, 'stroke'),
          fillRule: _attr(attrs, 'fill-rule') ?? 'nonzero',
          strokeWidth: double.tryParse(_attr(attrs, 'stroke-width') ?? ''),
        ),
      );
    }
    for (final match in RegExp(r'<circle\b([^>]*)/?>').allMatches(raw)) {
      final attrs = match[1]!;
      final cx = double.parse(_attr(attrs, 'cx') ?? '0');
      final cy = double.parse(_attr(attrs, 'cy') ?? '0');
      final r = double.parse(_attr(attrs, 'r') ?? '0');
      paths.add(
        RcSvgPath(
          path: Path()..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: r)),
          fill: _attr(attrs, 'fill'),
          stroke: _attr(attrs, 'stroke'),
          fillRule: 'nonzero',
          strokeWidth: double.tryParse(_attr(attrs, 'stroke-width') ?? ''),
        ),
      );
    }
    for (final match in RegExp(r'<rect\b([^>]*)/?>').allMatches(raw)) {
      final attrs = match[1]!;
      final x = double.parse(_attr(attrs, 'x') ?? '0');
      final y = double.parse(_attr(attrs, 'y') ?? '0');
      final w = double.parse(_attr(attrs, 'width') ?? '0');
      final h = double.parse(_attr(attrs, 'height') ?? '0');
      final rx = double.tryParse(_attr(attrs, 'rx') ?? '') ?? 0;
      final rect = Rect.fromLTWH(x, y, w, h);
      paths.add(
        RcSvgPath(
          path: Path()
            ..addRRect(RRect.fromRectXY(rect, rx, rx)),
          fill: _attr(attrs, 'fill'),
          stroke: _attr(attrs, 'stroke'),
          fillRule: 'nonzero',
          strokeWidth: double.tryParse(_attr(attrs, 'stroke-width') ?? ''),
        ),
      );
    }
    return RcSvgArt._(box, paths);
  }

  static String? _attr(String attrs, String name) =>
      RegExp('$name="([^"]*)"').firstMatch(attrs)?[1];
}

class RcSvgPath {
  const RcSvgPath({
    required this.path,
    required this.fill,
    required this.stroke,
    required this.fillRule,
    required this.strokeWidth,
  });
  final Path path;
  final String? fill;
  final String? stroke;
  final String fillRule;
  final double? strokeWidth;
}

Path parseSvgPath(String d) {
  final path = Path();
  final tokens = _tokenize(d);
  var i = 0;
  var cx = 0.0, cy = 0.0, sx = 0.0, sy = 0.0;
  var lastC = Offset.zero, lastQ = Offset.zero;
  var lastCmd = '';

  double next() => tokens[i++] as double;
  bool hasNum() => i < tokens.length && tokens[i] is double;

  while (i < tokens.length) {
    final token = tokens[i];
    final cmd = token is String ? token : lastCmd;
    if (token is String) i++;
    lastCmd = cmd;
    final rel = cmd == cmd.toLowerCase();
    switch (cmd.toUpperCase()) {
      case 'M':
        var first = true;
        while (hasNum()) {
          var x = next(), y = next();
          if (rel) {
            x += cx;
            y += cy;
          }
          if (first) {
            path.moveTo(x, y);
            sx = x;
            sy = y;
            first = false;
          } else {
            path.lineTo(x, y);
          }
          cx = x;
          cy = y;
        }
        lastCmd = rel ? 'l' : 'L';
      case 'L':
        while (hasNum()) {
          var x = next(), y = next();
          if (rel) {
            x += cx;
            y += cy;
          }
          path.lineTo(x, y);
          cx = x;
          cy = y;
        }
      case 'H':
        while (hasNum()) {
          var x = next();
          if (rel) x += cx;
          path.lineTo(x, cy);
          cx = x;
        }
      case 'V':
        while (hasNum()) {
          var y = next();
          if (rel) y += cy;
          path.lineTo(cx, y);
          cy = y;
        }
      case 'C':
        while (hasNum()) {
          var x1 = next(), y1 = next(), x2 = next(), y2 = next(), x = next(), y = next();
          if (rel) {
            x1 += cx;
            y1 += cy;
            x2 += cx;
            y2 += cy;
            x += cx;
            y += cy;
          }
          path.cubicTo(x1, y1, x2, y2, x, y);
          lastC = Offset(x2, y2);
          cx = x;
          cy = y;
        }
      case 'S':
        while (hasNum()) {
          var x2 = next(), y2 = next(), x = next(), y = next();
          if (rel) {
            x2 += cx;
            y2 += cy;
            x += cx;
            y += cy;
          }
          final x1 = 2 * cx - lastC.dx;
          final y1 = 2 * cy - lastC.dy;
          path.cubicTo(x1, y1, x2, y2, x, y);
          lastC = Offset(x2, y2);
          cx = x;
          cy = y;
        }
      case 'Q':
        while (hasNum()) {
          var x1 = next(), y1 = next(), x = next(), y = next();
          if (rel) {
            x1 += cx;
            y1 += cy;
            x += cx;
            y += cy;
          }
          path.quadraticBezierTo(x1, y1, x, y);
          lastQ = Offset(x1, y1);
          cx = x;
          cy = y;
        }
      case 'T':
        while (hasNum()) {
          var x = next(), y = next();
          if (rel) {
            x += cx;
            y += cy;
          }
          final x1 = 2 * cx - lastQ.dx;
          final y1 = 2 * cy - lastQ.dy;
          path.quadraticBezierTo(x1, y1, x, y);
          lastQ = Offset(x1, y1);
          cx = x;
          cy = y;
        }
      case 'Z':
        path.close();
        cx = sx;
        cy = sy;
      default:
        break;
    }
  }
  return path;
}

List<Object> _tokenize(String d) {
  final out = <Object>[];
  final re = RegExp(r'([MmLlHhVvCcSsQqTtZz])|(-?\d*\.?\d+(?:e[-+]?\d+)?)');
  for (final m in re.allMatches(d)) {
    if (m[1] != null) {
      out.add(m[1]!);
    } else {
      out.add(double.parse(m[2]!));
    }
  }
  return out;
}

class RcSvgPainter extends CustomPainter {
  const RcSvgPainter({
    required this.art,
    required this.color,
    this.strokeWidth,
    this.fillOpacity = 0,
  });
  final RcSvgArt art;
  final Color color;
  final double? strokeWidth;
  final double fillOpacity;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / art.viewBox.width;
    final sy = size.height / art.viewBox.height;
    final scale = math.min(sx, sy);
    final dx = (size.width - art.viewBox.width * scale) / 2 - art.viewBox.left * scale;
    final dy = (size.height - art.viewBox.height * scale) / 2 - art.viewBox.top * scale;
    canvas.save();
    canvas.translate(dx, dy);
    canvas.scale(scale);
    for (final item in art.paths) {
      final path = Path.from(item.path)
        ..fillType = item.fillRule == 'evenodd'
            ? ui.PathFillType.evenOdd
            : ui.PathFillType.nonZero;
      final fill = item.fill;
      if (fill != null && fill != 'none') {
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.fill
            ..color = fill == 'currentColor' ? color : _parseColor(fill, color),
        );
      } else if (fillOpacity > 0) {
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.fill
            ..color = color.withValues(alpha: fillOpacity),
        );
      }
      final stroke = item.stroke;
      if (stroke != null && stroke != 'none') {
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = strokeWidth ?? item.strokeWidth ?? 1.55
            ..color = stroke == 'currentColor'
                ? color
                : _parseColor(stroke, color),
        );
      }
    }
    canvas.restore();
  }

  Color _parseColor(String raw, Color fallback) {
    if (raw.startsWith('#') && (raw.length == 7 || raw.length == 9)) {
      final hex = raw.substring(1);
      final value = int.tryParse(hex.length == 6 ? 'FF$hex' : hex, radix: 16);
      if (value != null) return Color(value);
    }
    return fallback;
  }

  @override
  bool shouldRepaint(covariant RcSvgPainter oldDelegate) =>
      oldDelegate.art != art ||
      oldDelegate.color != color ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.fillOpacity != fillOpacity;
}

class RcSvg extends StatefulWidget {
  const RcSvg(
    this.asset, {
    super.key,
    required this.color,
    this.width,
    this.height,
    this.strokeWidth,
    this.fillOpacity = 0,
    this.semanticLabel,
  });
  final String asset;
  final Color color;
  final double? width;
  final double? height;
  final double? strokeWidth;
  final double fillOpacity;
  final String? semanticLabel;

  @override
  State<RcSvg> createState() => _RcSvgState();
}

class _RcSvgState extends State<RcSvg> {
  RcSvgArt? art;

  @override
  void initState() {
    super.initState();
    art = RcSvgArt.cached(widget.asset);
    if (art == null) {
      RcSvgArt.load(widget.asset).then((value) {
        if (mounted) setState(() => art = value);
      }).catchError((_) {});
    }
  }

  @override
  void didUpdateWidget(covariant RcSvg oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset != widget.asset) {
      art = RcSvgArt.cached(widget.asset);
      if (art == null) {
        RcSvgArt.load(widget.asset).then((value) {
          if (mounted) setState(() => art = value);
        }).catchError((_) {});
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final child = art == null
        ? SizedBox(width: widget.width, height: widget.height)
        : CustomPaint(
            size: Size(widget.width ?? 20, widget.height ?? 20),
            painter: RcSvgPainter(
              art: art!,
              color: widget.color,
              strokeWidth: widget.strokeWidth,
              fillOpacity: widget.fillOpacity,
            ),
          );
    if (widget.semanticLabel == null) return child;
    return Semantics(label: widget.semanticLabel, image: true, child: child);
  }
}
