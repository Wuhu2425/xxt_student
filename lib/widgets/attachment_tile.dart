import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/download_service.dart';
import '../models/attachment.dart';
import '../pages/preview_page.dart';
import '../state/session_controller.dart';


class AttachmentTile extends StatefulWidget {
  const AttachmentTile({super.key, required this.attachment});
  final Attachment attachment;

  @override
  State<AttachmentTile> createState() => _AttachmentTileState();
}

class _AttachmentTileState extends State<AttachmentTile> {
  bool _busy = false;
  int _received = 0;
  int? _total;
  File? _cachedFile;

  Future<File> _ensureDownloaded(DownloadService service) async {
    final cached = _cachedFile;
    if (cached != null && await cached.exists()) return cached;
    final result = await service.download(
      widget.attachment,
      onProgress: (received, total) {
        if (!mounted) return;
        setState(() {
          _received = received;
          _total = total;
        });
      },
    );
    _cachedFile = result.file;
    return result.file;
  }

  Future<void> _handle({required bool preview}) async {
    if (_busy) return;
    final service = context.read<SessionController>().downloadService;
    setState(() {
      _busy = true;
      _received = 0;
      _total = null;
    });
    try {
      final file = await _ensureDownloaded(service);
      if (!mounted) return;
      if (preview) {
        await _openPreview(file);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('已保存到：${file.path}'),
            action: SnackBarAction(label: '预览', onPressed: () => _openPreview(file)),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _openPreview(File file) async {
    if (!mounted) return;
    if (canPreviewInApp(widget.attachment.name)) {
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => PreviewPage(file: file, title: widget.attachment.name)),
      );
    } else {
      try {
        await openWithSystem(file);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('无法用系统应用打开：$e')),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final a = widget.attachment;
    final ext = a.extension;
    final subtitleParts = <String>[
      if ((a.sizeText ?? '').isNotEmpty) a.sizeText!,
      if (a.source == AttachmentSource.submission) '我提交的文件' else '老师附件',
    ];

    String? progressText;
    if (_busy) {
      if (_total != null && _total! > 0) {
        progressText = '${(_received / _total! * 100).clamp(0, 100).toStringAsFixed(0)}%';
      } else if (_received > 0) {
        progressText = '${(_received / 1024).toStringAsFixed(0)}KB';
      }
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        leading: CircleAvatar(
          backgroundColor: theme.colorScheme.primaryContainer,
          child: Icon(_iconFor(ext), color: theme.colorScheme.onPrimaryContainer, size: 22),
        ),
        title: Text(a.name, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(subtitleParts.join(' · ')),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_busy)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                    if (progressText != null) ...[
                      const SizedBox(width: 6),
                      Text(progressText, style: theme.textTheme.labelSmall),
                    ],
                  ],
                ),
              )
            else ...[
              IconButton(
                tooltip: '预览',
                icon: const Icon(Icons.visibility_outlined),
                onPressed: () => _handle(preview: true),
              ),
              IconButton(
                tooltip: '下载',
                icon: const Icon(Icons.download_outlined),
                onPressed: () => _handle(preview: false),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static IconData _iconFor(String ext) {
    switch (ext) {
      case 'pdf':
        return Icons.picture_as_pdf_outlined;
      case 'jpg':
      case 'jpeg':
      case 'png':
      case 'gif':
      case 'bmp':
      case 'webp':
        return Icons.image_outlined;
      case 'doc':
      case 'docx':
        return Icons.description_outlined;
      case 'ppt':
      case 'pptx':
        return Icons.slideshow_outlined;
      case 'xls':
      case 'xlsx':
        return Icons.table_chart_outlined;
      case 'zip':
      case 'rar':
      case '7z':
        return Icons.folder_zip_outlined;
      case 'mp4':
      case 'mov':
      case 'avi':
        return Icons.video_file_outlined;
      case 'mp3':
      case 'wav':
        return Icons.audio_file_outlined;
      default:
        return Icons.insert_drive_file_outlined;
    }
  }
}
