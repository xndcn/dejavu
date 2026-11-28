import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/settings_state.dart';

class OutputLimitField extends StatelessWidget {
  const OutputLimitField({
    required this.controller,
    required this.contextWindow,
    required this.onChanged,
    super.key,
  });

  final TextEditingController controller;
  final int contextWindow;
  final VoidCallback onChanged;

  static int? parse(String text, int contextWindow) {
    final value = int.tryParse(text.trim(), radix: 10);
    if (value == null ||
        value < AppSettings.minimumOutputTokens ||
        value > AppSettings.maximumOutputTokens(contextWindow)) {
      return null;
    }
    return value;
  }

  @override
  Widget build(BuildContext context) {
    final type = DejavuTypography.of(context);
    final tokens = DejavuThemeTokens.of(context);
    final maximum = AppSettings.maximumOutputTokens(contextWindow);
    final range = '${AppSettings.minimumOutputTokens}–$maximum';
    final value = parse(controller.text, contextWindow);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
      borderSide: BorderSide(color: tokens.borderHairline),
    );
    return Theme(
      data: DejavuThemeFactory.studioEditorTheme(context),
      child: TextField(
        key: const Key('settings_max_output_tokens'),
        controller: controller,
        keyboardType: TextInputType.number,
        onChanged: (_) => onChanged(),
        style: type.metaMono.copyWith(fontSize: 15, color: tokens.inkPrimary),
        decoration: InputDecoration(
          labelText: '单次最大输出 Token',
          floatingLabelBehavior: FloatingLabelBehavior.always,
          labelStyle: type.uiLabel.copyWith(color: tokens.inkSecondary),
          helperStyle: type.uiLabel.copyWith(
            fontSize: 12,
            color: tokens.inkSecondary,
          ),
          filled: true,
          fillColor: tokens.bgSubtle,
          isDense: true,
          border: border,
          enabledBorder: border,
          focusedBorder: border.copyWith(
            borderSide: BorderSide(color: tokens.accentAi, width: 1.3),
          ),
          suffixText: 'Token',
          helperText: value == maximum
              ? '已到可设上限。若仍被截断，可在问题或提示词中要求更短的回答。'
              : '可设 $range，长回答可适当调高。',
          helperMaxLines: 3,
          errorText: value == null ? '请输入 $range 之间的整数' : null,
          errorMaxLines: 3,
        ),
      ),
    );
  }
}
