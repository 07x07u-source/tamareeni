// Rasterize the existing Android brand vector at each requested Apple scale.
import 'dart:convert';
import 'dart:io';

import 'package:image/image.dart' as img;

void main() {
  for (final name in ['AppIcon.appiconset', 'LaunchImage.imageset']) {
    final dir = 'ios/Runner/Assets.xcassets/$name';
    final catalog =
        jsonDecode(File('$dir/Contents.json').readAsStringSync()) as Map;
    for (final entry in catalog['images'] as List) {
      final size = double.parse(
        (entry['size'] as String? ?? '132').split('x').first,
      );
      final n = (size * int.parse(entry['scale'][0])).round();
      final im = img.Image(width: n, height: n);
      img.fill(im, color: img.ColorRgb8(14, 15, 18));
      for (final (x, y, w, h) in [
        (26, 42, 9, 24),
        (37, 33, 10, 42),
        (47, 50, 14, 8),
        (61, 33, 10, 42),
        (73, 42, 9, 24),
      ]) {
        int px(int v) => (n * (.5 + (v - 54) / 94)).round();
        img.fillRect(
          im,
          x1: px(x),
          y1: px(y),
          x2: px(x + w) - 1,
          y2: px(y + h) - 1,
          color: img.ColorRgb8(200, 245, 84),
        );
      }
      File('$dir/${entry['filename']}').writeAsBytesSync(img.encodePng(im));
    }
  }
}
