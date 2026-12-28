import 'package:discuz7_adapter/discuz7_adapter.dart';
import 'package:flutter/widgets.dart';

/// A forum smiley from the bundled copies, so neither the picker nor a post
/// has to request it.
class SmileyImage extends StatelessWidget {
  const SmileyImage(this.smiley, {required this.size, super.key});

  final DiscuzSmiley smiley;
  final double size;

  /// The 48 px sets stay legible in running text without tearing lines apart.
  static double readingSize(DiscuzSmiley smiley) =>
      smiley.set.pixels > 20 ? 32 : 20;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/smilies/${smiley.set.directory}/${smiley.file}',
    width: size,
    height: size,
    fit: BoxFit.contain,
    filterQuality: FilterQuality.medium,
    gaplessPlayback: true,
    semanticLabel: smiley.label,
  );
}
