import 'dart:convert';

import 'package:forum_core/forum_core.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import 'dates.dart';
import 'forum_link_parser.dart';
import 'gbk.dart';
import 'video_link_recognizer.dart';

final class ParsedPostContent {
  const ParsedPostContent({
    required this.content,
    this.editedAt,
    this.editNote,
    this.clientTag,
    this.clientTagUrl,
  });

  final Content content;
  final DateTime? editedAt;
  final String? editNote;
  final String? clientTag;
  final String? clientTagUrl;
}

/// Parses Discuz! 7.2 post body + attachment area HTML into Canonical Content IR.
abstract final class DiscuzContentParser {
  static const int currentParserVersion = 6;
  static final Uri defaultBaseUri = Uri.parse('https://www.4d4y.com/forum/');

  static final RegExp _zoomUrlPattern = RegExp(
    r'''zoom\s*\(\s*this\s*,\s*['"]([^'"]+)['"]''',
  );
  static final RegExp _idPattern = RegExp(r'^\d+$');
  static final RegExp _aidPattern = RegExp(r'^aimg_(\d+)$');
  static final RegExp _fileSizePattern = RegExp(
    r'\((\d+(?:\.\d+)?)\s*(B|KB|MB|GB)\)',
    caseSensitive: false,
  );
  static final RegExp _fontSizeStylePattern = RegExp(
    r'font-size\s*:\s*(\d+(?:\.\d+)?)\s*(px|pt)',
    caseSensitive: false,
  );
  static final RegExp _textAlignPattern = RegExp(
    r'text-align\s*:\s*(left|center|right)',
    caseSensitive: false,
  );
  static final RegExp _quoteMetaPattern = RegExp(r'^(.*?)\s*发表于\s*(.+)$');

  /// Parses raw combined HTML (postmessage + postattachlist) for reparsing or live parsing.
  static ParsedPostContent parseRawHtml(String rawHtml, {Uri? baseUri}) {
    final fragment = html_parser.parseFragment(restoreEscapedEmoji(rawHtml));
    final locked = fragment.querySelector('div.locked');
    final postMessage = fragment.querySelector('td[id^="postmessage_"]');
    final attachList = fragment.querySelector('div.postattachlist');
    return parseElements(
      postMessage:
          postMessage ?? (locked == null ? _wrapFragment(fragment) : null),
      attachList: attachList,
      lockedElement: locked,
      baseUri: baseUri ?? defaultBaseUri,
    );
  }

  static dom.Element _wrapFragment(dom.DocumentFragment fragment) {
    final div = dom.Element.tag('div');
    for (final node in List<dom.Node>.from(fragment.nodes)) {
      if (node is dom.Element && node.classes.contains('postattachlist')) {
        continue;
      }
      div.append(node.clone(true));
    }
    for (final attachments in div.querySelectorAll('div.postattachlist')) {
      attachments.remove();
    }
    return div;
  }

  static ParsedPostContent parseElements({
    required dom.Element? postMessage,
    required dom.Element? attachList,
    required dom.Element? lockedElement,
    Uri? baseUri,
  }) {
    final resolvedBase = baseUri ?? defaultBaseUri;
    if (lockedElement != null && postMessage == null) {
      final noticeText = _collapseInlineSpaces(lockedElement.text).trim();
      return ParsedPostContent(
        content: Content(<Block>[
          NoticeBlock(
            kind: NoticeKind.blocked,
            text: noticeText.isEmpty ? '作者被禁止或删除 内容自动屏蔽' : noticeText,
          ),
        ]),
      );
    }

    DateTime? editedAt;
    String? editNote;
    String? clientTag;
    String? clientTagUrl;
    final blocks = <Block>[];

    if (postMessage != null) {
      final working = postMessage.clone(true);
      if (attachList != null) {
        for (final nested in working.querySelectorAll('div.postattachlist')) {
          nested.remove();
        }
      }

      // Extract leading edit note `i.pstatus`.
      final pstatus = working.querySelector('i.pstatus');
      if (pstatus != null) {
        final rawNote = _collapseInlineSpaces(pstatus.text).trim();
        if (rawNote.isNotEmpty) {
          editNote = rawNote;
          editedAt = DiscuzDates.tryParseDateTime(rawNote);
        }
        pstatus.remove();
      }

      for (final noise in working.querySelectorAll(
        'div.t_attach[id^="aimg_"]',
      )) {
        noise.remove();
      }
      for (final trigger in working.querySelectorAll('span[id^="attach_"]')) {
        final link = trigger.querySelector('a[href*="attachment.php"]');
        if (trigger.querySelector('img[src*="attachimg.gif"]') != null ||
            (link == null &&
                _hiddenStyle.hasMatch(trigger.attributes['style'] ?? ''))) {
          trigger.remove();
        }
      }
      final menus = {
        for (final menu in working.querySelectorAll(
          'div.t_attach[id^="attach_"]',
        ))
          menu.id: menu,
      };
      for (final menu in menus.values) {
        menu.remove();
      }

      // Extract trailing client tag (`font[size="1"]`, `a > font[size="1"]`,
      // `font[style*="font-size: 9..11px"]`, or trailing known-client thread link).
      final extractedTag = _extractTrailingClientTag(working, resolvedBase);
      clientTag = extractedTag?.label;
      clientTagUrl = extractedTag?.url;
      final builder = _BlockBuilder(
        baseUri: resolvedBase,
        quoteDepth: 0,
        attachmentMenus: menus,
      );
      builder.visitChildren(working.nodes, const _StyleState());
      blocks.addAll(builder.build());
    }

    if (attachList != null) {
      blocks.addAll(_parseAttachList(attachList, resolvedBase, blocks));
    }

    return ParsedPostContent(
      content: Content(blocks),
      editedAt: editedAt,
      editNote: editNote,
      clientTag: clientTag,
      clientTagUrl: clientTagUrl,
    );
  }

  /// Known third-party 4D4Y client showcase thread IDs whose bare trailing
  /// anchors (even without `<font size="1">`) represent client signatures.
  static const Set<String> _knownClientTailThreadIds = <String>{
    '1579403', // HiPDA·NG
    '2849673', // 每日地板
    '2950630', // 论坛助手
    '3419373', // Re:Source
    '3422395', // HarmonyOS Fly~
    '3469094', // Tanzi iOS
    '3470745', // Dis iOS
    '3472814', // 有2只梨
    '3476658', // DiscoveryOSX
    '3477742', // Tanzi
  };

  static ({String label, String? url})? _extractTrailingClientTag(
    dom.Element container,
    Uri baseUri,
  ) {
    final nodes = container.nodes;
    var index = nodes.length - 1;
    while (index >= 0) {
      final node = nodes[index];
      if (node is dom.Text && _collapseInlineSpaces(node.text).trim().isEmpty) {
        index--;
        continue;
      }
      if (node is dom.Element && node.localName == 'br') {
        index--;
        continue;
      }
      if (node is dom.Element) {
        final candidate = _matchClientTagElement(node, baseUri);
        if (candidate != null) {
          node.remove();
          return candidate;
        }
      }
      break;
    }
    return null;
  }

  static ({String label, String? url})? _matchClientTagElement(
    dom.Element element,
    Uri baseUri,
  ) {
    final tag = element.localName?.toLowerCase();
    if (tag == 'font' || tag == 'span') {
      final isSmallFont =
          (tag == 'font' && element.attributes['size']?.trim() == '1') ||
          _isTinyFontCss(element.attributes['style']);
      if (!isSmallFont) {
        // Unwrap single-child color/wrapper font/span: e.g. `<font color="#999"><font size="1">...</font></font>`.
        final nonEmptyChildren = element.nodes
            .where(
              (n) =>
                  n is dom.Element ||
                  (n is dom.Text &&
                      _collapseInlineSpaces(n.text).trim().isNotEmpty),
            )
            .toList(growable: false);
        if (nonEmptyChildren.length == 1 &&
            nonEmptyChildren.first is dom.Element) {
          return _matchClientTagElement(
            nonEmptyChildren.first as dom.Element,
            baseUri,
          );
        }
        return null;
      }
      final label = _collapseInlineSpaces(element.text).trim();
      if (label.isEmpty || label.length > 48) return null;
      final anchor = element.querySelector('a[href]');
      final url = anchor == null
          ? null
          : _resolveHttpUrl(anchor.attributes['href'], baseUri);
      return (label: label, url: url);
    }
    if (tag == 'a') {
      final rawHref = element.attributes['href']?.trim() ?? '';
      final resolvedUrl = _resolveHttpUrl(rawHref, baseUri);
      if (resolvedUrl == null) return null;
      final label = _collapseInlineSpaces(element.text).trim();
      if (label.isEmpty || label.length > 48) return null;
      // Case 1: `<a href="..."><font size="1">...</font></a>` or tiny CSS span/font inside `<a>`.
      final tinyDescendants = element
          .querySelectorAll('font, span')
          .where(
            (el) =>
                (el.localName?.toLowerCase() == 'font' &&
                    el.attributes['size']?.trim() == '1') ||
                _isTinyFontCss(el.attributes['style']),
          );
      final hasSmallDescendant =
          tinyDescendants.isNotEmpty &&
          _collapseInlineSpaces(
                tinyDescendants.map((e) => e.text).join(' '),
              ).trim() ==
              label;
      if (hasSmallDescendant) {
        return (label: label, url: resolvedUrl);
      }
      // Case 2: trailing bare `<a href="...tid=<knownClientTid>">HarmonyOS Fly~</a>`
      final target = DiscuzForumLinkParser.parse(resolvedUrl, baseUri: baseUri);
      if (target is ThreadLinkTarget &&
          _knownClientTailThreadIds.contains(target.threadId) &&
          label.length <= 28) {
        return (label: label, url: resolvedUrl);
      }
    }
    return null;
  }

  static bool _isTinyFontCss(String? css) {
    if (css == null || css.isEmpty) return false;
    final match = _fontSizeStylePattern.firstMatch(css);
    if (match == null) return false;
    final numVal = double.tryParse(match.group(1)!);
    if (numVal == null) return false;
    final unit = match.group(2)!.toLowerCase();
    final px = unit == 'pt' ? numVal * 1.333 : numVal;
    return px <= 11.5;
  }

  static final _hiddenStyle = RegExp(
    r'display\s*:\s*none\b',
    caseSensitive: false,
  );
  static final _inlineId = RegExp(r'^attach_(\d+)$');
  static final _listId = RegExp(r'^aid(\d+)$');
  static final _downloadCount = RegExp(r'下载次数\s*[:：]\s*(\d+)');
  static const _unnamedAttachment = '未命名附件';
  static final _modernImage = RegExp(r'\.(webp|avif)$', caseSensitive: false);

  static List<Block> _parseAttachList(
    dom.Element attachList,
    Uri baseUri,
    List<Block> body,
  ) {
    final blocks = <Block>[];
    final seenIds = <String>{};
    final seenUrls = <String>{};
    bool record(Block block) => switch (block) {
      FileBlock(:final attachmentId, :final filename) => seenIds.add(
        _idPattern.hasMatch(attachmentId)
            ? attachmentId
            : '$attachmentId/$filename',
      ),
      ImageBlock(:final url, :final attachmentId) =>
        seenUrls.add(url) &&
            (attachmentId == null || seenIds.add(attachmentId)),
      _ => false,
    };
    for (final block in body) {
      record(block);
    }

    for (final dl in attachList.querySelectorAll(
      'dl.t_attachlist, dl.attachimg',
    )) {
      final link = dl.querySelector('a[href*="attachment.php"]');
      final listId = _listId.firstMatch(link?.id ?? '')?.group(1);
      final attachment = link == null
          ? null
          : _parseAttachmentLink(link, baseUri, id: listId);
      final attachmentId = attachment?.id ?? listId;
      final popup = attachmentId != null && _idPattern.hasMatch(attachmentId)
          ? attachList.querySelector(
                  'div.attach_popup#aid${attachmentId}_menu',
                ) ??
                dl.querySelector('div.attach_popup:not([id])')
          : dl.querySelector('div.attach_popup');
      final popupParagraphs =
          popup?.querySelectorAll('p').toSet() ?? <dom.Element>{};
      final file = attachment == null
          ? null
          : _parseFile(
              attachment,
              menu: popup,
              sizeText: _fileSizePattern.stringMatch(dl.text),
              description: dl
                  .querySelectorAll('p')
                  .where(
                    (p) =>
                        !p.classes.contains('imgtitle') &&
                        p.querySelector('a[href*="attachment.php"], img') ==
                            null &&
                        !popupParagraphs.contains(p),
                  )
                  .map((p) => p.text.trim())
                  .where((text) => text.isNotEmpty)
                  .join('\n'),
            );

      var hasPreview = false;
      for (final img in dl.querySelectorAll('img')) {
        if (_isIgnoredIcon(img)) continue;
        final image = _parseImageElement(
          img,
          baseUri,
          fallbackId: file?.attachmentId ?? listId,
        );
        if (image != null) {
          hasPreview = true;
          if (record(image)) blocks.add(image);
        }
      }
      if (!hasPreview && file != null) {
        final block = _promoteImage(file);
        if (record(block)) blocks.add(block);
      }
    }
    return blocks;
  }

  static ({String id, String filename, String url})? _parseAttachmentLink(
    dom.Element link,
    Uri baseUri, {
    String? id,
  }) {
    final name = _collapseInlineSpaces(link.text).trim();
    final url = _resolveHttpUrl(link.attributes['href'], baseUri);
    if (url == null) return null;
    // An empty link around an image is a preview. Otherwise the forum lost the
    // original name (its download header is empty too), but the file remains.
    if (name.isEmpty && link.querySelector('img') != null) return null;
    final filename = name.isEmpty ? _unnamedAttachment : name;
    final uri = Uri.parse(url);
    if (!uri.path.endsWith('/attachment.php')) return null;
    final String? aid;
    try {
      aid = uri.queryParameters['aid'];
    } on FormatException {
      return null;
    }
    if (aid == null || aid.isEmpty) return null;
    return (id: id ?? _stableAid(aid), filename: filename, url: url);
  }

  static FileBlock _parseFile(
    ({String id, String filename, String url}) attachment, {
    String? sizeText,
    dom.Element? menu,
    String? description,
  }) {
    final buffer = StringBuffer();
    if (menu != null) {
      void read(dom.Node node) {
        if (node is dom.Text) {
          buffer.write(node.text);
        } else if (node is dom.Element) {
          final separates = const {'br', 'div', 'p'}.contains(node.localName);
          if (separates) buffer.writeln();
          node.nodes.forEach(read);
          if (separates && node.localName != 'br') buffer.writeln();
        }
      }

      read(menu);
    }
    int? downloadCount;
    DateTime? uploadedAt;
    final descriptions = <String>[];
    if (description != null && description.isNotEmpty) {
      descriptions.add(description);
    }
    for (final raw in buffer.toString().split('\n')) {
      final line = _collapseInlineSpaces(raw).trim();
      if (line.isEmpty) continue;
      final count = _downloadCount.firstMatch(line);
      if (count != null) {
        downloadCount = int.tryParse(count.group(1)!);
        continue;
      }
      final date = DiscuzDates.tryParseDateTime(line);
      if (date != null) {
        uploadedAt ??= date;
        continue;
      }
      descriptions.add(line);
    }
    return FileBlock(
      attachmentId: attachment.id,
      filename: attachment.filename,
      sizeBytes: sizeText == null ? null : _parseSizeBytes(sizeText),
      downloadUrl: attachment.url,
      downloadCount: downloadCount,
      uploadedAt: uploadedAt,
      description: descriptions.isEmpty ? null : descriptions.join('\n'),
    );
  }

  static String _stableAid(String aid) {
    if (_idPattern.hasMatch(aid)) return aid;
    try {
      final decoded = base64.decode(base64.normalize(aid.replaceAll(' ', '+')));
      final first = latin1.decode(decoded).split('|').first;
      if (_idPattern.hasMatch(first)) return first;
    } on FormatException {
      // Historical pages and fixtures can carry opaque IDs.
    }
    return aid;
  }

  static Block _promoteImage(FileBlock file) =>
      _modernImage.hasMatch(file.filename)
      ? ImageBlock(url: file.downloadUrl!, attachmentId: file.attachmentId)
      : file;

  static int? _parseSizeBytes(String text) {
    final match = _fileSizePattern.firstMatch(text);
    if (match == null) return null;
    final numVal = double.tryParse(match.group(1)!);
    if (numVal == null) return null;
    final unit = match.group(2)!.toUpperCase();
    return switch (unit) {
      'B' => numVal.round(),
      'KB' => (numVal * 1024).round(),
      'MB' => (numVal * 1024 * 1024).round(),
      'GB' => (numVal * 1024 * 1024 * 1024).round(),
      _ => null,
    };
  }

  static bool _isIgnoredIcon(dom.Element img) {
    final src = (img.attributes['src'] ?? '').toLowerCase();
    return src.contains('images/attachicons/') ||
        src.contains('attachimg.gif') ||
        src.contains('back.gif') ||
        src.contains('common.gif') ||
        src.contains('image.gif') ||
        src.contains('filetype/');
  }

  static ImageBlock? _parseImageElement(
    dom.Element img,
    Uri baseUri, {
    String? fallbackId,
  }) {
    final id = img.attributes['id'] ?? '';
    final attachmentId = _aidPattern.firstMatch(id)?.group(1) ?? fallbackId;
    final onclick = img.attributes['onclick'] ?? '';
    final zoomMatch = _zoomUrlPattern.firstMatch(onclick)?.group(1);
    final fileAttr = img.attributes['file']?.trim();
    final srcAttr = img.attributes['src']?.trim();

    String? fullRaw;
    String? thumbRaw;

    if (zoomMatch != null && zoomMatch.isNotEmpty && zoomMatch != 'this.src') {
      fullRaw = zoomMatch;
      if (srcAttr != null &&
          srcAttr.isNotEmpty &&
          !srcAttr.contains('none.gif') &&
          srcAttr != fullRaw) {
        thumbRaw = srcAttr;
      }
    } else if (fileAttr != null && fileAttr.isNotEmpty) {
      fullRaw = fileAttr;
      if (srcAttr != null &&
          srcAttr.isNotEmpty &&
          !srcAttr.contains('none.gif') &&
          srcAttr != fullRaw) {
        thumbRaw = srcAttr;
      }
    } else if (srcAttr != null &&
        srcAttr.isNotEmpty &&
        !srcAttr.contains('none.gif')) {
      fullRaw = srcAttr;
    }

    final url = _resolveHttpUrl(fullRaw, baseUri);
    if (url == null) return null;
    final thumbUrl = _resolveHttpUrl(thumbRaw, baseUri);

    final width = int.tryParse(img.attributes['width'] ?? '');
    final height = int.tryParse(img.attributes['height'] ?? '');

    return ImageBlock(
      url: url,
      thumbUrl: thumbUrl == url ? null : thumbUrl,
      attachmentId: attachmentId,
      width: (width != null && width > 0) ? width : null,
      height: (height != null && height > 0) ? height : null,
    );
  }

  /// Decodes Cloudflare email-protection XOR hex string.
  static String? decodeCfEmail(String hex) {
    final clean = hex.trim();
    if (clean.length < 4 || clean.length.isOdd) return null;
    final key = int.tryParse(clean.substring(0, 2), radix: 16);
    if (key == null) return null;
    final bytes = <int>[];
    for (var i = 2; i < clean.length; i += 2) {
      final value = int.tryParse(clean.substring(i, i + 2), radix: 16);
      if (value == null) return null;
      bytes.add(value ^ key);
    }
    return String.fromCharCodes(bytes);
  }

  static String? _resolveHttpUrl(String? raw, Uri baseUri) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty ||
        trimmed.startsWith('javascript:') ||
        trimmed.startsWith('data:') ||
        trimmed.startsWith('http://data:') ||
        trimmed.startsWith('https://data:')) {
      return null;
    }
    final parsed = Uri.tryParse(trimmed);
    if (parsed == null) return null;
    final resolved = parsed.hasScheme ? parsed : baseUri.resolveUri(parsed);
    if (resolved.scheme != 'http' && resolved.scheme != 'https') return null;
    if (resolved.host.isEmpty) return null;
    return resolved.toString();
  }

  static String _collapseInlineSpaces(String input) {
    return input
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll('\u00A0', ' ')
        .replaceAll('\t', ' ')
        .replaceAll(RegExp(r' {2,}'), ' ');
  }
}

final class _StyleState {
  const _StyleState({
    this.marks = Marks.none,
    this.size = TextSize.normal,
    this.color,
    this.href,
  });

  final int marks;
  final TextSize size;
  final int? color;
  final String? href;

  _StyleState copyWith({
    int? marks,
    TextSize? size,
    int? color,
    String? href,
    bool clearHref = false,
  }) {
    return _StyleState(
      marks: marks ?? this.marks,
      size: size ?? this.size,
      color: color ?? this.color,
      href: clearHref ? null : (href ?? this.href),
    );
  }
}

final class _BlockBuilder {
  _BlockBuilder({
    required this.baseUri,
    required this.quoteDepth,
    required this.attachmentMenus,
  });

  final Uri baseUri;
  final int quoteDepth;
  final Map<String, dom.Element> attachmentMenus;
  final List<Block> _blocks = <Block>[];
  List<Inline> _currentInlines = <Inline>[];
  BlockAlign _currentAlign = BlockAlign.start;

  void visitChildren(List<dom.Node> nodes, _StyleState style) {
    for (var i = 0; i < nodes.length; i++) {
      final node = nodes[i];
      if (node is dom.Text) {
        _appendText(node.text, style);
        continue;
      }
      if (node is! dom.Element) continue;

      final tag = node.localName?.toLowerCase() ?? '';

      // Handle Cloudflare email obfuscation anywhere (even inside <a href="/cdn-cgi/l/email-protection">).
      final cfHex = node.attributes['data-cfemail'];
      if (cfHex != null) {
        final decoded = DiscuzContentParser.decodeCfEmail(cfHex);
        if (decoded != null && decoded.isNotEmpty) {
          _appendText(decoded, style.copyWith(clearHref: true));
        }
        continue;
      }

      if (tag == 'strong') {
        final end = _handleReplyHeader(node, nodes, i);
        if (end != null) {
          i = end;
          continue;
        }
      }

      switch (tag) {
        case 'br':
          _appendText('\n', style);
        case 'div':
          _handleDiv(node, style);
        case 'blockquote':
          _handleQuote(node);
        case 'p':
          _flushTextBlock();
          final prevAlign = _currentAlign;
          _currentAlign = _parseAlign(node.attributes['style']);
          visitChildren(node.nodes, style);
          _flushTextBlock();
          _currentAlign = prevAlign;
        case 'ul' || 'ol':
          _flushTextBlock();
          _handleList(node, ordered: tag == 'ol', level: 0, style: style);
        case 'table':
          _flushTextBlock();
          final tableText = _extractTableText(node);
          if (tableText.isNotEmpty) {
            _blocks.add(FallbackBlock(source: 'table', text: tableText));
          }
        case 'img':
          _handleImg(node);
        case 'strong' || 'b':
          visitChildren(
            node.nodes,
            style.copyWith(marks: style.marks | Marks.bold),
          );
        case 'i' || 'em':
          visitChildren(
            node.nodes,
            style.copyWith(marks: style.marks | Marks.italic),
          );
        case 'u':
          visitChildren(
            node.nodes,
            style.copyWith(marks: style.marks | Marks.underline),
          );
        case 'strike' || 's' || 'del':
          visitChildren(
            node.nodes,
            style.copyWith(marks: style.marks | Marks.strike),
          );
        case 'code':
          visitChildren(
            node.nodes,
            style.copyWith(marks: style.marks | Marks.code),
          );
        case 'sup':
          visitChildren(
            node.nodes,
            style.copyWith(marks: style.marks | Marks.sup),
          );
        case 'sub':
          visitChildren(
            node.nodes,
            style.copyWith(marks: style.marks | Marks.sub),
          );
        case 'font':
          final nextStyle = _applyFontAttributes(node, style);
          visitChildren(node.nodes, nextStyle);
        case 'span':
          final idMatch = DiscuzContentParser._inlineId.firstMatch(node.id);
          final link = node.id.startsWith('attach_')
              ? node.querySelector('a[href*="attachment.php"]')
              : null;
          final attachment = link == null
              ? null
              : DiscuzContentParser._parseAttachmentLink(
                  link,
                  baseUri,
                  id: idMatch?.group(1),
                );
          if (attachment != null) {
            final next = i + 1 < nodes.length ? nodes[i + 1] : null;
            final suffix = next is dom.Text
                ? RegExp(r'^[\s\u00a0]*').matchAsPrefix(next.text)!.end
                : 0;
            final size = next is dom.Text
                ? DiscuzContentParser._fileSizePattern.matchAsPrefix(
                    next.text,
                    suffix,
                  )
                : null;
            final file = DiscuzContentParser._parseFile(
              attachment,
              sizeText: size?.group(0),
              menu: attachmentMenus['${node.id}_menu'],
            );
            _flushTextBlock();
            final block = DiscuzContentParser._promoteImage(file);
            if (block is! ImageBlock ||
                !_blocks.whereType<ImageBlock>().any(
                  (img) => img.attachmentId == block.attachmentId,
                )) {
              _blocks.add(block);
            }
            if (size != null && next is dom.Text) {
              i++;
              _appendText(next.text.substring(size.end), style);
            }
            continue;
          }
          final nextStyle = _applySpanStyle(node, style);
          visitChildren(node.nodes, nextStyle);
        case 'a':
          _handleAnchor(node, style);
        case 'script' || 'style':
          break;
        default:
          visitChildren(node.nodes, style);
      }
    }
  }

  ({String postId, String? threadId})? _findPostTarget(dom.Element anchor) {
    final href = DiscuzContentParser._resolveHttpUrl(
      anchor.attributes['href'],
      baseUri,
    );
    if (href == null) return null;
    final uri = Uri.parse(href);
    const forumHosts = {'www.4d4y.com', '4d4y.com'};
    final sameHost =
        uri.host == baseUri.host ||
        (forumHosts.contains(uri.host) && forumHosts.contains(baseUri.host));
    if (!sameHost || uri.path != baseUri.resolve('redirect.php').path) {
      return null;
    }
    final Map<String, String> params;
    try {
      params = uri.queryParameters;
    } on FormatException {
      return null;
    }
    final pid = params['pid'];
    final tid = params['ptid'];
    if (params['goto'] != 'findpost' ||
        pid == null ||
        !DiscuzContentParser._idPattern.hasMatch(pid) ||
        (tid != null && !DiscuzContentParser._idPattern.hasMatch(tid))) {
      return null;
    }
    return (postId: pid, threadId: tid);
  }

  String _inlineText(dom.Node node) =>
      DiscuzContentParser._collapseInlineSpaces(node.text ?? '').trim();

  int? _handleReplyHeader(dom.Element strong, List<dom.Node> nodes, int index) {
    final parts = strong.nodes
        .where(
          (n) =>
              n is dom.Element || (n is dom.Text && _inlineText(n).isNotEmpty),
        )
        .toList();
    final hasPrefix =
        parts.firstOrNull is dom.Text && _inlineText(parts.first) == '回复';
    final anchorIndex = hasPrefix ? 1 : 0;
    if (parts.length <= anchorIndex || parts.length > anchorIndex + 2) {
      return null;
    }
    final anchor = parts[anchorIndex];
    if (anchor is! dom.Element || anchor.localName != 'a') return null;
    final target = _findPostTarget(anchor);
    final label = _inlineText(anchor);
    if (target == null || label.isEmpty) return null;

    dom.Element? author;
    var end = index;
    if (parts.length == anchorIndex + 2) {
      final last = parts.last;
      if (last is! dom.Element || last.localName != 'i') return null;
      author = last;
    } else {
      final next = _skipWhitespace(nodes, end + 1);
      if (next < nodes.length) {
        final sibling = nodes[next];
        if (sibling is dom.Element && sibling.localName == 'i') {
          author = sibling;
          end = next;
        }
      }
    }

    final atBlockStart = _currentInlines.every(
      (inline) => inline is TextRun && inline.text.trim().isEmpty,
    );
    final after = _skipWhitespace(nodes, end + 1);
    final next = after < nodes.length ? nodes[after] : null;
    if (!atBlockStart ||
        (!hasPrefix &&
            author == null &&
            next != null &&
            !(next is dom.Element && next.localName == 'br'))) {
      return null;
    }

    final authorName = author == null ? '' : _inlineText(author);
    _flushTextBlock();
    _blocks.add(
      TextBlock(<Inline>[
        PostRefInline(
          postId: target.postId,
          label: label,
          authorName: authorName.isEmpty ? null : authorName,
          threadId: target.threadId,
        ),
      ], align: _currentAlign),
    );
    // Drop only the separators between the generated header and the next block.
    var body = after;
    while (body < nodes.length &&
        nodes[body] is dom.Element &&
        (nodes[body] as dom.Element).localName == 'br') {
      body = _skipWhitespace(nodes, body + 1);
    }
    return body - 1;
  }

  int _skipWhitespace(List<dom.Node> nodes, int index) {
    while (index < nodes.length) {
      final node = nodes[index];
      if (node is dom.Element ||
          (node is dom.Text && _inlineText(node).isNotEmpty)) {
        break;
      }
      index++;
    }
    return index;
  }

  void _handleDiv(dom.Element div, _StyleState style) {
    if (div.classes.contains('quote')) {
      final bq = div.querySelector('blockquote') ?? div;
      _handleQuote(bq);
      return;
    }
    if (div.classes.contains('blockcode')) {
      _flushTextBlock();
      final code = _extractBlockCode(div);
      if (code.isNotEmpty) {
        _blocks.add(CodeBlock(code: code));
      }
      return;
    }
    if (div.classes.contains('locked')) {
      _flushTextBlock();
      final text = DiscuzContentParser._collapseInlineSpaces(div.text).trim();
      if (text.isNotEmpty) {
        _blocks.add(NoticeBlock(kind: NoticeKind.blocked, text: text));
      }
      return;
    }
    _flushTextBlock();
    final prevAlign = _currentAlign;
    final align = _parseAlign(div.attributes['style']);
    if (align != BlockAlign.start) {
      _currentAlign = align;
    }
    visitChildren(div.nodes, style);
    _flushTextBlock();
    _currentAlign = prevAlign;
  }

  void _handleQuote(dom.Element blockquote) {
    final clone = blockquote.clone(true);
    String? authorName;
    DateTime? postedAt;
    ({String postId, String? threadId})? target;

    bool belongsToQuote(dom.Element element) {
      for (
        var parent = element.parent;
        parent != clone;
        parent = parent.parent
      ) {
        if (parent == null ||
            parent.localName == 'blockquote' ||
            parent.classes.contains('quote')) {
          return false;
        }
      }
      return true;
    }

    // The return link follows the author/date metadata in Discuz quotes.
    // Leave ordinary findpost links in the quoted body for _handleAnchor.
    for (final font in clone.querySelectorAll('font')) {
      final color = (font.attributes['color'] ?? '').toLowerCase().trim();
      if (!belongsToQuote(font) ||
          !{'#999999', '#999', 'gray'}.contains(color)) {
        continue;
      }
      final match = DiscuzContentParser._quoteMetaPattern.firstMatch(
        _inlineText(font),
      );
      if (match == null) continue;
      final parsedAuthor = match.group(1)!.trim();
      if (parsedAuthor.isNotEmpty) authorName = parsedAuthor;
      postedAt = DiscuzDates.tryParseDateTime(match.group(2)!.trim());
      final link = font.nextElementSibling;
      if (link != null && link.localName == 'a') {
        target = _findPostTarget(link);
        if (target != null) link.remove();
      }
      font.remove();
      break;
    }
    if (target == null) {
      for (final link in clone.querySelectorAll('a')) {
        if (!belongsToQuote(link) ||
            link.querySelector('img[src*="back.gif"]') == null) {
          continue;
        }
        target = _findPostTarget(link);
        if (target != null) {
          link.remove();
          break;
        }
      }
    }

    if (quoteDepth >= 2) {
      // Flatten deeper quotes to plain text to satisfy canonical max depth 2.
      final flatText = DiscuzContentParser._collapseInlineSpaces(
        clone.text,
      ).trim();
      if (flatText.isNotEmpty) {
        _flushTextBlock();
        _blocks.add(TextBlock(<Inline>[TextRun(flatText)]));
      }
      return;
    }

    final nestedBuilder = _BlockBuilder(
      baseUri: baseUri,
      quoteDepth: quoteDepth + 1,
      attachmentMenus: attachmentMenus,
    );
    nestedBuilder.visitChildren(clone.nodes, const _StyleState());
    final nestedBlocks = nestedBuilder.build();

    if (nestedBlocks.isEmpty) {
      if (target != null) {
        _flushTextBlock();
        _blocks.add(
          TextBlock(<Inline>[
            PostRefInline(
              postId: target.postId,
              label: '引用',
              authorName: authorName,
              threadId: target.threadId,
            ),
          ]),
        );
      }
      return;
    }

    _flushTextBlock();
    _blocks.add(
      QuoteBlock(
        nestedBlocks,
        authorName: authorName,
        postId: target?.postId,
        postedAt: postedAt,
        threadId: target?.threadId,
      ),
    );
  }

  void _handleList(
    dom.Element listEl, {
    required bool ordered,
    required int level,
    required _StyleState style,
  }) {
    final clampedLevel = level.clamp(0, 5);
    for (final child in listEl.children) {
      final tag = child.localName?.toLowerCase();
      if (tag == 'ul' || tag == 'ol') {
        _handleList(
          child,
          ordered: tag == 'ol',
          level: clampedLevel + 1,
          style: style,
        );
      } else if (tag == 'li') {
        final itemBuilder = _BlockBuilder(
          baseUri: baseUri,
          quoteDepth: quoteDepth,
          attachmentMenus: attachmentMenus,
        );
        // Separate nested ul/ol inside li from li's direct inline content.
        final nestedLists = <dom.Element>[];
        final directNodes = <dom.Node>[];
        for (final liNode in child.nodes) {
          if (liNode is dom.Element &&
              (liNode.localName == 'ul' || liNode.localName == 'ol')) {
            nestedLists.add(liNode);
          } else {
            directNodes.add(liNode);
          }
        }
        itemBuilder.visitChildren(directNodes, style);
        final itemBlocks = itemBuilder.build();
        for (final block in itemBlocks) {
          if (block is TextBlock) {
            _blocks.add(
              TextBlock(
                block.inlines,
                heading: block.heading,
                list: ListMark(ordered: ordered, level: clampedLevel),
                align: block.align,
              ),
            );
          } else {
            _blocks.add(block);
          }
        }
        for (final nested in nestedLists) {
          _handleList(
            nested,
            ordered: nested.localName == 'ol',
            level: clampedLevel + 1,
            style: style,
          );
        }
      }
    }
  }

  void _handleImg(dom.Element img) {
    if (DiscuzContentParser._isIgnoredIcon(img)) return;
    final smilieId = img.attributes['smilieid']?.trim();
    if (smilieId != null && smilieId.isNotEmpty) {
      final url = DiscuzContentParser._resolveHttpUrl(
        img.attributes['src'],
        baseUri,
      );
      _currentInlines.add(EmojiInline(code: smilieId, url: url));
      return;
    }

    final imageBlock = DiscuzContentParser._parseImageElement(img, baseUri);
    if (imageBlock == null) return;
    _flushTextBlock();
    final previous = imageBlock.attachmentId == null
        ? -1
        : _blocks.indexWhere(
            (block) =>
                block is ImageBlock &&
                block.attachmentId == imageBlock.attachmentId &&
                Uri.parse(block.url).path.endsWith('/attachment.php'),
          );
    if (previous < 0) {
      _blocks.add(imageBlock);
    } else {
      _blocks[previous] = imageBlock;
    }
  }

  void _handleAnchor(dom.Element anchor, _StyleState style) {
    final rawHref = anchor.attributes['href']?.trim() ?? '';
    // Cloudflare email wrapper `<a href="/cdn-cgi/l/email-protection">`.
    if (rawHref.contains('/cdn-cgi/l/email-protection')) {
      final cfSpan = anchor.querySelector('[data-cfemail]');
      final hex = cfSpan?.attributes['data-cfemail'];
      if (hex != null) {
        final decoded = DiscuzContentParser.decodeCfEmail(hex);
        if (decoded != null && decoded.isNotEmpty) {
          _appendText(decoded, style.copyWith(clearHref: true));
          return;
        }
      }
    }

    // Discard `javascript:;` wrapper around zoomable images.
    if (rawHref.startsWith('javascript:')) {
      visitChildren(anchor.nodes, style.copyWith(clearHref: true));
      return;
    }

    final target = _findPostTarget(anchor);
    final label = _inlineText(anchor);
    if (target != null && label.isNotEmpty) {
      _currentInlines.add(
        PostRefInline(
          postId: target.postId,
          label: label,
          threadId: target.threadId,
        ),
      );
      return;
    }

    final resolvedHref = DiscuzContentParser._resolveHttpUrl(rawHref, baseUri);
    visitChildren(
      anchor.nodes,
      resolvedHref == null
          ? style.copyWith(clearHref: true)
          : style.copyWith(href: resolvedHref),
    );
  }

  String _extractBlockCode(dom.Element blockcode) {
    final codeContainer =
        blockcode.querySelector('div[id^="code"]') ?? blockcode;
    final lines = <String>[];
    final lis = codeContainer.querySelectorAll('ol > li');
    if (lis.isNotEmpty) {
      for (final li in lis) {
        final line = _extractCodeLineText(li);
        lines.add(line);
      }
    } else {
      final clone = codeContainer.clone(true);
      for (final em in clone.querySelectorAll('em')) {
        if (em.text.contains('复制代码')) em.remove();
      }
      lines.addAll(
        clone.text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n'),
      );
    }
    return lines.join('\n').trimRight();
  }

  String _extractCodeLineText(dom.Element li) {
    final buffer = StringBuffer();
    void walk(dom.Node node) {
      if (node is dom.Text) {
        buffer.write(node.text.replaceAll('\r', '').replaceAll('\u00A0', ' '));
      } else if (node is dom.Element) {
        if (node.localName == 'br') {
          buffer.write('\n');
        } else {
          for (final child in node.nodes) {
            walk(child);
          }
        }
      }
    }

    for (final child in li.nodes) {
      walk(child);
    }
    return buffer.toString();
  }

  String _extractTableText(dom.Element table) {
    final rows = <String>[];
    for (final tr in table.querySelectorAll('tr')) {
      final cells = <String>[];
      for (final cell in tr.children) {
        if (cell.localName == 'td' || cell.localName == 'th') {
          cells.add(
            DiscuzContentParser._collapseInlineSpaces(cell.text).trim(),
          );
        }
      }
      final rowText = cells.join('\t').trim();
      if (rowText.isNotEmpty) rows.add(rowText);
    }
    return rows.join('\n');
  }

  _StyleState _applyFontAttributes(dom.Element font, _StyleState style) {
    var next = style;
    final rawColor = font.attributes['color'];
    if (rawColor != null) {
      final parsedColor = _parseCssColor(rawColor);
      if (parsedColor != null) next = next.copyWith(color: parsedColor);
    }
    final rawSize = font.attributes['size'];
    if (rawSize != null) {
      final sizeInt = int.tryParse(rawSize.trim());
      if (sizeInt != null) {
        next = next.copyWith(size: _mapDiscuzFontSize(sizeInt));
      }
    }
    final inlineStyle = font.attributes['style'];
    if (inlineStyle != null) {
      next = _applyInlineCss(inlineStyle, next);
    }
    return next;
  }

  _StyleState _applySpanStyle(dom.Element span, _StyleState style) {
    final inlineStyle = span.attributes['style'];
    if (inlineStyle == null) return style;
    return _applyInlineCss(inlineStyle, style);
  }

  _StyleState _applyInlineCss(String css, _StyleState style) {
    var next = style;
    final sizeMatch = DiscuzContentParser._fontSizeStylePattern.firstMatch(css);
    if (sizeMatch != null) {
      final numVal = double.tryParse(sizeMatch.group(1)!);
      final unit = sizeMatch.group(2)!.toLowerCase();
      if (numVal != null) {
        final px = unit == 'pt' ? numVal * 1.333 : numVal;
        next = next.copyWith(
          size: px <= 12
              ? TextSize.small
              : px >= 22
              ? TextSize.xLarge
              : px >= 17
              ? TextSize.large
              : TextSize.normal,
        );
      }
    }
    final colorMatch = RegExp(
      r'(?:^|;)\s*color\s*:\s*([^;]+)',
      caseSensitive: false,
    ).firstMatch(css);
    if (colorMatch != null) {
      final parsedColor = _parseCssColor(colorMatch.group(1)!);
      if (parsedColor != null) next = next.copyWith(color: parsedColor);
    }
    return next;
  }

  TextSize _mapDiscuzFontSize(int size) {
    if (size <= 1) return TextSize.small;
    if (size <= 3) return TextSize.normal;
    if (size == 4) return TextSize.large;
    return TextSize.xLarge;
  }

  BlockAlign _parseAlign(String? style) {
    if (style == null) return BlockAlign.start;
    final match = DiscuzContentParser._textAlignPattern.firstMatch(style);
    if (match == null) return BlockAlign.start;
    return switch (match.group(1)!.toLowerCase()) {
      'center' => BlockAlign.center,
      'right' => BlockAlign.end,
      _ => BlockAlign.start,
    };
  }

  bool _trailingNewlineInCurrent() {
    if (_currentInlines.isEmpty) return false;
    final last = _currentInlines.last;
    if (last is! TextRun) return false;
    final trimmedRight = last.text.replaceFirst(RegExp(r' +$'), '');
    return trimmedRight.endsWith('\n');
  }

  void _appendText(String raw, _StyleState style) {
    var normalized = DiscuzContentParser._collapseInlineSpaces(raw);
    if (normalized.isEmpty) return;

    // Cross-node `<br><br>` or `\n` + `<br>` paragraph boundary detection.
    if (normalized.startsWith('\n') && _trailingNewlineInCurrent()) {
      _flushTextBlock();
      normalized = normalized.replaceFirst(RegExp(r'^[ \n]+'), '');
      if (normalized.isEmpty) return;
    }

    // Split on two or more newlines (with optional intervening spaces) into distinct TextBlocks.
    final paragraphBreak = RegExp(r'\n[ ]*\n+');
    final parts = normalized.split(paragraphBreak);
    for (var i = 0; i < parts.length; i++) {
      if (i > 0) _flushTextBlock();
      final part = parts[i];
      if (part.isEmpty) continue;
      _currentInlines.add(
        TextRun(
          part,
          marks: style.marks,
          size: style.size,
          color: style.color,
          href: style.href,
        ),
      );
    }
  }

  void _flushTextBlock() {
    if (_currentInlines.isEmpty) return;
    final canonical = _canonicalizeInlines(_currentInlines);
    _currentInlines = <Inline>[];
    if (canonical.isEmpty) return;

    // Promote standalone recognized video links to rich EmbedBlock!
    if (canonical.length == 1 && canonical.first is TextRun) {
      final run = canonical.first as TextRun;
      final candidateUrl = run.href ?? run.text.trim();
      final embed = VideoLinkRecognizer.recognize(
        candidateUrl,
        title: run.href != null ? run.text : null,
      );
      if (embed != null) {
        _blocks.add(embed);
        return;
      }
    }

    _blocks.add(TextBlock(canonical, align: _currentAlign));
  }

  List<Inline> _canonicalizeInlines(List<Inline> raw) {
    // 1. Merge adjacent TextRuns with identical style and normalize internal whitespace.
    final merged = <Inline>[];
    for (final inline in raw) {
      if (inline is TextRun) {
        if (inline.text.isEmpty) continue;
        if (merged.isNotEmpty &&
            merged.last is TextRun &&
            (merged.last as TextRun).hasSameStyleAs(inline)) {
          final prev = merged.removeLast() as TextRun;
          final combined = _cleanAdjacentSpaces('${prev.text}${inline.text}');
          if (combined.isNotEmpty) {
            merged.add(
              TextRun(
                combined,
                marks: prev.marks,
                size: prev.size,
                color: prev.color,
                href: prev.href,
              ),
            );
          }
        } else {
          final cleaned = _cleanAdjacentSpaces(inline.text);
          if (cleaned.isNotEmpty) {
            merged.add(
              TextRun(
                cleaned,
                marks: inline.marks,
                size: inline.size,
                color: inline.color,
                href: inline.href,
              ),
            );
          }
        }
      } else {
        merged.add(inline);
      }
    }

    // 2. Trim leading whitespace from first TextRun(s).
    while (merged.isNotEmpty && merged.first is TextRun) {
      final first = merged.first as TextRun;
      final trimmed = first.text.replaceFirst(RegExp(r'^[ \n]+'), '');
      if (trimmed.isEmpty) {
        merged.removeAt(0);
      } else {
        merged[0] = TextRun(
          trimmed,
          marks: first.marks,
          size: first.size,
          color: first.color,
          href: first.href,
        );
        break;
      }
    }

    // 3. Trim trailing whitespace from last TextRun(s).
    while (merged.isNotEmpty && merged.last is TextRun) {
      final last = merged.last as TextRun;
      final trimmed = last.text.replaceFirst(RegExp(r'[ \n]+$'), '');
      if (trimmed.isEmpty) {
        merged.removeLast();
      } else {
        merged[merged.length - 1] = TextRun(
          trimmed,
          marks: last.marks,
          size: last.size,
          color: last.color,
          href: last.href,
        );
        break;
      }
    }

    return merged;
  }

  String _cleanAdjacentSpaces(String input) {
    return input
        .replaceAll(RegExp(r' {2,}'), ' ')
        .replaceAll(RegExp(r'\n[ ]*\n+'), '\n');
  }

  List<Block> build() {
    _flushTextBlock();
    return _blocks;
  }
}

int? _parseCssColor(String raw) {
  final value = raw.trim().toLowerCase();
  if (value.isEmpty) return null;
  if (value.startsWith('#')) {
    final hex = value.substring(1);
    if (hex.length == 3) {
      final expanded = '${hex[0]}${hex[0]}${hex[1]}${hex[1]}${hex[2]}${hex[2]}';
      final rgb = int.tryParse(expanded, radix: 16);
      return rgb == null ? null : (0xFF000000 | rgb);
    }
    if (hex.length == 6) {
      final rgb = int.tryParse(hex, radix: 16);
      return rgb == null ? null : (0xFF000000 | rgb);
    }
    return null;
  }
  final rgbMatch = RegExp(
    r'^rgb\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})\s*\)$',
  ).firstMatch(value);
  if (rgbMatch != null) {
    final r = int.tryParse(rgbMatch.group(1)!)?.clamp(0, 255);
    final g = int.tryParse(rgbMatch.group(2)!)?.clamp(0, 255);
    final b = int.tryParse(rgbMatch.group(3)!)?.clamp(0, 255);
    if (r != null && g != null && b != null) {
      return 0xFF000000 | (r << 16) | (g << 8) | b;
    }
  }
  return _namedColors[value];
}

const Map<String, int> _namedColors = <String, int>{
  'black': 0xFF000000,
  'white': 0xFFFFFFFF,
  'red': 0xFFFF0000,
  'green': 0xFF008000,
  'blue': 0xFF0000FF,
  'yellow': 0xFFFFFF00,
  'orange': 0xFFFFA500,
  'purple': 0xFF800080,
  'gray': 0xFF808080,
  'grey': 0xFF808080,
  'silver': 0xFFC0C0C0,
  'navy': 0xFF000080,
  'teal': 0xFF008080,
  'maroon': 0xFF800000,
  'olive': 0xFF808000,
  'cyan': 0xFF00FFFF,
  'magenta': 0xFFFF00FF,
  'brown': 0xFFA52A2A,
  'pink': 0xFFFFC0CB,
  'darkred': 0xFF8B0000,
  'darkgreen': 0xFF006400,
  'darkblue': 0xFF00008B,
  'dimgray': 0xFF696969,
  'darkslategray': 0xFF2F4F4F,
  'royalblue': 0xFF4169E1,
  'sienna': 0xFFA0522D,
  'indigo': 0xFF4B0082,
  'crimson': 0xFFDC143C,
};
