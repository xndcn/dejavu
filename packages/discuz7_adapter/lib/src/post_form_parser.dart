import 'package:forum_core/forum_core.dart';
import 'package:html/dom.dart' as dom;

/// Parses Discuz! 7.2 `post.php` compose forms (`newthread`, `reply`, `reppost`,
/// `repquote`), `swfupload` image upload replies, and submit result pages.
abstract final class DiscuzPostFormParser {
  static final RegExp _postMinCharsPattern = RegExp(
    r'''postminchars\s*=\s*parseInt\s*\(\s*['"](\d+)['"]\s*\)''',
  );
  static final RegExp _postMaxCharsPattern = RegExp(
    r'''postmaxchars\s*=\s*parseInt\s*\(\s*['"](\d+)['"]\s*\)''',
  );
  static final RegExp _typeRequiredPattern = RegExp(
    r'''typerequired\s*=\s*parseInt\s*\(\s*['"]([^'"]*)['"]\s*\)''',
  );
  static final RegExp _seccodePattern = RegExp(
    r'''seccodecheck\s*=\s*parseInt\s*\(\s*['"]([^'"]*)['"]\s*\)''',
  );
  static final RegExp _secqaaPattern = RegExp(
    r'''secqaacheck\s*=\s*parseInt\s*\(\s*['"]([^'"]*)['"]\s*\)''',
  );
  static final RegExp _allowPostImgPattern = RegExp(
    r'''allowpostimg\s*=\s*parseInt\s*\(\s*['"]([^'"]*)['"]\s*\)''',
  );
  static final RegExp _allowPostAttachPattern = RegExp(
    r'''allowpostattach\s*=\s*parseInt\s*\(\s*['"]([^'"]*)['"]\s*\)''',
  );
  static final RegExp _imgExtsPattern = RegExp(
    r'''imgexts\s*=\s*['"]([^'"]+)['"]''',
  );
  static final RegExp _maxAttachSizePattern = RegExp(
    r'文件尺寸\s*[:：]\s*(?:<[^>]+>\s*)*小于\s*(\d+(?:\.\d+)?)\s*(KB|MB|GB|B)',
    caseSensitive: false,
  );
  static final RegExp _fidPattern = RegExp(r'[?&]fid=(\d+)');
  static final RegExp _tidPattern = RegExp(r'[?&]tid=(\d+)');
  static final RegExp _pidPattern = RegExp(r'(?:[?&]pid=|#pid)(\d+)');
  static final RegExp _pagePattern = RegExp(r'[?&]page=(\d+)');
  static final RegExp _cooldownSecondsPattern = RegExp(r'(\d+)\s*秒');
  static final RegExp _cooldownHintPattern = RegExp(
    r'(?:两次发表(?:间隔|时间)|秒内只能(?:发表|发帖|回帖)|发表(?:过于频繁|间隔少于)|防灌水)',
  );
  static final RegExp _moderatedPattern = RegExp(r'(?:需要审核|等待审核|审核后(?:才会)?显示)');
  static final RegExp _successPattern = RegExp(
    r'(?:非常感谢，您的(?:主题|回复)已经发布|您的(?:主题|回复)已发布|现在将转入主题页|回复成功|发表成功)',
  );
  static final RegExp _metaRefreshUrlPattern = RegExp(
    r'''url\s*=\s*([^"'>\s;]+)''',
    caseSensitive: false,
  );

  /// Parses a `post.php` HTML [document] into a [ComposeFormSpec].
  ///
  /// Throws [ForbiddenException] if the server returned a permission/error page
  /// instead of `#postform`.
  static ComposeFormSpec parseForm(
    dom.Document document, {
    String? fallbackBoardId,
    String? fallbackThreadId,
  }) {
    final html = document.outerHtml;
    final form = document.querySelector('form#postform');
    if (form == null) {
      final alert = _extractAlertMessage(document);
      if (alert != null && alert.isNotEmpty) {
        _throwForAlertMessage(alert);
      }
      throw const ParseException('无法解析发帖表单 (#postform)');
    }

    final action = form.attributes['action']?.replaceAll('&amp;', '&').trim();
    final boardId =
        _fidPattern.firstMatch(action ?? '')?.group(1) ?? fallbackBoardId;
    final threadId =
        _tidPattern.firstMatch(action ?? '')?.group(1) ?? fallbackThreadId;

    final formhash =
        form
            .querySelector('input[name="formhash"]')
            ?.attributes['value']
            ?.trim() ??
        '';
    if (formhash.isEmpty) {
      throw const ParseException('发帖表单缺少 formhash');
    }
    final posttime =
        form
            .querySelector('input[name="posttime"]')
            ?.attributes['value']
            ?.trim() ??
        '';

    final minChars =
        int.tryParse(_postMinCharsPattern.firstMatch(html)?.group(1) ?? '') ??
        5;
    final maxChars =
        int.tryParse(_postMaxCharsPattern.firstMatch(html)?.group(1) ?? '') ??
        100000;
    final typeRequired = _isTruthyJsInt(
      _typeRequiredPattern.firstMatch(html)?.group(1),
    );
    final seccodeRequired = _isTruthyJsInt(
      _seccodePattern.firstMatch(html)?.group(1),
    );
    final secqaaRequired = _isTruthyJsInt(
      _secqaaPattern.firstMatch(html)?.group(1),
    );

    final types = <BoardThreadType>[];
    final typeSelect = form.querySelector(
      'select#typeid, select[name="typeid"]',
    );
    if (typeSelect != null) {
      for (final option in typeSelect.querySelectorAll('option')) {
        final value = option.attributes['value']?.trim() ?? '';
        final label = option.text.trim();
        if (value.isEmpty || value == '0' || label.isEmpty) continue;
        types.add(BoardThreadType(id: value, name: label));
      }
    }

    final imgForm =
        document.querySelector('form#imgattachform') ??
        document.querySelector('form[name="imgattachform"]');
    final uploadUid = imgForm
        ?.querySelector('input[name="uid"]')
        ?.attributes['value']
        ?.trim();
    final uploadHash = imgForm
        ?.querySelector('input[name="hash"]')
        ?.attributes['value']
        ?.trim();
    final allowPostImg = _isTruthyJsInt(
      _allowPostImgPattern.firstMatch(html)?.group(1),
    );
    final allowPostAttach = _isTruthyJsInt(
      _allowPostAttachPattern.firstMatch(html)?.group(1),
    );
    final allowAttach =
        (allowPostImg || allowPostAttach || imgForm != null) &&
        (uploadUid != null && uploadUid.isNotEmpty) &&
        (uploadHash != null && uploadHash.isNotEmpty);

    final maxAttachBytes = _parseMaxAttachBytes(html) ?? 8 * 1024 * 1024;
    final allowedExtensions = _parseAllowedImageExtensions(html);

    final noticeAuthor = form
        .querySelector('input[name="noticeauthor"]')
        ?.attributes['value'];
    final noticeTrimStr = form
        .querySelector('input[name="noticetrimstr"]')
        ?.attributes['value'];
    final noticeAuthorMsg = form
        .querySelector('input[name="noticeauthormsg"]')
        ?.attributes['value'];
    final prefilledMessage = form
        .querySelector('textarea#e_textarea, textarea[name="message"]')
        ?.text;

    final attentionCheckbox = form.querySelector('input[name="attention_add"]');
    final defaultWatchReplies =
        attentionCheckbox?.attributes.containsKey('checked') ?? false;

    return ComposeFormSpec(
      formhash: formhash,
      posttime: posttime,
      boardId: boardId,
      threadId: threadId,
      actionUrl: action,
      minChars: minChars,
      maxChars: maxChars,
      typeRequired: typeRequired,
      availableTypes: types,
      allowAttach: allowAttach,
      maxAttachBytes: maxAttachBytes,
      allowedImageExtensions: allowedExtensions,
      uploadUid: uploadUid,
      uploadHash: uploadHash,
      seccodeRequired: seccodeRequired,
      secqaaRequired: secqaaRequired,
      noticeAuthor: (noticeAuthor != null && noticeAuthor.isNotEmpty)
          ? noticeAuthor
          : null,
      noticeTrimStr: (noticeTrimStr != null && noticeTrimStr.isNotEmpty)
          ? noticeTrimStr
          : null,
      noticeAuthorMsg: (noticeAuthorMsg != null && noticeAuthorMsg.isNotEmpty)
          ? noticeAuthorMsg
          : null,
      prefilledMessage:
          (prefilledMessage != null && prefilledMessage.isNotEmpty)
          ? prefilledMessage
          : null,
      defaultWatchReplies: defaultWatchReplies,
    );
  }

  /// Parses Discuz! 7.2 `misc.php?action=swfupload&operation=upload&simple=1&type=image`
  /// response payload.
  ///
  /// Standard 5-part format: `DISCUZUPLOAD|<flag>|<errCode>|<aid>|<isImage>`
  /// Fallback 4-part format: `DISCUZUPLOAD|<errCode>|<aid>|<isImage>`
  /// Bare numeric `aid` response (some Discuz! 7.2 `swfupload` builds return
  /// just the positive integer `aid` when `simple=1` is omitted or customized).
  static UploadedAttachment parseUploadResponse(String rawBody) {
    final trimmed = rawBody.trim();
    if (trimmed.isEmpty) {
      throw const ParseException('图片上传响应为空');
    }

    // Standard pipe-delimited Discuz! 7.2 response.
    final prefixIdx = trimmed.indexOf('DISCUZUPLOAD|');
    if (prefixIdx >= 0) {
      final line = trimmed.substring(prefixIdx).split(RegExp(r'[\r\n<]')).first;
      final parts = line.split('|');
      int? errCode;
      String? aid;
      bool isImage = true;
      if (parts.length >= 5) {
        // DISCUZUPLOAD|<flag>|<errCode>|<aid>|<isImage>
        errCode = int.tryParse(parts[2].trim());
        aid = parts[3].trim();
        isImage = parts[4].trim() != '0';
      } else if (parts.length == 4) {
        // DISCUZUPLOAD|<errCode>|<aid>|<isImage>
        errCode = int.tryParse(parts[1].trim());
        aid = parts[2].trim();
        isImage = parts[3].trim() != '0';
      }
      if (errCode == null) {
        throw ParseException('无法识别图片上传响应：$line', snippet: line);
      }
      if (errCode != 0) {
        throw _mapUploadError(errCode, line);
      }
      final aidNum = int.tryParse(aid ?? '');
      if (aid == null || aidNum == null || aidNum <= 0) {
        throw ParseException('图片上传未返回有效附件 ID：$line', snippet: line);
      }
      return UploadedAttachment(aid: aid, isImage: isImage, rawResponse: line);
    }

    // Bare positive numeric aid fallback.
    final bareAid = int.tryParse(trimmed);
    if (bareAid != null && bareAid > 0) {
      return UploadedAttachment(
        aid: '$bareAid',
        isImage: true,
        rawResponse: trimmed,
      );
    }
    if (bareAid != null && bareAid < 0) {
      throw _mapUploadError(-bareAid, trimmed);
    }

    throw ParseException('图片上传失败：服务端返回非预期内容', snippet: trimmed);
  }

  /// Parses the response from `POST post.php?action=reply|newthread`.
  ///
  /// Handles HTTP 302 Location redirects, HTML meta-refresh / showmessage
  /// success pages, moderation notices, rate-limit cooldowns, and validation errors.
  static PostSubmitResult parseSubmitResponse({
    required dom.Document? document,
    String? locationHeader,
    String? finalUri,
    String? fallbackThreadId,
    String? fallbackBoardId,
  }) {
    // 1. Check HTTP Location redirect or final navigated URL directly.
    final redirectCandidate =
        (locationHeader != null && locationHeader.trim().isNotEmpty)
        ? locationHeader.trim()
        : _extractRedirectFromDocument(document);

    final effectiveUrl = redirectCandidate ?? finalUri ?? '';
    final extractedTid =
        _tidPattern.firstMatch(effectiveUrl)?.group(1) ??
        _extractTidFromDocument(document) ??
        fallbackThreadId;
    final extractedPid =
        _pidPattern.firstMatch(effectiveUrl)?.group(1) ??
        _extractPidFromDocument(document);
    final extractedPage = int.tryParse(
      _pagePattern.firstMatch(effectiveUrl)?.group(1) ?? '',
    );

    if (locationHeader != null &&
        locationHeader.trim().isNotEmpty &&
        (locationHeader.contains('viewthread.php') ||
            locationHeader.contains('redirect.php')) &&
        extractedTid != null &&
        extractedTid.isNotEmpty) {
      return PostSubmitResult(
        threadId: extractedTid,
        postId: extractedPid,
        boardId: fallbackBoardId,
        page: extractedPage,
        redirectUrl: locationHeader.trim(),
      );
    }

    if (document != null) {
      // 2. Inspect showmessage / alert boxes.
      final alert = _extractAlertMessage(document);
      if (alert != null && alert.isNotEmpty) {
        if (_moderatedPattern.hasMatch(alert)) {
          return PostSubmitResult(
            threadId: extractedTid ?? fallbackThreadId ?? '',
            postId: extractedPid,
            boardId: fallbackBoardId,
            page: extractedPage,
            redirectUrl: redirectCandidate,
            moderated: true,
            message: alert,
          );
        }
        if (_successPattern.hasMatch(alert) ||
            (redirectCandidate != null &&
                (redirectCandidate.contains('viewthread.php') ||
                    redirectCandidate.contains('redirect.php')))) {
          if (extractedTid != null && extractedTid.isNotEmpty) {
            return PostSubmitResult(
              threadId: extractedTid,
              postId: extractedPid,
              boardId: fallbackBoardId,
              page: extractedPage,
              redirectUrl: redirectCandidate,
              message: alert,
            );
          }
        }
        // Not a success or moderation notice -> map to typed error.
        _throwForAlertMessage(alert);
      }

      // 3. If Dio already followed a redirect straight to `viewthread.php`,
      //    confirm thread DOM exists.
      if (finalUri != null &&
          finalUri.contains('viewthread.php') &&
          document.querySelector('div#postlist, form#modactions') != null &&
          extractedTid != null &&
          extractedTid.isNotEmpty) {
        return PostSubmitResult(
          threadId: extractedTid,
          postId: extractedPid,
          boardId: fallbackBoardId,
          page: extractedPage,
          redirectUrl: finalUri,
        );
      }

      // 4. Meta refresh without alert box.
      if (redirectCandidate != null &&
          (redirectCandidate.contains('viewthread.php') ||
              redirectCandidate.contains('redirect.php')) &&
          extractedTid != null &&
          extractedTid.isNotEmpty) {
        return PostSubmitResult(
          threadId: extractedTid,
          postId: extractedPid,
          boardId: fallbackBoardId,
          page: extractedPage,
          redirectUrl: redirectCandidate,
        );
      }
    }

    throw const ParseException('无法确认发帖结果，请刷新主题核对');
  }

  static Never _throwForAlertMessage(String alert) {
    if (_cooldownHintPattern.hasMatch(alert)) {
      final secs =
          int.tryParse(
            _cooldownSecondsPattern.firstMatch(alert)?.group(1) ?? '',
          ) ??
          15;
      final clamped = secs.clamp(1, 600);
      throw RateLimitedException(alert, Duration(seconds: clamped));
    }
    if (RegExp(r'(?:请先|尚未|没有|未|重新)登[录陆]|登录后').hasMatch(alert)) {
      throw AuthRequiredException(alert);
    }
    if (RegExp(
      r'验证码|验证问答|安全提问|seccode|secqaa',
      caseSensitive: false,
    ).hasMatch(alert)) {
      throw ChallengeRequiredException(alert);
    }
    throw ForbiddenException(alert);
  }

  static ForumException _mapUploadError(int code, String raw) {
    return switch (code) {
      1 => const ForbiddenException('图片上传失败：不支持的图片格式'),
      2 => const ForbiddenException('图片上传失败：服务器拒绝写入附件'),
      3 => const ForbiddenException('图片上传失败：图片体积超出单文件上限'),
      4 => const ForbiddenException('图片上传失败：不支持的图片扩展名'),
      5 => const ForbiddenException('图片上传失败：图片体积超出当前用户组上限'),
      6 => const ForbiddenException('图片上传失败：今日上传附件额度已用完'),
      7 => const ForbiddenException('图片上传失败：请选择有效的图片文件'),
      8 => const ForbiddenException('图片上传失败：附件文件未能保存'),
      9 => const ForbiddenException('图片上传失败：没有合法的附件文件'),
      10 => const ForbiddenException('图片上传失败：非法上传操作'),
      11 => const ForbiddenException('图片上传失败：今日总上传容量已满'),
      _ => ParseException('图片上传失败（错误码 $code）', snippet: raw),
    };
  }

  static bool _isTruthyJsInt(String? raw) {
    if (raw == null) return false;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return false;
    final parsed = int.tryParse(trimmed);
    return parsed != null && parsed != 0;
  }

  static int? _parseMaxAttachBytes(String html) {
    final m = _maxAttachSizePattern.firstMatch(html);
    if (m == null) return null;
    final number = double.tryParse(m.group(1) ?? '');
    if (number == null || number <= 0) return null;
    final unit = (m.group(2) ?? '').toUpperCase();
    return switch (unit) {
      'GB' => (number * 1024 * 1024 * 1024).round(),
      'MB' => (number * 1024 * 1024).round(),
      'KB' => (number * 1024).round(),
      _ => number.round(),
    };
  }

  static List<String> _parseAllowedImageExtensions(String html) {
    final m = _imgExtsPattern.firstMatch(html);
    if (m == null) {
      return const <String>['jpg', 'jpeg', 'gif', 'png', 'bmp'];
    }
    final list = m
        .group(1)!
        .split(RegExp(r'[\s,;]+'))
        .map((e) => e.trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .toList();
    return list.isEmpty
        ? const <String>['jpg', 'jpeg', 'gif', 'png', 'bmp']
        : list;
  }

  static String? _extractAlertMessage(dom.Document document) {
    final alert = document.querySelector(
      'div.alert_right, div.alert_error, div.alert_info, #messagetext, .showmessage',
    );
    if (alert == null) return null;
    final clone = alert.clone(true);
    for (final p in clone.querySelectorAll('p.alert_btnleft')) {
      p.remove();
    }
    final text = clone.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return text.isEmpty ? null : text;
  }

  static String? _extractRedirectFromDocument(dom.Document? document) {
    if (document == null) return null;
    for (final meta in document.querySelectorAll('meta[http-equiv]')) {
      final eq = (meta.attributes['http-equiv'] ?? '').toLowerCase();
      if (eq != 'refresh') continue;
      final content = meta.attributes['content'] ?? '';
      final m = _metaRefreshUrlPattern.firstMatch(content);
      if (m != null) {
        return m.group(1)?.replaceAll('&amp;', '&').trim();
      }
    }
    final link = document.querySelector(
      'div.alert_right a[href*="viewthread.php"], '
      'div.alert_right a[href*="redirect.php"], '
      'div.showmessage a[href*="viewthread.php"], '
      'div.showmessage a[href*="redirect.php"], '
      '#messagetext a[href*="viewthread.php"], '
      '#messagetext a[href*="redirect.php"]',
    );
    final href = link?.attributes['href']?.replaceAll('&amp;', '&').trim();
    return (href != null && href.isNotEmpty) ? href : null;
  }

  static String? _extractTidFromDocument(dom.Document? document) {
    if (document == null) return null;
    final link = document.querySelector('a[href*="viewthread.php?tid="]');
    return _tidPattern.firstMatch(link?.attributes['href'] ?? '')?.group(1);
  }

  static String? _extractPidFromDocument(dom.Document? document) {
    if (document == null) return null;
    final link = document.querySelector('a[href*="pid="], a[href*="#pid"]');
    return _pidPattern.firstMatch(link?.attributes['href'] ?? '')?.group(1);
  }
}
