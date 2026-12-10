import 'dart:typed_data';
import 'package:image/image.dart' as img;

enum PhotoIssue { dark, blur }

enum PdfIssue { damaged, password }

/// 明显太暗或几乎没有字的照片。认不出时返回 null，不拦上传。
PhotoIssue? inspectPhoto(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;
  final small = decoded.width <= 96
      ? decoded
      : img.copyResize(decoded, width: 96, interpolation: img.Interpolation.nearest);
  final n = small.width * small.height;
  if (n == 0) return null;
  var sum = 0.0;
  for (final p in small) {
    sum += img.getLuminance(p);
  }
  if (sum / n < 40) return PhotoIssue.dark;
  if (small.width < 3 || small.height < 3) return null;
  var s = 0.0, s2 = 0.0, c = 0;
  for (var y = 1; y < small.height - 1; y++) {
    for (var x = 1; x < small.width - 1; x++) {
      final center = img.getLuminance(small.getPixel(x, y));
      final v = img.getLuminance(small.getPixel(x, y - 1)) +
          img.getLuminance(small.getPixel(x, y + 1)) +
          img.getLuminance(small.getPixel(x - 1, y)) +
          img.getLuminance(small.getPixel(x + 1, y)) -
          4 * center;
      s += v;
      s2 += v * v;
      c++;
    }
  }
  if (c == 0) return null;
  final mean = s / c;
  final variance = s2 / c - mean * mean;
  if (variance < 12) return PhotoIssue.blur;
  return null;
}

String photoIssueText(PhotoIssue issue) => switch (issue) {
  PhotoIssue.dark => '这张照片太暗，字看不清。可以重拍，或转一下再认。',
  PhotoIssue.blur => '这张照片太糊，字看不清。可以重拍，或转一下再认。',
};

/// 文件头不像 PDF，或里面写着加密。加密的还要等服务端确认是不是空密码。
PdfIssue? inspectPdf(Uint8List bytes) {
  if (bytes.length < 5 || bytes[0] != 0x25 || bytes[1] != 0x50 || bytes[2] != 0x44 || bytes[3] != 0x46 || bytes[4] != 0x2d) {
    return PdfIssue.damaged;
  }
  const needle = [0x2f, 0x45, 0x6e, 0x63, 0x72, 0x79, 0x70, 0x74]; // /Encrypt
  final last = bytes.length - needle.length;
  for (var i = 0; i <= last; i++) {
    var found = true;
    for (var j = 0; j < needle.length; j++) {
      if (bytes[i + j] != needle[j]) {
        found = false;
        break;
      }
    }
    if (found) return PdfIssue.password;
  }
  return null;
}
