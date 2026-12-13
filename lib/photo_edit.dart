import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// 打开「调清楚」时先给一个能看出来的程度，还可以再拉高或还原。
const defaultClarity = 0.6;

/// 裁剪框一开始向里收一点，边才抓得住。
const photoCropInset = 0.06;

/// 预览用的长边。确认时才按原图像素重做。
const previewMaxSide = 720;

const cropHintText = '拖动亮框，只留下要认的部分。';
const clarityHintText = '清楚会提高对比和锐度，字更醒目。';

/// 不承诺把已经拍糊的照片恢复成清楚原图。
const clarityLimitText = '已经拍糊的，变不成清楚原图。';

/// 还是 PDF、没有画成图片的那一页，不能按照片那样框。
bool canFramePage({required bool pdf}) => !pdf;

class PhotoTune {
  const PhotoTune({this.clarity = 0, this.brightness = 0});

  /// 0 是原图，1 是能调到的最清楚。只加对比和锐度。
  final double clarity;

  /// -1 更暗，0 不变，1 更亮。
  final double brightness;

  bool get isIdentity => clarity <= 0.0001 && brightness.abs() <= 0.0001;
}

class PixelCrop {
  const PixelCrop(this.x, this.y, this.width, this.height);
  final int x, y, width, height;
}

class PhotoFrame {
  const PhotoFrame(this.left, this.top, this.width, this.height);
  final double left, top, width, height;

  double get right => left + width;
  double get bottom => top + height;
  bool get isEmpty => width <= 0 || height <= 0;
}

enum FrameHandle {
  move,
  left,
  right,
  top,
  bottom,
  topLeft,
  topRight,
  bottomLeft,
  bottomRight,
}

/// 照片在预览区域里按比例放下的位置。
PhotoFrame fittedFrame(double viewW, double viewH, int imageW, int imageH) {
  if (viewW <= 0 || viewH <= 0 || imageW < 1 || imageH < 1) {
    return const PhotoFrame(0, 0, 0, 0);
  }
  final scale = math.min(viewW / imageW, viewH / imageH);
  final w = imageW * scale;
  final h = imageH * scale;
  return PhotoFrame((viewW - w) / 2, (viewH - h) / 2, w, h);
}

/// 手指能抓住的最短边。小图就不再往里收。
double minCropSide(PhotoFrame imageFrame) {
  final short = math.min(imageFrame.width, imageFrame.height);
  if (short <= 0) return 1;
  return math.min(math.max(56.0, short * 0.16), short);
}

FrameHandle? frameHandle(
  PhotoFrame crop,
  double x,
  double y, {
  double slop = 28,
}) {
  if (crop.isEmpty) return null;
  final points = <FrameHandle, (double, double)>{
    FrameHandle.topLeft: (crop.left, crop.top),
    FrameHandle.topRight: (crop.right, crop.top),
    FrameHandle.bottomLeft: (crop.left, crop.bottom),
    FrameHandle.bottomRight: (crop.right, crop.bottom),
  };
  FrameHandle? corner;
  var best = slop * slop;
  for (final entry in points.entries) {
    final dx = x - entry.value.$1;
    final dy = y - entry.value.$2;
    final dist = dx * dx + dy * dy;
    if (dist <= best) {
      best = dist;
      corner = entry.key;
    }
  }
  if (corner != null) return corner;

  final nearLeft = (x - crop.left).abs() <= slop;
  final nearRight = (x - crop.right).abs() <= slop;
  final nearTop = (y - crop.top).abs() <= slop;
  final nearBottom = (y - crop.bottom).abs() <= slop;
  final inX = x >= crop.left - slop && x <= crop.right + slop;
  final inY = y >= crop.top - slop && y <= crop.bottom + slop;
  if (nearLeft && inY) return FrameHandle.left;
  if (nearRight && inY) return FrameHandle.right;
  if (nearTop && inX) return FrameHandle.top;
  if (nearBottom && inX) return FrameHandle.bottom;
  if (x >= crop.left && x <= crop.right && y >= crop.top && y <= crop.bottom) {
    return FrameHandle.move;
  }
  return null;
}

PhotoFrame dragFrame({
  required PhotoFrame start,
  required FrameHandle handle,
  required double dx,
  required double dy,
  required PhotoFrame bounds,
  required double minSize,
}) {
  final minSide = math.min(minSize, math.min(bounds.width, bounds.height));
  var left = start.left;
  var top = start.top;
  var right = start.right;
  var bottom = start.bottom;

  double clampTo(double value, double low, double high) {
    if (high < low) return low;
    return value.clamp(low, high).toDouble();
  }

  switch (handle) {
    case FrameHandle.move:
      final w = right - left;
      final h = bottom - top;
      left = clampTo(left + dx, bounds.left, bounds.right - w);
      top = clampTo(top + dy, bounds.top, bounds.bottom - h);
      right = left + w;
      bottom = top + h;
    case FrameHandle.left:
      left = clampTo(left + dx, bounds.left, right - minSide);
    case FrameHandle.right:
      right = clampTo(right + dx, left + minSide, bounds.right);
    case FrameHandle.top:
      top = clampTo(top + dy, bounds.top, bottom - minSide);
    case FrameHandle.bottom:
      bottom = clampTo(bottom + dy, top + minSide, bounds.bottom);
    case FrameHandle.topLeft:
      left = clampTo(left + dx, bounds.left, right - minSide);
      top = clampTo(top + dy, bounds.top, bottom - minSide);
    case FrameHandle.topRight:
      right = clampTo(right + dx, left + minSide, bounds.right);
      top = clampTo(top + dy, bounds.top, bottom - minSide);
    case FrameHandle.bottomLeft:
      left = clampTo(left + dx, bounds.left, right - minSide);
      bottom = clampTo(bottom + dy, top + minSide, bounds.bottom);
    case FrameHandle.bottomRight:
      right = clampTo(right + dx, left + minSide, bounds.right);
      bottom = clampTo(bottom + dy, top + minSide, bounds.bottom);
  }
  return PhotoFrame(left, top, right - left, bottom - top);
}

/// 把屏幕上的框换算成原图像素。框要落在照片里面。
PixelCrop frameToPixels(
  PhotoFrame crop,
  PhotoFrame imageFrame,
  int imageW,
  int imageH,
) {
  if (imageFrame.isEmpty || imageW < 1 || imageH < 1) {
    throw StateError('这张照片裁不了，请重拍。');
  }
  double unitX(double x) =>
      ((x - imageFrame.left) / imageFrame.width).clamp(0.0, 1.0).toDouble();
  double unitY(double y) =>
      ((y - imageFrame.top) / imageFrame.height).clamp(0.0, 1.0).toDouble();
  var x0 = (unitX(crop.left) * imageW).round();
  var y0 = (unitY(crop.top) * imageH).round();
  var x1 = (unitX(crop.right) * imageW).round();
  var y1 = (unitY(crop.bottom) * imageH).round();
  x0 = x0.clamp(0, imageW - 1).toInt();
  y0 = y0.clamp(0, imageH - 1).toInt();
  x1 = x1.clamp(x0 + 1, imageW).toInt();
  y1 = y1.clamp(y0 + 1, imageH).toInt();
  return PixelCrop(x0, y0, x1 - x0, y1 - y0);
}

PixelCrop clampCrop(PixelCrop crop, int imageW, int imageH) {
  if (imageW < 1 || imageH < 1) {
    throw StateError('这张照片裁不了，请重拍。');
  }
  var x = crop.x;
  var y = crop.y;
  var w = crop.width;
  var h = crop.height;
  if (x < 0) {
    w += x;
    x = 0;
  }
  if (y < 0) {
    h += y;
    y = 0;
  }
  if (x >= imageW || y >= imageH || w < 1 || h < 1) {
    throw StateError('请框出要留下的部分。');
  }
  if (x + w > imageW) w = imageW - x;
  if (y + h > imageH) h = imageH - y;
  if (w < 1 || h < 1) throw StateError('请框出要留下的部分。');
  return PixelCrop(x, y, w, h);
}

img.Image? decodePhoto(Uint8List bytes) {
  try {
    final image = img.decodeImage(bytes);
    if (image == null || image.width < 1 || image.height < 1) return null;
    return image;
  } catch (_) {
    return null;
  }
}

/// 裁出要留下的一块，后面的上传和识别用这张。
Uint8List cropPhoto(Uint8List bytes, PixelCrop crop, {int quality = 85}) {
  final src = decodePhoto(bytes);
  if (src == null) throw StateError('这张照片裁不了，请重拍。');
  final c = clampCrop(crop, src.width, src.height);
  final cut = img.copyCrop(
    src,
    x: c.x,
    y: c.y,
    width: c.width,
    height: c.height,
  );
  final encoded = img.encodeJpg(cut, quality: quality);
  if (encoded.isEmpty) throw StateError('这张照片裁不了，请重拍。');
  return Uint8List.fromList(encoded);
}

img.Image previewSized(img.Image src, {int maxSide = previewMaxSide}) {
  final long = math.max(src.width, src.height);
  if (long <= maxSide) return src;
  final scale = maxSide / long;
  return img.copyResize(
    src,
    width: math.max(1, (src.width * scale).round()),
    height: math.max(1, (src.height * scale).round()),
    interpolation: img.Interpolation.linear,
  );
}

/// 提高对比和锐度。平的一块还是平的，变不出原来没有的字。
img.Image tuneImage(img.Image src, PhotoTune tune) {
  final clarity = tune.clarity.clamp(0.0, 1.0).toDouble();
  final brightness = tune.brightness.clamp(-1.0, 1.0).toDouble();
  if (clarity <= 0.0001 && brightness.abs() <= 0.0001) return src;
  final contrast = 1.0 + clarity * 0.55;
  final lift = brightness * 36.0;
  final amount = clarity * 0.7;
  final width = src.width;
  final height = src.height;
  final cursor = src.getPixel(0, 0);
  final base = img.Image(width: width, height: height, numChannels: 3);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final pixel = src.getPixel(x, y, cursor);
      base.setPixelRgb(
        x,
        y,
        _level(pixel.r, contrast, lift),
        _level(pixel.g, contrast, lift),
        _level(pixel.b, contrast, lift),
      );
    }
  }
  if (amount <= 0.0001) return base;
  return _sharpen(base, amount);
}

Uint8List clarifyPhoto(Uint8List bytes, PhotoTune tune, {int quality = 85}) {
  if (tune.isIdentity) return bytes;
  final src = decodePhoto(bytes);
  if (src == null) throw StateError('这张照片处理不了，请重拍。');
  final encoded = img.encodeJpg(tuneImage(src, tune), quality: quality);
  if (encoded.isEmpty) throw StateError('这张照片处理不了，请重拍。');
  return Uint8List.fromList(encoded);
}

Uint8List encodeTuned(img.Image image, PhotoTune tune, {int quality = 85}) {
  final encoded = img.encodeJpg(tuneImage(image, tune), quality: quality);
  if (encoded.isEmpty) throw StateError('这张照片处理不了，请重拍。');
  return Uint8List.fromList(encoded);
}

int _level(num channel, double contrast, double lift) {
  final value = (channel - 128.0) * contrast + 128.0 + lift;
  if (value <= 0) return 0;
  if (value >= 255) return 255;
  return value.round();
}

img.Image _sharpen(img.Image src, double amount) {
  final width = src.width;
  final height = src.height;
  final out = img.Image(width: width, height: height, numChannels: 3);
  final cursor = src.getPixel(0, 0);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final center = src.getPixel(x, y, cursor);
      final cr = center.r;
      final cg = center.g;
      final cb = center.b;
      if (x == 0 || y == 0 || x == width - 1 || y == height - 1) {
        out.setPixelRgb(x, y, cr.round(), cg.round(), cb.round());
        continue;
      }
      final left = src.getPixel(x - 1, y, cursor);
      final lr = left.r;
      final lg = left.g;
      final lb = left.b;
      final right = src.getPixel(x + 1, y, cursor);
      final rr = right.r;
      final rg = right.g;
      final rb = right.b;
      final up = src.getPixel(x, y - 1, cursor);
      final ur = up.r;
      final ug = up.g;
      final ub = up.b;
      final down = src.getPixel(x, y + 1, cursor);
      out.setPixelRgb(
        x,
        y,
        _mix(cr, lr, rr, ur, down.r, amount),
        _mix(cg, lg, rg, ug, down.g, amount),
        _mix(cb, lb, rb, ub, down.b, amount),
      );
    }
  }
  return out;
}

int _mix(num center, num left, num right, num up, num down, double amount) {
  final value = center + amount * (4 * center - left - right - up - down);
  if (value <= 0) return 0;
  if (value >= 255) return 255;
  return value.round();
}
