import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Markdown formatting actions supported by [MarkdownHighlightController].
enum MarkdownFormatAction {
  bold,
  italic,
  strike,
  heading,
  quote,
  inlineCode,
  codeBlock,
  bulletList,
  orderedList,
  link,
}

/// Editorial Markdown `TextEditingController` with zero-reflow lightweight
/// syntax tinting (Bear / iA Writer restraint) and IME-safe composition support.
class MarkdownHighlightController extends TextEditingController {
  MarkdownHighlightController({
    super.text,
    this.inlineTokens,
    this.inlineTokenBuilder,
  }) : assert((inlineTokens == null) == (inlineTokenBuilder == null));

  /// Finds the codes in the text that are drawn as a widget. The text itself
  /// keeps the code, so drafts, copying and sending never see the difference.
  ///
  /// The field needs an [InlineTokenEditing] around it.
  final List<TextRange> Function(String text)? inlineTokens;
  final Widget Function(BuildContext context, String token)? inlineTokenBuilder;

  bool _showInlineTokens = true;

  /// Whether [inlineTokens] are drawn, and edited, as one unit.
  bool get showInlineTokens => _showInlineTokens;
  set showInlineTokens(bool show) {
    if (show == _showInlineTokens) return;
    _showInlineTokens = show;
    notifyListeners();
  }

  static const String _nl = '\u000A';

  static final RegExp _tokenPattern = RegExp(
    r'(!\[[^\]]*\]\(attach:[^)]+\))'
    r'|(!\[[^\]]*\]\([^)]+\))'
    r'|(\[[^\]]+\]\([^)]+\))'
    r'|(`[^`\u000A]+`)'
    r'|(\*\*[^*\u000A]+\*\*)'
    r'|(~~[^~\u000A]+~~)'
    r'|(\*[^*\u000A]+\*)'
    r'|((?:^|\u000A)#{1,6}[ \u0009]+[^\u000A]*)'
    r'|((?:^|\u000A)>[ \u0009]?[^\u000A]*)'
    r'|((?:^|\u000A)(?:[-*+]|\d+\.)[ \u0009]+)',
    multiLine: false,
  );

  String? _rangesFor;
  List<TextRange> _ranges = const [];

  List<TextRange> _tokenRanges(String source) {
    final find = inlineTokens;
    if (find == null || !_showInlineTokens) return const [];
    if (source == _rangesFor) return _ranges;
    _rangesFor = source;
    return _ranges = List.unmodifiable(find(source));
  }

  /// The codes drawn as one unit in [of]. Typing can complete a code around the
  /// caret, as a colon before `Details` does. That one stays text until the
  /// caret has left it.
  List<TextRange> _drawnTokens(TextEditingValue of) {
    final ranges = _tokenRanges(of.text);
    final caret = of.selection;
    if (ranges.isEmpty || !caret.isValid || !caret.isCollapsed) return ranges;
    return [
      for (final range in ranges)
        if (caret.start <= range.start || caret.start >= range.end) range,
    ];
  }

  bool _pointerDown = false;
  bool _restoring = false;

  @override
  set value(TextEditingValue next) => super.value =
      _restoring ||
          inlineTokens == null ||
          !_showInlineTokens ||
          (next.composing.isValid && !next.composing.isCollapsed)
      ? next
      : next.text == value.text
      ? _selectWhole(value, next)
      : _deleteWhole(value, next);

  /// Extends a deletion at the caret to the drawn codes it touches.
  TextEditingValue _deleteWhole(TextEditingValue old, TextEditingValue next) {
    final caret = old.selection;
    final removed = old.text.length - next.text.length;
    if (removed <= 0 ||
        !caret.isValid ||
        !caret.isCollapsed ||
        !next.selection.isValid ||
        !next.selection.isCollapsed) {
      return next;
    }
    final at = next.selection.start;
    if ((at != caret.start - removed && at != caret.start) ||
        next.text != old.text.replaceRange(at, at + removed, '')) {
      return next;
    }
    var start = at;
    var end = at + removed;
    for (final range in _drawnTokens(old)) {
      if (range.start < end && range.end > start) {
        if (range.start < start) start = range.start;
        if (range.end > end) end = range.end;
      }
    }
    if (start == at && end == at + removed) return next;
    return TextEditingValue(
      text: old.text.replaceRange(start, end, ''),
      selection: TextSelection.collapsed(offset: start),
    );
  }

  /// Moves the ends of a selection out of the codes.
  TextEditingValue _selectWhole(TextEditingValue old, TextEditingValue next) {
    final selection = next.selection;
    if (!selection.isValid || selection == old.selection) return next;
    final ranges = _tokenRanges(next.text);
    int outside(int offset, int from) {
      for (final range in ranges) {
        if (offset <= range.start || offset >= range.end) continue;
        // The code is hidden behind its picture, so a pointer that lands
        // inside has hit the right half. In `:)` a left arrow lands there too.
        final rightHalf =
            _pointerDown ||
            (offset == range.start + 1 && range.end - range.start > 2);
        return rightHalf || offset > from ? range.end : range.start;
      }
      return offset;
    }

    var base = outside(selection.baseOffset, old.selection.baseOffset);
    var extent = outside(selection.extentOffset, old.selection.extentOffset);
    if (!selection.isCollapsed) {
      // A double click selects the word within the code.
      for (final range in ranges) {
        if (selection.start > range.start &&
            selection.start < range.end &&
            selection.end <= range.end) {
          final forward = selection.baseOffset < selection.extentOffset;
          base = forward ? range.start : range.end;
          extent = forward ? range.end : range.start;
        }
      }
    }
    return next.copyWith(
      selection: selection.copyWith(baseOffset: base, extentOffset: extent),
    );
  }

  /// Replaces the selection, or inserts at the caret or the end.
  void insertText(String inserted) {
    final sel = selection;
    final start = sel.isValid ? sel.start.clamp(0, text.length) : text.length;
    final end = sel.isValid ? sel.end.clamp(0, text.length) : text.length;
    value = TextEditingValue(
      text: text.replaceRange(start, end, inserted),
      selection: TextSelection.collapsed(offset: start + inserted.length),
    );
  }

  /// Removes the selection or the character before the caret.
  void deleteBackward() {
    final sel = selection;
    final start = sel.isValid ? sel.start.clamp(0, text.length) : text.length;
    final end = sel.isValid ? sel.end.clamp(0, text.length) : text.length;
    if (end == 0) return;
    if (start < end) {
      insertText('');
      return;
    }
    if (!sel.isValid) selection = TextSelection.collapsed(offset: end);
    final last = text.substring(0, end).characters.last.length;
    value = TextEditingValue(
      text: text.replaceRange(end - last, end, ''),
      selection: TextSelection.collapsed(offset: end - last),
    );
  }

  /// Draws the first code unit as the widget and hides the others, so every
  /// text offset keeps its place.
  List<InlineSpan> _textSpans(
    BuildContext context,
    String source,
    int at,
    List<TextRange> ranges,
    TextStyle base, [
    TextStyle? style,
  ]) {
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final range in ranges) {
      final start = range.start - at;
      final end = range.end - at;
      if (start < cursor || end > source.length) continue;
      if (start > cursor) {
        spans.add(
          TextSpan(text: source.substring(cursor, start), style: style),
        );
      }
      spans
        ..add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: inlineTokenBuilder!(context, source.substring(start, end)),
          ),
        )
        ..add(
          TextSpan(
            text: source.substring(start + 1, end),
            style: base.copyWith(
              fontSize: .01,
              letterSpacing: 0,
              wordSpacing: 0,
              color: const Color(0x00000000),
            ),
          ),
        );
      cursor = end;
    }
    if (cursor < source.length) {
      spans.add(TextSpan(text: source.substring(cursor), style: style));
    }
    return spans;
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final tokens = DejavuThemeTokens.of(context);
    final baseStyle = style ?? const TextStyle();
    final source = text;
    if (source.isEmpty) {
      return TextSpan(style: baseStyle, text: '');
    }

    final ranges = _drawnTokens(value);
    final composing = value.composing;
    // A keyboard marks the word at the caret, such as the D of `:D`.
    final inToken = ranges.any(
      (r) => composing.start >= r.start && composing.end <= r.end,
    );
    if (withComposing &&
        !inToken &&
        composing.isValid &&
        !composing.isCollapsed &&
        composing.start >= 0 &&
        composing.end <= source.length) {
      final before = source.substring(0, composing.start);
      final active = source.substring(composing.start, composing.end);
      final after = source.substring(composing.end);
      return TextSpan(
        style: baseStyle,
        children: <InlineSpan>[
          if (before.isNotEmpty)
            ..._buildHighlightedSpans(
              context,
              before,
              0,
              ranges,
              baseStyle,
              tokens,
            ),
          TextSpan(
            text: active,
            style: baseStyle.copyWith(decoration: TextDecoration.underline),
          ),
          if (after.isNotEmpty)
            ..._buildHighlightedSpans(
              context,
              after,
              composing.end,
              ranges,
              baseStyle,
              tokens,
            ),
        ],
      );
    }

    return TextSpan(
      style: baseStyle,
      children: _buildHighlightedSpans(
        context,
        source,
        0,
        ranges,
        baseStyle,
        tokens,
      ),
    );
  }

  List<InlineSpan> _buildHighlightedSpans(
    BuildContext context,
    String input,
    int at,
    List<TextRange> ranges,
    TextStyle base,
    DejavuThemeTokens tokens,
  ) {
    final muted = base.copyWith(color: tokens.inkMuted);
    final boldStyle = base.copyWith(fontWeight: FontWeight.w600);
    final italicStyle = base.copyWith(fontStyle: FontStyle.italic);
    final strikeStyle = base.copyWith(
      color: tokens.inkSecondary,
      decoration: TextDecoration.lineThrough,
    );
    final inlineCodeStyle = base.copyWith(
      color: tokens.accentAi,
      backgroundColor: tokens.bgSubtle,
    );
    final attachStyle = base.copyWith(
      color: tokens.accentPrimary,
      backgroundColor: tokens.accentPrimarySoft,
    );
    final linkTextStyle = base.copyWith(
      color: tokens.accentPrimary,
      decoration: TextDecoration.underline,
      decorationColor: tokens.accentPrimaryBorder,
    );
    final quoteStyle = base.copyWith(color: tokens.inkSecondary);

    final spans = <InlineSpan>[];
    var cursor = 0;
    List<InlineSpan> body(int start, int end, [TextStyle? style]) => _textSpans(
      context,
      input.substring(start, end),
      at + start,
      ranges,
      base,
      style,
    );

    for (final match in _tokenPattern.allMatches(input)) {
      if (match.start > cursor) {
        spans.addAll(body(cursor, match.start));
      }
      final raw = match.group(0)!;
      if (match.group(1) != null) {
        spans.add(TextSpan(text: raw, style: attachStyle));
      } else if (match.group(2) != null || match.group(3) != null) {
        final splitIdx = raw.indexOf('](');
        if (splitIdx > 0) {
          final isImg = raw.startsWith('!');
          final prefix = isImg ? '![' : '[';
          final label = raw.substring(prefix.length, splitIdx);
          final tail = raw.substring(splitIdx);
          spans
            ..add(TextSpan(text: prefix, style: muted))
            ..add(TextSpan(text: label, style: linkTextStyle))
            ..add(TextSpan(text: tail, style: muted));
        } else {
          spans.add(TextSpan(text: raw, style: muted));
        }
      } else if (match.group(4) != null && raw.length >= 2) {
        spans
          ..add(TextSpan(text: '`', style: muted))
          ..add(
            TextSpan(
              text: raw.substring(1, raw.length - 1),
              style: inlineCodeStyle,
            ),
          )
          ..add(TextSpan(text: '`', style: muted));
      } else if (match.group(5) != null && raw.length >= 4) {
        spans
          ..add(TextSpan(text: '**', style: muted))
          ..addAll(body(match.start + 2, match.end - 2, boldStyle))
          ..add(TextSpan(text: '**', style: muted));
      } else if (match.group(6) != null && raw.length >= 4) {
        spans
          ..add(TextSpan(text: '~~', style: muted))
          ..addAll(body(match.start + 2, match.end - 2, strikeStyle))
          ..add(TextSpan(text: '~~', style: muted));
      } else if (match.group(7) != null && raw.length >= 2) {
        spans
          ..add(TextSpan(text: '*', style: muted))
          ..addAll(body(match.start + 1, match.end - 1, italicStyle))
          ..add(TextSpan(text: '*', style: muted));
      } else if (match.group(8) != null) {
        final hasLeadingNl = raw.startsWith(_nl);
        final line = hasLeadingNl ? raw.substring(1) : raw;
        final hashEnd = line.indexOf(' ');
        if (hasLeadingNl) spans.add(const TextSpan(text: _nl));
        if (hashEnd > 0) {
          spans
            ..add(TextSpan(text: line.substring(0, hashEnd + 1), style: muted))
            ..addAll(
              body(match.end - line.length + hashEnd + 1, match.end, boldStyle),
            );
        } else {
          spans.addAll(body(match.end - line.length, match.end, boldStyle));
        }
      } else if (match.group(9) != null) {
        final hasLeadingNl = raw.startsWith(_nl);
        final line = hasLeadingNl ? raw.substring(1) : raw;
        if (hasLeadingNl) spans.add(const TextSpan(text: _nl));
        spans
          ..add(TextSpan(text: line.substring(0, 1), style: muted))
          ..addAll(body(match.end - line.length + 1, match.end, quoteStyle));
      } else if (match.group(10) != null) {
        spans.add(TextSpan(text: raw, style: muted));
      } else {
        spans.add(TextSpan(text: raw));
      }
      cursor = match.end;
    }

    if (cursor < input.length) {
      spans.addAll(body(cursor, input.length));
    }
    return spans;
  }

  /// Applies a Markdown formatting action to the current selection or caret.
  void applyFormat(MarkdownFormatAction action) {
    final sel = selection;
    final current = text;
    final start = sel.isValid
        ? sel.start.clamp(0, current.length)
        : current.length;
    final end = sel.isValid ? sel.end.clamp(0, current.length) : current.length;
    final selected = current.substring(start, end);

    switch (action) {
      case MarkdownFormatAction.bold:
        _wrapSelection('**', '**', selected, start, end, placeholder: '粗体文字');
      case MarkdownFormatAction.italic:
        _wrapSelection('*', '*', selected, start, end, placeholder: '斜体文字');
      case MarkdownFormatAction.strike:
        _wrapSelection('~~', '~~', selected, start, end, placeholder: '删除线');
      case MarkdownFormatAction.inlineCode:
        _wrapSelection('`', '`', selected, start, end, placeholder: 'code');
      case MarkdownFormatAction.codeBlock:
        final inner = selected.isEmpty ? '' : selected;
        final needsLeadNl = start > 0 && current[start - 1] != _nl;
        final prefix = '${needsLeadNl ? _nl : ''}```$_nl';
        const suffix = '$_nl```$_nl';
        final replacement = '$prefix$inner$suffix';
        final newText = current.replaceRange(start, end, replacement);
        final caretPos = start + prefix.length + inner.length;
        value = TextEditingValue(
          text: newText,
          selection: TextSelection.collapsed(offset: caretPos),
        );
      case MarkdownFormatAction.heading:
        _prefixCurrentLine('## ', start, end);
      case MarkdownFormatAction.quote:
        _prefixCurrentLine('> ', start, end);
      case MarkdownFormatAction.bulletList:
        _prefixCurrentLine('- ', start, end);
      case MarkdownFormatAction.orderedList:
        _prefixCurrentLine('1. ', start, end);
      case MarkdownFormatAction.link:
        final trimmed = selected.trim();
        final isUrl =
            trimmed.startsWith('http://') || trimmed.startsWith('https://');
        if (isUrl) {
          final replacement = '[链接说明]($trimmed)';
          final newText = current.replaceRange(start, end, replacement);
          value = TextEditingValue(
            text: newText,
            selection: TextSelection(
              baseOffset: start + 1,
              extentOffset: start + 5,
            ),
          );
        } else {
          final label = selected.isEmpty ? '链接文字' : selected;
          final replacement = '[$label](https://)';
          final newText = current.replaceRange(start, end, replacement);
          final urlStart = start + label.length + 3;
          value = TextEditingValue(
            text: newText,
            selection: TextSelection(
              baseOffset: urlStart,
              extentOffset: urlStart + 8,
            ),
          );
        }
    }
  }

  /// Inserts an attachment Markdown token `![alt](attach:<localId>)` at caret.
  void insertAttachmentToken(String localId, {String alt = '图片'}) {
    final sel = selection;
    final current = text;
    final start = sel.isValid
        ? sel.start.clamp(0, current.length)
        : current.length;
    final end = sel.isValid ? sel.end.clamp(0, current.length) : current.length;
    final needsLead = start > 0 && current[start - 1] != _nl;
    final token = '${needsLead ? _nl : ''}![$alt](attach:$localId)$_nl';
    final nextText = current.replaceRange(start, end, token);
    value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: start + token.length),
    );
  }

  /// Removes all `![...](attach:<localId>)` references from the editor text.
  void removeAttachmentToken(String localId) {
    final pattern = RegExp(
      r'\u000A?!\[[^\]]*\]\(attach:' + RegExp.escape(localId) + r'\)\u000A?',
    );
    final updated = text.replaceAll(pattern, _nl).trimLeft();
    if (updated != text) {
      value = TextEditingValue(
        text: updated,
        selection: TextSelection.collapsed(offset: updated.length),
      );
    }
  }

  /// Wraps a selected word/phrase as a Markdown link when pasting a URL over a
  /// non-empty selection. Returns `true` if handled.
  bool tryWrapSelectionWithPastedUrl(String pasted) {
    final trimmed = pasted.trim();
    if (!(trimmed.startsWith('http://') || trimmed.startsWith('https://')) ||
        trimmed.contains(RegExp(r'\s'))) {
      return false;
    }
    final sel = selection;
    if (!sel.isValid || sel.isCollapsed) return false;
    final start = sel.start.clamp(0, text.length);
    final end = sel.end.clamp(0, text.length);
    final label = text.substring(start, end);
    if (label.trim().isEmpty || label.contains(_nl)) return false;
    final replacement = '[$label]($trimmed)';
    value = TextEditingValue(
      text: text.replaceRange(start, end, replacement),
      selection: TextSelection.collapsed(offset: start + replacement.length),
    );
    return true;
  }

  /// Auto-continues Markdown list markers (`- `, `* `, `1. `) when the user
  /// presses Enter. Returns `true` if the newline was intercepted and handled.
  bool handleEnterListContinuation() {
    final sel = selection;
    if (!sel.isValid || !sel.isCollapsed) return false;
    final offset = sel.start.clamp(0, text.length);
    final lineStart = text.lastIndexOf(_nl, offset > 0 ? offset - 1 : 0) + 1;
    final currentLine = text.substring(lineStart, offset);

    final bulletMatch = RegExp(
      r'^([ 	]*)([-*+])[ 	]+(.*)$',
    ).firstMatch(currentLine);
    if (bulletMatch != null) {
      final indent = bulletMatch.group(1)!;
      final marker = bulletMatch.group(2)!;
      final body = bulletMatch.group(3)!;
      if (body.trim().isEmpty) {
        final next = text.replaceRange(lineStart, offset, '');
        value = TextEditingValue(
          text: next,
          selection: TextSelection.collapsed(offset: lineStart),
        );
        return true;
      }
      final insert = '$_nl$indent$marker ';
      final next = text.replaceRange(offset, offset, insert);
      value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: offset + insert.length),
      );
      return true;
    }

    final orderedMatch = RegExp(
      r'^([ 	]*)(\d+)\.[ 	]+(.*)$',
    ).firstMatch(currentLine);
    if (orderedMatch != null) {
      final indent = orderedMatch.group(1)!;
      final numVal = int.tryParse(orderedMatch.group(2)!) ?? 1;
      final body = orderedMatch.group(3)!;
      if (body.trim().isEmpty) {
        final next = text.replaceRange(lineStart, offset, '');
        value = TextEditingValue(
          text: next,
          selection: TextSelection.collapsed(offset: lineStart),
        );
        return true;
      }
      final insert = '$_nl$indent${numVal + 1}. ';
      final next = text.replaceRange(offset, offset, insert);
      value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: offset + insert.length),
      );
      return true;
    }

    return false;
  }

  void _wrapSelection(
    String before,
    String after,
    String selected,
    int start,
    int end, {
    required String placeholder,
  }) {
    final current = text;
    if (selected.isEmpty) {
      final replacement = '$before$placeholder$after';
      final nextText = current.replaceRange(start, end, replacement);
      value = TextEditingValue(
        text: nextText,
        selection: TextSelection(
          baseOffset: start + before.length,
          extentOffset: start + before.length + placeholder.length,
        ),
      );
    } else if (selected.startsWith(before) &&
        selected.endsWith(after) &&
        selected.length >= before.length + after.length) {
      final unwrapped = selected.substring(
        before.length,
        selected.length - after.length,
      );
      final nextText = current.replaceRange(start, end, unwrapped);
      value = TextEditingValue(
        text: nextText,
        selection: TextSelection(
          baseOffset: start,
          extentOffset: start + unwrapped.length,
        ),
      );
    } else {
      final replacement = '$before$selected$after';
      final nextText = current.replaceRange(start, end, replacement);
      value = TextEditingValue(
        text: nextText,
        selection: TextSelection(
          baseOffset: start + before.length,
          extentOffset: start + before.length + selected.length,
        ),
      );
    }
  }

  void _prefixCurrentLine(String prefix, int start, int end) {
    final current = text;
    final lineStart = start == 0 ? 0 : current.lastIndexOf(_nl, start - 1) + 1;
    if (current.substring(lineStart).startsWith(prefix)) {
      final nextText = current.replaceRange(
        lineStart,
        lineStart + prefix.length,
        '',
      );
      value = TextEditingValue(
        text: nextText,
        selection: TextSelection.collapsed(
          offset: (start - prefix.length).clamp(0, nextText.length),
        ),
      );
    } else {
      final nextText = current.replaceRange(lineStart, lineStart, prefix);
      value = TextEditingValue(
        text: nextText,
        selection: TextSelection.collapsed(
          offset: (end + prefix.length).clamp(0, nextText.length),
        ),
      );
    }
  }
}

/// Lets a [MarkdownHighlightController] tell pointers from keys, and leaves the
/// texts that undo and redo bring back untouched.
class InlineTokenEditing extends StatefulWidget {
  const InlineTokenEditing({
    required this.controller,
    required this.child,
    super.key,
  });

  final MarkdownHighlightController controller;
  final Widget child;

  @override
  State<InlineTokenEditing> createState() => _InlineTokenEditingState();
}

class _InlineTokenEditingState extends State<InlineTokenEditing> {
  final _pointers = <int>{};

  @override
  void initState() {
    super.initState();
    // Selection handles live in an overlay, outside this widget.
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
  }

  void _onPointer(PointerEvent event) {
    if (event is PointerDownEvent) {
      _pointers.add(event.pointer);
      widget.controller._pointerDown = true;
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _pointers.remove(event.pointer);
      // The tap itself is recognized right after this event is routed.
      scheduleMicrotask(
        () => widget.controller._pointerDown = _pointers.isNotEmpty,
      );
    }
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    widget.controller._pointerDown = false;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Actions(
    actions: {
      UndoTextIntent: _Restore<UndoTextIntent>(widget.controller),
      RedoTextIntent: _Restore<RedoTextIntent>(widget.controller),
    },
    child: widget.child,
  );
}

class _Restore<T extends Intent> extends Action<T> {
  _Restore(this.controller);

  final MarkdownHighlightController controller;

  @override
  Object? invoke(T intent) {
    controller._restoring = true;
    try {
      return callingAction?.invoke(intent);
    } finally {
      controller._restoring = false;
    }
  }
}
