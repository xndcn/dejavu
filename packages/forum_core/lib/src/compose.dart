/// Forum-independent compose, attachment upload, and posting domain models.
///
/// Kept zero-dependency inside `forum_core` so adapters, storage, and UI share
/// one canonical write contract.
library;

enum ReplyTargetMode { reply, quote }

/// Structured representation of a post being replied to or quoted.
final class ComposeTarget {
  const ComposeTarget({
    required this.postId,
    required this.authorName,
    this.floor,
    this.authorId = '',
    this.postedAt,
    this.timeText,
    this.excerpt = '',
  });

  final String postId;
  final int? floor;
  final String authorName;
  final String authorId;
  final DateTime? postedAt;
  final String? timeText;
  final String excerpt;

  ComposeTarget copyWith({
    String? postId,
    int? floor,
    String? authorName,
    String? authorId,
    DateTime? postedAt,
    String? timeText,
    String? excerpt,
  }) {
    return ComposeTarget(
      postId: postId ?? this.postId,
      floor: floor ?? this.floor,
      authorName: authorName ?? this.authorName,
      authorId: authorId ?? this.authorId,
      postedAt: postedAt ?? this.postedAt,
      timeText: timeText ?? this.timeText,
      excerpt: excerpt ?? this.excerpt,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ComposeTarget &&
      other.postId == postId &&
      other.floor == floor &&
      other.authorName == authorName &&
      other.authorId == authorId &&
      other.postedAt == postedAt &&
      other.timeText == timeText &&
      other.excerpt == excerpt;

  @override
  int get hashCode => Object.hash(
    postId,
    floor,
    authorName,
    authorId,
    postedAt,
    timeText,
    excerpt,
  );
}

/// Optional or required category/prefix for new threads in a board.
final class BoardThreadType {
  const BoardThreadType({required this.id, required this.name});

  final String id;
  final String name;

  @override
  bool operator ==(Object other) =>
      other is BoardThreadType && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);
}

/// Optional flags submitted alongside a reply or new thread.
final class ComposeOptions {
  const ComposeOptions({
    this.useSignature = false,
    this.watchReplies = false,
    this.reverseOrder = false,
    this.disableUrlParse = false,
    this.disableSmilies = false,
  });

  final bool useSignature;
  final bool watchReplies;
  final bool reverseOrder;
  final bool disableUrlParse;
  final bool disableSmilies;

  ComposeOptions copyWith({
    bool? useSignature,
    bool? watchReplies,
    bool? reverseOrder,
    bool? disableUrlParse,
    bool? disableSmilies,
  }) {
    return ComposeOptions(
      useSignature: useSignature ?? this.useSignature,
      watchReplies: watchReplies ?? this.watchReplies,
      reverseOrder: reverseOrder ?? this.reverseOrder,
      disableUrlParse: disableUrlParse ?? this.disableUrlParse,
      disableSmilies: disableSmilies ?? this.disableSmilies,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'useSignature': useSignature,
    'watchReplies': watchReplies,
    'reverseOrder': reverseOrder,
    'disableUrlParse': disableUrlParse,
    'disableSmilies': disableSmilies,
  };

  factory ComposeOptions.fromJson(Map<String, Object?> json) {
    return ComposeOptions(
      useSignature: json['useSignature'] == true,
      watchReplies: json['watchReplies'] == true,
      reverseOrder: json['reverseOrder'] == true,
      disableUrlParse: json['disableUrlParse'] == true,
      disableSmilies: json['disableSmilies'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ComposeOptions &&
      other.useSignature == useSignature &&
      other.watchReplies == watchReplies &&
      other.reverseOrder == reverseOrder &&
      other.disableUrlParse == disableUrlParse &&
      other.disableSmilies == disableSmilies;

  @override
  int get hashCode => Object.hash(
    useSignature,
    watchReplies,
    reverseOrder,
    disableUrlParse,
    disableSmilies,
  );
}

enum ComposeAttachmentStatus { pending, uploading, uploaded, failed }

/// Image attachment staged in a draft or active composer session.
final class ComposeAttachment {
  const ComposeAttachment({
    required this.localId,
    required this.filePath,
    required this.filename,
    required this.sizeBytes,
    this.originalSizeBytes,
    this.width,
    this.height,
    this.description = '',
    this.remoteAid,
    this.uploadHash,
    this.optimized = false,
    this.exifStripped = false,
    this.status = ComposeAttachmentStatus.pending,
    this.progress = 0,
    this.errorMessage,
  });

  final String localId;
  final String filePath;
  final String filename;
  final int sizeBytes;
  final int? originalSizeBytes;
  final int? width;
  final int? height;
  final String description;
  final String? remoteAid;
  final String? uploadHash;
  final bool optimized;
  final bool exifStripped;
  final ComposeAttachmentStatus status;
  final double progress;
  final String? errorMessage;

  bool get isUploaded =>
      remoteAid != null &&
      remoteAid!.isNotEmpty &&
      status == ComposeAttachmentStatus.uploaded;

  ComposeAttachment copyWith({
    String? localId,
    String? filePath,
    String? filename,
    int? sizeBytes,
    int? originalSizeBytes,
    int? width,
    int? height,
    String? description,
    String? remoteAid,
    bool clearRemoteAid = false,
    String? uploadHash,
    bool clearUploadHash = false,
    bool? optimized,
    bool? exifStripped,
    ComposeAttachmentStatus? status,
    double? progress,
    String? errorMessage,
    bool clearError = false,
  }) {
    return ComposeAttachment(
      localId: localId ?? this.localId,
      filePath: filePath ?? this.filePath,
      filename: filename ?? this.filename,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      originalSizeBytes: originalSizeBytes ?? this.originalSizeBytes,
      width: width ?? this.width,
      height: height ?? this.height,
      description: description ?? this.description,
      remoteAid: clearRemoteAid ? null : (remoteAid ?? this.remoteAid),
      uploadHash: clearUploadHash ? null : (uploadHash ?? this.uploadHash),
      optimized: optimized ?? this.optimized,
      exifStripped: exifStripped ?? this.exifStripped,
      status: status ?? this.status,
      progress: progress ?? this.progress,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'localId': localId,
    'filePath': filePath,
    'filename': filename,
    'sizeBytes': sizeBytes,
    if (originalSizeBytes != null) 'originalSizeBytes': originalSizeBytes,
    if (width != null) 'width': width,
    if (height != null) 'height': height,
    'description': description,
    if (remoteAid != null) 'remoteAid': remoteAid,
    if (uploadHash != null) 'uploadHash': uploadHash,
    'optimized': optimized,
    'exifStripped': exifStripped,
  };

  factory ComposeAttachment.fromJson(Map<String, Object?> json) {
    final aid = (json['remoteAid'] as String?)?.trim();
    return ComposeAttachment(
      localId: (json['localId'] as String?) ?? '',
      filePath: (json['filePath'] as String?) ?? '',
      filename: (json['filename'] as String?) ?? 'image.jpg',
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      originalSizeBytes: (json['originalSizeBytes'] as num?)?.toInt(),
      width: (json['width'] as num?)?.toInt(),
      height: (json['height'] as num?)?.toInt(),
      description: (json['description'] as String?) ?? '',
      remoteAid: (aid != null && aid.isNotEmpty) ? aid : null,
      uploadHash: (json['uploadHash'] as String?)?.trim(),
      optimized: json['optimized'] == true,
      exifStripped: json['exifStripped'] == true,
      status: (aid != null && aid.isNotEmpty)
          ? ComposeAttachmentStatus.uploaded
          : ComposeAttachmentStatus.pending,
      progress: (aid != null && aid.isNotEmpty) ? 1.0 : 0.0,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ComposeAttachment &&
      other.localId == localId &&
      other.filePath == filePath &&
      other.filename == filename &&
      other.sizeBytes == sizeBytes &&
      other.originalSizeBytes == originalSizeBytes &&
      other.width == width &&
      other.height == height &&
      other.description == description &&
      other.remoteAid == remoteAid &&
      other.uploadHash == uploadHash &&
      other.optimized == optimized &&
      other.exifStripped == exifStripped &&
      other.status == status &&
      other.progress == progress &&
      other.errorMessage == errorMessage;

  @override
  int get hashCode => Object.hash(
    localId,
    filePath,
    filename,
    sizeBytes,
    originalSizeBytes,
    width,
    height,
    description,
    remoteAid,
    uploadHash,
    optimized,
    exifStripped,
    status,
    progress,
    errorMessage,
  );
}

/// Request payload for uploading an image attachment before submitting a post.
final class UploadImageRequest {
  const UploadImageRequest({
    required this.filename,
    required this.bytes,
    required this.uploadUid,
    required this.uploadHash,
    this.mimeType = 'image/jpeg',
    this.boardId,
    this.threadId,
  });

  final String filename;
  final List<int> bytes;
  final String uploadUid;
  final String uploadHash;
  final String mimeType;
  final String? boardId;
  final String? threadId;
}

/// Server acknowledgement after a successful image attachment upload.
final class UploadedAttachment {
  const UploadedAttachment({
    required this.aid,
    required this.isImage,
    this.rawResponse = '',
  });

  final String aid;
  final bool isImage;
  final String rawResponse;

  @override
  bool operator ==(Object other) =>
      other is UploadedAttachment &&
      other.aid == aid &&
      other.isImage == isImage &&
      other.rawResponse == rawResponse;

  @override
  int get hashCode => Object.hash(aid, isImage, rawResponse);
}

/// An existing server-side attachment already bound to a post being edited.
final class ExistingPostAttachment {
  const ExistingPostAttachment({
    required this.aid,
    required this.filename,
    this.isImage = true,
    this.thumbnailUrl,
    this.description = '',
    this.sizeLabel,
  });

  final String aid;
  final String filename;
  final bool isImage;
  final String? thumbnailUrl;
  final String description;
  final String? sizeLabel;

  ExistingPostAttachment copyWith({
    String? aid,
    String? filename,
    bool? isImage,
    String? thumbnailUrl,
    String? description,
    String? sizeLabel,
  }) {
    return ExistingPostAttachment(
      aid: aid ?? this.aid,
      filename: filename ?? this.filename,
      isImage: isImage ?? this.isImage,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      description: description ?? this.description,
      sizeLabel: sizeLabel ?? this.sizeLabel,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'aid': aid,
    'filename': filename,
    'isImage': isImage,
    if (thumbnailUrl != null) 'thumbnailUrl': thumbnailUrl,
    'description': description,
    if (sizeLabel != null) 'sizeLabel': sizeLabel,
  };

  factory ExistingPostAttachment.fromJson(Map<String, Object?> json) {
    return ExistingPostAttachment(
      aid: (json['aid'] ?? '').toString(),
      filename: (json['filename'] ?? '').toString(),
      isImage: json['isImage'] as bool? ?? true,
      thumbnailUrl: json['thumbnailUrl']?.toString(),
      description: (json['description'] ?? '').toString(),
      sizeLabel: json['sizeLabel']?.toString(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ExistingPostAttachment &&
      other.aid == aid &&
      other.filename == filename &&
      other.isImage == isImage &&
      other.thumbnailUrl == thumbnailUrl &&
      other.description == description &&
      other.sizeLabel == sizeLabel;

  @override
  int get hashCode =>
      Object.hash(aid, filename, isImage, thumbnailUrl, description, sizeLabel);
}

/// Form specification scraped from the forum's compose page (`post.php`).
final class ComposeFormSpec {
  ComposeFormSpec({
    required this.formhash,
    required this.posttime,
    this.boardId,
    this.threadId,
    this.postId,
    this.page,
    this.isFirstPost = false,
    this.initialSubject,
    this.initialTypeId,
    this.canDelete = false,
    this.initialOptions,
    List<ExistingPostAttachment> existingAttachments =
        const <ExistingPostAttachment>[],
    this.actionUrl,
    this.minChars = 5,
    this.maxChars = 100000,
    this.typeRequired = false,
    List<BoardThreadType> availableTypes = const <BoardThreadType>[],
    this.allowAttach = false,
    this.maxAttachBytes = 8 * 1024 * 1024,
    List<String> allowedImageExtensions = const <String>[
      'jpg',
      'jpeg',
      'gif',
      'png',
      'bmp',
    ],
    this.uploadUid,
    this.uploadHash,
    this.seccodeRequired = false,
    this.secqaaRequired = false,
    this.noticeAuthor,
    this.noticeTrimStr,
    this.noticeAuthorMsg,
    this.prefilledMessage,
    this.defaultWatchReplies = false,
  }) : availableTypes = List<BoardThreadType>.unmodifiable(availableTypes),
       allowedImageExtensions = List<String>.unmodifiable(
         allowedImageExtensions,
       ),
       existingAttachments = List<ExistingPostAttachment>.unmodifiable(
         existingAttachments,
       );

  final String formhash;
  final String posttime;
  final String? boardId;
  final String? threadId;
  final String? postId;
  final int? page;
  final bool isFirstPost;
  final String? initialSubject;
  final String? initialTypeId;
  final bool canDelete;
  final ComposeOptions? initialOptions;
  final List<ExistingPostAttachment> existingAttachments;
  final String? actionUrl;
  final int minChars;
  final int maxChars;
  final bool typeRequired;
  final List<BoardThreadType> availableTypes;
  final bool allowAttach;
  final int maxAttachBytes;
  final List<String> allowedImageExtensions;
  final String? uploadUid;
  final String? uploadHash;
  final bool seccodeRequired;
  final bool secqaaRequired;
  final String? noticeAuthor;
  final String? noticeTrimStr;
  final String? noticeAuthorMsg;
  final String? prefilledMessage;
  final bool defaultWatchReplies;

  bool get canUploadImages =>
      allowAttach &&
      uploadUid != null &&
      uploadUid!.isNotEmpty &&
      uploadHash != null &&
      uploadHash!.isNotEmpty;

  bool get requiresVerification => seccodeRequired || secqaaRequired;
}

/// Typed result after creating a thread or posting a reply.
final class PostSubmitResult {
  const PostSubmitResult({
    required this.threadId,
    this.postId,
    this.boardId,
    this.page,
    this.redirectUrl,
    this.moderated = false,
    this.message,
    this.deleted = false,
  });

  final String threadId;
  final String? postId;
  final String? boardId;
  final int? page;
  final String? redirectUrl;
  final bool moderated;
  final String? message;
  final bool deleted;

  @override
  bool operator ==(Object other) =>
      other is PostSubmitResult &&
      other.threadId == threadId &&
      other.postId == postId &&
      other.boardId == boardId &&
      other.page == page &&
      other.redirectUrl == redirectUrl &&
      other.moderated == moderated &&
      other.message == message &&
      other.deleted == deleted;

  @override
  int get hashCode => Object.hash(
    threadId,
    postId,
    boardId,
    page,
    redirectUrl,
    moderated,
    message,
    deleted,
  );
}
