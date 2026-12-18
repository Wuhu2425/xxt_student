import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';

const Set<String> kImageExtensions = {'jpg', 'jpeg', 'png', 'gif', 'bmp', 'webp'};
const Set<String> kTextExtensions = {
  'txt', 'md', 'json', 'csv', 'log', 'xml', 'yaml', 'yml',
  'html', 'htm', 'dart', 'js', 'ts', 'py', 'java', 'kt', 'go', 'c', 'cpp', 'h', 'css',
};

String fileExtensionOf(String name) {
  final ext = p.extension(name).toLowerCase();
  return ext.startsWith('.') ? ext.substring(1) : ext;
}

bool canPreviewInApp(String name) {
  final ext = fileExtensionOf(name);
  return ext == 'pdf' || kImageExtensions.contains(ext) || kTextExtensions.contains(ext);
}

Future<void> openWithSystem(File file) async {
  final result = await OpenFilex.open(file.path);
  if (result.type != ResultType.done) {
    throw Exception(result.message.isEmpty ? '没有可打开该文件的应用' : result.message);
  }
}

/// 文件预览页：图片 / PDF / 纯文本内置预览，其余提示用系统应用打开。
class PreviewPage extends StatelessWidget {
  const PreviewPage({super.key, required this.file, required this.title});

  final File file;
  final String title;

  @override
  Widget build(BuildContext context) {
    final ext = fileExtensionOf(title.isNotEmpty ? title : file.path);
    Widget body;
    if (ext == 'pdf') {
      body = PdfViewer.file(file.path);
    } else if (kImageExtensions.contains(ext)) {
      body = InteractiveViewer(
        minScale: 0.5,
        maxScale: 5,
        child: Center(
          child: Image.file(
            file,
            errorBuilder: (_, __, ___) => const Center(child: Text('图片加载失败')),
          ),
        ),
      );
    } else if (kTextExtensions.contains(ext)) {
      body = FutureBuilder<String>(
        future: _readText(file),
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(child: Text('文本读取失败：${snap.error}'));
          }
          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: SelectableText(
              snap.data ?? '',
              style: const TextStyle(fontFamily: 'monospace', fontSize: 13, height: 1.5),
            ),
          );
        },
      );
    } else {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.insert_drive_file_outlined, size: 64),
              const SizedBox(height: 12),
              Text('该格式（${ext.isEmpty ? '未知' : ext}）不支持内置预览'),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () async {
                  try {
                    await openWithSystem(file);
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
                    }
                  }
                },
                icon: const Icon(Icons.open_in_new),
                label: const Text('用系统应用打开'),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(title, overflow: TextOverflow.ellipsis),
      ),
      body: body,
    );
  }

  static Future<String> _readText(File file) async {
    final bytes = await file.readAsBytes();
    try {
      return utf8.decode(bytes);
    } catch (_) {
      return utf8.decode(bytes, allowMalformed: true);
    }
  }
}
