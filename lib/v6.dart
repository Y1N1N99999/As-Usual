import 'package:flutter/material.dart';

const v6Paper = Color(0xFFF6EFE4);
const v6Ink = Color(0xFF302C25);
const v6Sub = Color(0xFF6C6357);
const v6Action = Color(0xFF6E8B5A);
const v6Seal = Color(0xFF9B543D);
const v6Underline = Color(0xFF97523B);
const v6Mark = Color(0xFFAD6645);
const v6Alert = Color(0xFF944625);
const v6Line = Color(0x306C5333);

const v6Kai = 'LXGW WenKai';
const v6Sans = 'Noto Sans SC';

double v6Side(double width) {
  if (width <= 345) return 12;
  if (width <= 371) return 16;
  return 25;
}

class PaperBackdrop extends StatelessWidget {
  const PaperBackdrop({super.key, required this.child, this.flower = false});
  final Widget child;
  final bool flower;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: v6Paper,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const Positioned.fill(child: _PaperTexture()),
          if (flower) const Positioned.fill(child: _HalfFlower()),
          child,
        ],
      ),
    );
  }
}

class _PaperTexture extends StatelessWidget {
  const _PaperTexture();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        final h = box.maxHeight;
        final drawW = w > h * 0.564 ? w : h * 0.564;
        final drawH = drawW * 1848 / 851;
        Widget half({required bool mirror}) {
          return ClipRect(
            child: Align(
              alignment: mirror ? Alignment.bottomCenter : Alignment.topCenter,
              heightFactor: 0.5,
              child: Transform.flip(
                flipY: mirror,
                child: Image.asset(
                  'assets/paper/paper_v6.png',
                  width: drawW,
                  height: drawH,
                  fit: BoxFit.cover,
                  alignment: const Alignment(0, -0.06),
                ),
              ),
            ),
          );
        }

        return IgnorePointer(
          child: Opacity(
            opacity: 0.73,
            child: Column(
              children: [
                Expanded(child: half(mirror: false)),
                Expanded(child: half(mirror: true)),
              ],
            ),
          ),
        );
      },
    );
  }
}

class HalfFlowerBloom extends StatelessWidget {
  const HalfFlowerBloom({super.key});

  @override
  Widget build(BuildContext context) {
    return const IgnorePointer(child: _HalfFlower());
  }
}

class _HalfFlower extends StatelessWidget {
  const _HalfFlower();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth.isFinite
            ? box.maxWidth
            : MediaQuery.sizeOf(context).width;
        final room = box.maxHeight.isFinite ? box.maxHeight : width * 0.53;
        final pad = room * 0.12 < 26 ? room * 0.12 : 26.0;
        final radius = [
          width * 0.69,
          room - pad,
        ].reduce((a, b) => a < b ? a : b);
        if (radius < 24) return const SizedBox.shrink();
        return Align(
          alignment: Alignment.bottomCenter,
          child: Opacity(
            opacity: 0.69,
            child: ClipPath(
              clipper: const _HalfFlowerClipper(),
              child: SizedBox(
                width: radius * 2,
                height: radius,
                child: OverflowBox(
                  alignment: Alignment.bottomCenter,
                  maxHeight: radius * 2,
                  child: Transform.flip(
                    flipY: true,
                    child: Image.asset(
                      'assets/paper/paper_v6.png',
                      width: radius * 2,
                      height: radius * 2,
                      fit: BoxFit.fitWidth,
                      alignment: Alignment.topCenter,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _HalfFlowerClipper extends CustomClipper<Path> {
  const _HalfFlowerClipper();

  @override
  Path getClip(Size size) {
    return Path()..addOval(
      Rect.fromCenter(
        center: Offset(size.width / 2, size.height),
        width: size.width * 1.04,
        height: size.height * 2,
      ),
    );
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
    return SizedBox(
      height: 58,
      child: Row(
        children: [
          if (title == '如常') ...[
            const Text(
              '如常',
              style: TextStyle(
                fontFamily: v6Kai,
                fontSize: 40,
                height: 1.1,
                letterSpacing: 2.4,
                color: Color(0xFF2E2920),
              ),
            ),
            const SizedBox(width: 5),
            Container(
              width: 16,
              height: 19,
              alignment: Alignment.center,
              color: v6Seal,
              child: const Text(
                '安',
                style: TextStyle(
                  fontFamily: v6Sans,
                  fontSize: 11,
                  height: 1,
                  color: Color(0xFFF6EBD5),
                ),
              ),
            ),
          ] else
            Text(
              title,
              style: const TextStyle(
                fontFamily: v6Sans,
                fontSize: 26,
                color: v6Ink,
              ),
            ),
          const Spacer(),
          TextButton(
            onPressed: onProfile,
            child: Row(
              children: [
                Text(
                  profileLabel,
                  style: const TextStyle(
                    fontFamily: v6Sans,
                    fontSize: 15,
                    color: v6Sub,
                  ),
                ),
                const Icon(Icons.expand_more, size: 18, color: v6Sub),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String archiveLabel({required bool self, required String name}) =>
    self ? '我的档案' : '$name的档案';
