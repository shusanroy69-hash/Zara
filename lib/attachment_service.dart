import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';

import 'attachment_models.dart';

// Opens the Android pickers and turns the result into ZaraAttachment items.
// Nothing is uploaded or sent here.
class AttachmentService {
  static final ImagePicker _picker = ImagePicker();

  // Some pickers return a name without an extension; the real file path has it.
  static String _nameOf(XFile x) =>
      x.name.contains('.') ? x.name : x.path.split('/').last;

  // Files: the Android system file picker, any type, several files.
  static Future<List<ZaraAttachment>> pickFiles() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.any,
      allowMultiple: true,
      withData: false,
    );

    if (result == null) return [];

    final out = <ZaraAttachment>[];
    for (final f in result.files) {
      final p = f.path;
      if (p == null) continue;
      out.add(ZaraAttachment.create(name: f.name, path: p, size: f.size));
    }
    return out;
  }

  // Camera: one photo. It is not sent until the user presses Send.
  static Future<ZaraAttachment?> takePhoto() async {
    final x = await _picker.pickImage(
      source: ImageSource.camera,
      maxWidth: 2560,
      maxHeight: 2560,
      imageQuality: 88,
    );

    if (x == null) return null;

    final size = await x.length();
    return ZaraAttachment.create(name: _nameOf(x), path: x.path, size: size);
  }

  // Gallery: images AND videos, several at once.
  static Future<List<ZaraAttachment>> pickGallery() async {
    final xs = await _picker.pickMultipleMedia();

    final out = <ZaraAttachment>[];
    for (final x in xs) {
      final size = await x.length();
      out.add(ZaraAttachment.create(name: _nameOf(x), path: x.path, size: size));
    }
    return out;
  }
}
