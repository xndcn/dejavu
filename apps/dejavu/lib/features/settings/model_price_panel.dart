import 'dart:async';

import 'package:ai_core/ai_core.dart';
import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';

/// Only mounted inline editors on the current route participate in Esc.
mixin PricingEscape<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  static final _layers = <bool Function()>[];
  bool dismissPricing();
  bool _dismiss() =>
      mounted &&
      ModalRoute.isCurrentOf(context) != false &&
      TickerMode.valuesOf(context).enabled &&
      dismissPricing();
  static bool dismissTop() {
    for (final dismiss in _layers.reversed) {
      if (dismiss()) return true;
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    _layers.add(_dismiss);
  }

  @override
  void dispose() {
    _layers.remove(_dismiss);
    super.dispose();
  }
}

Color pricingColor(DejavuThemeTokens t, ModelPricing p) => p.locked
    ? t.accentPrimary
    : switch (p.source) {
        ModelPricingSource.modelsDev => t.accentAi,
        ModelPricingSource.manual ||
        ModelPricingSource.aiVerified => t.accentPrimary,
        _ => t.semanticPositive,
      };

String pricingLabel(ModelPricing p) => switch (p.source) {
  ModelPricingSource.modelsDev => 'models.dev',
  ModelPricingSource.manual => '手改锁定',
  ModelPricingSource.aiVerified => p.locked ? '历史锁定' : '历史单价',
  ModelPricingSource.localFree => '本地免费',
  ModelPricingSource.endpointNative => '端点直读',
};

String pricingLine(ModelPricing p) {
  final fmt = p.currency.formatAmount;
  // Keep each label with its value at narrow widths.
  return '入\u00a0${fmt(p.inputPerMillion)} · 缓\u00a0${p.cacheReadPerMillion == null ? '同输入' : fmt(p.cacheRate)} · 出\u00a0${fmt(p.outputPerMillion)}\u00a0/1M';
}

class PriceProgress extends StatelessWidget {
  const PriceProgress(this.progress, this.cancel, {super.key});
  final AiStageProgress progress;
  final VoidCallback cancel;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: EditorialStageProgressCard(
              inline: true,
              title: progress.title,
              stepIndex: progress.stepIndex,
              totalSteps: progress.totalSteps,
              fraction: progress.fraction,
            ),
          ),
          EditorialButton(
            label: '取消',
            compact: true,
            variant: EditorialButtonVariant.ghost,
            onPressed: cancel,
          ),
        ],
      ),
      const SizedBox(
        height: 2,
        child: EditorialAiHairline(phase: EditorialAiProgressPhase.tooling),
      ),
    ],
  );
}

// Only the visible model picker previews unsaved prices. Its last listener
// releases the catalog and the alias index when the picker closes.
final modelPricePreviewProvider = FutureProvider.autoDispose<ModelsDevCatalog?>(
  (ref) {
    ref.watch(appSettingsProvider.select((s) => s.catalogStamp));
    return ref.watch(appSettingsProvider.notifier).readPriceCatalog();
  },
);

// The model picker and usage ledger share the same catalog task.
typedef _CatalogState = ({AiStageProgress? progress, bool failed});
final _catalogSyncProvider =
    NotifierProvider.autoDispose<_CatalogSync, _CatalogState>(_CatalogSync.new);

class _CatalogSync extends Notifier<_CatalogState> {
  LlmCancelToken? _token;
  @override
  _CatalogState build() {
    ref.onDispose(() => _token?.cancel());
    return (progress: null, failed: false);
  }

  void cancel() => _token?.cancel();

  Future<void> refresh() async {
    if (_token != null) return;
    final token = _token = LlmCancelToken();
    void progress(AiStageProgress stage) {
      if (ref.mounted && !token.isCancelled) {
        state = (progress: stage, failed: false);
      }
    }

    var failed = false;
    try {
      progress(
        const AiStageProgress(
          stepIndex: 1,
          totalSteps: 2,
          fraction: 0,
          title: '获取价格目录',
        ),
      );
      final catalog = await ref.read(modelsDevClientProvider)(token, progress);
      if (!ref.mounted || token.isCancelled) return;
      await ref
          .read(appSettingsProvider.notifier)
          .saveCatalog(catalog, cancelToken: token);
    } on LlmCancelledException {
      return;
    } catch (_) {
      failed = !token.isCancelled;
    } finally {
      _token = null;
      if (ref.mounted) state = (progress: null, failed: failed);
    }
  }
}

class CatalogAction extends ConsumerWidget {
  const CatalogAction({super.key, this.header = false});
  final bool header;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:progress, :failed) = ref.watch(_catalogSyncProvider);
    final catalog = ref.watch(
      appSettingsProvider.select((s) => s.catalogStamp),
    );
    final t = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    if (progress != null) {
      return SizedBox(
        width: 224,
        child: PriceProgress(
          progress,
          ref.read(_catalogSyncProvider.notifier).cancel,
        ),
      );
    }
    final ms = catalog?.snapshotAtMs ?? catalog?.syncedAtMs;
    final date = ms == null
        ? null
        : UsageAnalyticsAggregator.formatLocalDateKey(
            DateTime.fromMillisecondsSinceEpoch(ms),
          ).substring(5);
    final status = date == null
        ? '目录未更新'
        : catalog?.snapshotAtMs == null
        ? '更新于 $date'
        : '镜像数据 · $date';
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.end,
      children: [
        if (failed || header || catalog != null)
          Text(
            failed ? '更新失败，请稍后重试' : status,
            style: type.metaMono.copyWith(
              fontSize: 10.5,
              color: failed ? t.semanticWarning : t.inkMuted,
            ),
          ),
        EditorialButton(
          label: '更新价格目录',
          compact: true,
          variant: EditorialButtonVariant.ai,
          onPressed: ref.read(_catalogSyncProvider.notifier).refresh,
        ),
      ],
    );
  }
}

class PriceNumberField extends StatelessWidget {
  const PriceNumberField({
    super.key,
    required this.fieldKey,
    required this.label,
    required this.controller,
    required this.onChanged,
    this.whole = false,
    this.prefix,
    this.suffix,
    this.hint,
  });
  final Key fieldKey;
  final String label;
  final TextEditingController controller;
  final VoidCallback onChanged;
  final bool whole;
  final String? prefix, suffix, hint;
  @override
  Widget build(BuildContext context) {
    final t = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final mono = type.metaMono.copyWith(color: t.inkPrimary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: type.uiLabel.copyWith(fontSize: 12, color: t.inkSecondary),
        ),
        const SizedBox(height: 5),
        Theme(
          data: DejavuThemeFactory.studioEditorTheme(context),
          child: TextField(
            key: fieldKey,
            controller: controller,
            keyboardType: TextInputType.numberWithOptions(decimal: !whole),
            style: mono,
            inputFormatters: [
              TextInputFormatter.withFunction(
                (old, next) =>
                    (whole
                            ? RegExp(r'^\d{0,15}$')
                            : RegExp(r'^\d{0,12}\.?\d{0,10}$'))
                        .hasMatch(next.text)
                    ? next
                    : old,
              ),
            ],
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: t.bgCanvas,
              contentPadding: const EdgeInsets.all(10),
              prefixText: prefix,
              suffixText: suffix,
              prefixStyle: mono,
              suffixStyle: mono,
              hintText: hint,
              hintStyle: mono.copyWith(color: t.inkMuted),
              enabledBorder: OutlineInputBorder(
                borderSide: BorderSide(color: t.borderSubtle),
              ),
              focusedBorder: OutlineInputBorder(
                borderSide: BorderSide(color: t.accentAi),
              ),
            ),
            onChanged: (_) => onChanged(),
          ),
        ),
      ],
    );
  }
}

class ModelPricePanel extends ConsumerStatefulWidget {
  const ModelPricePanel({
    super.key,
    required this.endpoint,
    required this.model,
    this.providerId,
    this.history = false,
  });
  final String endpoint, model;
  final String? providerId;
  final bool history;
  @override
  ConsumerState<ModelPricePanel> createState() => _ModelPricePanelState();
}

class _ModelPricePanelState extends ConsumerState<ModelPricePanel>
    with PricingEscape<ModelPricePanel> {
  @override
  bool dismissPricing() {
    if (!editing) return false;
    setState(() => editing = false);
    return true;
  }

  bool editing = false;

  void save(ModelPricing? p) {
    unawaited(
      ref
          .read(appSettingsProvider.notifier)
          .setModelPricing(widget.endpoint, widget.model, p),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    final s = ref.watch(appSettingsProvider);
    final price = s.pricingFor(
      widget.endpoint,
      widget.model,
      providerId: widget.providerId,
    );
    final free = price?.source == ModelPricingSource.localFree;
    final ready = widget.model.isNotEmpty && widget.endpoint.isNotEmpty;
    final badge = price == null ? null : pricingColor(t, price);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: t.bgCanvas,
        border: Border.all(color: t.borderSubtle),
        borderRadius: BorderRadius.circular(DejavuThemeTokens.rSm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 5,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (price != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: t.softTint(badge!),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        pricingLabel(price),
                        style: type.uiLabel.copyWith(
                          color: badge,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  Text(
                    free
                        ? '零费用推理，账本默认显示 Token 视角'
                        : price == null
                        ? '未设单价'
                        : pricingLine(price),
                    style: type.metaMono.copyWith(
                      color: price == null || free
                          ? t.inkMuted
                          : t.semanticPositive,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
              if (!free)
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (!widget.history) const CatalogAction(),
                    if (widget.history)
                      EditorialButton(
                        compact: true,
                        label: editing
                            ? '收起'
                            : price == null
                            ? '手填'
                            : '修改',
                        variant: EditorialButtonVariant.subtle,
                        onPressed: ready
                            ? () => setState(() => editing = !editing)
                            : null,
                      ),
                    if (price?.locked == true)
                      EditorialButton(
                        compact: true,
                        label: '重置锁定',
                        variant: EditorialButtonVariant.ghost,
                        onPressed: () => save(null),
                      ),
                  ],
                ),
            ],
          ),
          if (!free && ready)
            AnimatedSize(
              duration: DejavuMotion.standard(context),
              alignment: Alignment.topCenter,
              child: editing || !widget.history
                  ? _PriceFields(
                      key: ValueKey((widget.endpoint, widget.model)),
                      price: price,
                      onSave: save,
                    )
                  : const SizedBox.shrink(),
            ),
          if (!ready && !free && !widget.history)
            Text(
              '请先在引擎连接中设置模型',
              style: type.uiLabel.copyWith(color: t.inkMuted),
            ),
        ],
      ),
    );
  }
}

class _PriceFields extends StatefulWidget {
  const _PriceFields({super.key, required this.price, required this.onSave});
  final ModelPricing? price;
  final ValueChanged<ModelPricing> onSave;
  @override
  State<_PriceFields> createState() => _PriceFieldsState();
}

class _PriceFieldsState extends State<_PriceFields> {
  late PricingCurrency currency = widget.price?.currency ?? PricingCurrency.usd;
  late final fields = [
    for (final price in [
      widget.price?.inputPerMillion,
      widget.price?.cacheReadPerMillion,
      widget.price?.outputPerMillion,
    ])
      TextEditingController(text: price?.toString() ?? ''),
  ];
  @override
  void dispose() {
    for (final c in fields) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  void didUpdateWidget(_PriceFields old) {
    super.didUpdateWidget(old);
    final p = widget.price;
    if (p != old.price) {
      currency = p?.currency ?? PricingCurrency.usd;
      final values = [
        p?.inputPerMillion,
        p?.cacheReadPerMillion,
        p?.outputPerMillion,
      ];
      for (var i = 0; i < 3; i++) {
        if (parseUnitPrice(fields[i].text) != values[i]) {
          fields[i].text = values[i]?.toString() ?? '';
        }
      }
    }
  }

  void change() {
    final input = parseUnitPrice(fields[0].text),
        output = parseUnitPrice(fields[2].text),
        cache = parseUnitPrice(fields[1].text);
    if (input == null ||
        output == null ||
        (fields[1].text.isNotEmpty && cache == null)) {
      return;
    }
    widget.onSave(
      ModelPricing(
        currency: currency,
        inputPerMillion: input,
        cacheReadPerMillion: cache,
        outputPerMillion: output,
        source: ModelPricingSource.manual,
        locked: true,
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
        contextWindow: widget.price?.contextWindow,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = DejavuThemeTokens.of(context);
    final type = DejavuTypography.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 10),
        EditorialSegmentedControl<PricingCurrency>(
          compact: true,
          activeColor: t.accentAi,
          segments: const [
            EditorialSegment(value: PricingCurrency.cny, label: '¥ CNY'),
            EditorialSegment(value: PricingCurrency.usd, label: r'$ USD'),
          ],
          selected: currency,
          onChanged: (v) {
            setState(() => currency = v);
            change();
          },
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, box) {
            final wide =
                box.maxWidth > MediaQuery.textScalerOf(context).scale(410);
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < 3; i++)
                  SizedBox(
                    width: wide ? (box.maxWidth - 16) / 3 : box.maxWidth,
                    child: PriceNumberField(
                      fieldKey: Key(
                        [
                          'usage_input_price_field',
                          'usage_cache_price_field',
                          'usage_output_price_field',
                        ][i],
                      ),
                      label: ['输入 /1M', '缓存读取（选填）', '输出（含思考）'][i],
                      prefix: '${currency.symbol} ',
                      controller: fields[i],
                      hint: i == 1 ? '同输入' : null,
                      onChanged: change,
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 8),
        Text(
          '每百万 Token · 缓存读取留空按输入价。无缓存输出项，思考 Token 计入输出。',
          style: type.metaMono.copyWith(color: t.inkMuted, fontSize: 11),
        ),
      ],
    );
  }
}
