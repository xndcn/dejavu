/// Lifecycle status of a single step in the live agent step ledger.
enum AiStepStatus { pending, running, done, skipped, failed }

/// High-level phase of a live agent execution for hairline & ledger UX.
enum AiRunPhase {
  idle,
  preparing,
  tooling,
  streaming,
  completed,
  cancelled,
  failed,
}

/// Single auditable step emitted by Genkit middleware or orchestration stages.
final class AiStepEntry {
  const AiStepEntry({
    required this.id,
    required this.phase,
    required this.title,
    required this.status,
    this.toolName,
    this.detail,
    this.durationMs,
    this.artifacts = const <String>[],
    this.canSkip = false,
  });

  final String id;
  final AiRunPhase phase;
  final String title;
  final AiStepStatus status;
  final String? toolName;
  final String? detail;
  final int? durationMs;
  final List<String> artifacts;
  final bool canSkip;

  AiStepEntry copyWith({
    AiRunPhase? phase,
    String? title,
    AiStepStatus? status,
    String? toolName,
    String? detail,
    int? durationMs,
    List<String>? artifacts,
    bool? canSkip,
  }) => AiStepEntry(
    id: id,
    phase: phase ?? this.phase,
    title: title ?? this.title,
    status: status ?? this.status,
    toolName: toolName ?? this.toolName,
    detail: detail ?? this.detail,
    durationMs: durationMs ?? this.durationMs,
    artifacts: artifacts ?? this.artifacts,
    canSkip: canSkip ?? this.canSkip,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'phase': phase.name,
    'title': title,
    'status': status.name,
    if (toolName != null) 'toolName': toolName,
    if (detail != null && detail!.isNotEmpty) 'detail': detail,
    if (durationMs != null) 'durationMs': durationMs,
    if (artifacts.isNotEmpty) 'artifacts': artifacts,
  };

  factory AiStepEntry.fromJson(Map<String, dynamic> json) => AiStepEntry(
    id: json['id']?.toString() ?? '',
    phase: AiRunPhase.values.firstWhere(
      (p) => p.name == json['phase'],
      orElse: () => AiRunPhase.tooling,
    ),
    title: json['title']?.toString() ?? '',
    status: AiStepStatus.values.firstWhere(
      (s) => s.name == json['status'],
      orElse: () => AiStepStatus.done,
    ),
    toolName: json['toolName'] as String?,
    detail: json['detail'] as String?,
    durationMs: (json['durationMs'] as num?)?.toInt(),
    artifacts: (json['artifacts'] as List?)?.cast<String>() ?? const <String>[],
  );
}

/// Snapshot of the live step ledger for UI rendering & post-run audit receipt.
final class AiStepLedgerSnapshot {
  const AiStepLedgerSnapshot({
    required this.phase,
    required this.steps,
    required this.elapsedMs,
    this.headline,
    this.receiptSummary,
    this.effortLabel,
    this.fraction = 0,
  });

  static const AiStepLedgerSnapshot empty = AiStepLedgerSnapshot(
    phase: AiRunPhase.idle,
    steps: <AiStepEntry>[],
    elapsedMs: 0,
  );

  final AiRunPhase phase;
  final List<AiStepEntry> steps;
  final int elapsedMs;
  final String? headline;
  final String? receiptSummary;

  /// Optional explicit reasoning effort label (e.g. `'深度'`, `'均衡'`, `'极速'`)
  /// attached when the caller requested a non-`auto` reasoning tier.
  final String? effortLabel;
  final double fraction;

  bool get isActive =>
      phase == AiRunPhase.preparing ||
      phase == AiRunPhase.tooling ||
      phase == AiRunPhase.streaming;

  int get completedCount => steps
      .where(
        (s) =>
            s.status == AiStepStatus.done || s.status == AiStepStatus.skipped,
      )
      .length;

  AiStepEntry? get activeStep =>
      steps.where((s) => s.status == AiStepStatus.running).lastOrNull;

  String buildReceiptSummary() {
    final effortSuffix = effortLabel != null && effortLabel!.isNotEmpty
        ? ' · 思考：$effortLabel'
        : '';
    if (receiptSummary != null && receiptSummary!.isNotEmpty) {
      if (effortSuffix.isNotEmpty && !receiptSummary!.contains('思考：')) {
        return '$receiptSummary$effortSuffix';
      }
      return receiptSummary!;
    }
    var sqlQueries = 0;
    var shellCommands = 0;
    var forumSyncs = 0;
    var links = 0;
    var searches = 0;
    final images = <String>{};
    for (final s in steps) {
      if (s.status != AiStepStatus.done) continue;
      switch (s.toolName) {
        case 'view_image':
          images.addAll(
            s.artifacts
                .where((a) => a.startsWith('img:'))
                .map((a) => a.split('|').first),
          );
        case 'sql':
          sqlQueries++;
        case 'sh':
          shellCommands++;
        case 'forum_sync':
          forumSyncs++;
        case 'fetch_url':
          links++;
        case 'web_search':
          searches++;
      }
    }
    final parts = <String>[
      if (images.isNotEmpty) '${images.length} 张配图',
      if (sqlQueries > 0) '$sqlQueries 次 SQL 检索',
      if (shellCommands > 0) '$shellCommands 次 VFS 查阅',
      if (forumSyncs > 0) '$forumSyncs 次远端同步',
      if (links > 0) '$links 处外链',
      if (searches > 0) '实时联网检索',
    ];
    final secs = (elapsedMs / 1000).toStringAsFixed(1);
    if (parts.isEmpty) {
      return '已完成生成$effortSuffix · ${secs}s';
    }
    return '已查阅 ${parts.join('、')}$effortSuffix · ${secs}s';
  }
}

typedef StepLedgerCallback = void Function(AiStepLedgerSnapshot snapshot);

/// Mutable ledger controller that emits immutable snapshots to listeners.
class AiStepLedgerController {
  AiStepLedgerController({StepLedgerCallback? onSnapshot, this.effortLabel})
    : _onSnapshot = onSnapshot {
    _watch.start();
  }

  final StepLedgerCallback? _onSnapshot;
  final String? effortLabel;
  final Stopwatch _watch = Stopwatch();
  final List<AiStepEntry> _steps = <AiStepEntry>[];
  AiRunPhase _phase = AiRunPhase.preparing;
  String? _headline;
  String? _receiptSummary;
  double _fraction = 0;
  int _seq = 0;

  AiStepLedgerSnapshot get snapshot => AiStepLedgerSnapshot(
    phase: _phase,
    steps: List<AiStepEntry>.unmodifiable(_steps),
    elapsedMs: _watch.elapsedMilliseconds,
    headline: _headline,
    receiptSummary: _receiptSummary,
    effortLabel: effortLabel,
    fraction: _fraction,
  );

  String startStep({
    required AiRunPhase phase,
    required String title,
    String? toolName,
    String? detail,
    bool canSkip = false,
  }) {
    final id = 'step_${++_seq}';
    _phase = phase;
    _headline = title;
    _steps.add(
      AiStepEntry(
        id: id,
        phase: phase,
        title: title,
        status: AiStepStatus.running,
        toolName: toolName,
        detail: detail,
        canSkip: canSkip,
      ),
    );
    _recomputeFraction();
    _emit();
    return id;
  }

  void updateStep(
    String id, {
    AiStepStatus? status,
    String? title,
    String? detail,
    int? durationMs,
    List<String>? artifacts,
    bool? canSkip,
  }) {
    final idx = _steps.indexWhere((s) => s.id == id);
    if (idx < 0) return;
    _steps[idx] = _steps[idx].copyWith(
      status: status,
      title: title,
      detail: detail,
      durationMs: durationMs,
      artifacts: artifacts,
      canSkip: canSkip,
    );
    if (status == AiStepStatus.running && title != null) {
      _headline = title;
    }
    _recomputeFraction();
    _emit();
  }

  void setPhase(AiRunPhase phase, {String? headline, double? fraction}) {
    _phase = phase;
    if (headline != null) _headline = headline;
    if (fraction != null) {
      final clamped = fraction.clamp(0.0, 1.0);
      if (clamped > _fraction) _fraction = clamped;
    }
    if (phase == AiRunPhase.completed ||
        phase == AiRunPhase.cancelled ||
        phase == AiRunPhase.failed) {
      _watch.stop();
    }
    _emit();
  }

  void complete({String? receiptSummary}) {
    _receiptSummary = receiptSummary;
    _phase = AiRunPhase.completed;
    _fraction = 1.0;
    _watch.stop();
    _emit();
  }

  void _recomputeFraction() {
    if (_phase == AiRunPhase.streaming) {
      if (_fraction < 0.85) _fraction = 0.85;
      return;
    }
    if (_steps.isEmpty) return;
    final done = _steps
        .where(
          (s) =>
              s.status == AiStepStatus.done || s.status == AiStepStatus.skipped,
        )
        .length;
    final candidate = ((done + 0.35) / (_steps.length + 1)).clamp(0.08, 0.82);
    if (candidate > _fraction) {
      _fraction = candidate;
    }
  }

  void _emit() {
    _onSnapshot?.call(snapshot);
  }
}
