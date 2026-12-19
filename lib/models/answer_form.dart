import 'dart:convert';

/// 已上传到学习通的作答附件（通过 upload-ans 接口获得的 objectid）。
class AnswerAttachment {
  const AnswerAttachment({
    required this.objectId,
    required this.name,
    required this.fileType,
    required this.size,
  });

  final String objectId;
  final String name;

  /// 文件扩展名（小写、不含点），如 docx / pdf / png。
  final String fileType;
  final int size;

  bool get isImage => const {'jpg', 'jpeg', 'png', 'gif'}.contains(fileType.toLowerCase());

  /// 图片附件在线预览地址（超星 star4 图床）。
  String get previewUrl {
    final ext = fileType.toLowerCase();
    final id = objectId.split('.').first;
    return 'https://p.ananas.chaoxing.com/star4/$id/origin.${ext.isEmpty ? 'png' : ext}';
  }

  String get sizeText => humanFileSize(size);

  /// 生成学习通答案 HTML 中的附件片段（与网页 UEditor 插入格式一致）。
  String toEditorHtml() {
    final ext = fileType.toLowerCase();
    if (isImage) {
      return '<img class="ans-ued-img" src="https://p.ananas.chaoxing.com/star4/$objectId/origin.$ext">';
    }
    final sizeStr = humanFileSize(size);
    final payload = jsonEncode({
      'objectid': objectId,
      'name': name,
      'type': ext,
      'size': sizeStr,
    });
    final encoded = base64Encode(utf8.encode(Uri.encodeComponent(payload)));
    final safeName = name
        .replaceAll('&', '&amp;')
        .replaceAll('"', '&quot;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;');
    return '<p><br></p><div class="editor-iframe" contenteditable="false">'
        '<iframe frameborder="0" scrolling="no" '
        'src="/ananas/common-modules/attachment/insertCloud.html" '
        'class="attach-iframe" module="insertAttach" '
        'objectid="$objectId" filename="$safeName" filetype="$ext" filesize="$sizeStr" '
        'name="$encoded" style="display: block; max-width: 620px; width: 100%; height: 74px;"></iframe>'
        '</div><p><br></p>';
  }
}

String humanFileSize(int size) {
  if (size <= 0) return '0B';
  if (size < 1024) return '${size}B';
  const units = ['K', 'M', 'G', 'T'];
  var v = size.toDouble();
  var i = -1;
  do {
    v /= 1024;
    i++;
  } while (v >= 1024 && i < units.length - 1);
  return '${v.toStringAsFixed(2)}${units[i]}';
}

/// 作答页选项（单选/多选/判断）。
class AnswerOption {
  const AnswerOption({required this.key, required this.label, this.labelHtml = ''});

  /// 提交值：单选/多选为选项字母（A/B/C/D），判断为 true/false。
  final String key;
  final String label;

  /// 选项内容的 HTML（可能包含图片），用于富文本渲染。
  final String labelHtml;
}

/// 一道可作答的题目。
class AnswerQuestion {
  const AnswerQuestion({
    required this.id,
    required this.typeCode,
    required this.typeName,
    required this.title,
    this.titleHtml = '',
    this.options = const [],
    this.blankCount = 1,
  });

  final String id;

  /// 学习通题型代码：0 单选 1 多选 2 填空 3 判断 4 简答 5 名词解释 6 论述 7 计算 8 其他 18 ...
  final String typeCode;
  final String typeName;
  final String title;

  /// 题干 HTML（可能包含图片/段落），用于富文本渲染。
  final String titleHtml;
  final List<AnswerOption> options;
  final int blankCount;

  bool get isSingle => typeCode == '0';
  bool get isMultiple => typeCode == '1';

  /// 填空题及其变体（2 普通填空 / 9、10 多空富文本填空变体）。
  bool get isCompletion => const {'2', '9', '10'}.contains(typeCode);
  bool get isJudgement => typeCode == '3';

  /// 文本/富文本作答类（简答、名词解释、论述、计算等）。
  bool get isEssay => const {'4', '5', '6', '7', '8', '18'}.contains(typeCode);

  bool get isSupported => isSingle || isMultiple || isJudgement || isCompletion || isEssay;
}

/// 从作答页解析出来的表单：提交地址、隐藏字段与题目列表。
class AnswerForm {
  const AnswerForm({
    required this.actionUrl,
    required this.baseFields,
    required this.questions,
    this.uploadEnc = '',
    this.uploadTimeStamp = '',
    this.uploadUid = '',
    this.uploadType = 'work',
    this.initialDraft,
  });

  final String actionUrl;
  final Map<String, String> baseFields;
  final List<AnswerQuestion> questions;

  /// 页面上已暂存/已保存的作答（用于重新打开时回填）。
  final AnswerDraft? initialDraft;

  /// 附件上传所需参数（页面隐藏域 uploadEnc / uploadTimeStamp / userId / uploadtype）。
  final String uploadEnc;
  final String uploadTimeStamp;
  final String uploadUid;
  final String uploadType;

  bool get uploadParamsValid =>
      uploadEnc.isNotEmpty && uploadTimeStamp.isNotEmpty && uploadUid.isNotEmpty;

  List<AnswerQuestion> get unsupportedQuestions =>
      questions.where((q) => !q.isSupported).toList();
}

/// 用户的作答草稿。
class AnswerDraft {
  AnswerDraft();

  /// 单选/判断：qid -> "A" / "true"；多选：qid -> "ABC"（按字母排序拼接）。
  final Map<String, String> choices = {};

  /// 填空：qid -> 每个空的文本。
  final Map<String, List<String>> blanks = {};

  /// 简答等：qid -> 文本。
  final Map<String, String> essays = {};

  /// 简答等题型上传的附件：qid -> 附件列表。
  final Map<String, List<AnswerAttachment>> attachments = {};
}
