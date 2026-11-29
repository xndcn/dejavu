import 'dart:convert';

import 'content.dart';

/// Deterministic compact JSON serializer/deserializer for Canonical Content IR.
///
/// Key ordering is strictly fixed so identical [Content] instances encode to
/// byte-identical JSON strings (suitable for SHA-256 content hashing).
abstract final class ContentCodec {
  static String encode(Content content) => jsonEncode(toJson(content));

  static Content decode(String source) {
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, Object?>) {
      throw const FormatException('Content JSON root must be an object');
    }
    return fromJson(decoded);
  }

  static Map<String, Object?> toJson(Content content) => <String, Object?>{
    'v': Content.schemaVersion,
    'b': <Object?>[for (final block in content.blocks) _encodeBlock(block)],
  };

  static Content fromJson(Map<String, Object?> map) {
    final version = map['v'];
    if (version != Content.schemaVersion) {
      throw FormatException('Unsupported Content schema version: $version');
    }
    final rawBlocks = map['b'];
    if (rawBlocks is! List<Object?>) {
      throw const FormatException('Content "b" must be a list');
    }
    return Content(<Block>[for (final raw in rawBlocks) _decodeBlock(raw)]);
  }

  static List<Object?> _encodeBlock(Block block) {
    switch (block) {
      case TextBlock(:final inlines, :final heading, :final list, :final align):
        final attrs = <String, Object?>{};
        if (heading != 0) attrs['h'] = heading;
        if (list != null) attrs['l'] = <Object?>[list.ordered, list.level];
        if (align != BlockAlign.start) attrs['a'] = align.name;
        final encodedInlines = <Object?>[
          for (final inline in inlines) _encodeInline(inline),
        ];
        return attrs.isEmpty
            ? <Object?>['p', encodedInlines]
            : <Object?>['p', encodedInlines, attrs];
      case ImageBlock(
        :final url,
        :final thumbUrl,
        :final attachmentId,
        :final width,
        :final height,
      ):
        final attrs = <String, Object?>{};
        if (thumbUrl != null) attrs['t'] = thumbUrl;
        if (attachmentId != null) attrs['a'] = attachmentId;
        if (width != null) attrs['w'] = width;
        if (height != null) attrs['h'] = height;
        return attrs.isEmpty
            ? <Object?>['img', url]
            : <Object?>['img', url, attrs];
      case QuoteBlock(
        :final blocks,
        :final authorName,
        :final postId,
        :final postedAt,
        :final threadId,
      ):
        final attrs = <String, Object?>{};
        if (authorName != null) attrs['n'] = authorName;
        if (postId != null) attrs['p'] = postId;
        if (postedAt != null) attrs['t'] = postedAt.toUtc().toIso8601String();
        if (threadId != null) attrs['tid'] = threadId;
        final encodedChildren = <Object?>[
          for (final child in blocks) _encodeBlock(child),
        ];
        return attrs.isEmpty
            ? <Object?>['quote', encodedChildren]
            : <Object?>['quote', encodedChildren, attrs];
      case CodeBlock(:final code, :final language):
        return language == null
            ? <Object?>['code', code]
            : <Object?>['code', code, language];
      case FileBlock():
        final attrs = <String, Object?>{
          if (block.downloadUrl != null) 'u': block.downloadUrl,
          if (block.downloadCount != null) 'n': block.downloadCount,
          if (block.uploadedAt != null)
            't': block.uploadedAt!.toUtc().toIso8601String(),
          if (block.description != null) 'd': block.description,
        };
        return <Object?>[
          'file',
          block.attachmentId,
          block.filename,
          if (block.sizeBytes != null || attrs.isNotEmpty) block.sizeBytes,
          if (attrs.isNotEmpty) attrs,
        ];
      case EmbedBlock(
        :final kind,
        :final platform,
        :final url,
        :final title,
        :final mediaId,
        :final thumbnailUrl,
      ):
        final attrs = <String, Object?>{};
        if (platform != null) attrs['p'] = platform.name;
        if (title != null) attrs['t'] = title;
        if (mediaId != null) attrs['m'] = mediaId;
        if (thumbnailUrl != null) attrs['i'] = thumbnailUrl;
        return attrs.isEmpty
            ? <Object?>['embed', kind.name, url]
            : <Object?>['embed', kind.name, url, attrs];
      case NoticeBlock(:final kind, :final text):
        return <Object?>['note', kind.name, text];
      case FallbackBlock(:final source, :final text):
        return <Object?>['x', source, text];
    }
  }

  static Object _encodeInline(Inline inline) {
    switch (inline) {
      case TextRun(
        :final text,
        :final marks,
        :final size,
        :final color,
        :final href,
      ):
        if (inline.isPlain) return text;
        final attrs = <String, Object?>{};
        if (size != TextSize.normal) attrs['s'] = size.name;
        if (color != null) attrs['c'] = color;
        if (href != null) attrs['h'] = href;
        return attrs.isEmpty
            ? <Object?>['t', text, marks]
            : <Object?>['t', text, marks, attrs];
      case EmojiInline(:final code, :final url):
        return url == null ? <Object?>['e', code] : <Object?>['e', code, url];
      case PostRefInline(
        :final postId,
        :final label,
        :final authorName,
        :final threadId,
      ):
        return <Object?>[
          'ref',
          postId,
          label,
          if (authorName != null || threadId != null) authorName,
          ?threadId,
        ];
      case MentionInline(:final userId, :final name):
        return <Object?>['at', userId, name];
      case FallbackInline(:final source, :final text):
        return <Object?>['x', source, text];
    }
  }

  static Block _decodeBlock(Object? raw) {
    if (raw is! List<Object?> || raw.isEmpty || raw.first is! String) {
      throw const FormatException('Block must be a non-empty list with tag');
    }
    final tag = raw.first! as String;
    switch (tag) {
      case 'p':
        if (raw.length < 2 || raw[1] is! List<Object?>) {
          throw const FormatException('TextBlock missing inlines');
        }
        final inlines = <Inline>[
          for (final item in raw[1]! as List<Object?>) _decodeInline(item),
        ];
        final attrs = raw.length > 2 ? _expectMap(raw[2], 'TextBlock') : null;
        final heading = attrs == null ? 0 : _optionalInt(attrs['h']) ?? 0;
        ListMark? list;
        if (attrs != null && attrs['l'] != null) {
          final rawList = attrs['l'];
          if (rawList is! List<Object?> ||
              rawList.length != 2 ||
              rawList[0] is! bool ||
              rawList[1] is! int) {
            throw const FormatException('Invalid TextBlock list mark');
          }
          list = ListMark(
            ordered: rawList[0]! as bool,
            level: rawList[1]! as int,
          );
        }
        final align = attrs == null || attrs['a'] == null
            ? BlockAlign.start
            : _parseEnum(BlockAlign.values, attrs['a'], 'BlockAlign');
        return TextBlock(inlines, heading: heading, list: list, align: align);
      case 'img':
        if (raw.length < 2 || raw[1] is! String) {
          throw const FormatException('ImageBlock missing url');
        }
        final attrs = raw.length > 2 ? _expectMap(raw[2], 'ImageBlock') : null;
        return ImageBlock(
          url: raw[1]! as String,
          thumbUrl: _optionalString(attrs?['t']),
          attachmentId: _optionalString(attrs?['a']),
          width: _optionalInt(attrs?['w']),
          height: _optionalInt(attrs?['h']),
        );
      case 'quote':
        if (raw.length < 2 || raw[1] is! List<Object?>) {
          throw const FormatException('QuoteBlock missing blocks');
        }
        final children = <Block>[
          for (final child in raw[1]! as List<Object?>) _decodeBlock(child),
        ];
        final attrs = raw.length > 2 ? _expectMap(raw[2], 'QuoteBlock') : null;
        final rawDate = _optionalString(attrs?['t']);
        DateTime? postedAt;
        if (rawDate != null) {
          postedAt = DateTime.tryParse(rawDate);
          if (postedAt == null) {
            throw FormatException('Invalid QuoteBlock date: $rawDate');
          }
        }
        return QuoteBlock(
          children,
          authorName: _optionalString(attrs?['n']),
          postId: _optionalString(attrs?['p']),
          postedAt: postedAt,
          threadId: _optionalString(attrs?['tid']),
        );
      case 'code':
        if (raw.length < 2 || raw[1] is! String) {
          throw const FormatException('CodeBlock missing code');
        }
        return CodeBlock(
          code: raw[1]! as String,
          language: raw.length > 2 ? _optionalString(raw[2]) : null,
        );
      case 'file':
        if (raw.length < 3 || raw[1] is! String || raw[2] is! String) {
          throw const FormatException('FileBlock missing fields');
        }
        final attrs = raw.length > 4 ? _expectMap(raw[4], 'FileBlock') : null;
        final uploadedAt = _optionalString(attrs?['t']);
        return FileBlock(
          downloadUrl: _optionalString(attrs?['u']),
          downloadCount: _optionalInt(attrs?['n']),
          uploadedAt: uploadedAt == null
              ? null
              : DateTime.parse(uploadedAt).toUtc(),
          description: _optionalString(attrs?['d']),
          attachmentId: raw[1]! as String,
          filename: raw[2]! as String,
          sizeBytes: raw.length > 3 ? _optionalInt(raw[3]) : null,
        );
      case 'embed':
        if (raw.length < 3 || raw[2] is! String) {
          throw const FormatException('EmbedBlock missing fields');
        }
        final kind = _parseEnum(EmbedKind.values, raw[1], 'EmbedKind');
        final url = raw[2]! as String;
        if (raw.length > 3 && raw[3] is String) {
          return EmbedBlock(kind: kind, url: url, title: raw[3]! as String);
        }
        final attrs = raw.length > 3 ? _expectMap(raw[3], 'EmbedBlock') : null;
        final platform = attrs == null || attrs['p'] == null
            ? null
            : _parseEnum(VideoPlatform.values, attrs['p'], 'VideoPlatform');
        return EmbedBlock(
          kind: kind,
          platform: platform,
          url: url,
          title: _optionalString(attrs?['t']),
          mediaId: _optionalString(attrs?['m']),
          thumbnailUrl: _optionalString(attrs?['i']),
        );
      case 'note':
        if (raw.length < 3 || raw[2] is! String) {
          throw const FormatException('NoticeBlock missing fields');
        }
        return NoticeBlock(
          kind: _parseEnum(NoticeKind.values, raw[1], 'NoticeKind'),
          text: raw[2]! as String,
        );
      case 'x':
        if (raw.length < 3 || raw[1] is! String || raw[2] is! String) {
          throw const FormatException('FallbackBlock missing fields');
        }
        return FallbackBlock(
          source: raw[1]! as String,
          text: raw[2]! as String,
        );
      default:
        return FallbackBlock(source: tag, text: _lastString(raw));
    }
  }

  static Inline _decodeInline(Object? raw) {
    if (raw is String) return TextRun(raw);
    if (raw is! List<Object?> || raw.isEmpty || raw.first is! String) {
      throw const FormatException('Inline must be string or tagged list');
    }
    final tag = raw.first! as String;
    switch (tag) {
      case 't':
        if (raw.length < 3 || raw[1] is! String || raw[2] is! int) {
          throw const FormatException('TextRun missing fields');
        }
        final attrs = raw.length > 3 ? _expectMap(raw[3], 'TextRun') : null;
        final size = attrs == null || attrs['s'] == null
            ? TextSize.normal
            : _parseEnum(TextSize.values, attrs['s'], 'TextSize');
        return TextRun(
          raw[1]! as String,
          marks: raw[2]! as int,
          size: size,
          color: _optionalInt(attrs?['c']),
          href: _optionalString(attrs?['h']),
        );
      case 'e':
        if (raw.length < 2 || raw[1] is! String) {
          throw const FormatException('EmojiInline missing code');
        }
        return EmojiInline(
          code: raw[1]! as String,
          url: raw.length > 2 ? _optionalString(raw[2]) : null,
        );
      case 'ref':
        if (raw.length < 3 || raw[1] is! String || raw[2] is! String) {
          throw const FormatException('PostRefInline missing fields');
        }
        return PostRefInline(
          postId: raw[1]! as String,
          label: raw[2]! as String,
          authorName: raw.length > 3 ? _optionalString(raw[3]) : null,
          threadId: raw.length > 4 ? _optionalString(raw[4]) : null,
        );
      case 'at':
        if (raw.length < 3 || raw[1] is! String || raw[2] is! String) {
          throw const FormatException('MentionInline missing fields');
        }
        return MentionInline(
          userId: raw[1]! as String,
          name: raw[2]! as String,
        );
      case 'x':
        if (raw.length < 3 || raw[1] is! String || raw[2] is! String) {
          throw const FormatException('FallbackInline missing fields');
        }
        return FallbackInline(
          source: raw[1]! as String,
          text: raw[2]! as String,
        );
      default:
        return FallbackInline(source: tag, text: _lastString(raw));
    }
  }

  static Map<String, Object?> _expectMap(Object? value, String name) {
    if (value is! Map<String, Object?>) {
      throw FormatException('$name attrs must be a map');
    }
    return value;
  }

  static String? _optionalString(Object? value) {
    if (value == null) return null;
    if (value is! String) {
      throw FormatException('Expected String, got ${value.runtimeType}');
    }
    return value;
  }

  static int? _optionalInt(Object? value) {
    if (value == null) return null;
    if (value is! int) {
      throw FormatException('Expected int, got ${value.runtimeType}');
    }
    return value;
  }

  static T _parseEnum<T extends Enum>(
    List<T> values,
    Object? raw,
    String typeName,
  ) {
    if (raw is! String) {
      throw FormatException('Expected string for $typeName');
    }
    for (final value in values) {
      if (value.name == raw) return value;
    }
    throw FormatException('Unknown $typeName value: $raw');
  }

  static String _lastString(List<Object?> values) {
    for (var i = values.length - 1; i >= 1; i--) {
      final item = values[i];
      if (item is String) return item;
    }
    return '';
  }
}
