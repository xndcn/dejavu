import 'package:forum_core/forum_core.dart';

abstract final class PostExcerptBuilder {
  static String build(List<Post> posts) {
    if (posts.isEmpty) return '';
    String clip(String s, int n) => String.fromCharCodes(s.runes.take(n));
    String clean(Post p) => Content(
      p.content.blocks.where((b) => b is! QuoteBlock).toList(),
    ).plainText().replaceAll(RegExp(r'\s+'), ' ').trim();
    final op = posts.first;
    final replies =
        [for (final post in posts.skip(1)) (post: post, text: clean(post))]
          ..removeWhere(
            (r) =>
                r.text.isEmpty ||
                (r.text.runes.length < 15 &&
                    !(r.post.authorId == op.authorId &&
                        RegExp('已出|降价|更新|售出').hasMatch(r.text))) ||
                RegExp(
                  r'^(顶|帮顶|马克|mark|哈哈|绑定|路过|[\s！!。])+$',
                  caseSensitive: false,
                ).hasMatch(r.text),
          );
    replies.sort((a, b) {
      final ao = a.post.authorId == op.authorId,
          bo = b.post.authorId == op.authorId;
      return ao == bo
          ? b.text.length.compareTo(a.text.length)
          : ao
          ? -1
          : 1;
    });
    return clip(
      [
        clip(clean(op), 260),
        for (final r in replies.take(5))
          '#${r.post.floor ?? '?'} ${r.post.authorName} ${clip(r.text, 120)}',
      ].join('\n'),
      700,
    );
  }
}
