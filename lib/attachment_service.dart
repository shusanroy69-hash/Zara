import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';

enum ZaraAttachmentType {
  image,
  document,
  audio,
  video,
  other,
}

class ZaraAttachment {
  final String name;
  final String path;
  final String extension;
  final ZaraAttachmentType type;
  final int size;

  const ZaraAttachment({
    required this.name,
    required this.path,
    required this.extension,
    required this.type,
    required this.size,
  });

  File get file => File(path);

  Future<Uint8List> readBytes() async {
    return await file.readAsBytes();
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'path': path,
        'extension': extension,
        'type': type.name,
        'size': size,
      };
}

class AttachmentService {
  static final ImagePicker _imagePicker = ImagePicker();

  static ZaraAttachmentType _getType(String extension) {
    final ext = extension.toLowerCase();

    if ([
      'jpg',
      'jpeg',
      'png',
      'webp',
      'gif',
      'bmp',
      'heic',
    ].contains(ext)) {
      return ZaraAttachmentType.image;
    }

    if ([
      'pdf',
      'doc',
      'docx',
      'txt',
      'rtf',
      'xls',
      'xlsx',
      'ppt',
      'pptx',
      'zip',
      'csv',
    ].contains(ext)) {
      return ZaraAttachmentType.document;
    }

    if ([
      'mp3',
      'wav',
      'm4a',
      'aac',
      'ogg',
      'flac',
    ].contains(ext)) {
      return ZaraAttachmentType.audio;
    }

    if ([
      'mp4',
      'mov',
      'avi',
      'mkv',
      'webm',
      '3gp',
    ].contains(ext)) {
      return ZaraAttachmentType.video;
    }

    return ZaraAttachmentType.other;
  }

  static Future<List<ZaraAttachment>> pickFiles() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.any,
      allowMultiple: true,
      withData: false,
    );

    if (result == null) return [];

    return _convertFiles(result.files);
  }

  static Future<List<ZaraAttachment>> pickDocuments() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: [
        'pdf',
        'doc',
        'docx',
        'txt',
        'rtf',
        'xls',
        'xlsx',
        'ppt',
        'pptx',
        'zip',
        'csv',
      ],
      allowMultiple: true,
      withData: false,
    );

    if (result == null) return [];

    return _convertFiles(result.files);
  }

  static Future<List<ZaraAttachment>> pickImages() async {
    final result = await _imagePicker.pickMultiImage();

    return result.map(_convertImage).toList();
  }

  static Future<ZaraAttachment?> takePhoto() async {
    final result = await _imagePicker.pickImage(
      source: ImageSource.camera,
      imageQuality: 85,
    );

    if (result == null) return null;

    return _convertImage(result);
  }

  static Future<List<ZaraAttachment>> pickAudio() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.audio,
      allowMultiple: true,
      withData: false,
    );

    if (result == null) return [];

    return _convertFiles(result.files);
  }

  static Future<List<ZaraAttachment>> pickVideos() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.video,
      allowMultiple: true,
      withData: false,
    );

    if (result == null) return [];

    return _convertFiles(result.files);
  }

  static List<ZaraAttachment> _convertFiles(
    List<PlatformFile> files,
  ) {
    return files
        .where((item) => item.path != null)
        .map((item) {
      final extension = (item.extension ?? '').toLowerCase();

      return ZaraAttachment(
        name: item.name,
        path: item.path!,
        extension: extension,
        type: _getType(extension),
        size: item.size,
      );
    }).toList();
  }

  static ZaraAttachment _convertImage(XFile image) {
    final extension =
        image.name.contains('.') ? image.name.split('.').last : 'jpg';

    return ZaraAttachment(
      name: image.name,
      path: image.path,
      extension: extension.toLowerCase(),
      type: ZaraAttachmentType.image,
      size: 0,
    );
  }
}