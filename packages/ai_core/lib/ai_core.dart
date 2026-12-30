/// Client-side AI core: LLM providers, thread summaries, hot radar, and daily digests.
library;

export 'src/agent_tools.dart';
export 'src/image_reading_service.dart';
export 'src/board_intelligence.dart';
export 'src/citations.dart';
export 'src/composer_ai_service.dart';
export 'src/genkit_agent.dart';
export 'src/step_ledger.dart';
export 'src/trade_intelligence.dart';
export 'src/web_search_policy.dart';
export 'src/web_tools.dart';
export 'src/vfs/forum_vfs.dart';
export 'src/vfs/vfs_backend.dart';
export 'src/vfs/vfs_benchmark.dart';
export 'src/vfs/vfs_toolset.dart';
export 'src/vfs/virtual_shell.dart';

export 'src/llm_trace.dart'
    show
        AiRunTrace,
        AiRunTraceController,
        AiRunTraceObserver,
        AiTraceSpan,
        AiTraceSpanKind,
        LlmTraceEvent,
        LlmTraceMessage,
        LlmTraceObserver,
        LlmTraceToolCall,
        generateAiRunId;
export 'src/daily_catchup.dart';
export 'src/daily_catchup_pipeline.dart' show AutoDreamPlan;
export 'src/daily_catchup_validator.dart';
export 'src/reader_memory.dart';
export 'src/intelligence_source.dart';
export 'src/external_handoff.dart';
export 'src/forum_research_agent.dart';
export 'src/hot_radar_service.dart';
export 'src/living_artifact.dart';
export 'src/llm_provider.dart';
export 'src/structured_schemas.dart';
export 'src/partial_json_parser.dart';
export 'src/openai_compatible_provider.dart';
export 'src/post_compressor.dart';
export 'src/progress.dart';
export 'src/prompt_registry.dart';
export 'src/editorial_request.dart';
export 'src/followup_stream_filter.dart';
export 'src/post_excerpt_builder.dart';
export 'src/selection_explain_service.dart';
export 'src/stores.dart';
export 'src/model_pricing.dart';
export 'src/models_dev_pricing_client.dart';
export 'src/usage_analytics.dart';
export 'src/thread_gist_service.dart';
export 'src/thread_gist_derivation.dart';
export 'src/thread_qa_service.dart';
export 'src/thread_summary_service.dart';
export 'src/token_estimator.dart';
export 'src/tool_step_detail.dart';

String aiCorePackageVersion() => '0.1.0';
