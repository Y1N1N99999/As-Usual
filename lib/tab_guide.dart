import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'ui_common.dart';

/// 旧的整页卡片用过这个键。点过「知道了」也不算看过新的分步引导。
const seenTabGuideKey = 'seen_tab_guide';

/// 分步引导走完或关掉之后才记下。
const seenTabWalkthroughKey = 'seen_tab_walkthrough';

final tabWalkthroughVisible = ValueNotifier<bool>(false);

const _guideStore = FlutterSecureStorage();

/// 只看新引导有没有走完。旧卡片记下的 [previousCard] 不算数。
bool tabWalkthroughShouldShow({String? previousCard, String? walkthrough}) {
  final oldCardDismissed = previousCard == '1';
  if (oldCardDismissed && walkthrough == '1') return false;
  return walkthrough != '1';
}

Future<void> loadTabGuide() async {
  try {
    final walkthrough = await _guideStore.read(key: seenTabWalkthroughKey);
    tabWalkthroughVisible.value = tabWalkthroughShouldShow(
      walkthrough: walkthrough,
    );
  } catch (_) {
    tabWalkthroughVisible.value = false;
  }
}

Future<void> dismissTabWalkthrough() async {
  tabWalkthroughVisible.value = false;
  try {
    await _guideStore.write(key: seenTabWalkthroughKey, value: '1');
  } catch (_) {}
}

class WalkStep {
  const WalkStep({
    required this.tab,
    required this.copy,
    this.besideHeading = false,
  });

  /// 底部栏里的位置：0 今天，1 报告，2 就诊，3 日程。
  final int tab;
  final String copy;

  /// 「今天」这一步的句子放在「今天想记点什么？」旁边，而不是贴着底栏。
  final bool besideHeading;
}

const walkSteps = [
  WalkStep(tab: 0, copy: '想到什么，就写一句。', besideHeading: true),
  WalkStep(tab: 1, copy: '检查报告收在这里'),
  WalkStep(tab: 2, copy: '要带什么、想问什么，先写在这儿。'),
  WalkStep(tab: 3, copy: '该检查、该吃药、该康复，都替你记着'),
];

const walkNextLabel = '下一步';
const walkDoneLabel = '知道了';
const walkSkipLabel = '跳过';

/// 一次只点亮一个底栏。前面三步点「下一步」才进入下一步，也可以点「跳过」结束。
/// 最后一步只显示「知道了」，点它才结束。点暗处不会自己跳。
class TabWalkthrough extends StatefulWidget {
  const TabWalkthrough({
    super.key,
    this.tabKeys,
    this.headingKey,
    this.tabRects,
    this.headingRect,
    required this.onFinished,
  });

  final List<GlobalKey>? tabKeys;
  final GlobalKey? headingKey;

  /// 测试里直接给出位置。正式页面改用 [tabKeys]。
  final List<Rect>? tabRects;
  final Rect? headingRect;
  final VoidCallback onFinished;

  @override
  State<TabWalkthrough> createState() => _TabWalkthroughState();
}

class _TabWalkthroughState extends State<TabWalkthrough> {
  int step = 0;
  var _revealedHeading = false;
  List<Rect>? _measuredTabs;
  Rect? _measuredHeading;

  WalkStep get current => walkSteps[step];

  bool get _last => step >= walkSteps.length - 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  void didUpdateWidget(TabWalkthrough oldWidget) {
    super.didUpdateWidget(oldWidget);
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  Future<void> _measure() async {
    if (!mounted || widget.tabRects != null) return;
    final keys = widget.tabKeys;
    if (keys == null) return;
    if (current.besideHeading && !_revealedHeading) {
      final heading = widget.headingKey?.currentContext;
      if (heading != null) {
        _revealedHeading = true;
        try {
          await Scrollable.ensureVisible(
            heading,
            alignment: 0.22,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOut,
          );
        } catch (_) {}
        if (!mounted) return;
      }
    }
    final overlay = context.findRenderObject();
    if (overlay is! RenderBox || !overlay.hasSize) return;
    Rect? localOf(BuildContext? target) {
      final box = target?.findRenderObject();
      if (box is! RenderBox || !box.hasSize) return null;
      final topLeft = overlay.globalToLocal(box.localToGlobal(Offset.zero));
      return topLeft & box.size;
    }

    final tabs = [
      for (final key in keys) localOf(key.currentContext) ?? Rect.zero,
    ];
    final heading = localOf(widget.headingKey?.currentContext);
    if (!mounted) return;
    if (_sameRects(_measuredTabs, tabs) && _measuredHeading == heading) return;
    setState(() {
      _measuredTabs = tabs;
      _measuredHeading = heading;
    });
  }

  bool _sameRects(List<Rect>? a, List<Rect> b) {
    if (a == null || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _finish() {
    widget.onFinished();
  }

  void _next() {
    if (_last) {
      _finish();
      return;
    }
    setState(() {
      step++;
      _revealedHeading = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  List<Rect> _holes(Size size) {
    final tabs = widget.tabRects ?? _measuredTabs;
    final holes = <Rect>[];
    if (tabs != null && current.tab >= 0 && current.tab < tabs.length) {
      final tab = tabs[current.tab];
      if (tab.width > 0 && tab.height > 0) holes.add(tab.inflate(4));
    }
    if (current.besideHeading) {
      final heading = widget.headingRect ?? _measuredHeading;
      if (heading != null && heading.width > 0 && heading.height > 0) {
        holes.add(heading.inflate(8));
      }
    }
    return holes;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final holes = _holes(size);
        final tabHole = holes.isEmpty ? null : holes.first;
        final headingHole = current.besideHeading && holes.length > 1
            ? holes.last
            : null;
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                key: const Key('walk_scrim'),
                onTap: () {},
                behavior: HitTestBehavior.opaque,
                child: CustomPaint(
                  painter: _ScrimPainter(holes),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
            _bubble(size, tabHole, headingHole),
          ],
        );
      },
    );
  }

  Widget _bubble(Size size, Rect? tabHole, Rect? headingHole) {
    final card = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: size.width - 32),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: line),
          boxShadow: const [
            BoxShadow(
              color: Color(0x2A1C2430),
              blurRadius: 28,
              offset: Offset(0, 12),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                current.copy,
                key: Key('walk_copy_$step'),
                style: const TextStyle(fontSize: 16, height: 1.4, color: ink),
              ),
              Row(
                children: [
                  if (!_last)
                    TextButton(
                      key: const Key('walk_skip'),
                      onPressed: lightPress(_finish),
                      child: const Text(
                        walkSkipLabel,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: ink,
                        ),
                      ),
                    ),
                  const Spacer(),
                  TextButton(
                    key: const Key('walk_next'),
                    onPressed: lightPress(_next),
                    child: Text(
                      _last ? walkDoneLabel : walkNextLabel,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: teal,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (headingHole != null) {
      final below = headingHole.bottom + 8;
      if (size.height - below > 96) {
        return Positioned(left: 16, right: 16, top: below, child: card);
      }
      return Positioned(
        left: 16,
        right: 16,
        top: 12,
        bottom: size.height - headingHole.top + 8,
        child: Align(alignment: Alignment.bottomLeft, child: card),
      );
    }

    final anchorTop = tabHole?.top ?? size.height - 88;
    final center = tabHole == null
        ? 0.0
        : ((tabHole.center.dx / size.width) * 2 - 1).clamp(-1.0, 1.0);
    return Positioned(
      left: 16,
      right: 16,
      top: 12,
      bottom: size.height - anchorTop + 10,
      child: Align(alignment: Alignment(center, 1), child: card),
    );
  }
}

class _ScrimPainter extends CustomPainter {
  _ScrimPainter(this.holes);
  final List<Rect> holes;

  @override
  void paint(Canvas canvas, Size size) {
    final shade = Path()..addRect(Offset.zero & size);
    for (final hole in holes) {
      shade.addRRect(RRect.fromRectAndRadius(hole, const Radius.circular(18)));
    }
    shade.fillType = PathFillType.evenOdd;
    canvas.drawPath(shade, Paint()..color = const Color(0x731C2430));
  }

  @override
  bool shouldRepaint(covariant _ScrimPainter old) => old.holes != holes;
}
