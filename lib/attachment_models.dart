import 'dart:io';

// Limits checked on the phone before anything is uploaded.
const kMaxAttachBytes = 50 * 1024 * 1024; // 50 MB per file
const kMaxAttachCount = 10; // files in one message

enum AttachKind { image, video, audio, document, code, archive, other }

enum AttachStatus { waiting, uploading, processing, ready, unsupported, failed }

const _imageExt = ['jpg', 'jpeg', 'png', 'webp', 'heic', 'heif', 'gif', 'bmp'];
const _videoExt = ['mp4', 'mov', 'webm', 'mkv', 'avi', 'mpeg', 'mpg', '3gp', 'wmv', 'flv'];
const _audioExt = ['mp3', 'wav', 'm4a', 'aac', 'ogg', 'flac'];
const _docExt = ['pdf', 'doc', 'docx', 'rtf', 'xls', 'xlsx', 'ppt', 'pptx', 'csv', 'txt', 'md', 'odt'];
const _archiveExt = ['zip', 'apk', 'jar', 'rar', '7z', 'tar', 'gz'];
const _codeExt = [
  'dart', 'py', 'js', 'ts', 'jsx', 'tsx', 'html', 'htm', 'css', 'java', 'kt', 'c', 'h', 'cpp',
  'cs', 'php', 'json', 'yaml', 'yml', 'xml', 'sql', 'sh', 'go', 'rs', 'swift', 'rb', 'gradle',
];

AttachKind kindForExt(String ext) {
  final e = ext.toLowerCase();
  if (_imageExt.contains(e)) return AttachKind.image;
  if (_videoExt.contains(e)) return AttachKind.video;
  if (_audioExt.contains(e)) return AttachKind.audio;
  if (_archiveExt.contains(e)) return AttachKind.archive;
  if (_codeExt.contains(e)) return AttachKind.code;
  if (_docExt.contains(e)) return AttachKind.document;
  return AttachKind.other;
}

// Formats that are known not to be readable. The server also checks the real content.
String? clientUnsupportedReason(String ext) {
  switch (ext.toLowerCase()) {
    case 'doc':
    case 'xls':
    case 'ppt':
      return 'Old Office format. Save it as DOCX, XLSX, PPTX or PDF';
    case 'rtf':
    case 'odt':
      return 'Not supported yet. Save it as DOCX or PDF';
    case 'gif':
    case 'bmp':
      return 'Not supported. Use PNG, JPG, WEBP or HEIC';
    case 'mkv':
      return 'MKV is not supported. Convert it to MP4 or WEBM';
    case 'rar':
    case '7z':
    case 'tar':
    case 'gz':
      return 'Archive type not supported. Use ZIP';
    case 'exe':
    case 'dll':
    case 'msi':
    case 'bin':
    case 'so':
    case 'dex':
      return 'Programs are never opened or run';
  }
  return null;
}

String mimeForExt(String ext) {
  switch (ext.toLowerCase()) {
    case 'jpg':
    case 'jpeg':
      return 'image/jpeg';
    case 'png':
      return 'image/png';
    case 'webp':
      return 'image/webp';
    case 'heic':
    case 'heif':
      return 'image/heic';
    case 'pdf':
      return 'application/pdf';
    case 'zip':
      return 'application/zip';
    case 'mp3':
      return 'audio/mpeg';
    case 'wav':
      return 'audio/wav';
    case 'm4a':
      return 'audio/mp4';
    case 'aac':
      return 'audio/aac';
    case 'ogg':
      return 'audio/ogg';
    case 'flac':
      return 'audio/flac';
    case 'mp4':
      return 'video/mp4';
    case 'mov':
      return 'video/quicktime';
    case 'webm':
      return 'video/webm';
    case 'txt':
    case 'md':
      return 'text/plain';
    case 'csv':
      return 'text/csv';
    case 'json':
      return 'application/json';
  }
  return 'application/octet-stream';
}

String humanSize(int bytes) {
  if (bytes <= 0) return '';
  if (bytes >= 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  if (bytes >= 1024) return '${(bytes / 1024).round()} KB';
  return '$bytes B';
}

// A file the user picked, waiting in the message box (not saved in chat history).
class ZaraAttachment {
  final String id;
  final String name;
  final String path; // file on this phone
  final String ext;
  final int size;
  final AttachKind kind;

  AttachStatus status;
  double progress;
  String? error;
  String? remotePath; // set once the upload succeeded, so it is never uploaded twice

  ZaraAttachment._({
    required this.id,
    required this.name,
    required this.path,
    required this.ext,
    required this.size,
    required this.kind,
    required this.status,
    this.error,
  }) : progress = 0;

  static int _counter = 0;

  factory ZaraAttachment.create({
    required String name,
    required String path,
    required int size,
  }) {
    final dot = name.lastIndexOf('.');
    final ext = dot >= 0 && dot < name.length - 1 ? name.substring(dot + 1).toLowerCase() : '';

    var status = AttachStatus.waiting;
    String? error;

    final reason = clientUnsupportedReason(ext);
    if (reason != null) {
      status = AttachStatus.unsupported;
      error = reason;
    } else if (size > kMaxAttachBytes) {
      status = AttachStatus.unsupported;
      error = 'Too large (limit ${humanSize(kMaxAttachBytes)})';
    } else if (size == 0) {
      status = AttachStatus.unsupported;
      error = 'The file is empty';
    }

    _counter++;

    return ZaraAttachment._(
      id: '${DateTime.now().microsecondsSinceEpoch}_$_counter',
      name: name,
      path: path,
      ext: ext,
      size: size,
      kind: kindForExt(ext),
      status: status,
      error: error,
    );
  }

  File get file => File(path);

  AttachmentRef toRef() => AttachmentRef(
        name: name,
        ext: ext,
        size: size,
        kind: kind,
        path: remotePath,
        localPath: path,
        status: status == AttachStatus.unsupported ? 'unsupported' : 'ready',
        note: status == AttachStatus.unsupported ? error : null,
      );
}

// What is saved in chat history for a sent attachment (small data only, never file bytes).
class AttachmentRef {
  final String name;
  final String ext;
  final int size;
  final AttachKind kind;
  final String? path; // private storage path
  final String? localPath;
  final String status; // ready | unsupported
  final String? note;

  const AttachmentRef({
    required this.name,
    required this.ext,
    required this.size,
    required this.kind,
    this.path,
    this.localPath,
    this.status = 'ready',
    this.note,
  });

  Map<String, dynamic> toJson() => {
        'n': name,
        'x': ext,
        's': size,
        'k': kind.name,
        'p': path,
        'l': localPath,
        'st': status,
        'no': note,
      };

  factory AttachmentRef.fromJson(Map<String, dynamic> j) {
    final k = (j['k'] ?? 'other').toString();
    return AttachmentRef(
      name: (j['n'] ?? 'file').toString(),
      ext: (j['x'] ?? '').toString(),
      size: j['s'] is int ? j['s'] as int : 0,
      kind: AttachKind.values.firstWhere((e) => e.name == k, orElse: () => AttachKind.other),
      path: j['p'] as String?,
      localPath: j['l'] as String?,
      status: (j['st'] ?? 'ready').toString(),
      note: j['no'] as String?,
    );
  }
}
