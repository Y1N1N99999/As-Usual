import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import 'photo_edit.dart';
import 'ui_common.dart';

/// 框出这一页要留下的部分。取消则不改照片。
class PhotoCropPage extends StatefulWidget {
  const PhotoCropPage({super.key, required this.bytes});
  final Uint8List bytes;

  @override
  State<PhotoCropPage> createState() => _PhotoCropPageState();
}

class _PhotoCropPageState extends State<PhotoCropPage> {
  img.Image? _image;
  bool _failed = false;
  bool _busy = false;
  PhotoFrame? _fitted;
  FrameHandle? _handle;
  PhotoFrame? _startDisplay;
  Offset? _startLocal;
  double _left = photoCropInset;
  double _top = photoCropInset;
  double _right = 1 - photoCropInset;
  double _bottom = 1 - photoCropInset;

  @override
  void initState() {
    super.initState();
    final decoded = decodePhoto(widget.bytes);
    if (decoded == null || decoded.width < 2 || decoded.height < 2) {
      _failed = true;
    } else {
      _image = decoded;
    }
  }

  PhotoFrame _display(PhotoFrame fitted) => PhotoFrame(
    fitted.left + _left * fitted.width,
    fitted.top + _top * fitted.height,
    (_right - _left) * fitted.width,
    (_bottom - _top) * fitted.height,
  );

  void _begin(Offset local) {
    final fitted = _fitted;
    if (fitted == null || fitted.isEmpty || _busy) return;
    final display = _display(fitted);
    _handle = frameHandle(display, local.dx, local.dy, slop: 32);
    _startDisplay = display;
    _startLocal = local;
  }

  void _move(Offset local) {
    final fitted = _fitted;
    final handle = _handle;
    final start = _startDisplay;
    final origin = _startLocal;
    if (fitted == null ||
        fitted.isEmpty ||
        handle == null ||
        start == null ||
        origin == null) {
      return;
    }
    final next = dragFrame(
      start: start,
      handle: handle,
      dx: local.dx - origin.dx,
      dy: local.dy - origin.dy,
      bounds: fitted,
      minSize: minCropSide(fitted),
    );
    setState(() {
      _left = ((next.left - fitted.left) / fitted.width).clamp(0.0, 1.0).toDouble();
      _top = ((next.top - fitted.top) / fitted.height).clamp(0.0, 1.0).toDouble();
      _right = ((next.right - fitted.left) / fitted.width)
          .clamp(0.0, 1.0)
          .toDouble();
      _bottom = ((next.bottom - fitted.top) / fitted.height)
          .clamp(0.0, 1.0)
          .toDouble();
    });
  }

  Future<void> _confirm() async {
    final image = _image;
    final fitted = _fitted;
    if (image == null || fitted == null || fitted.isEmpty || _busy) return;
    setState(() => _busy = true);
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    try {
      final pixels = frameToPixels(
        _display(fitted),
        fitted,
        image.width,
        image.height,
      );
      final bytes = cropPhoto(widget.bytes, pixels);
      if (!mounted) return;
      Navigator.pop(context, bytes);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      message(context, humanError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('裁一下'),
          automaticallyImplyLeading: !_busy,
        ),
        body: SafeArea(
          child: _failed
              ? _FailedBody(
                  text: '这张照片裁不了，请重拍。',
                  onBack: () => Navigator.pop(context),
                )
              : Column(
                  children: [
                    const Padding(
                      padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
                      child: Text(
                        cropHintText,
                        style: TextStyle(fontSize: 18, height: 1.4),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final image = _image!;
                            final fitted = fittedFrame(
                              constraints.maxWidth,
                              constraints.maxHeight,
                              image.width,
                              image.height,
                            );
                            _fitted = fitted;
                            final crop = fitted.isEmpty
                                ? fitted
                                : _display(fitted);
                            return SizedBox(
                              key: const Key('crop_surface'),
                              width: constraints.maxWidth,
                              height: constraints.maxHeight,
                              child: Stack(
                                children: [
                                  Positioned(
                                    left: fitted.left,
                                    top: fitted.top,
                                    width: fitted.width,
                                    height: fitted.height,
                                    child: Image.memory(
                                      widget.bytes,
                                      fit: BoxFit.fill,
                                      gaplessPlayback: true,
                                    ),
                                  ),
                                  Positioned.fill(
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onPanStart: (d) =>
                                          _begin(d.localPosition),
                                      onPanUpdate: (d) =>
                                          _move(d.localPosition),
                                      child: CustomPaint(
                                        painter: _CropPainter(crop: crop),
                                        child: const SizedBox.expand(),
                                      ),
                                    ),
                                  ),
                                  if (!crop.isEmpty)
                                    Positioned(
                                      left: crop.left,
                                      top: crop.top,
                                      width: crop.width,
                                      height: crop.height,
                                      child: const IgnorePointer(
                                        child: SizedBox(
                                          key: Key('crop_box'),
                                          width: double.infinity,
                                          height: double.infinity,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: Row(
                        children: [
                          SizedBox(
                            height: 52,
                            child: TextButton(
                              key: const Key('crop_cancel'),
                              onPressed: _busy
                                  ? null
                                  : () => Navigator.pop(context),
                              child: const Text(
                                '取消',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: BigButton(
                              _busy ? '正在裁…' : '就留这块',
                              key: const Key('crop_confirm'),
                              onPressed: _busy ? null : _confirm,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _CropPainter extends CustomPainter {
  _CropPainter({required this.crop});
  final PhotoFrame crop;

  @override
  void paint(Canvas canvas, Size size) {
    if (crop.isEmpty) return;
    final hole = Rect.fromLTWH(crop.left, crop.top, crop.width, crop.height);
    final shade = Path()
      ..addRect(Offset.zero & size)
      ..addRect(hole)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(shade, Paint()..color = const Color(0x99000000));
    canvas.drawRect(
      hole,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..color = Colors.white,
    );
    canvas.drawRect(
      hole,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = teal,
    );
    final handle = Paint()..color = teal;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = Colors.white;
    for (final point in <Offset>[
      hole.topLeft,
      hole.topRight,
      hole.bottomLeft,
      hole.bottomRight,
      hole.topCenter,
      hole.bottomCenter,
      hole.centerLeft,
      hole.centerRight,
    ]) {
      canvas.drawCircle(point, 12, handle);
      canvas.drawCircle(point, 12, ring);
    }
  }

  @override
  bool shouldRepaint(covariant _CropPainter oldDelegate) =>
      oldDelegate.crop.left != crop.left ||
      oldDelegate.crop.top != crop.top ||
      oldDelegate.crop.width != crop.width ||
      oldDelegate.crop.height != crop.height;
}

/// 把字调得更醒目。已经拍糊的照片只会提高对比和锐度，变不回清楚原图。
class PhotoClarityPage extends StatefulWidget {
  const PhotoClarityPage({super.key, required this.bytes});
  final Uint8List bytes;

  @override
  State<PhotoClarityPage> createState() => _PhotoClarityPageState();
}

class _PhotoClarityPageState extends State<PhotoClarityPage> {
  img.Image? _preview;
  Uint8List? _shown;
  Timer? _wait;
  bool _failed = false;
  bool _busy = false;
  double _clarity = defaultClarity;
  double _brightness = 0;

  @override
  void initState() {
    super.initState();
    final decoded = decodePhoto(widget.bytes);
    if (decoded == null || decoded.width < 2 || decoded.height < 2) {
      _failed = true;
      return;
    }
    _preview = previewSized(decoded);
    _shown = widget.bytes;
    _queuePreview();
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  void _queuePreview() {
    _wait?.cancel();
    final tune = PhotoTune(clarity: _clarity, brightness: _brightness);
    final preview = _preview;
    if (tune.isIdentity || preview == null) {
      _shown = widget.bytes;
      return;
    }
    _wait = Timer(const Duration(milliseconds: 40), () {
      if (!mounted) return;
      try {
        final bytes = encodeTuned(preview, tune, quality: 80);
        setState(() => _shown = bytes);
      } catch (_) {
        return;
      }
    });
  }

  void _setClarity(double value) {
    _clarity = value;
    _queuePreview();
    setState(() {});
  }

  void _setBrightness(double value) {
    _brightness = value;
    _queuePreview();
    setState(() {});
  }

  void _reset() {
    _clarity = 0;
    _brightness = 0;
    _queuePreview();
    setState(() {});
  }

  Future<void> _confirm() async {
    if (_busy || _failed) return;
    setState(() => _busy = true);
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    try {
      final bytes = clarifyPhoto(
        widget.bytes,
        PhotoTune(clarity: _clarity, brightness: _brightness),
      );
      if (!mounted) return;
      Navigator.pop(context, bytes);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      message(context, humanError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown ?? widget.bytes;
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('调清楚'),
          automaticallyImplyLeading: !_busy,
        ),
        body: SafeArea(
          child: _failed
              ? _FailedBody(
                  text: '这张照片处理不了，请重拍。',
                  onBack: () => Navigator.pop(context),
                )
              : Column(
                  children: [
                    const Padding(
                      padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
                      child: Text(
                        '$clarityHintText\n$clarityLimitText',
                        style: TextStyle(fontSize: 17, height: 1.45),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Center(
                          child: Image.memory(
                            shown,
                            key: ValueKey(identityHashCode(shown)),
                            fit: BoxFit.contain,
                            gaplessPlayback: true,
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                      child: Column(
                        children: [
                          _slider(
                            label: '清楚',
                            low: '原来',
                            high: '更清楚',
                            value: _clarity,
                            min: 0,
                            max: 1,
                            sliderKey: const Key('clarity_slider'),
                            onChanged: _busy ? null : _setClarity,
                          ),
                          _slider(
                            label: '亮度',
                            low: '暗一点',
                            high: '亮一点',
                            value: _brightness,
                            min: -1,
                            max: 1,
                            sliderKey: const Key('brightness_slider'),
                            onChanged: _busy ? null : _setBrightness,
                          ),
                          SizedBox(
                            height: 48,
                            child: TextButton(
                              key: const Key('clarity_reset'),
                              onPressed: _busy ? null : _reset,
                              child: const Text(
                                '还原',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
                            child: Row(
                              children: [
                                SizedBox(
                                  height: 52,
                                  child: TextButton(
                                    key: const Key('clarity_cancel'),
                                    onPressed: _busy
                                        ? null
                                        : () => Navigator.pop(context),
                                    child: const Text(
                                      '取消',
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: BigButton(
                                    _busy ? '正在调…' : '用这张',
                                    key: const Key('clarity_confirm'),
                                    onPressed: _busy ? null : _confirm,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _slider({
    required String label,
    required String low,
    required String high,
    required double value,
    required double min,
    required double max,
    required Key sliderKey,
    required ValueChanged<double>? onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 8,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 14),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 26),
            ),
            child: Slider(
              key: sliderKey,
              value: value.clamp(min, max).toDouble(),
              min: min,
              max: max,
              onChanged: onChanged,
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(low, style: const TextStyle(fontSize: 16, color: muted)),
              Text(high, style: const TextStyle(fontSize: 16, color: muted)),
            ],
          ),
        ],
      ),
    );
  }
}

class _FailedBody extends StatelessWidget {
  const _FailedBody({required this.text, required this.onBack});
  final String text;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(text, style: const TextStyle(fontSize: 18, height: 1.45)),
          BigButton('返回', onPressed: onBack),
        ],
      ),
    );
  }
}
