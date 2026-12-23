import 'dart:convert';
import 'dart:io';

import 'package:image/image.dart' as img;

void main() {
  final rows = jsonDecode(
    File('assets/editorial/manifest.json').readAsStringSync(),
  ) as List;
  final sheet = img.Image(width: 1536, height: 840);
  img.fill(sheet, color: img.ColorRgb8(20, 24, 22));
  for (var i = 0; i < rows.length; i++) {
    final decoded = img.decodeJpg(File(rows[i]['asset']).readAsBytesSync())!;
    final thumb = img.copyResize(decoded, width: 384, height: 256);
    img.compositeImage(sheet, thumb, dstX: (i % 4) * 384, dstY: (i ~/ 4) * 280);
    img.drawString(
      sheet,
      rows[i]['key'],
      font: img.arial14,
      x: (i % 4) * 384 + 8,
      y: (i ~/ 4) * 280 + 260,
      color: img.ColorRgb8(235, 239, 225),
    );
  }
  File('../editorial-assets/contact-sheet.jpg')
      .writeAsBytesSync(img.encodeJpg(sheet, quality: 90));
}
