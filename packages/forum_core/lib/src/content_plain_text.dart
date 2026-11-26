import 'content.dart';

extension ContentPlainText on Content {
  /// Unified plain-text rendering for clipboard copy, previews, and local search.
  String plainText() {
    final parts = <String>[];
    for (final block in blocks) {
      final rendered = _renderBlock(block);
      if (rendered.isNotEmpty) {
        parts.add(rendered);
      }
    }
    return parts.join('\n\n');
  }
}

String _renderBlock(Block block) {
  switch (block) {
    case TextBlock(:final inlines):
      final buffer = StringBuffer();
      for (final inline in inlines) {
        switch (inline) {
          case TextRun(:final text):
            buffer.write(text);
          case EmojiInline():
            break;
          case PostRefInline(:final label, :final authorName):
            buffer.write(label);
            if (authorName != null && authorName.isNotEmpty) {
              buffer
                ..write(' ')
                ..write(authorName);
            }
          case MentionInline(:final name):
            buffer
              ..write('@')
              ..write(name);
          case FallbackInline(:final text):
            buffer.write(text);
        }
      }
      return buffer.toString().trim();
    case ImageBlock():
      return '[图片]';
    case FileBlock(:final filename):
      return '[附件: $filename]';
    case QuoteBlock(:final blocks):
      final inner = Content(blocks).plainText();
      if (inner.isEmpty) return '';
      return inner.split('\n').map((line) => '> $line').join('\n');
    case CodeBlock(:final code):
      return code;
    case EmbedBlock(:final title, :final url):
      return (title != null && title.isNotEmpty) ? title : url;
    case NoticeBlock(:final text):
      return text;
    case FallbackBlock(:final text):
      return text;
  }
}
