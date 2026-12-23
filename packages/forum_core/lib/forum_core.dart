/// Forum-independent domain models, canonical Content IR, and adapter contracts.
library;

export 'src/board_catalog.dart';
export 'src/board_scope.dart';
export 'src/challenge.dart';
export 'src/site_boards.dart';

export 'src/diagnostic_text.dart';
export 'src/request_context.dart';
export 'src/compose.dart';
export 'src/content.dart';
export 'src/content_codec.dart';
export 'src/content_plain_text.dart';
export 'src/content_validate.dart';
export 'src/exceptions.dart';
export 'src/favorites.dart';
export 'src/highlights.dart';
export 'src/inbox.dart';
export 'src/login.dart';
export 'src/notes_markdown_exporter.dart';
export 'src/forum_adapter.dart';
export 'src/forum_link.dart';
export 'src/models.dart';
export 'src/thread_activity.dart';
export 'src/read_origin.dart';
export 'src/image_key.dart';
export 'src/my_activity.dart';
export 'src/trade_signal.dart';
export 'src/user_profile.dart';

String forumCorePackageVersion() => '0.1.0';
