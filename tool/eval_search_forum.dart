part of 'eval_driver.dart';

/// Three days of passing remarks about one fictional router. No title names
/// it, so only paged full-text results reveal the whole story, and the start
/// of that story sits on the third result page.
ForumSnapshot syntheticSearchForum() {
  // Midnight in Shanghai on December 10.
  final from = DateTime.utc(2026, 12, 9, 16);
  const titles = [
    ['晚上视频会议老是掉线', '搬家后网线怎么走', '客厅电视投屏卡顿', '孩子上网课用什么设备'],
    ['旧固件还能不能刷回去', '弱电箱太小怎么办', '周末折腾家里网络', '宽带提速值得吗'],
    ['路由器放弱电箱里的来说说', '书房信号怎么救', '出租屋上网方案', '年底清理旧设备'],
  ];
  const facts = {
    (0, 0, 4): '我这台雾桥 R5 前天升到固件 1.0.3，之后每晚断流四五次，重启才恢复。',
    (1, 0, 5): '雾桥客服今天回复我了，确认 1.0.3 会断流，让先退回 1.0.1 等修复版。',
    (2, 0, 6): '雾桥 R5 退回 1.0.1 过了一晚，一次都没断过。只代表我这台。',
  };
  const remarks = [
    '雾桥那台外壳太白了，放客厅有点扎眼。',
    '我用的不是雾桥，帮不上忙。',
    '雾桥的指示灯晚上能关吗？',
    '同事也买了雾桥，还没拆。',
    '雾桥配的网线偏短，我另买了一根。',
    '看到有人聊雾桥，进来蹲一下。',
    '雾桥的管理页面字太小，老人看不清。',
    '雾桥比我想的重，壁挂要打孔。',
    '当时在雾桥和另一款之间犹豫，最后买了便宜的。',
    '雾桥的说明书只有一页纸。',
    '雾桥这名字挺好听。',
  ];
  // 12 threads of 11 remarks: 132 hits, so three pages of 50.
  final topics = <Json>[];
  for (final (day, names) in titles.indexed) {
    for (final (i, title) in names.indexed) {
      final tid = 9401 + day * 4 + i;
      final posts = <Json>[];
      for (var floor = 1; floor <= 12; floor++) {
        // Threads of one day interleave, as they do in the live results.
        final slot = (floor - 1) * 4 + i;
        final uid = floor == 1 ? 1000 + tid : 700 + (tid * 7 + floor) % 97;
        posts.add({
          'id': '${94000000 + day * 1000 + slot}',
          'uid': '$uid',
          'name': '样本$uid',
          'page': 1,
          'floor': floor,
          'time': from
              .add(Duration(days: day, minutes: 480 + slot * 18))
              .millisecondsSinceEpoch,
          'content': ContentCodec.toJson(
            Content([
              TextBlock([
                TextRun(
                  floor == 1
                      ? '$title，大家有什么经验？'
                      : facts[(day, i, floor)] ??
                            remarks[(tid + floor) % remarks.length],
                ),
              ]),
            ]),
          ),
        });
      }
      topics.add({
        'meta': ThreadSummary(
          id: '$tid',
          boardId: '2',
          title: title,
          authorName: posts.first['name'] as String,
          authorId: posts.first['uid'] as String,
          createdDate: from.add(Duration(days: day)),
          replyCount: 11,
          viewCount: 200 + tid % 90,
          lastPostAt: DateTime.fromMillisecondsSinceEpoch(
            posts.last['time'] as int,
          ),
          lastPosterName: posts.last['name'] as String,
        ).toJson(),
        'posts': posts,
      });
    }
  }
  return ForumSnapshot.decode(
    gzip.encode(
      utf8.encode(
        jsonEncode({
          'format': ForumSnapshot.format,
          'fromUtc': from.toIso8601String(),
          'untilUtc': from.add(const Duration(days: 3)).toIso8601String(),
          'threads': topics,
        }),
      ),
    ),
  );
}
