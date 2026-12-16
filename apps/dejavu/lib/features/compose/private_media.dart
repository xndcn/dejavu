import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/providers.dart';
import '../gallery/image_gallery_page.dart';
import '../reader/content_view.dart';

/// Keep private sender and thread metadata out of the image request.
class PrivateContent extends ConsumerStatefulWidget {
  const PrivateContent({super.key, required this.content, required this.id});
  final Content content;
  final String id;

  @override
  ConsumerState<PrivateContent> createState() => _PrivateContentState();
}

Uri? _https(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  return uri;
}

class _PrivateContentState extends ConsumerState<PrivateContent> {
  static final _forumCdn = RegExp(r'^img[0-9]*\.4d4y\.com$');
  final _approved = <String>{};

  // External image URLs can identify a recipient. Until explicitly opened
  // they take one line and are absent from both the image queue and gallery.
  List<Block> _visible(List<Block> blocks, Set<String> deferred) {
    Block project(Block block) {
      if (block is QuoteBlock) {
        return QuoteBlock(
          _visible(block.blocks, deferred),
          authorName: block.authorName,
          threadId: block.threadId,
          postId: block.postId,
          postedAt: block.postedAt,
        );
      }
      if (block is! ImageBlock) return block;
      final uri = _https(block.url);
      if (uri == null) return TextBlock([const TextRun('不支持的图片地址')]);
      if (!_forumCdn.hasMatch(uri.host) && !_approved.contains(block.url)) {
        deferred.add(block.url);
        return TextBlock([TextRun('加载外部图片 · ${uri.host}', href: block.url)]);
      }
      final thumb = _https(block.thumbUrl ?? '');
      if (block.thumbUrl == null ||
          (thumb != null && _forumCdn.hasMatch(thumb.host))) {
        return block;
      }
      return ImageBlock(
        url: block.url,
        width: block.width,
        height: block.height,
        attachmentId: block.attachmentId,
      );
    }

    return blocks.map(project).toList();
  }

  @override
  Widget build(BuildContext context) {
    final deps = ref.watch(appDependenciesProvider);
    final (dim, merge, mode) = ref.watch(
      appSettingsProvider.select(
        (s) => (
          s.dimImagesInDarkMode,
          s.mergeConsecutiveImages,
          s.autoFullImageMode,
        ),
      ),
    );
    final deferred = <String>{};
    final content = Content(_visible(widget.content.blocks, deferred));
    final prefix = 'pm_${widget.id}_';
    return PostContentView(
      content: content,
      postId: widget.id,
      imageTagPrefix: prefix,
      shrinkWrapText: true,
      dimImagesInDarkMode: dim,
      mergeConsecutiveImages: merge,
      imageEnvironment: (
        store: deps.imageStore,
        saver: deps.imageSaveService,
        network: deps.networkPolicy,
        mode: mode,
        referer: null,
      ),
      onLocatePost: (_) {},
      onOpenUrl: (url) {
        if (deferred.contains(url)) {
          setState(() => _approved.add(url));
          return;
        }
        _openLink(url);
      },
      onOpenImage: (tag, _) {
        final images = content.collectImages();
        final items = [
          for (var i = 0; i < images.length; i++)
            GalleryImageItem(
              url: images[i].url,
              thumbUrl: images[i].thumbUrl,
              heroTag: '$prefix$i',
            ),
        ];
        final index = items.indexWhere((item) => item.heroTag == tag);
        if (index < 0) return;
        ImageGalleryPage.open(
          context,
          items: items,
          initialIndex: index,
          store: deps.imageStore,
          saver: deps.imageSaveService,
        ).ignore();
      },
    );
  }

  void _openLink(String url) {
    final c = DejavuThemeTokens.of(context);
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: c.bgSurface,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SelectableText(url),
              if (_https(url) case final uri?)
                EditorialButton(
                  label: '在浏览器打开',
                  onPressed: () {
                    Navigator.pop(ctx);
                    launchUrl(
                      uri,
                      mode: LaunchMode.externalApplication,
                    ).ignore();
                  },
                ),
              const SizedBox(height: 12),
              EditorialButton(label: '关闭', onPressed: () => Navigator.pop(ctx)),
            ],
          ),
        ),
      ),
    );
  }
}

Future<String?> choosePrivateImage(BuildContext context) {
  var url = '';
  return showEditorialAdaptiveSheet<String>(
    context: context,
    builder: (ctx, dialog) {
      final t = DejavuTypography.of(ctx);
      return EditorialSheetContainer(
        title: '添加配图',
        subtitle: '论坛私信仅支持图片网址，不会上传本机文件。',
        isDialog: dialog,
        child: StatefulBuilder(
          builder: (ctx, update) {
            final parsed = _https(url);
            final valid =
                parsed != null && !url.contains(RegExp(r'[\s\[\]()]'));
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: const Key('pm_image_url'),
                  keyboardType: TextInputType.url,
                  onChanged: (v) => update(() => url = v.trim()),
                  style: t.uiLabel,
                  decoration: InputDecoration(
                    hintText: 'https://…',
                    labelText: '图片网址',
                    errorText: url.isNotEmpty && !valid
                        ? '请填写有效的 HTTPS 图片地址'
                        : null,
                  ),
                ),
                const SizedBox(height: 12),
                EditorialButton(
                  label: '插入图片网址',
                  icon: FLucideIcons.link,
                  onPressed: valid ? () => Navigator.pop(ctx, url) : null,
                ),
              ],
            );
          },
        ),
      );
    },
  );
}
