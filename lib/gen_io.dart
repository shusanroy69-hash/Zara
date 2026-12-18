import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

// Saving, sharing and storing generated files / images on the phone. No cloud storage is used.
class GenIO {
  // Lets the user choose where to save (Android system file picker). Returns true when saved.
  static Future<bool> download(String fileName, Uint8List bytes) async {
    final saved = await FilePicker.platform.saveFile(
      dialogTitle: 'Save $fileName',
      fileName: fileName,
      bytes: bytes,
    );
    return saved != null;
  }

  // Shares the real file (not a link) through the Android share sheet.
  static Future<void> share(String fileName, Uint8List bytes, String mime) async {
    final dir = await Directory.systemTemp.createTemp('zara_share_');
    final file = File('${dir.path}/$fileName');
    await file.writeAsBytes(bytes, flush: true);
    await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: mime, name: fileName)]));
  }

  static Future<Directory> _imageDir() async {
    final base = await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/zara_images');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  // Keeps a generated image inside the app so it is still there after a restart.
  static Future<String> saveImage(Uint8List bytes, String mime) async {
    final d = await _imageDir();
    final ext = mime.contains('jpeg') || mime.contains('jpg') ? 'jpg' : mime.contains('webp') ? 'webp' : 'png';
    final f = File('${d.path}/zara_${DateTime.now().microsecondsSinceEpoch}.$ext');
    await f.writeAsBytes(bytes, flush: true);
    return f.path;
  }

  static Future<Uint8List?> readFile(String path) async {
    try {
      final f = File(path);
      if (!await f.exists()) return null;
      return await f.readAsBytes();
    } catch (_) {
      return null;
    }
  }

  // Shrinks a photo to at most 512 px on the long side (sizes divisible by 8) for the free
  // photo-edit model, and returns PNG bytes. Returns null if the file cannot be read.
  static Future<Uint8List?> prepareEditImage(String path) async {
    try {
      final bytes = await File(path).readAsBytes();

      final c0 = await ui.instantiateImageCodec(bytes);
      final f0 = await c0.getNextFrame();
      final w = f0.image.width;
      final h = f0.image.height;
      f0.image.dispose();
      c0.dispose();

      final scale = math.min(1.0, 512 / math.max(w, h));
      var tw = ((w * scale) / 8).round() * 8;
      var th = ((h * scale) / 8).round() * 8;
      if (tw < 64) tw = 64;
      if (th < 64) th = 64;

      final c = await ui.instantiateImageCodec(bytes, targetWidth: tw, targetHeight: th);
      final f = await c.getNextFrame();
      final data = await f.image.toByteData(format: ui.ImageByteFormat.png);
      f.image.dispose();
      c.dispose();

      return data?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }
}
