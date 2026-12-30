import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'rc_svg.dart';

export 'rc_svg.dart';

const rcPaper = Color(0xFFF6F2E9);
const rcBrand = Color(0xFF193E35);
const rcPine = Color(0xFF244B44);
const rcInk = Color(0xFF223B33);
const rcDate = Color(0xFF345246);
const rcSoft = Color(0xFF52645A);
const rcMuted = Color(0xFF5A675F);
const rcRed = Color(0xFFA63A33);
const rcReverse = Color(0xFFFFFAF0);
const rcRule = Color(0xFFDFD8C8);
const rcUpper = Color(0xFFB7A782);
const rcLower = Color(0xFFC6B896);
const rcTail = Color(0xFF867354);
const rcAxis = Color(0xFFC9BDA7);
const rcDivision = Color(0xFFD9CFBE);
const rcNavLine = Color(0xFFD7CDB9);
const rcInlay = Color(0x69DCC891);
const rcScrim = Color(0x69211E19);
const rcLeaf = Color(0xFFCABC9F);

const rcSong = 'Ruchang Serif';
const rcData = 'Noto Sans SC';
const rcBrush = 'MaShanZheng';
const rcDayFont = 'Georgia';

const rcSongFallback = <String>[
  'Songti SC',
  'STSong',
  'Noto Serif CJK SC',
  'Noto Serif SC',
  'Source Han Serif SC',
  'SimSun',
  'Noto Sans SC',
  'serif',
];
const rcBrushFallback = <String>['Kaiti SC', 'KaiTi', rcSong, ...rcSongFallback];
const rcDayFallback = <String>['Times New Roman', 'serif'];
const rcDataFallback = <String>[
  'PingFang SC',
  'Noto Sans CJK SC',
  'Microsoft YaHei',
  'sans-serif',
];

const rcColumnMax = 430.0;
const rcGrain = 0.80;
const rcNarrowMax = 365.0;

enum RcSurface { home, inner, read, compare }

double rcPad(double width) => (width * 0.067).clamp(24.0, 28.0);

bool rcNarrow(double width) => width <= rcNarrowMax;

double rcTextScale(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(1);

bool rcReduceMotion(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context);

TextStyle rcSongStyle({
  required double size,
  FontWeight weight = FontWeight.w400,
  double height = 1.8,
  double trackingEm = 0.05,
  Color color = rcInk,
}) => TextStyle(
  // 随包宋体是标题子集，缺字时用完整正文字库，保证阅读。
  fontFamily: rcData,
  fontFamilyFallback: const [rcSong, ...rcSongFallback],
  fontSize: size,
  fontWeight: weight,
  height: height,
  letterSpacing: size * trackingEm,
  color: color,
);

TextStyle rcDataStyle({
  required double size,
  FontWeight weight = FontWeight.w500,
  double height = 1.6,
  Color color = rcInk,
}) => TextStyle(
  fontFamily: rcData,
  fontFamilyFallback: rcDataFallback,
  fontSize: size,
  fontWeight: weight,
  height: height,
  letterSpacing: 0,
  color: color,
  fontFeatures: const [ui.FontFeature.tabularFigures()],
);

TextStyle rcWordmarkStyle(double width) => TextStyle(
  fontFamily: rcSong,
  fontFamilyFallback: const [rcData, ...rcSongFallback],
  fontSize: rcNarrow(width) ? 40 : 44,
  fontWeight: FontWeight.w600,
  height: 1.25,
  letterSpacing: (rcNarrow(width) ? 40 : 44) * 0.095,
  color: rcBrand,
);

TextStyle rcPageTitleStyle() => rcSongStyle(
  size: 26,
  weight: FontWeight.w600,
  height: 1.48,
  trackingEm: 0.085,
  color: rcInk,
);

TextStyle rcSectionTitleStyle() => rcSongStyle(
  size: 20,
  weight: FontWeight.w600,
  height: 1.48,
  trackingEm: 0.10,
  color: rcInk,
);

TextStyle rcPanelTitleStyle() => rcSongStyle(
  size: 22,
  weight: FontWeight.w600,
  height: 1.48,
  trackingEm: 0.085,
  color: rcInk,
);

TextStyle rcBodyStyle() => rcSongStyle(size: 15, height: 1.8, trackingEm: 0.05);

TextStyle rcBylineStyle(double width) => rcSongStyle(
  size: rcNarrow(width) ? 13 : 14,
  height: 1.8,
  trackingEm: rcNarrow(width) ? 0.05 : 0.11,
  color: rcSoft,
);

TextStyle rcCaptionStyle(double width) => rcSongStyle(
  size: rcNarrow(width) ? 13.5 : 14,
  height: 24 / (rcNarrow(width) ? 13.5 : 14),
  trackingEm: rcNarrow(width) ? 0.05 : 0.09,
  color: rcDate,
);

TextStyle rcButtonStyle() => rcSongStyle(
  size: 16,
  weight: FontWeight.w600,
  height: 1.7,
  trackingEm: 0.10,
  color: rcReverse,
);

TextStyle rcRowTitleStyle(double width) => rcSongStyle(
  size: rcNarrow(width) ? 17 : 18,
  weight: FontWeight.w600,
  height: 1.55,
  trackingEm: 0.07,
  color: rcInk,
);

TextStyle rcRowMetaStyle(double width) => rcSongStyle(
  size: rcNarrow(width) ? 12 : 12.5,
  height: 1.7,
  trackingEm: 0.02,
  color: rcSoft,
);

TextStyle rcDateMajorStyle() => TextStyle(
  fontFamily: rcData,
  fontFamilyFallback: const [rcDayFont, ...rcDayFallback, ...rcDataFallback],
  fontSize: 28,
  fontWeight: FontWeight.w400,
  height: 1,
  letterSpacing: 0,
  color: rcDate,
  fontFeatures: const [ui.FontFeature.tabularFigures()],
);

TextStyle rcDateMinorStyle() =>
    rcSongStyle(size: 12, height: 1.5, trackingEm: 0.08, color: rcSoft);

TextStyle rcNavStyle({required bool selected}) => rcSongStyle(
  size: 12,
  weight: selected ? FontWeight.w700 : FontWeight.w400,
  height: 1.8,
  trackingEm: 0.10,
  color: selected ? rcPine : rcSoft,
);

/// 宣纸底。纹理异步铺上，不挡住启动。
class RcPaper extends StatefulWidget {
  const RcPaper({
    super.key,
    required this.child,
    this.surface = RcSurface.inner,
  });
  final Widget child;
  final RcSurface surface;

  @override
  State<RcPaper> createState() => _RcPaperState();
}

class _RcPaperState extends State<RcPaper> {
  ui.Image? paper;
  ui.Image? relief;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final paperBytes = await rootBundle.load('assets/paper/paper.png');
      final paperImage = await decodeImageFromList(
        paperBytes.buffer.asUint8List(),
      );
      ui.Image? reliefImage;
      if (widget.surface == RcSurface.home) {
        final reliefBytes = await rootBundle.load('assets/paper/surface.png');
        reliefImage = await decodeImageFromList(
          reliefBytes.buffer.asUint8List(),
        );
      }
      if (!mounted) {
        paperImage.dispose();
        reliefImage?.dispose();
        return;
      }
      setState(() {
        paper = paperImage;
        relief = reliefImage;
      });
    } catch (_) {}
  }

  @override
  void didUpdateWidget(covariant RcPaper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.surface != widget.surface &&
        widget.surface == RcSurface.home &&
        relief == null) {
      _load();
    }
  }

  @override
  void dispose() {
    paper?.dispose();
    relief?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reading =
        widget.surface == RcSurface.read || widget.surface == RcSurface.compare;
    return ColoredBox(
      color: rcPaper,
      child: CustomPaint(
        painter: _PaperPainter(
          paper: paper,
          relief: widget.surface == RcSurface.home ? relief : null,
          paperOpacity: reading ? rcGrain * 0.54 : rcGrain,
        ),
        child: widget.child,
      ),
    );
  }
}

class _PaperPainter extends CustomPainter {
  const _PaperPainter({
    required this.paper,
    required this.relief,
    required this.paperOpacity,
  });
  final ui.Image? paper;
  final ui.Image? relief;
  final double paperOpacity;

  @override
  void paint(Canvas canvas, Size size) {
    final dest = Offset.zero & size;
    if (paper != null) {
      paintImage(
        canvas: canvas,
        rect: dest,
        image: paper!,
        fit: BoxFit.fill,
        opacity: paperOpacity,
        filterQuality: FilterQuality.medium,
      );
    }
    if (relief != null) {
      final height = size.height * 0.36;
      final reliefRect = Rect.fromLTWH(0, 0, size.width, height);
      canvas.saveLayer(reliefRect, Paint()..blendMode = BlendMode.softLight);
      paintImage(
        canvas: canvas,
        rect: reliefRect,
        image: relief!,
        fit: BoxFit.fill,
        opacity: rcGrain * 0.65,
        filterQuality: FilterQuality.medium,
      );
      canvas.drawRect(
        reliefRect,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = ui.Gradient.linear(
            Offset(0, height * 0.79),
            Offset(0, height),
            const [Color(0xFF000000), Color(0x00000000)],
          ),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _PaperPainter oldDelegate) =>
      oldDelegate.paper != paper ||
      oldDelegate.relief != relief ||
      oldDelegate.paperOpacity != paperOpacity;
}

class RcSeal extends StatelessWidget {
  const RcSeal({super.key, this.shiftY = 4.5});
  final double shiftY;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      key: const Key('seal-an'),
      label: '安',
      image: true,
      child: Transform.translate(
        offset: Offset(0, shiftY),
        child: Transform.rotate(
          angle: -2 * math.pi / 180,
          child: const SizedBox(
            width: 17,
            height: 28,
            child: RcSvg(
              'assets/brand/an.svg',
              color: rcRed,
              width: 17,
              height: 28,
            ),
          ),
        ),
      ),
    );
  }
}

class RcSignature extends StatelessWidget {
  const RcSignature({super.key, this.word = '如常'});
  final String word;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(word, style: rcWordmarkStyle(width)),
          const SizedBox(width: 5),
          const RcSeal(),
        ],
      ),
    );
  }
}

class RcArt extends StatefulWidget {
  const RcArt({super.key, this.standard = false});
  final bool standard;

  @override
  State<RcArt> createState() => _RcArtState();
}

class _RcArtState extends State<RcArt> with SingleTickerProviderStateMixin {
  late final AnimationController _fade;
  ui.Image? image;

  @override
  void initState() {
    super.initState();
    _fade = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
    );
    _load();
  }

  Future<void> _load() async {
    try {
      final bytes = await rootBundle.load('assets/paper/landscape.png');
      final decoded = await decodeImageFromList(bytes.buffer.asUint8List());
      if (!mounted) {
        decoded.dispose();
        return;
      }
      setState(() => image = decoded);
      if (rcReduceMotion(context)) {
        _fade.value = 1;
      } else {
        _fade.forward();
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _fade.dispose();
    image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (image == null) return const SizedBox.shrink();
    return FadeTransition(
      opacity: Tween<double>(begin: 0.22, end: 1).animate(
        CurvedAnimation(parent: _fade, curve: Curves.easeOut),
      ),
      child: CustomPaint(
        painter: _ArtPainter(image: image!, standard: widget.standard),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _ArtPainter extends CustomPainter {
  const _ArtPainter({required this.image, required this.standard});
  final ui.Image image;
  final bool standard;

  @override
  void paint(Canvas canvas, Size size) {
    final dest = Offset.zero & size;
    canvas.saveLayer(dest, Paint()..color = const Color(0xF2FFFFFF));
    canvas.saveLayer(
      dest,
      Paint()
        ..blendMode = BlendMode.multiply
        ..colorFilter = const ColorFilter.matrix(<double>[
          0.7015, 0.2145, 0.054, 0, 0,
          0.1515, 0.7645, 0.054, 0, 0,
          0.1515, 0.2145, 0.604, 0, 0,
          0, 0, 0, 1, 0,
        ]),
    );
    paintImage(
      canvas: canvas,
      rect: dest,
      image: image,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.medium,
    );
    canvas.restore();

    final fadeX = standard
        ? ui.Gradient.linear(
            Offset.zero,
            Offset(size.width, 0),
            const [
              Color(0x00000000),
              Color(0xFF000000),
              Color(0xFF000000),
              Color(0x00000000),
            ],
            const [0, 0.12, 0.93, 1],
          )
        : ui.Gradient.linear(
            Offset.zero,
            Offset(size.width, 0),
            const [Color(0x00000000), Color(0xFF000000)],
            const [0, 0.21],
          );
    final fadeY = standard
        ? ui.Gradient.linear(
            Offset.zero,
            Offset(0, size.height),
            const [
              Color(0x00000000),
              Color(0xFF000000),
              Color(0xFF000000),
              Color(0x00000000),
            ],
            const [0, 0.09, 0.91, 0.99],
          )
        : ui.Gradient.linear(
            Offset(0, size.height * 0.73),
            Offset(0, size.height * 0.99),
            const [Color(0xFF000000), Color(0x00000000)],
          );
    canvas.drawRect(
      dest,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = fadeX,
    );
    canvas.drawRect(
      dest,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = fadeY,
    );
    if (!standard) {
      canvas.drawRect(
        dest,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = ui.Gradient.radial(
            Offset(size.width * 0.84, size.height * 0.84),
            math.max(size.width * 0.40, size.height * 0.36),
            const [Color(0x00000000), Color(0xFF000000)],
            const [0.2, 1],
          ),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ArtPainter oldDelegate) =>
      oldDelegate.image != image || oldDelegate.standard != standard;
}

class RcHero extends StatelessWidget {
  const RcHero({
    super.key,
    required this.byline,
    this.onByline,
    this.primary,
    this.caption,
    this.showArt = true,
    this.verticalTitle,
  });
  final String byline;
  final VoidCallback? onByline;
  final Widget? primary;
  final Widget? caption;
  final bool showArt;
  final String? verticalTitle;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final pad = rcPad(width);
    final content = width > rcColumnMax ? rcColumnMax : width;
    final c = content - pad * 2;
    final narrow = rcNarrow(width);
    final artWidth = c * (narrow ? 0.60 : 0.68);
    final hasArt = showArt;
    final hasVertical =
        verticalTitle != null && verticalTitle!.trim().isNotEmpty;
    return ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: hasArt || hasVertical ? (narrow ? 246 : 257) : 0,
      ),
      child: Padding(
        padding: EdgeInsets.only(
          top: narrow ? 35 : 38,
          bottom: narrow ? 19 : 20,
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            if (hasArt)
              Positioned(
                top: 0,
                right: -pad - 1,
                width: artWidth,
                height: artWidth,
                child: const IgnorePointer(child: RcArt()),
              ),
            if (hasVertical)
              Positioned(
                right: 2,
                bottom: 23,
                child: Text(
                  verticalTitle!,
                  style: TextStyle(
                    fontFamily: rcBrush,
                    fontFamilyFallback: rcBrushFallback,
                    fontSize: narrow ? 37 : 40,
                    height: 1,
                    letterSpacing: (narrow ? 37 : 40) * 0.04,
                    color: rcBrand,
                  ),
                ),
              ),
            Align(
              alignment: Alignment.topLeft,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: hasArt ? (c - artWidth * 0.72).clamp(120, c) : c,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const RcSignature(),
                    const SizedBox(height: 9),
                    GestureDetector(
                      onTap: onByline,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(byline, style: rcBylineStyle(width)),
                        ),
                      ),
                    ),
                    if (primary != null) ...[
                      const SizedBox(height: 24),
                      primary!,
                    ],
                    if (caption != null) ...[
                      const SizedBox(height: 16),
                      Padding(
                        padding: EdgeInsets.only(
                          right: hasVertical ? (narrow ? 37 : 40) + 12 : 0,
                        ),
                        child: DefaultTextStyle(
                          style: rcCaptionStyle(width),
                          child: caption!,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class RcSection extends StatelessWidget {
  const RcSection({
    super.key,
    required this.title,
    this.trailing,
  });
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Row(
        children: [
          Expanded(child: Text(title, style: rcSectionTitleStyle())),
          ?trailing,
        ],
      ),
    );
  }
}

class RcRule extends StatelessWidget {
  const RcRule({super.key});

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(top: 6),
      child: SizedBox(
        height: 7,
        width: double.infinity,
        child: CustomPaint(painter: _RulePainter()),
      ),
    );
  }
}

class _RulePainter extends CustomPainter {
  const _RulePainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawLine(
      Offset.zero,
      Offset(size.width, 0),
      Paint()
        ..color = rcUpper
        ..strokeWidth = 1,
    );
    canvas.drawRect(
      Rect.fromLTWH(0, 1, size.width, 1.5),
      Paint()..color = rcPaper,
    );
    canvas.drawLine(
      const Offset(0, 2.5),
      Offset(size.width, 2.5),
      Paint()
        ..color = rcLower
        ..strokeWidth = 1,
    );
    final tail = RcSvgArt.cached('assets/icons/tail.svg');
    if (tail != null) {
      canvas.save();
      canvas.translate(57, 0);
      RcSvgPainter(art: tail, color: rcTail).paint(canvas, const Size(18, 12));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _RulePainter oldDelegate) => false;
}

class RcRuleHost extends StatefulWidget {
  const RcRuleHost({super.key});

  @override
  State<RcRuleHost> createState() => _RcRuleHostState();
}

class _RcRuleHostState extends State<RcRuleHost> {
  @override
  void initState() {
    super.initState();
    if (RcSvgArt.cached('assets/icons/tail.svg') == null) {
      RcSvgArt.load('assets/icons/tail.svg').then((_) {
        if (mounted) setState(() {});
      }).catchError((_) {});
    }
  }

  @override
  Widget build(BuildContext context) => const RcRule();
}

class RcPrimaryButton extends StatelessWidget {
  const RcPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.wide = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final Widget? icon;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    return RcPress(
      onPressed: onPressed,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: wide ? double.infinity : 138,
          minHeight: wide ? 49 : 46,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: onPressed == null ? rcRule : rcPine,
            borderRadius: BorderRadius.circular(3),
          ),
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(1),
                border: Border.all(color: rcInlay, width: 0.5),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 1),
                child: Row(
                  mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (icon != null) ...[icon!, const SizedBox(width: 9)],
                    Text(label, style: rcButtonStyle()),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class RcPress extends StatefulWidget {
  const RcPress({super.key, required this.child, this.onPressed});
  final Widget child;
  final VoidCallback? onPressed;

  @override
  State<RcPress> createState() => _RcPressState();
}

class _RcPressState extends State<RcPress> {
  bool down = false;

  @override
  Widget build(BuildContext context) {
    final reduce = rcReduceMotion(context);
    return GestureDetector(
      onTapDown: widget.onPressed == null
          ? null
          : (_) => setState(() => down = true),
      onTapUp: widget.onPressed == null
          ? null
          : (_) => setState(() => down = false),
      onTapCancel: widget.onPressed == null
          ? null
          : () => setState(() => down = false),
      onTap: widget.onPressed,
      child: AnimatedOpacity(
        duration: reduce ? Duration.zero : const Duration(milliseconds: 80),
        opacity: down ? 0.72 : 1,
        child: AnimatedSlide(
          duration: reduce ? Duration.zero : const Duration(milliseconds: 80),
          offset: down && !reduce ? const Offset(0, 0.5 / 46) : Offset.zero,
          child: widget.child,
        ),
      ),
    );
  }
}

class RcEnter extends StatefulWidget {
  const RcEnter({super.key, required this.child});
  final Widget child;

  @override
  State<RcEnter> createState() => _RcEnterState();
}

class _RcEnterState extends State<RcEnter> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (rcReduceMotion(context)) {
        _controller.value = 1;
      } else {
        _controller.forward();
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curved = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    return FadeTransition(
      opacity: Tween<double>(begin: 0.4, end: 1).animate(curved),
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 5 / 400),
          end: Offset.zero,
        ).animate(curved),
        child: widget.child,
      ),
    );
  }
}

class RcBadge extends StatelessWidget {
  const RcBadge(this.text, {super.key, this.stamp = false});
  final String text;
  final bool stamp;

  @override
  Widget build(BuildContext context) {
    final badge = Transform.rotate(
      angle: -3 * math.pi / 180,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
        decoration: BoxDecoration(
          border: Border.all(color: rcRed, width: 1),
          borderRadius: BorderRadius.circular(2),
        ),
        child: Text(
          text,
          style: rcSongStyle(
            size: 12,
            weight: FontWeight.w700,
            height: 1.55,
            trackingEm: 0,
            color: rcRed,
          ),
        ),
      ),
    );
    if (!stamp || rcReduceMotion(context)) return badge;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 410),
      curve: Curves.easeOut,
      builder: (context, t, child) {
        final y = t < 0.65 ? -7 * (1 - t / 0.65) : 0.0;
        final scale = t < 0.65
            ? 1.32 - 0.36 * (t / 0.65)
            : 0.96 + 0.04 * ((t - 0.65) / 0.35);
        return Opacity(
          opacity: t < 0.65 ? 0.05 + 0.95 * (t / 0.65) : 1,
          child: Transform.translate(
            offset: Offset(0, y),
            child: Transform.scale(scale: scale, child: child),
          ),
        );
      },
      child: badge,
    );
  }
}

class RcTab extends StatelessWidget {
  const RcTab({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return RcPress(
      onPressed: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              label,
              style: rcSongStyle(
                size: 15,
                weight: selected ? FontWeight.w700 : FontWeight.w400,
                height: 1.4,
                trackingEm: 0.05,
                color: selected ? rcPine : rcSoft,
              ),
            ),
            const SizedBox(height: 2),
            Transform.rotate(
              angle: math.pi / 4,
              child: Container(
                width: 4,
                height: 4,
                color: selected ? rcPine : Colors.transparent,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class RcInnerHead extends StatelessWidget {
  const RcInnerHead({
    super.key,
    required this.title,
    this.trailing,
  });
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 36, bottom: 21),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            Expanded(child: Text(title, style: rcPageTitleStyle())),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

class RcField extends StatelessWidget {
  const RcField({super.key, required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 45),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: rcRule, width: 0.5)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: rcSongStyle(
                  size: 14,
                  height: 1.5,
                  trackingEm: 0.04,
                  color: rcSoft,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                value,
                textAlign: TextAlign.right,
                style: rcSongStyle(
                  size: 14,
                  weight: FontWeight.w600,
                  height: 1.5,
                  trackingEm: 0.02,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> rcWarmAssets() async {
  try {
    await Future.wait([
      RcSvgArt.load('assets/brand/an.svg'),
      RcSvgArt.load('assets/icons/tail.svg'),
      RcSvgArt.load('assets/icons/home.svg'),
      RcSvgArt.load('assets/icons/page.svg'),
      RcSvgArt.load('assets/icons/plus.svg'),
      RcSvgArt.load('assets/icons/archive.svg'),
      RcSvgArt.load('assets/icons/next.svg'),
    ]);
  } catch (_) {}
}
