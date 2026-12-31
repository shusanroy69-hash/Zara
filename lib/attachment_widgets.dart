import 'dart:io';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'attachment_models.dart';
import 'attachment_pipeline.dart';
import 'config.dart';
import 'glass_ui.dart';

IconData attachIcon(AttachKind k, String ext) {
  if (ext == 'pdf') return Icons.picture_as_pdf_rounded;
  switch (k) {
    case AttachKind.image:
      return Icons.image_rounded;
    case AttachKind.video:
      return Icons.videocam_rounded;
    case AttachKind.audio:
      return Icons.audiotrack_rounded;
    case AttachKind.document:
      return Icons.description_rounded;
    case AttachKind.code:
      return Icons.code_rounded;
    case AttachKind.archive:
      return Icons.folder_zip_rounded;
    case AttachKind.other:
      return Icons.insert_drive_file_rounded;
  }
}

// ---------- the "+" menu: exactly three options ----------

Future<void> showAttachSheet(
  BuildContext context, {
  required VoidCallback onFiles,
  required VoidCallback onCamera,
  required VoidCallback onGallery,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (ctx) {
      final fg = fgOf(ctx);

      Widget option(IconData icon, String label, VoidCallback cb) => Expanded(
            child: Pop(
              onTap: () {
                Navigator.pop(ctx);
                cb();
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 60,
                    height: 60,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [Color(0xFF6C8CFF), Color(0xFF8E5CFF)],
                      ),
                    ),
                    child: Icon(icon, color: Colors.white, size: 28),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    label,
                    style: TextStyle(
                      color: fg,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          );

      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          child: Glass(
            radius: 28,
            blur: 24,
            padding: const EdgeInsets.fromLTRB(12, 20, 12, 18),
            child: Row(
              children: [
                option(Icons.folder_open_rounded, 'Files', onFiles),
                option(Icons.camera_alt_rounded, 'Camera', onCamera),
                option(Icons.photo_library_rounded, 'Gallery', onGallery),
              ],
            ),
          ),
        ),
      );
    },
  );
}

// ---------- previews above the text box ----------

class AttachTray extends StatelessWidget {
  final List<ZaraAttachment> items;
  final void Function(ZaraAttachment) onRemove;
  final void Function(ZaraAttachment) onRetry;

  const AttachTray({
    super.key,
    required this.items,
    required this.onRemove,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();

    return SizedBox(
      height: 86,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(2, 0, 2, 8),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) => _TrayChip(
          a: items[i],
          onRemove: () => onRemove(items[i]),
          onRetry: () => onRetry(items[i]),
        ),
      ),
    );
  }
}

class _TrayChip extends StatelessWidget {
  final ZaraAttachment a;
  final VoidCallback onRemove;
  final VoidCallback onRetry;

  const _TrayChip({required this.a, required this.onRemove, required this.onRetry});

  String _stateText() {
    switch (a.status) {
      case AttachStatus.waiting:
        return 'Waiting';
      case AttachStatus.uploading:
        return 'Uploading ${(a.progress * 100).round()}%';
      case AttachStatus.processing:
        return 'Reading...';
      case AttachStatus.ready:
        return 'Ready';
      case AttachStatus.unsupported:
        return a.error ?? 'Not supported';
      case AttachStatus.failed:
        return a.error ?? 'Failed';
    }
  }

  @override
  Widget build(BuildContext context) {
    final fg = fgOf(context);
    final bad = a.status == AttachStatus.failed;
    final warn = a.status == AttachStatus.unsupported;

    final stateColor = bad
        ? const Color(0xFFFF6B6B)
        : warn
            ? const Color(0xFFFFB74D)
            : fg.withAlpha(150);

    Widget lead;
    if (a.kind == AttachKind.image) {
      lead = ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.file(
          File(a.path),
          width: 56,
          height: 56,
          fit: BoxFit.cover,
          cacheWidth: 160,
          errorBuilder: (_, __, ___) => _iconBox(fg),
        ),
      );
    } else {
      lead = _iconBox(fg);
    }

    return SizedBox(
      width: 196,
      child: Stack(
        children: [
          GlassBox(
            radius: 16,
            padding: const EdgeInsets.fromLTRB(8, 8, 26, 8),
            tint: bad ? const Color(0xFFFF6B6B) : null,
            child: Row(
              children: [
                lead,
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        a.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: fg, fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        [
                          if (a.ext.isNotEmpty) a.ext.toUpperCase(),
                          if (humanSize(a.size).isNotEmpty) humanSize(a.size),
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: fg.withAlpha(150), fontSize: 11),
                      ),
                      const SizedBox(height: 2),
                      if (a.status == AttachStatus.uploading)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: a.progress <= 0 ? null : a.progress,
                            minHeight: 4,
                          ),
                        )
                      else
                        Text(
                          _stateText(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: stateColor, fontSize: 10.5, height: 1.15),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // Always there, also while the file is uploading.
          Positioned(
              top: 2,
              right: 2,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onRemove,
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(shape: BoxShape.circle, color: fg.withAlpha(36)),
                    child: Icon(Icons.close_rounded, size: 16, color: fg),
                  ),
                ),
              ),
            ),
          if (bad)
            Positioned(
              bottom: 2,
              right: 2,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onRetry,
                child: const Padding(
                  padding: EdgeInsets.all(4),
                  child: Icon(Icons.refresh_rounded, size: 18, color: Color(0xFFFF6B6B)),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _iconBox(Color fg) => Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: fg.withAlpha(24),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Icon(attachIcon(a.kind, a.ext), size: 28, color: fg.withAlpha(210)),
            if (a.kind == AttachKind.video)
              Icon(Icons.play_circle_fill_rounded, size: 16, color: fg.withAlpha(230)),
          ],
        ),
      );
}

// ---------- attachments inside a sent message ----------

class MsgAttachments extends StatelessWidget {
  final List<AttachmentRef> items;
  final Color fg;

  const MsgAttachments({super.key, required this.items, required this.fg});

  Widget _thumb(AttachmentRef r) {
    final icon = Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(9),
        color: fg.withAlpha(24),
      ),
      child: Icon(attachIcon(r.kind, r.ext), size: 22, color: fg.withAlpha(210)),
    );

    if (r.kind != AttachKind.image || r.status != 'ready') return icon;

    Widget network() {
      final token = Supabase.instance.client.auth.currentSession?.accessToken;
      if (r.path == null || token == null) return icon;

      return Image.network(
        '$supabaseUrl/storage/v1/object/authenticated/$kBucket/${r.path}',
        headers: {'Authorization': 'Bearer $token', 'apikey': supabasePublishableKey},
        width: 40,
        height: 40,
        fit: BoxFit.cover,
        cacheWidth: 120,
        errorBuilder: (_, __, ___) => icon,
      );
    }

    Widget child;
    final lp = r.localPath;
    if (lp != null && File(lp).existsSync()) {
      child = Image.file(
        File(lp),
        width: 40,
        height: 40,
        fit: BoxFit.cover,
        cacheWidth: 120,
        errorBuilder: (_, __, ___) => network(),
      );
    } else {
      child = network();
    }

    return ClipRRect(borderRadius: BorderRadius.circular(9), child: child);
  }

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final r in items)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220),
            child: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: fg.withAlpha(18),
                border: Border.all(color: fg.withAlpha(40)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _thumb(r),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          r.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: fg, fontSize: 12.5, fontWeight: FontWeight.w600),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              r.status == 'ready'
                                  ? Icons.check_circle_rounded
                                  : Icons.warning_amber_rounded,
                              size: 12,
                              color: r.status == 'ready'
                                  ? const Color(0xFF4CAF50)
                                  : const Color(0xFFFFB74D),
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                r.status == 'ready'
                                    ? [
                                        if (r.ext.isNotEmpty) r.ext.toUpperCase(),
                                        if (humanSize(r.size).isNotEmpty) humanSize(r.size),
                                      ].join(' · ')
                                    : (r.note ?? 'Could not be read'),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: fg.withAlpha(150), fontSize: 10.5),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
