/// Typed forum exceptions used by adapters, repositories, and UI branches.
sealed class ForumException implements Exception {
  const ForumException(this.message, {this.cause});

  final String message;
  final Object? cause;

  @override
  String toString() => '$runtimeType: $message';
}

/// Session missing or expired; UI should redirect to login.
final class AuthRequiredException extends ForumException {
  const AuthRequiredException([super.message = '需要登录或登录已过期', Object? cause])
    : super(cause: cause);
}

/// The kind of anti-bot challenge that blocked a request.
enum ChallengeKind { cloudflare, loginCaptcha, generic }

/// Anti-bot / Cloudflare challenge detected; never bypassed automatically.
final class ChallengeRequiredException extends ForumException {
  const ChallengeRequiredException([
    super.message = '论坛触发安全校验，请稍后重试或在浏览器中打开',
    Object? cause,
    this.kind = ChallengeKind.cloudflare,
  ]) : super(cause: cause);

  final ChallengeKind kind;
}

/// HTTP 429 or explicit rate-limiting response; eligible for exponential backoff.
final class RateLimitedException extends ForumException {
  const RateLimitedException([
    super.message = '请求过于频繁，请稍后重试',
    this.retryAfter,
    Object? cause,
  ]) : super(cause: cause);

  final Duration? retryAfter;
}

/// Missing permission, closed/deleted thread, or unsupported board.
final class ForbiddenException extends ForumException {
  const ForbiddenException([super.message = '无权访问或内容不存在', Object? cause])
    : super(cause: cause);
}

/// Whole-page structural failure (individual unknown nodes degrade to Fallback).
final class ParseException extends ForumException {
  const ParseException(super.message, {this.snippet, super.cause});

  final String? snippet;
}

/// Connectivity, DNS, timeout, or 5xx transport error.
final class NetworkException extends ForumException {
  const NetworkException([super.message = '网络连接失败', Object? cause])
    : mayHaveSucceeded = false,
      super(cause: cause);

  /// The request body was at least partly sent, but no usable answer came
  /// back. A new post or message may exist on the server: check before
  /// sending it again.
  const NetworkException.unconfirmed(super.message, [Object? cause])
    : mayHaveSucceeded = true,
      super(cause: cause);

  final bool mayHaveSucceeded;
}
