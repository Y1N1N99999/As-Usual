import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:printing/printing.dart';

/// 预览可以翻完，交给模型的页数和云函数一致，避免一次塞进太多图片。
const previewPageCap = 20;
const recognizePageCap = 8;
const maxRecognizePaths = 10;

/// 相册或文件选择器有时只给路径、不把内容放进内存。
Future<Uint8List?> readLocalBytes({List<int>? bytes, String? path}) async {
  if (bytes != null && bytes.isNotEmpty) return Uint8List.fromList(bytes);
  if (path == null || path.isEmpty) return null;
  final data = await File(path).readAsBytes();
  return data.isEmpty ? null : data;
}

/// 把 PDF 每一页画成 JPEG，供上传前预览，也作为识别用的页面图片。
Future<List<Uint8List>> rasterPdfPages(
  Uint8List pdf, {
  int maxPages = previewPageCap,
}) async {
  if (pdf.length < 5 || maxPages < 1) return const [];
  final out = <Uint8List>[];
  await for (final page in Printing.raster(pdf, dpi: 130)) {
    final png = await page.toPng();
    final decoded = img.decodeImage(png);
    if (decoded == null) continue;
    final fitted = _fit(decoded, 1600);
    out.add(Uint8List.fromList(img.encodeJpg(fitted, quality: 82)));
    if (out.length >= maxPages) break;
  }
  return out;
}

img.Image _fit(img.Image image, int longEdge) {
  final long = math.max(image.width, image.height);
  if (long <= longEdge) return image;
  final scale = longEdge / long;
  return img.copyResize(
    image,
    width: math.max(1, (image.width * scale).round()),
    height: math.max(1, (image.height * scale).round()),
  );
}
