/// 作业相关文件：老师附件或学生已提交的文件。
class Attachment {
  const Attachment({
    required this.name,
    required this.url,
    this.objectId,
    this.sizeText,
    this.source = AttachmentSource.teacher,
  });

  final String name;

  /// 可直接带 Cookie 请求的地址（可能是预览/下载接口，也可能 302 到 CDN）。
  final String url;
  final String? objectId;
  final String? sizeText;
  final AttachmentSource source;

  /// 文件扩展名（小写，不含点）。
  String get extension {
    final idx = name.lastIndexOf('.');
    if (idx < 0 || idx == name.length - 1) return '';
    return name.substring(idx + 1).toLowerCase();
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is Attachment && other.url == url && other.name == name);

  @override
  int get hashCode => Object.hash(url, name);
}

enum AttachmentSource { teacher, submission }

extension AttachmentSourceLabel on AttachmentSource {
  String get label => this == AttachmentSource.teacher ? '老师附件' : '我提交的文件';
}
