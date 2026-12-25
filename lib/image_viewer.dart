import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'device_service.dart';
import 'gen_io.dart';

// Full-screen image preview: pinch to zoom, Download, Share, and X to close.
class ImageViewerScreen extends StatefulWidget {
  final String path;
  final String title;

  const ImageViewerScreen({super.key, required this.path, this.title = 'Zara image'});

  @override
  State<ImageViewerScreen> createState() => _ImageViewerScreenState();
}

class _ImageViewerScreenState extends State<ImageViewerScreen> {
  String _status = '';
  bool _busy = false;

  String get _fileName {
    final ext = widget.path.contains('.') ? widget.path.split('.').last : 'png';
    return 'zara_image_${DateTime.now().millisecondsSinceEpoch}.$ext';
  }

  String get _mime {
    final p = widget.path.toLowerCase();
    if (p.endsWith('.jpg') || p.endsWith('.jpeg')) return 'image/jpeg';
    if (p.endsWith('.webp')) return 'image/webp';
    return 'image/png';
  }

  Future<void> _download() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = 'Downloading Image';
    });
    try {
      final Uint8List? bytes = await GenIO.readFile(widget.path);
      if (bytes == null) throw 'The image file is no longer on this phone.';
      final ok = await GenIO.download(_fileName, bytes);
      if (mounted) setState(() => _status = ok ? 'Image saved' : 'Saving was cancelled');
    } catch (e) {
      if (mounted) setState(() => _status = 'Could not save the image');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveToGallery() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = 'Saving to gallery';
    });
    final ok = await DeviceService.saveToGallery(widget.path);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = ok ? 'Saved to your gallery (Pictures/Zara)' : 'Could not save. Please allow Photos permission for Zara.';
    });
  }

  Future<void> _share() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final bytes = await GenIO.readFile(widget.path);
      if (bytes == null) throw 'missing';
      await GenIO.share(_fileName, bytes, _mime);
    } catch (_) {
      if (mounted) setState(() => _status = 'Could not share the image');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: InteractiveViewer(
                minScale: 1,
                maxScale: 6,
                child: Center(
                  child: Image.file(
                    File(widget.path),
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const Text(
                      'The image could not be opened.',
                      style: TextStyle(color: Colors.white70),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 6,
              left: 8,
              right: 8,
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Download',
                    icon: const Icon(Icons.download_rounded, color: Colors.white),
                    onPressed: _busy ? null : _download,
                  ),
                  IconButton(
                    tooltip: 'Save to gallery',
                    icon: const Icon(Icons.photo_library_outlined, color: Colors.white),
                    onPressed: _busy ? null : _saveToGallery,
                  ),
                  IconButton(
                    tooltip: 'Share',
                    icon: const Icon(Icons.share_rounded, color: Colors.white),
                    onPressed: _busy ? null : _share,
                  ),
                ],
              ),
            ),
            if (_status.isNotEmpty)
              Positioned(
                bottom: 20,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(color: Colors.white12, borderRadius: BorderRadius.circular(20)),
                    child: Text(_status, style: const TextStyle(color: Colors.white, fontSize: 13)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
