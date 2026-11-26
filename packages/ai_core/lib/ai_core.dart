/// Client-side AI core: LLM providers, thread summaries, hot radar, and daily digests.
library;

export 'src/daily_digest_service.dart';
export 'src/hot_radar_service.dart';
export 'src/llm_provider.dart';
export 'src/openai_compatible_provider.dart';
export 'src/post_compressor.dart';
export 'src/stores.dart';
export 'src/thread_qa_service.dart';
export 'src/thread_summary_service.dart';
export 'src/token_estimator.dart';

String aiCorePackageVersion() => '0.1.0';
