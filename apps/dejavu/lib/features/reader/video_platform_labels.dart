import 'package:discuz7_adapter/discuz7_adapter.dart';

/// Keep the poster, group, darkroom and minimap consistent before and after
/// asynchronous metadata resolution.
ResolvedVideoPlatform videoPlatformFor(
  ProjectedVideoShare share,
  ResolvedVideoMedia? resolved,
) {
  if (resolved != null) return resolved.platform;
  if (share.directStreamUrl != null) return ResolvedVideoPlatform.directVideo;
  return switch (share.share.kind) {
    VideoShareKind.youtubeVideo => ResolvedVideoPlatform.youtube,
    VideoShareKind.bilibiliVideo ||
    VideoShareKind.bilibiliShort ||
    VideoShareKind.bilibiliLive => ResolvedVideoPlatform.bilibili,
    VideoShareKind.douyinVideo ||
    VideoShareKind.douyinShort ||
    VideoShareKind.douyinLive => ResolvedVideoPlatform.douyin,
    VideoShareKind.xiaohongshuNote ||
    VideoShareKind.xiaohongshuLive => ResolvedVideoPlatform.xiaohongshu,
  };
}

extension VideoPlatformLabels on ResolvedVideoPlatform {
  String get label =>
      this == ResolvedVideoPlatform.directVideo ? 'VIDEO' : name.toUpperCase();

  String get shortLabel => switch (this) {
    ResolvedVideoPlatform.youtube => 'YouTube',
    ResolvedVideoPlatform.bilibili => 'B站',
    ResolvedVideoPlatform.douyin => '抖音',
    ResolvedVideoPlatform.xiaohongshu => '小红书',
    ResolvedVideoPlatform.directVideo => '视频',
  };
}
