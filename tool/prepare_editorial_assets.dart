import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as img;

// Build-time JPEG encoding only. Original generated pixels are retained separately.
Future<void> main(List<String> args) async {
  final file = File(args.single);
  final rows = (jsonDecode(await file.readAsString()) as List)
      .cast<Map<String, dynamic>>();
  final originals = Directory('${file.parent.path}/originals');
  await originals.create(recursive: true);
  for (final row in rows) {
    final source = File(row['source'] as String);
    final original = File('${originals.path}/${row['key']}-v1.png');
    if (!await original.exists()) await source.copy(original.path);
    final decoded = img.decodePng(await source.readAsBytes());
    if (decoded == null) throw StateError('Invalid generated PNG');
    final target = File(row['asset'] as String);
    if (await target.exists()) continue;
    await target.parent.create(recursive: true);
    final bytes = img.encodeJpg(decoded, quality: 87);
    await target.writeAsBytes(bytes, flush: true);
    row['sha256'] = sha256.convert(bytes).toString();
    row['bytes'] = bytes.length;
    row['width'] = decoded.width;
    row['height'] = decoded.height;
    stdout.writeln('${row['key']}: ${bytes.length} bytes');
  }
  await File('assets/editorial/manifest.json').writeAsString(
    const JsonEncoder.withIndent('  ').convert([
      for (final row in rows) {...row}..remove('source'),
    ]),
    flush: true,
  );
}
