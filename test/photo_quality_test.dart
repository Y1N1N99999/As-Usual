import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:as_usual/photo_quality.dart';

Uint8List jpg(img.Image image) => Uint8List.fromList(img.encodeJpg(image));

void main() {
  test('a dark frame is too dark and a blank frame is too blurry', () {
    final dark = img.Image(width: 48, height: 48);
    img.fill(dark, color: img.ColorRgb8(6, 6, 8));
    expect(inspectPhoto(jpg(dark)), PhotoIssue.dark);

    final blank = img.Image(width: 48, height: 48);
    img.fill(blank, color: img.ColorRgb8(180, 180, 180));
    expect(inspectPhoto(jpg(blank)), PhotoIssue.blur);

    final sharp = img.Image(width: 48, height: 48);
    for (var y = 0; y < sharp.height; y++) {
      for (var x = 0; x < sharp.width; x++) {
        final on = (x + y).isEven;
        img.drawPixel(sharp, x, y, on ? img.ColorRgb8(250, 250, 250) : img.ColorRgb8(12, 12, 12));
      }
    }
    expect(inspectPhoto(jpg(sharp)), isNull);
  });

  test('pdf sniff rejects a non-pdf and notices encryption', () {
    expect(inspectPdf(Uint8List.fromList('%PDF-1.7 hello'.codeUnits)), isNull);
    expect(inspectPdf(Uint8List.fromList('not a pdf'.codeUnits)), PdfIssue.damaged);
    expect(inspectPdf(Uint8List.fromList('%PDF-1.4 /Encrypt 12 0 R'.codeUnits)), PdfIssue.password);
  });
}