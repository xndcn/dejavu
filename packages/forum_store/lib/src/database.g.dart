// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'database.dart';

// ignore_for_file: type=lint
class $PostCacheTableTable extends PostCacheTable
    with TableInfo<$PostCacheTableTable, PostCacheRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PostCacheTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _siteIdMeta = const VerificationMeta('siteId');
  @override
  late final GeneratedColumn<String> siteId = GeneratedColumn<String>(
    'site_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _postIdMeta = const VerificationMeta('postId');
  @override
  late final GeneratedColumn<String> postId = GeneratedColumn<String>(
    'post_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _threadIdMeta = const VerificationMeta(
    'threadId',
  );
  @override
  late final GeneratedColumn<String> threadId = GeneratedColumn<String>(
    'thread_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sortKeyMeta = const VerificationMeta(
    'sortKey',
  );
  @override
  late final GeneratedColumn<int> sortKey = GeneratedColumn<int>(
    'sort_key',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _floorMeta = const VerificationMeta('floor');
  @override
  late final GeneratedColumn<int> floor = GeneratedColumn<int>(
    'floor',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _authorNameMeta = const VerificationMeta(
    'authorName',
  );
  @override
  late final GeneratedColumn<String> authorName = GeneratedColumn<String>(
    'author_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _authorIdMeta = const VerificationMeta(
    'authorId',
  );
  @override
  late final GeneratedColumn<String> authorId = GeneratedColumn<String>(
    'author_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _postedAtMsMeta = const VerificationMeta(
    'postedAtMs',
  );
  @override
  late final GeneratedColumn<int> postedAtMs = GeneratedColumn<int>(
    'posted_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _editedAtMsMeta = const VerificationMeta(
    'editedAtMs',
  );
  @override
  late final GeneratedColumn<int> editedAtMs = GeneratedColumn<int>(
    'edited_at_ms',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _editNoteMeta = const VerificationMeta(
    'editNote',
  );
  @override
  late final GeneratedColumn<String> editNote = GeneratedColumn<String>(
    'edit_note',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _clientTagMeta = const VerificationMeta(
    'clientTag',
  );
  @override
  late final GeneratedColumn<String> clientTag = GeneratedColumn<String>(
    'client_tag',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _authorPreviewJsonMeta = const VerificationMeta(
    'authorPreviewJson',
  );
  @override
  late final GeneratedColumn<String> authorPreviewJson =
      GeneratedColumn<String>(
        'author_preview_json',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _rawHtmlMeta = const VerificationMeta(
    'rawHtml',
  );
  @override
  late final GeneratedColumn<String> rawHtml = GeneratedColumn<String>(
    'raw_html',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _contentJsonMeta = const VerificationMeta(
    'contentJson',
  );
  @override
  late final GeneratedColumn<String> contentJson = GeneratedColumn<String>(
    'content_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _parserVersionMeta = const VerificationMeta(
    'parserVersion',
  );
  @override
  late final GeneratedColumn<int> parserVersion = GeneratedColumn<int>(
    'parser_version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _contentHashMeta = const VerificationMeta(
    'contentHash',
  );
  @override
  late final GeneratedColumn<String> contentHash = GeneratedColumn<String>(
    'content_hash',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _changedAtMsMeta = const VerificationMeta(
    'changedAtMs',
  );
  @override
  late final GeneratedColumn<int> changedAtMs = GeneratedColumn<int>(
    'changed_at_ms',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _isDeletedMeta = const VerificationMeta(
    'isDeleted',
  );
  @override
  late final GeneratedColumn<bool> isDeleted = GeneratedColumn<bool>(
    'is_deleted',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_deleted" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _fetchedAtMsMeta = const VerificationMeta(
    'fetchedAtMs',
  );
  @override
  late final GeneratedColumn<int> fetchedAtMs = GeneratedColumn<int>(
    'fetched_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    siteId,
    postId,
    threadId,
    sortKey,
    floor,
    authorName,
    authorId,
    postedAtMs,
    editedAtMs,
    editNote,
    clientTag,
    authorPreviewJson,
    rawHtml,
    contentJson,
    parserVersion,
    contentHash,
    changedAtMs,
    isDeleted,
    fetchedAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'post_cache';
  @override
  VerificationContext validateIntegrity(
    Insertable<PostCacheRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('site_id')) {
      context.handle(
        _siteIdMeta,
        siteId.isAcceptableOrUnknown(data['site_id']!, _siteIdMeta),
      );
    } else if (isInserting) {
      context.missing(_siteIdMeta);
    }
    if (data.containsKey('post_id')) {
      context.handle(
        _postIdMeta,
        postId.isAcceptableOrUnknown(data['post_id']!, _postIdMeta),
      );
    } else if (isInserting) {
      context.missing(_postIdMeta);
    }
    if (data.containsKey('thread_id')) {
      context.handle(
        _threadIdMeta,
        threadId.isAcceptableOrUnknown(data['thread_id']!, _threadIdMeta),
      );
    } else if (isInserting) {
      context.missing(_threadIdMeta);
    }
    if (data.containsKey('sort_key')) {
      context.handle(
        _sortKeyMeta,
        sortKey.isAcceptableOrUnknown(data['sort_key']!, _sortKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_sortKeyMeta);
    }
    if (data.containsKey('floor')) {
      context.handle(
        _floorMeta,
        floor.isAcceptableOrUnknown(data['floor']!, _floorMeta),
      );
    }
    if (data.containsKey('author_name')) {
      context.handle(
        _authorNameMeta,
        authorName.isAcceptableOrUnknown(data['author_name']!, _authorNameMeta),
      );
    } else if (isInserting) {
      context.missing(_authorNameMeta);
    }
    if (data.containsKey('author_id')) {
      context.handle(
        _authorIdMeta,
        authorId.isAcceptableOrUnknown(data['author_id']!, _authorIdMeta),
      );
    } else if (isInserting) {
      context.missing(_authorIdMeta);
    }
    if (data.containsKey('posted_at_ms')) {
      context.handle(
        _postedAtMsMeta,
        postedAtMs.isAcceptableOrUnknown(
          data['posted_at_ms']!,
          _postedAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_postedAtMsMeta);
    }
    if (data.containsKey('edited_at_ms')) {
      context.handle(
        _editedAtMsMeta,
        editedAtMs.isAcceptableOrUnknown(
          data['edited_at_ms']!,
          _editedAtMsMeta,
        ),
      );
    }
    if (data.containsKey('edit_note')) {
      context.handle(
        _editNoteMeta,
        editNote.isAcceptableOrUnknown(data['edit_note']!, _editNoteMeta),
      );
    }
    if (data.containsKey('client_tag')) {
      context.handle(
        _clientTagMeta,
        clientTag.isAcceptableOrUnknown(data['client_tag']!, _clientTagMeta),
      );
    }
    if (data.containsKey('author_preview_json')) {
      context.handle(
        _authorPreviewJsonMeta,
        authorPreviewJson.isAcceptableOrUnknown(
          data['author_preview_json']!,
          _authorPreviewJsonMeta,
        ),
      );
    }
    if (data.containsKey('raw_html')) {
      context.handle(
        _rawHtmlMeta,
        rawHtml.isAcceptableOrUnknown(data['raw_html']!, _rawHtmlMeta),
      );
    } else if (isInserting) {
      context.missing(_rawHtmlMeta);
    }
    if (data.containsKey('content_json')) {
      context.handle(
        _contentJsonMeta,
        contentJson.isAcceptableOrUnknown(
          data['content_json']!,
          _contentJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_contentJsonMeta);
    }
    if (data.containsKey('parser_version')) {
      context.handle(
        _parserVersionMeta,
        parserVersion.isAcceptableOrUnknown(
          data['parser_version']!,
          _parserVersionMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_parserVersionMeta);
    }
    if (data.containsKey('content_hash')) {
      context.handle(
        _contentHashMeta,
        contentHash.isAcceptableOrUnknown(
          data['content_hash']!,
          _contentHashMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_contentHashMeta);
    }
    if (data.containsKey('changed_at_ms')) {
      context.handle(
        _changedAtMsMeta,
        changedAtMs.isAcceptableOrUnknown(
          data['changed_at_ms']!,
          _changedAtMsMeta,
        ),
      );
    }
    if (data.containsKey('is_deleted')) {
      context.handle(
        _isDeletedMeta,
        isDeleted.isAcceptableOrUnknown(data['is_deleted']!, _isDeletedMeta),
      );
    }
    if (data.containsKey('fetched_at_ms')) {
      context.handle(
        _fetchedAtMsMeta,
        fetchedAtMs.isAcceptableOrUnknown(
          data['fetched_at_ms']!,
          _fetchedAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_fetchedAtMsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {siteId, postId};
  @override
  PostCacheRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PostCacheRow(
      siteId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}site_id'],
      )!,
      postId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}post_id'],
      )!,
      threadId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}thread_id'],
      )!,
      sortKey: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sort_key'],
      )!,
      floor: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}floor'],
      ),
      authorName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}author_name'],
      )!,
      authorId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}author_id'],
      )!,
      postedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}posted_at_ms'],
      )!,
      editedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}edited_at_ms'],
      ),
      editNote: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}edit_note'],
      ),
      clientTag: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}client_tag'],
      ),
      authorPreviewJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}author_preview_json'],
      ),
      rawHtml: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}raw_html'],
      )!,
      contentJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}content_json'],
      )!,
      parserVersion: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}parser_version'],
      )!,
      contentHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}content_hash'],
      )!,
      changedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}changed_at_ms'],
      ),
      isDeleted: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_deleted'],
      )!,
      fetchedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}fetched_at_ms'],
      )!,
    );
  }

  @override
  $PostCacheTableTable createAlias(String alias) {
    return $PostCacheTableTable(attachedDatabase, alias);
  }
}

class PostCacheRow extends DataClass implements Insertable<PostCacheRow> {
  final String siteId;
  final String postId;
  final String threadId;
  final int sortKey;
  final int? floor;
  final String authorName;
  final String authorId;
  final int postedAtMs;
  final int? editedAtMs;
  final String? editNote;
  final String? clientTag;
  final String? authorPreviewJson;
  final String rawHtml;
  final String contentJson;
  final int parserVersion;
  final String contentHash;
  final int? changedAtMs;
  final bool isDeleted;
  final int fetchedAtMs;
  const PostCacheRow({
    required this.siteId,
    required this.postId,
    required this.threadId,
    required this.sortKey,
    this.floor,
    required this.authorName,
    required this.authorId,
    required this.postedAtMs,
    this.editedAtMs,
    this.editNote,
    this.clientTag,
    this.authorPreviewJson,
    required this.rawHtml,
    required this.contentJson,
    required this.parserVersion,
    required this.contentHash,
    this.changedAtMs,
    required this.isDeleted,
    required this.fetchedAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['site_id'] = Variable<String>(siteId);
    map['post_id'] = Variable<String>(postId);
    map['thread_id'] = Variable<String>(threadId);
    map['sort_key'] = Variable<int>(sortKey);
    if (!nullToAbsent || floor != null) {
      map['floor'] = Variable<int>(floor);
    }
    map['author_name'] = Variable<String>(authorName);
    map['author_id'] = Variable<String>(authorId);
    map['posted_at_ms'] = Variable<int>(postedAtMs);
    if (!nullToAbsent || editedAtMs != null) {
      map['edited_at_ms'] = Variable<int>(editedAtMs);
    }
    if (!nullToAbsent || editNote != null) {
      map['edit_note'] = Variable<String>(editNote);
    }
    if (!nullToAbsent || clientTag != null) {
      map['client_tag'] = Variable<String>(clientTag);
    }
    if (!nullToAbsent || authorPreviewJson != null) {
      map['author_preview_json'] = Variable<String>(authorPreviewJson);
    }
    map['raw_html'] = Variable<String>(rawHtml);
    map['content_json'] = Variable<String>(contentJson);
    map['parser_version'] = Variable<int>(parserVersion);
    map['content_hash'] = Variable<String>(contentHash);
    if (!nullToAbsent || changedAtMs != null) {
      map['changed_at_ms'] = Variable<int>(changedAtMs);
    }
    map['is_deleted'] = Variable<bool>(isDeleted);
    map['fetched_at_ms'] = Variable<int>(fetchedAtMs);
    return map;
  }

  PostCacheTableCompanion toCompanion(bool nullToAbsent) {
    return PostCacheTableCompanion(
      siteId: Value(siteId),
      postId: Value(postId),
      threadId: Value(threadId),
      sortKey: Value(sortKey),
      floor: floor == null && nullToAbsent
          ? const Value.absent()
          : Value(floor),
      authorName: Value(authorName),
      authorId: Value(authorId),
      postedAtMs: Value(postedAtMs),
      editedAtMs: editedAtMs == null && nullToAbsent
          ? const Value.absent()
          : Value(editedAtMs),
      editNote: editNote == null && nullToAbsent
          ? const Value.absent()
          : Value(editNote),
      clientTag: clientTag == null && nullToAbsent
          ? const Value.absent()
          : Value(clientTag),
      authorPreviewJson: authorPreviewJson == null && nullToAbsent
          ? const Value.absent()
          : Value(authorPreviewJson),
      rawHtml: Value(rawHtml),
      contentJson: Value(contentJson),
      parserVersion: Value(parserVersion),
      contentHash: Value(contentHash),
      changedAtMs: changedAtMs == null && nullToAbsent
          ? const Value.absent()
          : Value(changedAtMs),
      isDeleted: Value(isDeleted),
      fetchedAtMs: Value(fetchedAtMs),
    );
  }

  factory PostCacheRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PostCacheRow(
      siteId: serializer.fromJson<String>(json['siteId']),
      postId: serializer.fromJson<String>(json['postId']),
      threadId: serializer.fromJson<String>(json['threadId']),
      sortKey: serializer.fromJson<int>(json['sortKey']),
      floor: serializer.fromJson<int?>(json['floor']),
      authorName: serializer.fromJson<String>(json['authorName']),
      authorId: serializer.fromJson<String>(json['authorId']),
      postedAtMs: serializer.fromJson<int>(json['postedAtMs']),
      editedAtMs: serializer.fromJson<int?>(json['editedAtMs']),
      editNote: serializer.fromJson<String?>(json['editNote']),
      clientTag: serializer.fromJson<String?>(json['clientTag']),
      authorPreviewJson: serializer.fromJson<String?>(
        json['authorPreviewJson'],
      ),
      rawHtml: serializer.fromJson<String>(json['rawHtml']),
      contentJson: serializer.fromJson<String>(json['contentJson']),
      parserVersion: serializer.fromJson<int>(json['parserVersion']),
      contentHash: serializer.fromJson<String>(json['contentHash']),
      changedAtMs: serializer.fromJson<int?>(json['changedAtMs']),
      isDeleted: serializer.fromJson<bool>(json['isDeleted']),
      fetchedAtMs: serializer.fromJson<int>(json['fetchedAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'siteId': serializer.toJson<String>(siteId),
      'postId': serializer.toJson<String>(postId),
      'threadId': serializer.toJson<String>(threadId),
      'sortKey': serializer.toJson<int>(sortKey),
      'floor': serializer.toJson<int?>(floor),
      'authorName': serializer.toJson<String>(authorName),
      'authorId': serializer.toJson<String>(authorId),
      'postedAtMs': serializer.toJson<int>(postedAtMs),
      'editedAtMs': serializer.toJson<int?>(editedAtMs),
      'editNote': serializer.toJson<String?>(editNote),
      'clientTag': serializer.toJson<String?>(clientTag),
      'authorPreviewJson': serializer.toJson<String?>(authorPreviewJson),
      'rawHtml': serializer.toJson<String>(rawHtml),
      'contentJson': serializer.toJson<String>(contentJson),
      'parserVersion': serializer.toJson<int>(parserVersion),
      'contentHash': serializer.toJson<String>(contentHash),
      'changedAtMs': serializer.toJson<int?>(changedAtMs),
      'isDeleted': serializer.toJson<bool>(isDeleted),
      'fetchedAtMs': serializer.toJson<int>(fetchedAtMs),
    };
  }

  PostCacheRow copyWith({
    String? siteId,
    String? postId,
    String? threadId,
    int? sortKey,
    Value<int?> floor = const Value.absent(),
    String? authorName,
    String? authorId,
    int? postedAtMs,
    Value<int?> editedAtMs = const Value.absent(),
    Value<String?> editNote = const Value.absent(),
    Value<String?> clientTag = const Value.absent(),
    Value<String?> authorPreviewJson = const Value.absent(),
    String? rawHtml,
    String? contentJson,
    int? parserVersion,
    String? contentHash,
    Value<int?> changedAtMs = const Value.absent(),
    bool? isDeleted,
    int? fetchedAtMs,
  }) => PostCacheRow(
    siteId: siteId ?? this.siteId,
    postId: postId ?? this.postId,
    threadId: threadId ?? this.threadId,
    sortKey: sortKey ?? this.sortKey,
    floor: floor.present ? floor.value : this.floor,
    authorName: authorName ?? this.authorName,
    authorId: authorId ?? this.authorId,
    postedAtMs: postedAtMs ?? this.postedAtMs,
    editedAtMs: editedAtMs.present ? editedAtMs.value : this.editedAtMs,
    editNote: editNote.present ? editNote.value : this.editNote,
    clientTag: clientTag.present ? clientTag.value : this.clientTag,
    authorPreviewJson: authorPreviewJson.present
        ? authorPreviewJson.value
        : this.authorPreviewJson,
    rawHtml: rawHtml ?? this.rawHtml,
    contentJson: contentJson ?? this.contentJson,
    parserVersion: parserVersion ?? this.parserVersion,
    contentHash: contentHash ?? this.contentHash,
    changedAtMs: changedAtMs.present ? changedAtMs.value : this.changedAtMs,
    isDeleted: isDeleted ?? this.isDeleted,
    fetchedAtMs: fetchedAtMs ?? this.fetchedAtMs,
  );
  PostCacheRow copyWithCompanion(PostCacheTableCompanion data) {
    return PostCacheRow(
      siteId: data.siteId.present ? data.siteId.value : this.siteId,
      postId: data.postId.present ? data.postId.value : this.postId,
      threadId: data.threadId.present ? data.threadId.value : this.threadId,
      sortKey: data.sortKey.present ? data.sortKey.value : this.sortKey,
      floor: data.floor.present ? data.floor.value : this.floor,
      authorName: data.authorName.present
          ? data.authorName.value
          : this.authorName,
      authorId: data.authorId.present ? data.authorId.value : this.authorId,
      postedAtMs: data.postedAtMs.present
          ? data.postedAtMs.value
          : this.postedAtMs,
      editedAtMs: data.editedAtMs.present
          ? data.editedAtMs.value
          : this.editedAtMs,
      editNote: data.editNote.present ? data.editNote.value : this.editNote,
      clientTag: data.clientTag.present ? data.clientTag.value : this.clientTag,
      authorPreviewJson: data.authorPreviewJson.present
          ? data.authorPreviewJson.value
          : this.authorPreviewJson,
      rawHtml: data.rawHtml.present ? data.rawHtml.value : this.rawHtml,
      contentJson: data.contentJson.present
          ? data.contentJson.value
          : this.contentJson,
      parserVersion: data.parserVersion.present
          ? data.parserVersion.value
          : this.parserVersion,
      contentHash: data.contentHash.present
          ? data.contentHash.value
          : this.contentHash,
      changedAtMs: data.changedAtMs.present
          ? data.changedAtMs.value
          : this.changedAtMs,
      isDeleted: data.isDeleted.present ? data.isDeleted.value : this.isDeleted,
      fetchedAtMs: data.fetchedAtMs.present
          ? data.fetchedAtMs.value
          : this.fetchedAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PostCacheRow(')
          ..write('siteId: $siteId, ')
          ..write('postId: $postId, ')
          ..write('threadId: $threadId, ')
          ..write('sortKey: $sortKey, ')
          ..write('floor: $floor, ')
          ..write('authorName: $authorName, ')
          ..write('authorId: $authorId, ')
          ..write('postedAtMs: $postedAtMs, ')
          ..write('editedAtMs: $editedAtMs, ')
          ..write('editNote: $editNote, ')
          ..write('clientTag: $clientTag, ')
          ..write('authorPreviewJson: $authorPreviewJson, ')
          ..write('rawHtml: $rawHtml, ')
          ..write('contentJson: $contentJson, ')
          ..write('parserVersion: $parserVersion, ')
          ..write('contentHash: $contentHash, ')
          ..write('changedAtMs: $changedAtMs, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('fetchedAtMs: $fetchedAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    siteId,
    postId,
    threadId,
    sortKey,
    floor,
    authorName,
    authorId,
    postedAtMs,
    editedAtMs,
    editNote,
    clientTag,
    authorPreviewJson,
    rawHtml,
    contentJson,
    parserVersion,
    contentHash,
    changedAtMs,
    isDeleted,
    fetchedAtMs,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PostCacheRow &&
          other.siteId == this.siteId &&
          other.postId == this.postId &&
          other.threadId == this.threadId &&
          other.sortKey == this.sortKey &&
          other.floor == this.floor &&
          other.authorName == this.authorName &&
          other.authorId == this.authorId &&
          other.postedAtMs == this.postedAtMs &&
          other.editedAtMs == this.editedAtMs &&
          other.editNote == this.editNote &&
          other.clientTag == this.clientTag &&
          other.authorPreviewJson == this.authorPreviewJson &&
          other.rawHtml == this.rawHtml &&
          other.contentJson == this.contentJson &&
          other.parserVersion == this.parserVersion &&
          other.contentHash == this.contentHash &&
          other.changedAtMs == this.changedAtMs &&
          other.isDeleted == this.isDeleted &&
          other.fetchedAtMs == this.fetchedAtMs);
}

class PostCacheTableCompanion extends UpdateCompanion<PostCacheRow> {
  final Value<String> siteId;
  final Value<String> postId;
  final Value<String> threadId;
  final Value<int> sortKey;
  final Value<int?> floor;
  final Value<String> authorName;
  final Value<String> authorId;
  final Value<int> postedAtMs;
  final Value<int?> editedAtMs;
  final Value<String?> editNote;
  final Value<String?> clientTag;
  final Value<String?> authorPreviewJson;
  final Value<String> rawHtml;
  final Value<String> contentJson;
  final Value<int> parserVersion;
  final Value<String> contentHash;
  final Value<int?> changedAtMs;
  final Value<bool> isDeleted;
  final Value<int> fetchedAtMs;
  final Value<int> rowid;
  const PostCacheTableCompanion({
    this.siteId = const Value.absent(),
    this.postId = const Value.absent(),
    this.threadId = const Value.absent(),
    this.sortKey = const Value.absent(),
    this.floor = const Value.absent(),
    this.authorName = const Value.absent(),
    this.authorId = const Value.absent(),
    this.postedAtMs = const Value.absent(),
    this.editedAtMs = const Value.absent(),
    this.editNote = const Value.absent(),
    this.clientTag = const Value.absent(),
    this.authorPreviewJson = const Value.absent(),
    this.rawHtml = const Value.absent(),
    this.contentJson = const Value.absent(),
    this.parserVersion = const Value.absent(),
    this.contentHash = const Value.absent(),
    this.changedAtMs = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.fetchedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PostCacheTableCompanion.insert({
    required String siteId,
    required String postId,
    required String threadId,
    required int sortKey,
    this.floor = const Value.absent(),
    required String authorName,
    required String authorId,
    required int postedAtMs,
    this.editedAtMs = const Value.absent(),
    this.editNote = const Value.absent(),
    this.clientTag = const Value.absent(),
    this.authorPreviewJson = const Value.absent(),
    required String rawHtml,
    required String contentJson,
    required int parserVersion,
    required String contentHash,
    this.changedAtMs = const Value.absent(),
    this.isDeleted = const Value.absent(),
    required int fetchedAtMs,
    this.rowid = const Value.absent(),
  }) : siteId = Value(siteId),
       postId = Value(postId),
       threadId = Value(threadId),
       sortKey = Value(sortKey),
       authorName = Value(authorName),
       authorId = Value(authorId),
       postedAtMs = Value(postedAtMs),
       rawHtml = Value(rawHtml),
       contentJson = Value(contentJson),
       parserVersion = Value(parserVersion),
       contentHash = Value(contentHash),
       fetchedAtMs = Value(fetchedAtMs);
  static Insertable<PostCacheRow> custom({
    Expression<String>? siteId,
    Expression<String>? postId,
    Expression<String>? threadId,
    Expression<int>? sortKey,
    Expression<int>? floor,
    Expression<String>? authorName,
    Expression<String>? authorId,
    Expression<int>? postedAtMs,
    Expression<int>? editedAtMs,
    Expression<String>? editNote,
    Expression<String>? clientTag,
    Expression<String>? authorPreviewJson,
    Expression<String>? rawHtml,
    Expression<String>? contentJson,
    Expression<int>? parserVersion,
    Expression<String>? contentHash,
    Expression<int>? changedAtMs,
    Expression<bool>? isDeleted,
    Expression<int>? fetchedAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (siteId != null) 'site_id': siteId,
      if (postId != null) 'post_id': postId,
      if (threadId != null) 'thread_id': threadId,
      if (sortKey != null) 'sort_key': sortKey,
      if (floor != null) 'floor': floor,
      if (authorName != null) 'author_name': authorName,
      if (authorId != null) 'author_id': authorId,
      if (postedAtMs != null) 'posted_at_ms': postedAtMs,
      if (editedAtMs != null) 'edited_at_ms': editedAtMs,
      if (editNote != null) 'edit_note': editNote,
      if (clientTag != null) 'client_tag': clientTag,
      if (authorPreviewJson != null) 'author_preview_json': authorPreviewJson,
      if (rawHtml != null) 'raw_html': rawHtml,
      if (contentJson != null) 'content_json': contentJson,
      if (parserVersion != null) 'parser_version': parserVersion,
      if (contentHash != null) 'content_hash': contentHash,
      if (changedAtMs != null) 'changed_at_ms': changedAtMs,
      if (isDeleted != null) 'is_deleted': isDeleted,
      if (fetchedAtMs != null) 'fetched_at_ms': fetchedAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PostCacheTableCompanion copyWith({
    Value<String>? siteId,
    Value<String>? postId,
    Value<String>? threadId,
    Value<int>? sortKey,
    Value<int?>? floor,
    Value<String>? authorName,
    Value<String>? authorId,
    Value<int>? postedAtMs,
    Value<int?>? editedAtMs,
    Value<String?>? editNote,
    Value<String?>? clientTag,
    Value<String?>? authorPreviewJson,
    Value<String>? rawHtml,
    Value<String>? contentJson,
    Value<int>? parserVersion,
    Value<String>? contentHash,
    Value<int?>? changedAtMs,
    Value<bool>? isDeleted,
    Value<int>? fetchedAtMs,
    Value<int>? rowid,
  }) {
    return PostCacheTableCompanion(
      siteId: siteId ?? this.siteId,
      postId: postId ?? this.postId,
      threadId: threadId ?? this.threadId,
      sortKey: sortKey ?? this.sortKey,
      floor: floor ?? this.floor,
      authorName: authorName ?? this.authorName,
      authorId: authorId ?? this.authorId,
      postedAtMs: postedAtMs ?? this.postedAtMs,
      editedAtMs: editedAtMs ?? this.editedAtMs,
      editNote: editNote ?? this.editNote,
      clientTag: clientTag ?? this.clientTag,
      authorPreviewJson: authorPreviewJson ?? this.authorPreviewJson,
      rawHtml: rawHtml ?? this.rawHtml,
      contentJson: contentJson ?? this.contentJson,
      parserVersion: parserVersion ?? this.parserVersion,
      contentHash: contentHash ?? this.contentHash,
      changedAtMs: changedAtMs ?? this.changedAtMs,
      isDeleted: isDeleted ?? this.isDeleted,
      fetchedAtMs: fetchedAtMs ?? this.fetchedAtMs,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (siteId.present) {
      map['site_id'] = Variable<String>(siteId.value);
    }
    if (postId.present) {
      map['post_id'] = Variable<String>(postId.value);
    }
    if (threadId.present) {
      map['thread_id'] = Variable<String>(threadId.value);
    }
    if (sortKey.present) {
      map['sort_key'] = Variable<int>(sortKey.value);
    }
    if (floor.present) {
      map['floor'] = Variable<int>(floor.value);
    }
    if (authorName.present) {
      map['author_name'] = Variable<String>(authorName.value);
    }
    if (authorId.present) {
      map['author_id'] = Variable<String>(authorId.value);
    }
    if (postedAtMs.present) {
      map['posted_at_ms'] = Variable<int>(postedAtMs.value);
    }
    if (editedAtMs.present) {
      map['edited_at_ms'] = Variable<int>(editedAtMs.value);
    }
    if (editNote.present) {
      map['edit_note'] = Variable<String>(editNote.value);
    }
    if (clientTag.present) {
      map['client_tag'] = Variable<String>(clientTag.value);
    }
    if (authorPreviewJson.present) {
      map['author_preview_json'] = Variable<String>(authorPreviewJson.value);
    }
    if (rawHtml.present) {
      map['raw_html'] = Variable<String>(rawHtml.value);
    }
    if (contentJson.present) {
      map['content_json'] = Variable<String>(contentJson.value);
    }
    if (parserVersion.present) {
      map['parser_version'] = Variable<int>(parserVersion.value);
    }
    if (contentHash.present) {
      map['content_hash'] = Variable<String>(contentHash.value);
    }
    if (changedAtMs.present) {
      map['changed_at_ms'] = Variable<int>(changedAtMs.value);
    }
    if (isDeleted.present) {
      map['is_deleted'] = Variable<bool>(isDeleted.value);
    }
    if (fetchedAtMs.present) {
      map['fetched_at_ms'] = Variable<int>(fetchedAtMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PostCacheTableCompanion(')
          ..write('siteId: $siteId, ')
          ..write('postId: $postId, ')
          ..write('threadId: $threadId, ')
          ..write('sortKey: $sortKey, ')
          ..write('floor: $floor, ')
          ..write('authorName: $authorName, ')
          ..write('authorId: $authorId, ')
          ..write('postedAtMs: $postedAtMs, ')
          ..write('editedAtMs: $editedAtMs, ')
          ..write('editNote: $editNote, ')
          ..write('clientTag: $clientTag, ')
          ..write('authorPreviewJson: $authorPreviewJson, ')
          ..write('rawHtml: $rawHtml, ')
          ..write('contentJson: $contentJson, ')
          ..write('parserVersion: $parserVersion, ')
          ..write('contentHash: $contentHash, ')
          ..write('changedAtMs: $changedAtMs, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('fetchedAtMs: $fetchedAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ThreadPageTableTable extends ThreadPageTable
    with TableInfo<$ThreadPageTableTable, ThreadPageRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ThreadPageTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _siteIdMeta = const VerificationMeta('siteId');
  @override
  late final GeneratedColumn<String> siteId = GeneratedColumn<String>(
    'site_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _threadIdMeta = const VerificationMeta(
    'threadId',
  );
  @override
  late final GeneratedColumn<String> threadId = GeneratedColumn<String>(
    'thread_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pageMeta = const VerificationMeta('page');
  @override
  late final GeneratedColumn<int> page = GeneratedColumn<int>(
    'page',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _firstSortKeyMeta = const VerificationMeta(
    'firstSortKey',
  );
  @override
  late final GeneratedColumn<int> firstSortKey = GeneratedColumn<int>(
    'first_sort_key',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lastSortKeyMeta = const VerificationMeta(
    'lastSortKey',
  );
  @override
  late final GeneratedColumn<int> lastSortKey = GeneratedColumn<int>(
    'last_sort_key',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _postCountMeta = const VerificationMeta(
    'postCount',
  );
  @override
  late final GeneratedColumn<int> postCount = GeneratedColumn<int>(
    'post_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fetchedAtMsMeta = const VerificationMeta(
    'fetchedAtMs',
  );
  @override
  late final GeneratedColumn<int> fetchedAtMs = GeneratedColumn<int>(
    'fetched_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    siteId,
    threadId,
    page,
    firstSortKey,
    lastSortKey,
    postCount,
    fetchedAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'thread_page';
  @override
  VerificationContext validateIntegrity(
    Insertable<ThreadPageRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('site_id')) {
      context.handle(
        _siteIdMeta,
        siteId.isAcceptableOrUnknown(data['site_id']!, _siteIdMeta),
      );
    } else if (isInserting) {
      context.missing(_siteIdMeta);
    }
    if (data.containsKey('thread_id')) {
      context.handle(
        _threadIdMeta,
        threadId.isAcceptableOrUnknown(data['thread_id']!, _threadIdMeta),
      );
    } else if (isInserting) {
      context.missing(_threadIdMeta);
    }
    if (data.containsKey('page')) {
      context.handle(
        _pageMeta,
        page.isAcceptableOrUnknown(data['page']!, _pageMeta),
      );
    } else if (isInserting) {
      context.missing(_pageMeta);
    }
    if (data.containsKey('first_sort_key')) {
      context.handle(
        _firstSortKeyMeta,
        firstSortKey.isAcceptableOrUnknown(
          data['first_sort_key']!,
          _firstSortKeyMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_firstSortKeyMeta);
    }
    if (data.containsKey('last_sort_key')) {
      context.handle(
        _lastSortKeyMeta,
        lastSortKey.isAcceptableOrUnknown(
          data['last_sort_key']!,
          _lastSortKeyMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_lastSortKeyMeta);
    }
    if (data.containsKey('post_count')) {
      context.handle(
        _postCountMeta,
        postCount.isAcceptableOrUnknown(data['post_count']!, _postCountMeta),
      );
    } else if (isInserting) {
      context.missing(_postCountMeta);
    }
    if (data.containsKey('fetched_at_ms')) {
      context.handle(
        _fetchedAtMsMeta,
        fetchedAtMs.isAcceptableOrUnknown(
          data['fetched_at_ms']!,
          _fetchedAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_fetchedAtMsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {siteId, threadId, page};
  @override
  ThreadPageRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ThreadPageRow(
      siteId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}site_id'],
      )!,
      threadId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}thread_id'],
      )!,
      page: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}page'],
      )!,
      firstSortKey: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}first_sort_key'],
      )!,
      lastSortKey: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_sort_key'],
      )!,
      postCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}post_count'],
      )!,
      fetchedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}fetched_at_ms'],
      )!,
    );
  }

  @override
  $ThreadPageTableTable createAlias(String alias) {
    return $ThreadPageTableTable(attachedDatabase, alias);
  }
}

class ThreadPageRow extends DataClass implements Insertable<ThreadPageRow> {
  final String siteId;
  final String threadId;
  final int page;
  final int firstSortKey;
  final int lastSortKey;
  final int postCount;
  final int fetchedAtMs;
  const ThreadPageRow({
    required this.siteId,
    required this.threadId,
    required this.page,
    required this.firstSortKey,
    required this.lastSortKey,
    required this.postCount,
    required this.fetchedAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['site_id'] = Variable<String>(siteId);
    map['thread_id'] = Variable<String>(threadId);
    map['page'] = Variable<int>(page);
    map['first_sort_key'] = Variable<int>(firstSortKey);
    map['last_sort_key'] = Variable<int>(lastSortKey);
    map['post_count'] = Variable<int>(postCount);
    map['fetched_at_ms'] = Variable<int>(fetchedAtMs);
    return map;
  }

  ThreadPageTableCompanion toCompanion(bool nullToAbsent) {
    return ThreadPageTableCompanion(
      siteId: Value(siteId),
      threadId: Value(threadId),
      page: Value(page),
      firstSortKey: Value(firstSortKey),
      lastSortKey: Value(lastSortKey),
      postCount: Value(postCount),
      fetchedAtMs: Value(fetchedAtMs),
    );
  }

  factory ThreadPageRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ThreadPageRow(
      siteId: serializer.fromJson<String>(json['siteId']),
      threadId: serializer.fromJson<String>(json['threadId']),
      page: serializer.fromJson<int>(json['page']),
      firstSortKey: serializer.fromJson<int>(json['firstSortKey']),
      lastSortKey: serializer.fromJson<int>(json['lastSortKey']),
      postCount: serializer.fromJson<int>(json['postCount']),
      fetchedAtMs: serializer.fromJson<int>(json['fetchedAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'siteId': serializer.toJson<String>(siteId),
      'threadId': serializer.toJson<String>(threadId),
      'page': serializer.toJson<int>(page),
      'firstSortKey': serializer.toJson<int>(firstSortKey),
      'lastSortKey': serializer.toJson<int>(lastSortKey),
      'postCount': serializer.toJson<int>(postCount),
      'fetchedAtMs': serializer.toJson<int>(fetchedAtMs),
    };
  }

  ThreadPageRow copyWith({
    String? siteId,
    String? threadId,
    int? page,
    int? firstSortKey,
    int? lastSortKey,
    int? postCount,
    int? fetchedAtMs,
  }) => ThreadPageRow(
    siteId: siteId ?? this.siteId,
    threadId: threadId ?? this.threadId,
    page: page ?? this.page,
    firstSortKey: firstSortKey ?? this.firstSortKey,
    lastSortKey: lastSortKey ?? this.lastSortKey,
    postCount: postCount ?? this.postCount,
    fetchedAtMs: fetchedAtMs ?? this.fetchedAtMs,
  );
  ThreadPageRow copyWithCompanion(ThreadPageTableCompanion data) {
    return ThreadPageRow(
      siteId: data.siteId.present ? data.siteId.value : this.siteId,
      threadId: data.threadId.present ? data.threadId.value : this.threadId,
      page: data.page.present ? data.page.value : this.page,
      firstSortKey: data.firstSortKey.present
          ? data.firstSortKey.value
          : this.firstSortKey,
      lastSortKey: data.lastSortKey.present
          ? data.lastSortKey.value
          : this.lastSortKey,
      postCount: data.postCount.present ? data.postCount.value : this.postCount,
      fetchedAtMs: data.fetchedAtMs.present
          ? data.fetchedAtMs.value
          : this.fetchedAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ThreadPageRow(')
          ..write('siteId: $siteId, ')
          ..write('threadId: $threadId, ')
          ..write('page: $page, ')
          ..write('firstSortKey: $firstSortKey, ')
          ..write('lastSortKey: $lastSortKey, ')
          ..write('postCount: $postCount, ')
          ..write('fetchedAtMs: $fetchedAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    siteId,
    threadId,
    page,
    firstSortKey,
    lastSortKey,
    postCount,
    fetchedAtMs,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ThreadPageRow &&
          other.siteId == this.siteId &&
          other.threadId == this.threadId &&
          other.page == this.page &&
          other.firstSortKey == this.firstSortKey &&
          other.lastSortKey == this.lastSortKey &&
          other.postCount == this.postCount &&
          other.fetchedAtMs == this.fetchedAtMs);
}

class ThreadPageTableCompanion extends UpdateCompanion<ThreadPageRow> {
  final Value<String> siteId;
  final Value<String> threadId;
  final Value<int> page;
  final Value<int> firstSortKey;
  final Value<int> lastSortKey;
  final Value<int> postCount;
  final Value<int> fetchedAtMs;
  final Value<int> rowid;
  const ThreadPageTableCompanion({
    this.siteId = const Value.absent(),
    this.threadId = const Value.absent(),
    this.page = const Value.absent(),
    this.firstSortKey = const Value.absent(),
    this.lastSortKey = const Value.absent(),
    this.postCount = const Value.absent(),
    this.fetchedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ThreadPageTableCompanion.insert({
    required String siteId,
    required String threadId,
    required int page,
    required int firstSortKey,
    required int lastSortKey,
    required int postCount,
    required int fetchedAtMs,
    this.rowid = const Value.absent(),
  }) : siteId = Value(siteId),
       threadId = Value(threadId),
       page = Value(page),
       firstSortKey = Value(firstSortKey),
       lastSortKey = Value(lastSortKey),
       postCount = Value(postCount),
       fetchedAtMs = Value(fetchedAtMs);
  static Insertable<ThreadPageRow> custom({
    Expression<String>? siteId,
    Expression<String>? threadId,
    Expression<int>? page,
    Expression<int>? firstSortKey,
    Expression<int>? lastSortKey,
    Expression<int>? postCount,
    Expression<int>? fetchedAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (siteId != null) 'site_id': siteId,
      if (threadId != null) 'thread_id': threadId,
      if (page != null) 'page': page,
      if (firstSortKey != null) 'first_sort_key': firstSortKey,
      if (lastSortKey != null) 'last_sort_key': lastSortKey,
      if (postCount != null) 'post_count': postCount,
      if (fetchedAtMs != null) 'fetched_at_ms': fetchedAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ThreadPageTableCompanion copyWith({
    Value<String>? siteId,
    Value<String>? threadId,
    Value<int>? page,
    Value<int>? firstSortKey,
    Value<int>? lastSortKey,
    Value<int>? postCount,
    Value<int>? fetchedAtMs,
    Value<int>? rowid,
  }) {
    return ThreadPageTableCompanion(
      siteId: siteId ?? this.siteId,
      threadId: threadId ?? this.threadId,
      page: page ?? this.page,
      firstSortKey: firstSortKey ?? this.firstSortKey,
      lastSortKey: lastSortKey ?? this.lastSortKey,
      postCount: postCount ?? this.postCount,
      fetchedAtMs: fetchedAtMs ?? this.fetchedAtMs,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (siteId.present) {
      map['site_id'] = Variable<String>(siteId.value);
    }
    if (threadId.present) {
      map['thread_id'] = Variable<String>(threadId.value);
    }
    if (page.present) {
      map['page'] = Variable<int>(page.value);
    }
    if (firstSortKey.present) {
      map['first_sort_key'] = Variable<int>(firstSortKey.value);
    }
    if (lastSortKey.present) {
      map['last_sort_key'] = Variable<int>(lastSortKey.value);
    }
    if (postCount.present) {
      map['post_count'] = Variable<int>(postCount.value);
    }
    if (fetchedAtMs.present) {
      map['fetched_at_ms'] = Variable<int>(fetchedAtMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ThreadPageTableCompanion(')
          ..write('siteId: $siteId, ')
          ..write('threadId: $threadId, ')
          ..write('page: $page, ')
          ..write('firstSortKey: $firstSortKey, ')
          ..write('lastSortKey: $lastSortKey, ')
          ..write('postCount: $postCount, ')
          ..write('fetchedAtMs: $fetchedAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ThreadMetaTableTable extends ThreadMetaTable
    with TableInfo<$ThreadMetaTableTable, ThreadMetaRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ThreadMetaTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _siteIdMeta = const VerificationMeta('siteId');
  @override
  late final GeneratedColumn<String> siteId = GeneratedColumn<String>(
    'site_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _threadIdMeta = const VerificationMeta(
    'threadId',
  );
  @override
  late final GeneratedColumn<String> threadId = GeneratedColumn<String>(
    'thread_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _boardIdMeta = const VerificationMeta(
    'boardId',
  );
  @override
  late final GeneratedColumn<String> boardId = GeneratedColumn<String>(
    'board_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _typeLabelMeta = const VerificationMeta(
    'typeLabel',
  );
  @override
  late final GeneratedColumn<String> typeLabel = GeneratedColumn<String>(
    'type_label',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _authorNameMeta = const VerificationMeta(
    'authorName',
  );
  @override
  late final GeneratedColumn<String> authorName = GeneratedColumn<String>(
    'author_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _authorIdMeta = const VerificationMeta(
    'authorId',
  );
  @override
  late final GeneratedColumn<String> authorId = GeneratedColumn<String>(
    'author_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdDateMsMeta = const VerificationMeta(
    'createdDateMs',
  );
  @override
  late final GeneratedColumn<int> createdDateMs = GeneratedColumn<int>(
    'created_date_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _replyCountMeta = const VerificationMeta(
    'replyCount',
  );
  @override
  late final GeneratedColumn<int> replyCount = GeneratedColumn<int>(
    'reply_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _viewCountMeta = const VerificationMeta(
    'viewCount',
  );
  @override
  late final GeneratedColumn<int> viewCount = GeneratedColumn<int>(
    'view_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _lastPostAtMsMeta = const VerificationMeta(
    'lastPostAtMs',
  );
  @override
  late final GeneratedColumn<int> lastPostAtMs = GeneratedColumn<int>(
    'last_post_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lastPosterNameMeta = const VerificationMeta(
    'lastPosterName',
  );
  @override
  late final GeneratedColumn<String> lastPosterName = GeneratedColumn<String>(
    'last_poster_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _isStickyMeta = const VerificationMeta(
    'isSticky',
  );
  @override
  late final GeneratedColumn<bool> isSticky = GeneratedColumn<bool>(
    'is_sticky',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_sticky" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _hasImageMeta = const VerificationMeta(
    'hasImage',
  );
  @override
  late final GeneratedColumn<bool> hasImage = GeneratedColumn<bool>(
    'has_image',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("has_image" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _isDigestMeta = const VerificationMeta(
    'isDigest',
  );
  @override
  late final GeneratedColumn<bool> isDigest = GeneratedColumn<bool>(
    'is_digest',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_digest" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _totalPagesMeta = const VerificationMeta(
    'totalPages',
  );
  @override
  late final GeneratedColumn<int> totalPages = GeneratedColumn<int>(
    'total_pages',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _listPageMeta = const VerificationMeta(
    'listPage',
  );
  @override
  late final GeneratedColumn<int> listPage = GeneratedColumn<int>(
    'list_page',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _listTotalPagesMeta = const VerificationMeta(
    'listTotalPages',
  );
  @override
  late final GeneratedColumn<int> listTotalPages = GeneratedColumn<int>(
    'list_total_pages',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _listFetchedAtMsMeta = const VerificationMeta(
    'listFetchedAtMs',
  );
  @override
  late final GeneratedColumn<int> listFetchedAtMs = GeneratedColumn<int>(
    'list_fetched_at_ms',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _fetchedAtMsMeta = const VerificationMeta(
    'fetchedAtMs',
  );
  @override
  late final GeneratedColumn<int> fetchedAtMs = GeneratedColumn<int>(
    'fetched_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    siteId,
    threadId,
    boardId,
    title,
    typeLabel,
    authorName,
    authorId,
    createdDateMs,
    replyCount,
    viewCount,
    lastPostAtMs,
    lastPosterName,
    isSticky,
    hasImage,
    isDigest,
    totalPages,
    listPage,
    listTotalPages,
    listFetchedAtMs,
    fetchedAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'thread_meta';
  @override
  VerificationContext validateIntegrity(
    Insertable<ThreadMetaRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('site_id')) {
      context.handle(
        _siteIdMeta,
        siteId.isAcceptableOrUnknown(data['site_id']!, _siteIdMeta),
      );
    } else if (isInserting) {
      context.missing(_siteIdMeta);
    }
    if (data.containsKey('thread_id')) {
      context.handle(
        _threadIdMeta,
        threadId.isAcceptableOrUnknown(data['thread_id']!, _threadIdMeta),
      );
    } else if (isInserting) {
      context.missing(_threadIdMeta);
    }
    if (data.containsKey('board_id')) {
      context.handle(
        _boardIdMeta,
        boardId.isAcceptableOrUnknown(data['board_id']!, _boardIdMeta),
      );
    } else if (isInserting) {
      context.missing(_boardIdMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('type_label')) {
      context.handle(
        _typeLabelMeta,
        typeLabel.isAcceptableOrUnknown(data['type_label']!, _typeLabelMeta),
      );
    }
    if (data.containsKey('author_name')) {
      context.handle(
        _authorNameMeta,
        authorName.isAcceptableOrUnknown(data['author_name']!, _authorNameMeta),
      );
    } else if (isInserting) {
      context.missing(_authorNameMeta);
    }
    if (data.containsKey('author_id')) {
      context.handle(
        _authorIdMeta,
        authorId.isAcceptableOrUnknown(data['author_id']!, _authorIdMeta),
      );
    } else if (isInserting) {
      context.missing(_authorIdMeta);
    }
    if (data.containsKey('created_date_ms')) {
      context.handle(
        _createdDateMsMeta,
        createdDateMs.isAcceptableOrUnknown(
          data['created_date_ms']!,
          _createdDateMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_createdDateMsMeta);
    }
    if (data.containsKey('reply_count')) {
      context.handle(
        _replyCountMeta,
        replyCount.isAcceptableOrUnknown(data['reply_count']!, _replyCountMeta),
      );
    }
    if (data.containsKey('view_count')) {
      context.handle(
        _viewCountMeta,
        viewCount.isAcceptableOrUnknown(data['view_count']!, _viewCountMeta),
      );
    }
    if (data.containsKey('last_post_at_ms')) {
      context.handle(
        _lastPostAtMsMeta,
        lastPostAtMs.isAcceptableOrUnknown(
          data['last_post_at_ms']!,
          _lastPostAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_lastPostAtMsMeta);
    }
    if (data.containsKey('last_poster_name')) {
      context.handle(
        _lastPosterNameMeta,
        lastPosterName.isAcceptableOrUnknown(
          data['last_poster_name']!,
          _lastPosterNameMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_lastPosterNameMeta);
    }
    if (data.containsKey('is_sticky')) {
      context.handle(
        _isStickyMeta,
        isSticky.isAcceptableOrUnknown(data['is_sticky']!, _isStickyMeta),
      );
    }
    if (data.containsKey('has_image')) {
      context.handle(
        _hasImageMeta,
        hasImage.isAcceptableOrUnknown(data['has_image']!, _hasImageMeta),
      );
    }
    if (data.containsKey('is_digest')) {
      context.handle(
        _isDigestMeta,
        isDigest.isAcceptableOrUnknown(data['is_digest']!, _isDigestMeta),
      );
    }
    if (data.containsKey('total_pages')) {
      context.handle(
        _totalPagesMeta,
        totalPages.isAcceptableOrUnknown(data['total_pages']!, _totalPagesMeta),
      );
    }
    if (data.containsKey('list_page')) {
      context.handle(
        _listPageMeta,
        listPage.isAcceptableOrUnknown(data['list_page']!, _listPageMeta),
      );
    }
    if (data.containsKey('list_total_pages')) {
      context.handle(
        _listTotalPagesMeta,
        listTotalPages.isAcceptableOrUnknown(
          data['list_total_pages']!,
          _listTotalPagesMeta,
        ),
      );
    }
    if (data.containsKey('list_fetched_at_ms')) {
      context.handle(
        _listFetchedAtMsMeta,
        listFetchedAtMs.isAcceptableOrUnknown(
          data['list_fetched_at_ms']!,
          _listFetchedAtMsMeta,
        ),
      );
    }
    if (data.containsKey('fetched_at_ms')) {
      context.handle(
        _fetchedAtMsMeta,
        fetchedAtMs.isAcceptableOrUnknown(
          data['fetched_at_ms']!,
          _fetchedAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_fetchedAtMsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {siteId, threadId};
  @override
  ThreadMetaRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ThreadMetaRow(
      siteId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}site_id'],
      )!,
      threadId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}thread_id'],
      )!,
      boardId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}board_id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      typeLabel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}type_label'],
      ),
      authorName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}author_name'],
      )!,
      authorId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}author_id'],
      )!,
      createdDateMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_date_ms'],
      )!,
      replyCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}reply_count'],
      )!,
      viewCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}view_count'],
      )!,
      lastPostAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_post_at_ms'],
      )!,
      lastPosterName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_poster_name'],
      )!,
      isSticky: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_sticky'],
      )!,
      hasImage: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}has_image'],
      )!,
      isDigest: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_digest'],
      )!,
      totalPages: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}total_pages'],
      ),
      listPage: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}list_page'],
      ),
      listTotalPages: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}list_total_pages'],
      ),
      listFetchedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}list_fetched_at_ms'],
      ),
      fetchedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}fetched_at_ms'],
      )!,
    );
  }

  @override
  $ThreadMetaTableTable createAlias(String alias) {
    return $ThreadMetaTableTable(attachedDatabase, alias);
  }
}

class ThreadMetaRow extends DataClass implements Insertable<ThreadMetaRow> {
  final String siteId;
  final String threadId;
  final String boardId;
  final String title;
  final String? typeLabel;
  final String authorName;
  final String authorId;
  final int createdDateMs;
  final int replyCount;
  final int viewCount;
  final int lastPostAtMs;
  final String lastPosterName;
  final bool isSticky;
  final bool hasImage;
  final bool isDigest;
  final int? totalPages;
  final int? listPage;
  final int? listTotalPages;
  final int? listFetchedAtMs;
  final int fetchedAtMs;
  const ThreadMetaRow({
    required this.siteId,
    required this.threadId,
    required this.boardId,
    required this.title,
    this.typeLabel,
    required this.authorName,
    required this.authorId,
    required this.createdDateMs,
    required this.replyCount,
    required this.viewCount,
    required this.lastPostAtMs,
    required this.lastPosterName,
    required this.isSticky,
    required this.hasImage,
    required this.isDigest,
    this.totalPages,
    this.listPage,
    this.listTotalPages,
    this.listFetchedAtMs,
    required this.fetchedAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['site_id'] = Variable<String>(siteId);
    map['thread_id'] = Variable<String>(threadId);
    map['board_id'] = Variable<String>(boardId);
    map['title'] = Variable<String>(title);
    if (!nullToAbsent || typeLabel != null) {
      map['type_label'] = Variable<String>(typeLabel);
    }
    map['author_name'] = Variable<String>(authorName);
    map['author_id'] = Variable<String>(authorId);
    map['created_date_ms'] = Variable<int>(createdDateMs);
    map['reply_count'] = Variable<int>(replyCount);
    map['view_count'] = Variable<int>(viewCount);
    map['last_post_at_ms'] = Variable<int>(lastPostAtMs);
    map['last_poster_name'] = Variable<String>(lastPosterName);
    map['is_sticky'] = Variable<bool>(isSticky);
    map['has_image'] = Variable<bool>(hasImage);
    map['is_digest'] = Variable<bool>(isDigest);
    if (!nullToAbsent || totalPages != null) {
      map['total_pages'] = Variable<int>(totalPages);
    }
    if (!nullToAbsent || listPage != null) {
      map['list_page'] = Variable<int>(listPage);
    }
    if (!nullToAbsent || listTotalPages != null) {
      map['list_total_pages'] = Variable<int>(listTotalPages);
    }
    if (!nullToAbsent || listFetchedAtMs != null) {
      map['list_fetched_at_ms'] = Variable<int>(listFetchedAtMs);
    }
    map['fetched_at_ms'] = Variable<int>(fetchedAtMs);
    return map;
  }

  ThreadMetaTableCompanion toCompanion(bool nullToAbsent) {
    return ThreadMetaTableCompanion(
      siteId: Value(siteId),
      threadId: Value(threadId),
      boardId: Value(boardId),
      title: Value(title),
      typeLabel: typeLabel == null && nullToAbsent
          ? const Value.absent()
          : Value(typeLabel),
      authorName: Value(authorName),
      authorId: Value(authorId),
      createdDateMs: Value(createdDateMs),
      replyCount: Value(replyCount),
      viewCount: Value(viewCount),
      lastPostAtMs: Value(lastPostAtMs),
      lastPosterName: Value(lastPosterName),
      isSticky: Value(isSticky),
      hasImage: Value(hasImage),
      isDigest: Value(isDigest),
      totalPages: totalPages == null && nullToAbsent
          ? const Value.absent()
          : Value(totalPages),
      listPage: listPage == null && nullToAbsent
          ? const Value.absent()
          : Value(listPage),
      listTotalPages: listTotalPages == null && nullToAbsent
          ? const Value.absent()
          : Value(listTotalPages),
      listFetchedAtMs: listFetchedAtMs == null && nullToAbsent
          ? const Value.absent()
          : Value(listFetchedAtMs),
      fetchedAtMs: Value(fetchedAtMs),
    );
  }

  factory ThreadMetaRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ThreadMetaRow(
      siteId: serializer.fromJson<String>(json['siteId']),
      threadId: serializer.fromJson<String>(json['threadId']),
      boardId: serializer.fromJson<String>(json['boardId']),
      title: serializer.fromJson<String>(json['title']),
      typeLabel: serializer.fromJson<String?>(json['typeLabel']),
      authorName: serializer.fromJson<String>(json['authorName']),
      authorId: serializer.fromJson<String>(json['authorId']),
      createdDateMs: serializer.fromJson<int>(json['createdDateMs']),
      replyCount: serializer.fromJson<int>(json['replyCount']),
      viewCount: serializer.fromJson<int>(json['viewCount']),
      lastPostAtMs: serializer.fromJson<int>(json['lastPostAtMs']),
      lastPosterName: serializer.fromJson<String>(json['lastPosterName']),
      isSticky: serializer.fromJson<bool>(json['isSticky']),
      hasImage: serializer.fromJson<bool>(json['hasImage']),
      isDigest: serializer.fromJson<bool>(json['isDigest']),
      totalPages: serializer.fromJson<int?>(json['totalPages']),
      listPage: serializer.fromJson<int?>(json['listPage']),
      listTotalPages: serializer.fromJson<int?>(json['listTotalPages']),
      listFetchedAtMs: serializer.fromJson<int?>(json['listFetchedAtMs']),
      fetchedAtMs: serializer.fromJson<int>(json['fetchedAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'siteId': serializer.toJson<String>(siteId),
      'threadId': serializer.toJson<String>(threadId),
      'boardId': serializer.toJson<String>(boardId),
      'title': serializer.toJson<String>(title),
      'typeLabel': serializer.toJson<String?>(typeLabel),
      'authorName': serializer.toJson<String>(authorName),
      'authorId': serializer.toJson<String>(authorId),
      'createdDateMs': serializer.toJson<int>(createdDateMs),
      'replyCount': serializer.toJson<int>(replyCount),
      'viewCount': serializer.toJson<int>(viewCount),
      'lastPostAtMs': serializer.toJson<int>(lastPostAtMs),
      'lastPosterName': serializer.toJson<String>(lastPosterName),
      'isSticky': serializer.toJson<bool>(isSticky),
      'hasImage': serializer.toJson<bool>(hasImage),
      'isDigest': serializer.toJson<bool>(isDigest),
      'totalPages': serializer.toJson<int?>(totalPages),
      'listPage': serializer.toJson<int?>(listPage),
      'listTotalPages': serializer.toJson<int?>(listTotalPages),
      'listFetchedAtMs': serializer.toJson<int?>(listFetchedAtMs),
      'fetchedAtMs': serializer.toJson<int>(fetchedAtMs),
    };
  }

  ThreadMetaRow copyWith({
    String? siteId,
    String? threadId,
    String? boardId,
    String? title,
    Value<String?> typeLabel = const Value.absent(),
    String? authorName,
    String? authorId,
    int? createdDateMs,
    int? replyCount,
    int? viewCount,
    int? lastPostAtMs,
    String? lastPosterName,
    bool? isSticky,
    bool? hasImage,
    bool? isDigest,
    Value<int?> totalPages = const Value.absent(),
    Value<int?> listPage = const Value.absent(),
    Value<int?> listTotalPages = const Value.absent(),
    Value<int?> listFetchedAtMs = const Value.absent(),
    int? fetchedAtMs,
  }) => ThreadMetaRow(
    siteId: siteId ?? this.siteId,
    threadId: threadId ?? this.threadId,
    boardId: boardId ?? this.boardId,
    title: title ?? this.title,
    typeLabel: typeLabel.present ? typeLabel.value : this.typeLabel,
    authorName: authorName ?? this.authorName,
    authorId: authorId ?? this.authorId,
    createdDateMs: createdDateMs ?? this.createdDateMs,
    replyCount: replyCount ?? this.replyCount,
    viewCount: viewCount ?? this.viewCount,
    lastPostAtMs: lastPostAtMs ?? this.lastPostAtMs,
    lastPosterName: lastPosterName ?? this.lastPosterName,
    isSticky: isSticky ?? this.isSticky,
    hasImage: hasImage ?? this.hasImage,
    isDigest: isDigest ?? this.isDigest,
    totalPages: totalPages.present ? totalPages.value : this.totalPages,
    listPage: listPage.present ? listPage.value : this.listPage,
    listTotalPages: listTotalPages.present
        ? listTotalPages.value
        : this.listTotalPages,
    listFetchedAtMs: listFetchedAtMs.present
        ? listFetchedAtMs.value
        : this.listFetchedAtMs,
    fetchedAtMs: fetchedAtMs ?? this.fetchedAtMs,
  );
  ThreadMetaRow copyWithCompanion(ThreadMetaTableCompanion data) {
    return ThreadMetaRow(
      siteId: data.siteId.present ? data.siteId.value : this.siteId,
      threadId: data.threadId.present ? data.threadId.value : this.threadId,
      boardId: data.boardId.present ? data.boardId.value : this.boardId,
      title: data.title.present ? data.title.value : this.title,
      typeLabel: data.typeLabel.present ? data.typeLabel.value : this.typeLabel,
      authorName: data.authorName.present
          ? data.authorName.value
          : this.authorName,
      authorId: data.authorId.present ? data.authorId.value : this.authorId,
      createdDateMs: data.createdDateMs.present
          ? data.createdDateMs.value
          : this.createdDateMs,
      replyCount: data.replyCount.present
          ? data.replyCount.value
          : this.replyCount,
      viewCount: data.viewCount.present ? data.viewCount.value : this.viewCount,
      lastPostAtMs: data.lastPostAtMs.present
          ? data.lastPostAtMs.value
          : this.lastPostAtMs,
      lastPosterName: data.lastPosterName.present
          ? data.lastPosterName.value
          : this.lastPosterName,
      isSticky: data.isSticky.present ? data.isSticky.value : this.isSticky,
      hasImage: data.hasImage.present ? data.hasImage.value : this.hasImage,
      isDigest: data.isDigest.present ? data.isDigest.value : this.isDigest,
      totalPages: data.totalPages.present
          ? data.totalPages.value
          : this.totalPages,
      listPage: data.listPage.present ? data.listPage.value : this.listPage,
      listTotalPages: data.listTotalPages.present
          ? data.listTotalPages.value
          : this.listTotalPages,
      listFetchedAtMs: data.listFetchedAtMs.present
          ? data.listFetchedAtMs.value
          : this.listFetchedAtMs,
      fetchedAtMs: data.fetchedAtMs.present
          ? data.fetchedAtMs.value
          : this.fetchedAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ThreadMetaRow(')
          ..write('siteId: $siteId, ')
          ..write('threadId: $threadId, ')
          ..write('boardId: $boardId, ')
          ..write('title: $title, ')
          ..write('typeLabel: $typeLabel, ')
          ..write('authorName: $authorName, ')
          ..write('authorId: $authorId, ')
          ..write('createdDateMs: $createdDateMs, ')
          ..write('replyCount: $replyCount, ')
          ..write('viewCount: $viewCount, ')
          ..write('lastPostAtMs: $lastPostAtMs, ')
          ..write('lastPosterName: $lastPosterName, ')
          ..write('isSticky: $isSticky, ')
          ..write('hasImage: $hasImage, ')
          ..write('isDigest: $isDigest, ')
          ..write('totalPages: $totalPages, ')
          ..write('listPage: $listPage, ')
          ..write('listTotalPages: $listTotalPages, ')
          ..write('listFetchedAtMs: $listFetchedAtMs, ')
          ..write('fetchedAtMs: $fetchedAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    siteId,
    threadId,
    boardId,
    title,
    typeLabel,
    authorName,
    authorId,
    createdDateMs,
    replyCount,
    viewCount,
    lastPostAtMs,
    lastPosterName,
    isSticky,
    hasImage,
    isDigest,
    totalPages,
    listPage,
    listTotalPages,
    listFetchedAtMs,
    fetchedAtMs,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ThreadMetaRow &&
          other.siteId == this.siteId &&
          other.threadId == this.threadId &&
          other.boardId == this.boardId &&
          other.title == this.title &&
          other.typeLabel == this.typeLabel &&
          other.authorName == this.authorName &&
          other.authorId == this.authorId &&
          other.createdDateMs == this.createdDateMs &&
          other.replyCount == this.replyCount &&
          other.viewCount == this.viewCount &&
          other.lastPostAtMs == this.lastPostAtMs &&
          other.lastPosterName == this.lastPosterName &&
          other.isSticky == this.isSticky &&
          other.hasImage == this.hasImage &&
          other.isDigest == this.isDigest &&
          other.totalPages == this.totalPages &&
          other.listPage == this.listPage &&
          other.listTotalPages == this.listTotalPages &&
          other.listFetchedAtMs == this.listFetchedAtMs &&
          other.fetchedAtMs == this.fetchedAtMs);
}

class ThreadMetaTableCompanion extends UpdateCompanion<ThreadMetaRow> {
  final Value<String> siteId;
  final Value<String> threadId;
  final Value<String> boardId;
  final Value<String> title;
  final Value<String?> typeLabel;
  final Value<String> authorName;
  final Value<String> authorId;
  final Value<int> createdDateMs;
  final Value<int> replyCount;
  final Value<int> viewCount;
  final Value<int> lastPostAtMs;
  final Value<String> lastPosterName;
  final Value<bool> isSticky;
  final Value<bool> hasImage;
  final Value<bool> isDigest;
  final Value<int?> totalPages;
  final Value<int?> listPage;
  final Value<int?> listTotalPages;
  final Value<int?> listFetchedAtMs;
  final Value<int> fetchedAtMs;
  final Value<int> rowid;
  const ThreadMetaTableCompanion({
    this.siteId = const Value.absent(),
    this.threadId = const Value.absent(),
    this.boardId = const Value.absent(),
    this.title = const Value.absent(),
    this.typeLabel = const Value.absent(),
    this.authorName = const Value.absent(),
    this.authorId = const Value.absent(),
    this.createdDateMs = const Value.absent(),
    this.replyCount = const Value.absent(),
    this.viewCount = const Value.absent(),
    this.lastPostAtMs = const Value.absent(),
    this.lastPosterName = const Value.absent(),
    this.isSticky = const Value.absent(),
    this.hasImage = const Value.absent(),
    this.isDigest = const Value.absent(),
    this.totalPages = const Value.absent(),
    this.listPage = const Value.absent(),
    this.listTotalPages = const Value.absent(),
    this.listFetchedAtMs = const Value.absent(),
    this.fetchedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ThreadMetaTableCompanion.insert({
    required String siteId,
    required String threadId,
    required String boardId,
    required String title,
    this.typeLabel = const Value.absent(),
    required String authorName,
    required String authorId,
    required int createdDateMs,
    this.replyCount = const Value.absent(),
    this.viewCount = const Value.absent(),
    required int lastPostAtMs,
    required String lastPosterName,
    this.isSticky = const Value.absent(),
    this.hasImage = const Value.absent(),
    this.isDigest = const Value.absent(),
    this.totalPages = const Value.absent(),
    this.listPage = const Value.absent(),
    this.listTotalPages = const Value.absent(),
    this.listFetchedAtMs = const Value.absent(),
    required int fetchedAtMs,
    this.rowid = const Value.absent(),
  }) : siteId = Value(siteId),
       threadId = Value(threadId),
       boardId = Value(boardId),
       title = Value(title),
       authorName = Value(authorName),
       authorId = Value(authorId),
       createdDateMs = Value(createdDateMs),
       lastPostAtMs = Value(lastPostAtMs),
       lastPosterName = Value(lastPosterName),
       fetchedAtMs = Value(fetchedAtMs);
  static Insertable<ThreadMetaRow> custom({
    Expression<String>? siteId,
    Expression<String>? threadId,
    Expression<String>? boardId,
    Expression<String>? title,
    Expression<String>? typeLabel,
    Expression<String>? authorName,
    Expression<String>? authorId,
    Expression<int>? createdDateMs,
    Expression<int>? replyCount,
    Expression<int>? viewCount,
    Expression<int>? lastPostAtMs,
    Expression<String>? lastPosterName,
    Expression<bool>? isSticky,
    Expression<bool>? hasImage,
    Expression<bool>? isDigest,
    Expression<int>? totalPages,
    Expression<int>? listPage,
    Expression<int>? listTotalPages,
    Expression<int>? listFetchedAtMs,
    Expression<int>? fetchedAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (siteId != null) 'site_id': siteId,
      if (threadId != null) 'thread_id': threadId,
      if (boardId != null) 'board_id': boardId,
      if (title != null) 'title': title,
      if (typeLabel != null) 'type_label': typeLabel,
      if (authorName != null) 'author_name': authorName,
      if (authorId != null) 'author_id': authorId,
      if (createdDateMs != null) 'created_date_ms': createdDateMs,
      if (replyCount != null) 'reply_count': replyCount,
      if (viewCount != null) 'view_count': viewCount,
      if (lastPostAtMs != null) 'last_post_at_ms': lastPostAtMs,
      if (lastPosterName != null) 'last_poster_name': lastPosterName,
      if (isSticky != null) 'is_sticky': isSticky,
      if (hasImage != null) 'has_image': hasImage,
      if (isDigest != null) 'is_digest': isDigest,
      if (totalPages != null) 'total_pages': totalPages,
      if (listPage != null) 'list_page': listPage,
      if (listTotalPages != null) 'list_total_pages': listTotalPages,
      if (listFetchedAtMs != null) 'list_fetched_at_ms': listFetchedAtMs,
      if (fetchedAtMs != null) 'fetched_at_ms': fetchedAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ThreadMetaTableCompanion copyWith({
    Value<String>? siteId,
    Value<String>? threadId,
    Value<String>? boardId,
    Value<String>? title,
    Value<String?>? typeLabel,
    Value<String>? authorName,
    Value<String>? authorId,
    Value<int>? createdDateMs,
    Value<int>? replyCount,
    Value<int>? viewCount,
    Value<int>? lastPostAtMs,
    Value<String>? lastPosterName,
    Value<bool>? isSticky,
    Value<bool>? hasImage,
    Value<bool>? isDigest,
    Value<int?>? totalPages,
    Value<int?>? listPage,
    Value<int?>? listTotalPages,
    Value<int?>? listFetchedAtMs,
    Value<int>? fetchedAtMs,
    Value<int>? rowid,
  }) {
    return ThreadMetaTableCompanion(
      siteId: siteId ?? this.siteId,
      threadId: threadId ?? this.threadId,
      boardId: boardId ?? this.boardId,
      title: title ?? this.title,
      typeLabel: typeLabel ?? this.typeLabel,
      authorName: authorName ?? this.authorName,
      authorId: authorId ?? this.authorId,
      createdDateMs: createdDateMs ?? this.createdDateMs,
      replyCount: replyCount ?? this.replyCount,
      viewCount: viewCount ?? this.viewCount,
      lastPostAtMs: lastPostAtMs ?? this.lastPostAtMs,
      lastPosterName: lastPosterName ?? this.lastPosterName,
      isSticky: isSticky ?? this.isSticky,
      hasImage: hasImage ?? this.hasImage,
      isDigest: isDigest ?? this.isDigest,
      totalPages: totalPages ?? this.totalPages,
      listPage: listPage ?? this.listPage,
      listTotalPages: listTotalPages ?? this.listTotalPages,
      listFetchedAtMs: listFetchedAtMs ?? this.listFetchedAtMs,
      fetchedAtMs: fetchedAtMs ?? this.fetchedAtMs,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (siteId.present) {
      map['site_id'] = Variable<String>(siteId.value);
    }
    if (threadId.present) {
      map['thread_id'] = Variable<String>(threadId.value);
    }
    if (boardId.present) {
      map['board_id'] = Variable<String>(boardId.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (typeLabel.present) {
      map['type_label'] = Variable<String>(typeLabel.value);
    }
    if (authorName.present) {
      map['author_name'] = Variable<String>(authorName.value);
    }
    if (authorId.present) {
      map['author_id'] = Variable<String>(authorId.value);
    }
    if (createdDateMs.present) {
      map['created_date_ms'] = Variable<int>(createdDateMs.value);
    }
    if (replyCount.present) {
      map['reply_count'] = Variable<int>(replyCount.value);
    }
    if (viewCount.present) {
      map['view_count'] = Variable<int>(viewCount.value);
    }
    if (lastPostAtMs.present) {
      map['last_post_at_ms'] = Variable<int>(lastPostAtMs.value);
    }
    if (lastPosterName.present) {
      map['last_poster_name'] = Variable<String>(lastPosterName.value);
    }
    if (isSticky.present) {
      map['is_sticky'] = Variable<bool>(isSticky.value);
    }
    if (hasImage.present) {
      map['has_image'] = Variable<bool>(hasImage.value);
    }
    if (isDigest.present) {
      map['is_digest'] = Variable<bool>(isDigest.value);
    }
    if (totalPages.present) {
      map['total_pages'] = Variable<int>(totalPages.value);
    }
    if (listPage.present) {
      map['list_page'] = Variable<int>(listPage.value);
    }
    if (listTotalPages.present) {
      map['list_total_pages'] = Variable<int>(listTotalPages.value);
    }
    if (listFetchedAtMs.present) {
      map['list_fetched_at_ms'] = Variable<int>(listFetchedAtMs.value);
    }
    if (fetchedAtMs.present) {
      map['fetched_at_ms'] = Variable<int>(fetchedAtMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ThreadMetaTableCompanion(')
          ..write('siteId: $siteId, ')
          ..write('threadId: $threadId, ')
          ..write('boardId: $boardId, ')
          ..write('title: $title, ')
          ..write('typeLabel: $typeLabel, ')
          ..write('authorName: $authorName, ')
          ..write('authorId: $authorId, ')
          ..write('createdDateMs: $createdDateMs, ')
          ..write('replyCount: $replyCount, ')
          ..write('viewCount: $viewCount, ')
          ..write('lastPostAtMs: $lastPostAtMs, ')
          ..write('lastPosterName: $lastPosterName, ')
          ..write('isSticky: $isSticky, ')
          ..write('hasImage: $hasImage, ')
          ..write('isDigest: $isDigest, ')
          ..write('totalPages: $totalPages, ')
          ..write('listPage: $listPage, ')
          ..write('listTotalPages: $listTotalPages, ')
          ..write('listFetchedAtMs: $listFetchedAtMs, ')
          ..write('fetchedAtMs: $fetchedAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ThreadStatSnapshotTableTable extends ThreadStatSnapshotTable
    with TableInfo<$ThreadStatSnapshotTableTable, ThreadStatSnapshotRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ThreadStatSnapshotTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _siteIdMeta = const VerificationMeta('siteId');
  @override
  late final GeneratedColumn<String> siteId = GeneratedColumn<String>(
    'site_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _threadIdMeta = const VerificationMeta(
    'threadId',
  );
  @override
  late final GeneratedColumn<String> threadId = GeneratedColumn<String>(
    'thread_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _tsMsMeta = const VerificationMeta('tsMs');
  @override
  late final GeneratedColumn<int> tsMs = GeneratedColumn<int>(
    'ts_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _replyCountMeta = const VerificationMeta(
    'replyCount',
  );
  @override
  late final GeneratedColumn<int> replyCount = GeneratedColumn<int>(
    'reply_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _viewCountMeta = const VerificationMeta(
    'viewCount',
  );
  @override
  late final GeneratedColumn<int> viewCount = GeneratedColumn<int>(
    'view_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    siteId,
    threadId,
    tsMs,
    replyCount,
    viewCount,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'thread_stat_snapshot';
  @override
  VerificationContext validateIntegrity(
    Insertable<ThreadStatSnapshotRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('site_id')) {
      context.handle(
        _siteIdMeta,
        siteId.isAcceptableOrUnknown(data['site_id']!, _siteIdMeta),
      );
    } else if (isInserting) {
      context.missing(_siteIdMeta);
    }
    if (data.containsKey('thread_id')) {
      context.handle(
        _threadIdMeta,
        threadId.isAcceptableOrUnknown(data['thread_id']!, _threadIdMeta),
      );
    } else if (isInserting) {
      context.missing(_threadIdMeta);
    }
    if (data.containsKey('ts_ms')) {
      context.handle(
        _tsMsMeta,
        tsMs.isAcceptableOrUnknown(data['ts_ms']!, _tsMsMeta),
      );
    } else if (isInserting) {
      context.missing(_tsMsMeta);
    }
    if (data.containsKey('reply_count')) {
      context.handle(
        _replyCountMeta,
        replyCount.isAcceptableOrUnknown(data['reply_count']!, _replyCountMeta),
      );
    } else if (isInserting) {
      context.missing(_replyCountMeta);
    }
    if (data.containsKey('view_count')) {
      context.handle(
        _viewCountMeta,
        viewCount.isAcceptableOrUnknown(data['view_count']!, _viewCountMeta),
      );
    } else if (isInserting) {
      context.missing(_viewCountMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {siteId, threadId, tsMs};
  @override
  ThreadStatSnapshotRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ThreadStatSnapshotRow(
      siteId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}site_id'],
      )!,
      threadId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}thread_id'],
      )!,
      tsMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}ts_ms'],
      )!,
      replyCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}reply_count'],
      )!,
      viewCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}view_count'],
      )!,
    );
  }

  @override
  $ThreadStatSnapshotTableTable createAlias(String alias) {
    return $ThreadStatSnapshotTableTable(attachedDatabase, alias);
  }
}

class ThreadStatSnapshotRow extends DataClass
    implements Insertable<ThreadStatSnapshotRow> {
  final String siteId;
  final String threadId;
  final int tsMs;
  final int replyCount;
  final int viewCount;
  const ThreadStatSnapshotRow({
    required this.siteId,
    required this.threadId,
    required this.tsMs,
    required this.replyCount,
    required this.viewCount,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['site_id'] = Variable<String>(siteId);
    map['thread_id'] = Variable<String>(threadId);
    map['ts_ms'] = Variable<int>(tsMs);
    map['reply_count'] = Variable<int>(replyCount);
    map['view_count'] = Variable<int>(viewCount);
    return map;
  }

  ThreadStatSnapshotTableCompanion toCompanion(bool nullToAbsent) {
    return ThreadStatSnapshotTableCompanion(
      siteId: Value(siteId),
      threadId: Value(threadId),
      tsMs: Value(tsMs),
      replyCount: Value(replyCount),
      viewCount: Value(viewCount),
    );
  }

  factory ThreadStatSnapshotRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ThreadStatSnapshotRow(
      siteId: serializer.fromJson<String>(json['siteId']),
      threadId: serializer.fromJson<String>(json['threadId']),
      tsMs: serializer.fromJson<int>(json['tsMs']),
      replyCount: serializer.fromJson<int>(json['replyCount']),
      viewCount: serializer.fromJson<int>(json['viewCount']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'siteId': serializer.toJson<String>(siteId),
      'threadId': serializer.toJson<String>(threadId),
      'tsMs': serializer.toJson<int>(tsMs),
      'replyCount': serializer.toJson<int>(replyCount),
      'viewCount': serializer.toJson<int>(viewCount),
    };
  }

  ThreadStatSnapshotRow copyWith({
    String? siteId,
    String? threadId,
    int? tsMs,
    int? replyCount,
    int? viewCount,
  }) => ThreadStatSnapshotRow(
    siteId: siteId ?? this.siteId,
    threadId: threadId ?? this.threadId,
    tsMs: tsMs ?? this.tsMs,
    replyCount: replyCount ?? this.replyCount,
    viewCount: viewCount ?? this.viewCount,
  );
  ThreadStatSnapshotRow copyWithCompanion(
    ThreadStatSnapshotTableCompanion data,
  ) {
    return ThreadStatSnapshotRow(
      siteId: data.siteId.present ? data.siteId.value : this.siteId,
      threadId: data.threadId.present ? data.threadId.value : this.threadId,
      tsMs: data.tsMs.present ? data.tsMs.value : this.tsMs,
      replyCount: data.replyCount.present
          ? data.replyCount.value
          : this.replyCount,
      viewCount: data.viewCount.present ? data.viewCount.value : this.viewCount,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ThreadStatSnapshotRow(')
          ..write('siteId: $siteId, ')
          ..write('threadId: $threadId, ')
          ..write('tsMs: $tsMs, ')
          ..write('replyCount: $replyCount, ')
          ..write('viewCount: $viewCount')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(siteId, threadId, tsMs, replyCount, viewCount);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ThreadStatSnapshotRow &&
          other.siteId == this.siteId &&
          other.threadId == this.threadId &&
          other.tsMs == this.tsMs &&
          other.replyCount == this.replyCount &&
          other.viewCount == this.viewCount);
}

class ThreadStatSnapshotTableCompanion
    extends UpdateCompanion<ThreadStatSnapshotRow> {
  final Value<String> siteId;
  final Value<String> threadId;
  final Value<int> tsMs;
  final Value<int> replyCount;
  final Value<int> viewCount;
  final Value<int> rowid;
  const ThreadStatSnapshotTableCompanion({
    this.siteId = const Value.absent(),
    this.threadId = const Value.absent(),
    this.tsMs = const Value.absent(),
    this.replyCount = const Value.absent(),
    this.viewCount = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ThreadStatSnapshotTableCompanion.insert({
    required String siteId,
    required String threadId,
    required int tsMs,
    required int replyCount,
    required int viewCount,
    this.rowid = const Value.absent(),
  }) : siteId = Value(siteId),
       threadId = Value(threadId),
       tsMs = Value(tsMs),
       replyCount = Value(replyCount),
       viewCount = Value(viewCount);
  static Insertable<ThreadStatSnapshotRow> custom({
    Expression<String>? siteId,
    Expression<String>? threadId,
    Expression<int>? tsMs,
    Expression<int>? replyCount,
    Expression<int>? viewCount,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (siteId != null) 'site_id': siteId,
      if (threadId != null) 'thread_id': threadId,
      if (tsMs != null) 'ts_ms': tsMs,
      if (replyCount != null) 'reply_count': replyCount,
      if (viewCount != null) 'view_count': viewCount,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ThreadStatSnapshotTableCompanion copyWith({
    Value<String>? siteId,
    Value<String>? threadId,
    Value<int>? tsMs,
    Value<int>? replyCount,
    Value<int>? viewCount,
    Value<int>? rowid,
  }) {
    return ThreadStatSnapshotTableCompanion(
      siteId: siteId ?? this.siteId,
      threadId: threadId ?? this.threadId,
      tsMs: tsMs ?? this.tsMs,
      replyCount: replyCount ?? this.replyCount,
      viewCount: viewCount ?? this.viewCount,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (siteId.present) {
      map['site_id'] = Variable<String>(siteId.value);
    }
    if (threadId.present) {
      map['thread_id'] = Variable<String>(threadId.value);
    }
    if (tsMs.present) {
      map['ts_ms'] = Variable<int>(tsMs.value);
    }
    if (replyCount.present) {
      map['reply_count'] = Variable<int>(replyCount.value);
    }
    if (viewCount.present) {
      map['view_count'] = Variable<int>(viewCount.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ThreadStatSnapshotTableCompanion(')
          ..write('siteId: $siteId, ')
          ..write('threadId: $threadId, ')
          ..write('tsMs: $tsMs, ')
          ..write('replyCount: $replyCount, ')
          ..write('viewCount: $viewCount, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ReadStateTableTable extends ReadStateTable
    with TableInfo<$ReadStateTableTable, ReadStateRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ReadStateTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _siteIdMeta = const VerificationMeta('siteId');
  @override
  late final GeneratedColumn<String> siteId = GeneratedColumn<String>(
    'site_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _threadIdMeta = const VerificationMeta(
    'threadId',
  );
  @override
  late final GeneratedColumn<String> threadId = GeneratedColumn<String>(
    'thread_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lastReadPostIdMeta = const VerificationMeta(
    'lastReadPostId',
  );
  @override
  late final GeneratedColumn<String> lastReadPostId = GeneratedColumn<String>(
    'last_read_post_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastReadSortKeyMeta = const VerificationMeta(
    'lastReadSortKey',
  );
  @override
  late final GeneratedColumn<int> lastReadSortKey = GeneratedColumn<int>(
    'last_read_sort_key',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastOpenedAtMsMeta = const VerificationMeta(
    'lastOpenedAtMs',
  );
  @override
  late final GeneratedColumn<int> lastOpenedAtMs = GeneratedColumn<int>(
    'last_opened_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lastReadReplyCountMeta =
      const VerificationMeta('lastReadReplyCount');
  @override
  late final GeneratedColumn<int> lastReadReplyCount = GeneratedColumn<int>(
    'last_read_reply_count',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    siteId,
    threadId,
    lastReadPostId,
    lastReadSortKey,
    lastOpenedAtMs,
    lastReadReplyCount,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'read_state';
  @override
  VerificationContext validateIntegrity(
    Insertable<ReadStateRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('site_id')) {
      context.handle(
        _siteIdMeta,
        siteId.isAcceptableOrUnknown(data['site_id']!, _siteIdMeta),
      );
    } else if (isInserting) {
      context.missing(_siteIdMeta);
    }
    if (data.containsKey('thread_id')) {
      context.handle(
        _threadIdMeta,
        threadId.isAcceptableOrUnknown(data['thread_id']!, _threadIdMeta),
      );
    } else if (isInserting) {
      context.missing(_threadIdMeta);
    }
    if (data.containsKey('last_read_post_id')) {
      context.handle(
        _lastReadPostIdMeta,
        lastReadPostId.isAcceptableOrUnknown(
          data['last_read_post_id']!,
          _lastReadPostIdMeta,
        ),
      );
    }
    if (data.containsKey('last_read_sort_key')) {
      context.handle(
        _lastReadSortKeyMeta,
        lastReadSortKey.isAcceptableOrUnknown(
          data['last_read_sort_key']!,
          _lastReadSortKeyMeta,
        ),
      );
    }
    if (data.containsKey('last_opened_at_ms')) {
      context.handle(
        _lastOpenedAtMsMeta,
        lastOpenedAtMs.isAcceptableOrUnknown(
          data['last_opened_at_ms']!,
          _lastOpenedAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_lastOpenedAtMsMeta);
    }
    if (data.containsKey('last_read_reply_count')) {
      context.handle(
        _lastReadReplyCountMeta,
        lastReadReplyCount.isAcceptableOrUnknown(
          data['last_read_reply_count']!,
          _lastReadReplyCountMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {siteId, threadId};
  @override
  ReadStateRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ReadStateRow(
      siteId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}site_id'],
      )!,
      threadId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}thread_id'],
      )!,
      lastReadPostId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_read_post_id'],
      ),
      lastReadSortKey: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_read_sort_key'],
      ),
      lastOpenedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_opened_at_ms'],
      )!,
      lastReadReplyCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_read_reply_count'],
      ),
    );
  }

  @override
  $ReadStateTableTable createAlias(String alias) {
    return $ReadStateTableTable(attachedDatabase, alias);
  }
}

class ReadStateRow extends DataClass implements Insertable<ReadStateRow> {
  final String siteId;
  final String threadId;
  final String? lastReadPostId;
  final int? lastReadSortKey;
  final int lastOpenedAtMs;
  final int? lastReadReplyCount;
  const ReadStateRow({
    required this.siteId,
    required this.threadId,
    this.lastReadPostId,
    this.lastReadSortKey,
    required this.lastOpenedAtMs,
    this.lastReadReplyCount,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['site_id'] = Variable<String>(siteId);
    map['thread_id'] = Variable<String>(threadId);
    if (!nullToAbsent || lastReadPostId != null) {
      map['last_read_post_id'] = Variable<String>(lastReadPostId);
    }
    if (!nullToAbsent || lastReadSortKey != null) {
      map['last_read_sort_key'] = Variable<int>(lastReadSortKey);
    }
    map['last_opened_at_ms'] = Variable<int>(lastOpenedAtMs);
    if (!nullToAbsent || lastReadReplyCount != null) {
      map['last_read_reply_count'] = Variable<int>(lastReadReplyCount);
    }
    return map;
  }

  ReadStateTableCompanion toCompanion(bool nullToAbsent) {
    return ReadStateTableCompanion(
      siteId: Value(siteId),
      threadId: Value(threadId),
      lastReadPostId: lastReadPostId == null && nullToAbsent
          ? const Value.absent()
          : Value(lastReadPostId),
      lastReadSortKey: lastReadSortKey == null && nullToAbsent
          ? const Value.absent()
          : Value(lastReadSortKey),
      lastOpenedAtMs: Value(lastOpenedAtMs),
      lastReadReplyCount: lastReadReplyCount == null && nullToAbsent
          ? const Value.absent()
          : Value(lastReadReplyCount),
    );
  }

  factory ReadStateRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ReadStateRow(
      siteId: serializer.fromJson<String>(json['siteId']),
      threadId: serializer.fromJson<String>(json['threadId']),
      lastReadPostId: serializer.fromJson<String?>(json['lastReadPostId']),
      lastReadSortKey: serializer.fromJson<int?>(json['lastReadSortKey']),
      lastOpenedAtMs: serializer.fromJson<int>(json['lastOpenedAtMs']),
      lastReadReplyCount: serializer.fromJson<int?>(json['lastReadReplyCount']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'siteId': serializer.toJson<String>(siteId),
      'threadId': serializer.toJson<String>(threadId),
      'lastReadPostId': serializer.toJson<String?>(lastReadPostId),
      'lastReadSortKey': serializer.toJson<int?>(lastReadSortKey),
      'lastOpenedAtMs': serializer.toJson<int>(lastOpenedAtMs),
      'lastReadReplyCount': serializer.toJson<int?>(lastReadReplyCount),
    };
  }

  ReadStateRow copyWith({
    String? siteId,
    String? threadId,
    Value<String?> lastReadPostId = const Value.absent(),
    Value<int?> lastReadSortKey = const Value.absent(),
    int? lastOpenedAtMs,
    Value<int?> lastReadReplyCount = const Value.absent(),
  }) => ReadStateRow(
    siteId: siteId ?? this.siteId,
    threadId: threadId ?? this.threadId,
    lastReadPostId: lastReadPostId.present
        ? lastReadPostId.value
        : this.lastReadPostId,
    lastReadSortKey: lastReadSortKey.present
        ? lastReadSortKey.value
        : this.lastReadSortKey,
    lastOpenedAtMs: lastOpenedAtMs ?? this.lastOpenedAtMs,
    lastReadReplyCount: lastReadReplyCount.present
        ? lastReadReplyCount.value
        : this.lastReadReplyCount,
  );
  ReadStateRow copyWithCompanion(ReadStateTableCompanion data) {
    return ReadStateRow(
      siteId: data.siteId.present ? data.siteId.value : this.siteId,
      threadId: data.threadId.present ? data.threadId.value : this.threadId,
      lastReadPostId: data.lastReadPostId.present
          ? data.lastReadPostId.value
          : this.lastReadPostId,
      lastReadSortKey: data.lastReadSortKey.present
          ? data.lastReadSortKey.value
          : this.lastReadSortKey,
      lastOpenedAtMs: data.lastOpenedAtMs.present
          ? data.lastOpenedAtMs.value
          : this.lastOpenedAtMs,
      lastReadReplyCount: data.lastReadReplyCount.present
          ? data.lastReadReplyCount.value
          : this.lastReadReplyCount,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ReadStateRow(')
          ..write('siteId: $siteId, ')
          ..write('threadId: $threadId, ')
          ..write('lastReadPostId: $lastReadPostId, ')
          ..write('lastReadSortKey: $lastReadSortKey, ')
          ..write('lastOpenedAtMs: $lastOpenedAtMs, ')
          ..write('lastReadReplyCount: $lastReadReplyCount')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    siteId,
    threadId,
    lastReadPostId,
    lastReadSortKey,
    lastOpenedAtMs,
    lastReadReplyCount,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ReadStateRow &&
          other.siteId == this.siteId &&
          other.threadId == this.threadId &&
          other.lastReadPostId == this.lastReadPostId &&
          other.lastReadSortKey == this.lastReadSortKey &&
          other.lastOpenedAtMs == this.lastOpenedAtMs &&
          other.lastReadReplyCount == this.lastReadReplyCount);
}

class ReadStateTableCompanion extends UpdateCompanion<ReadStateRow> {
  final Value<String> siteId;
  final Value<String> threadId;
  final Value<String?> lastReadPostId;
  final Value<int?> lastReadSortKey;
  final Value<int> lastOpenedAtMs;
  final Value<int?> lastReadReplyCount;
  final Value<int> rowid;
  const ReadStateTableCompanion({
    this.siteId = const Value.absent(),
    this.threadId = const Value.absent(),
    this.lastReadPostId = const Value.absent(),
    this.lastReadSortKey = const Value.absent(),
    this.lastOpenedAtMs = const Value.absent(),
    this.lastReadReplyCount = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ReadStateTableCompanion.insert({
    required String siteId,
    required String threadId,
    this.lastReadPostId = const Value.absent(),
    this.lastReadSortKey = const Value.absent(),
    required int lastOpenedAtMs,
    this.lastReadReplyCount = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : siteId = Value(siteId),
       threadId = Value(threadId),
       lastOpenedAtMs = Value(lastOpenedAtMs);
  static Insertable<ReadStateRow> custom({
    Expression<String>? siteId,
    Expression<String>? threadId,
    Expression<String>? lastReadPostId,
    Expression<int>? lastReadSortKey,
    Expression<int>? lastOpenedAtMs,
    Expression<int>? lastReadReplyCount,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (siteId != null) 'site_id': siteId,
      if (threadId != null) 'thread_id': threadId,
      if (lastReadPostId != null) 'last_read_post_id': lastReadPostId,
      if (lastReadSortKey != null) 'last_read_sort_key': lastReadSortKey,
      if (lastOpenedAtMs != null) 'last_opened_at_ms': lastOpenedAtMs,
      if (lastReadReplyCount != null)
        'last_read_reply_count': lastReadReplyCount,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ReadStateTableCompanion copyWith({
    Value<String>? siteId,
    Value<String>? threadId,
    Value<String?>? lastReadPostId,
    Value<int?>? lastReadSortKey,
    Value<int>? lastOpenedAtMs,
    Value<int?>? lastReadReplyCount,
    Value<int>? rowid,
  }) {
    return ReadStateTableCompanion(
      siteId: siteId ?? this.siteId,
      threadId: threadId ?? this.threadId,
      lastReadPostId: lastReadPostId ?? this.lastReadPostId,
      lastReadSortKey: lastReadSortKey ?? this.lastReadSortKey,
      lastOpenedAtMs: lastOpenedAtMs ?? this.lastOpenedAtMs,
      lastReadReplyCount: lastReadReplyCount ?? this.lastReadReplyCount,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (siteId.present) {
      map['site_id'] = Variable<String>(siteId.value);
    }
    if (threadId.present) {
      map['thread_id'] = Variable<String>(threadId.value);
    }
    if (lastReadPostId.present) {
      map['last_read_post_id'] = Variable<String>(lastReadPostId.value);
    }
    if (lastReadSortKey.present) {
      map['last_read_sort_key'] = Variable<int>(lastReadSortKey.value);
    }
    if (lastOpenedAtMs.present) {
      map['last_opened_at_ms'] = Variable<int>(lastOpenedAtMs.value);
    }
    if (lastReadReplyCount.present) {
      map['last_read_reply_count'] = Variable<int>(lastReadReplyCount.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ReadStateTableCompanion(')
          ..write('siteId: $siteId, ')
          ..write('threadId: $threadId, ')
          ..write('lastReadPostId: $lastReadPostId, ')
          ..write('lastReadSortKey: $lastReadSortKey, ')
          ..write('lastOpenedAtMs: $lastOpenedAtMs, ')
          ..write('lastReadReplyCount: $lastReadReplyCount, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AiSummaryTableTable extends AiSummaryTable
    with TableInfo<$AiSummaryTableTable, AiSummaryRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AiSummaryTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _siteIdMeta = const VerificationMeta('siteId');
  @override
  late final GeneratedColumn<String> siteId = GeneratedColumn<String>(
    'site_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _threadIdMeta = const VerificationMeta(
    'threadId',
  );
  @override
  late final GeneratedColumn<String> threadId = GeneratedColumn<String>(
    'thread_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _coveredUntilSortKeyMeta =
      const VerificationMeta('coveredUntilSortKey');
  @override
  late final GeneratedColumn<int> coveredUntilSortKey = GeneratedColumn<int>(
    'covered_until_sort_key',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _coveredPostCountMeta = const VerificationMeta(
    'coveredPostCount',
  );
  @override
  late final GeneratedColumn<int> coveredPostCount = GeneratedColumn<int>(
    'covered_post_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _summaryMdMeta = const VerificationMeta(
    'summaryMd',
  );
  @override
  late final GeneratedColumn<String> summaryMd = GeneratedColumn<String>(
    'summary_md',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _postIdsBySequenceJsonMeta =
      const VerificationMeta('postIdsBySequenceJson');
  @override
  late final GeneratedColumn<String> postIdsBySequenceJson =
      GeneratedColumn<String>(
        'post_ids_by_sequence_json',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _modeMeta = const VerificationMeta('mode');
  @override
  late final GeneratedColumn<String> mode = GeneratedColumn<String>(
    'mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('standard'),
  );
  static const VerificationMeta _modelMeta = const VerificationMeta('model');
  @override
  late final GeneratedColumn<String> model = GeneratedColumn<String>(
    'model',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _promptVersionMeta = const VerificationMeta(
    'promptVersion',
  );
  @override
  late final GeneratedColumn<int> promptVersion = GeneratedColumn<int>(
    'prompt_version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMsMeta = const VerificationMeta(
    'createdAtMs',
  );
  @override
  late final GeneratedColumn<int> createdAtMs = GeneratedColumn<int>(
    'created_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    siteId,
    threadId,
    coveredUntilSortKey,
    coveredPostCount,
    summaryMd,
    postIdsBySequenceJson,
    mode,
    model,
    promptVersion,
    createdAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'ai_summary';
  @override
  VerificationContext validateIntegrity(
    Insertable<AiSummaryRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('site_id')) {
      context.handle(
        _siteIdMeta,
        siteId.isAcceptableOrUnknown(data['site_id']!, _siteIdMeta),
      );
    } else if (isInserting) {
      context.missing(_siteIdMeta);
    }
    if (data.containsKey('thread_id')) {
      context.handle(
        _threadIdMeta,
        threadId.isAcceptableOrUnknown(data['thread_id']!, _threadIdMeta),
      );
    } else if (isInserting) {
      context.missing(_threadIdMeta);
    }
    if (data.containsKey('covered_until_sort_key')) {
      context.handle(
        _coveredUntilSortKeyMeta,
        coveredUntilSortKey.isAcceptableOrUnknown(
          data['covered_until_sort_key']!,
          _coveredUntilSortKeyMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_coveredUntilSortKeyMeta);
    }
    if (data.containsKey('covered_post_count')) {
      context.handle(
        _coveredPostCountMeta,
        coveredPostCount.isAcceptableOrUnknown(
          data['covered_post_count']!,
          _coveredPostCountMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_coveredPostCountMeta);
    }
    if (data.containsKey('summary_md')) {
      context.handle(
        _summaryMdMeta,
        summaryMd.isAcceptableOrUnknown(data['summary_md']!, _summaryMdMeta),
      );
    } else if (isInserting) {
      context.missing(_summaryMdMeta);
    }
    if (data.containsKey('post_ids_by_sequence_json')) {
      context.handle(
        _postIdsBySequenceJsonMeta,
        postIdsBySequenceJson.isAcceptableOrUnknown(
          data['post_ids_by_sequence_json']!,
          _postIdsBySequenceJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_postIdsBySequenceJsonMeta);
    }
    if (data.containsKey('mode')) {
      context.handle(
        _modeMeta,
        mode.isAcceptableOrUnknown(data['mode']!, _modeMeta),
      );
    }
    if (data.containsKey('model')) {
      context.handle(
        _modelMeta,
        model.isAcceptableOrUnknown(data['model']!, _modelMeta),
      );
    } else if (isInserting) {
      context.missing(_modelMeta);
    }
    if (data.containsKey('prompt_version')) {
      context.handle(
        _promptVersionMeta,
        promptVersion.isAcceptableOrUnknown(
          data['prompt_version']!,
          _promptVersionMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_promptVersionMeta);
    }
    if (data.containsKey('created_at_ms')) {
      context.handle(
        _createdAtMsMeta,
        createdAtMs.isAcceptableOrUnknown(
          data['created_at_ms']!,
          _createdAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_createdAtMsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {siteId, threadId};
  @override
  AiSummaryRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AiSummaryRow(
      siteId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}site_id'],
      )!,
      threadId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}thread_id'],
      )!,
      coveredUntilSortKey: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}covered_until_sort_key'],
      )!,
      coveredPostCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}covered_post_count'],
      )!,
      summaryMd: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}summary_md'],
      )!,
      postIdsBySequenceJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}post_ids_by_sequence_json'],
      )!,
      mode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mode'],
      )!,
      model: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}model'],
      )!,
      promptVersion: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}prompt_version'],
      )!,
      createdAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at_ms'],
      )!,
    );
  }

  @override
  $AiSummaryTableTable createAlias(String alias) {
    return $AiSummaryTableTable(attachedDatabase, alias);
  }
}

class AiSummaryRow extends DataClass implements Insertable<AiSummaryRow> {
  final String siteId;
  final String threadId;
  final int coveredUntilSortKey;
  final int coveredPostCount;
  final String summaryMd;
  final String postIdsBySequenceJson;
  final String mode;
  final String model;
  final int promptVersion;
  final int createdAtMs;
  const AiSummaryRow({
    required this.siteId,
    required this.threadId,
    required this.coveredUntilSortKey,
    required this.coveredPostCount,
    required this.summaryMd,
    required this.postIdsBySequenceJson,
    required this.mode,
    required this.model,
    required this.promptVersion,
    required this.createdAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['site_id'] = Variable<String>(siteId);
    map['thread_id'] = Variable<String>(threadId);
    map['covered_until_sort_key'] = Variable<int>(coveredUntilSortKey);
    map['covered_post_count'] = Variable<int>(coveredPostCount);
    map['summary_md'] = Variable<String>(summaryMd);
    map['post_ids_by_sequence_json'] = Variable<String>(postIdsBySequenceJson);
    map['mode'] = Variable<String>(mode);
    map['model'] = Variable<String>(model);
    map['prompt_version'] = Variable<int>(promptVersion);
    map['created_at_ms'] = Variable<int>(createdAtMs);
    return map;
  }

  AiSummaryTableCompanion toCompanion(bool nullToAbsent) {
    return AiSummaryTableCompanion(
      siteId: Value(siteId),
      threadId: Value(threadId),
      coveredUntilSortKey: Value(coveredUntilSortKey),
      coveredPostCount: Value(coveredPostCount),
      summaryMd: Value(summaryMd),
      postIdsBySequenceJson: Value(postIdsBySequenceJson),
      mode: Value(mode),
      model: Value(model),
      promptVersion: Value(promptVersion),
      createdAtMs: Value(createdAtMs),
    );
  }

  factory AiSummaryRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AiSummaryRow(
      siteId: serializer.fromJson<String>(json['siteId']),
      threadId: serializer.fromJson<String>(json['threadId']),
      coveredUntilSortKey: serializer.fromJson<int>(
        json['coveredUntilSortKey'],
      ),
      coveredPostCount: serializer.fromJson<int>(json['coveredPostCount']),
      summaryMd: serializer.fromJson<String>(json['summaryMd']),
      postIdsBySequenceJson: serializer.fromJson<String>(
        json['postIdsBySequenceJson'],
      ),
      mode: serializer.fromJson<String>(json['mode']),
      model: serializer.fromJson<String>(json['model']),
      promptVersion: serializer.fromJson<int>(json['promptVersion']),
      createdAtMs: serializer.fromJson<int>(json['createdAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'siteId': serializer.toJson<String>(siteId),
      'threadId': serializer.toJson<String>(threadId),
      'coveredUntilSortKey': serializer.toJson<int>(coveredUntilSortKey),
      'coveredPostCount': serializer.toJson<int>(coveredPostCount),
      'summaryMd': serializer.toJson<String>(summaryMd),
      'postIdsBySequenceJson': serializer.toJson<String>(postIdsBySequenceJson),
      'mode': serializer.toJson<String>(mode),
      'model': serializer.toJson<String>(model),
      'promptVersion': serializer.toJson<int>(promptVersion),
      'createdAtMs': serializer.toJson<int>(createdAtMs),
    };
  }

  AiSummaryRow copyWith({
    String? siteId,
    String? threadId,
    int? coveredUntilSortKey,
    int? coveredPostCount,
    String? summaryMd,
    String? postIdsBySequenceJson,
    String? mode,
    String? model,
    int? promptVersion,
    int? createdAtMs,
  }) => AiSummaryRow(
    siteId: siteId ?? this.siteId,
    threadId: threadId ?? this.threadId,
    coveredUntilSortKey: coveredUntilSortKey ?? this.coveredUntilSortKey,
    coveredPostCount: coveredPostCount ?? this.coveredPostCount,
    summaryMd: summaryMd ?? this.summaryMd,
    postIdsBySequenceJson: postIdsBySequenceJson ?? this.postIdsBySequenceJson,
    mode: mode ?? this.mode,
    model: model ?? this.model,
    promptVersion: promptVersion ?? this.promptVersion,
    createdAtMs: createdAtMs ?? this.createdAtMs,
  );
  AiSummaryRow copyWithCompanion(AiSummaryTableCompanion data) {
    return AiSummaryRow(
      siteId: data.siteId.present ? data.siteId.value : this.siteId,
      threadId: data.threadId.present ? data.threadId.value : this.threadId,
      coveredUntilSortKey: data.coveredUntilSortKey.present
          ? data.coveredUntilSortKey.value
          : this.coveredUntilSortKey,
      coveredPostCount: data.coveredPostCount.present
          ? data.coveredPostCount.value
          : this.coveredPostCount,
      summaryMd: data.summaryMd.present ? data.summaryMd.value : this.summaryMd,
      postIdsBySequenceJson: data.postIdsBySequenceJson.present
          ? data.postIdsBySequenceJson.value
          : this.postIdsBySequenceJson,
      mode: data.mode.present ? data.mode.value : this.mode,
      model: data.model.present ? data.model.value : this.model,
      promptVersion: data.promptVersion.present
          ? data.promptVersion.value
          : this.promptVersion,
      createdAtMs: data.createdAtMs.present
          ? data.createdAtMs.value
          : this.createdAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AiSummaryRow(')
          ..write('siteId: $siteId, ')
          ..write('threadId: $threadId, ')
          ..write('coveredUntilSortKey: $coveredUntilSortKey, ')
          ..write('coveredPostCount: $coveredPostCount, ')
          ..write('summaryMd: $summaryMd, ')
          ..write('postIdsBySequenceJson: $postIdsBySequenceJson, ')
          ..write('mode: $mode, ')
          ..write('model: $model, ')
          ..write('promptVersion: $promptVersion, ')
          ..write('createdAtMs: $createdAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    siteId,
    threadId,
    coveredUntilSortKey,
    coveredPostCount,
    summaryMd,
    postIdsBySequenceJson,
    mode,
    model,
    promptVersion,
    createdAtMs,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AiSummaryRow &&
          other.siteId == this.siteId &&
          other.threadId == this.threadId &&
          other.coveredUntilSortKey == this.coveredUntilSortKey &&
          other.coveredPostCount == this.coveredPostCount &&
          other.summaryMd == this.summaryMd &&
          other.postIdsBySequenceJson == this.postIdsBySequenceJson &&
          other.mode == this.mode &&
          other.model == this.model &&
          other.promptVersion == this.promptVersion &&
          other.createdAtMs == this.createdAtMs);
}

class AiSummaryTableCompanion extends UpdateCompanion<AiSummaryRow> {
  final Value<String> siteId;
  final Value<String> threadId;
  final Value<int> coveredUntilSortKey;
  final Value<int> coveredPostCount;
  final Value<String> summaryMd;
  final Value<String> postIdsBySequenceJson;
  final Value<String> mode;
  final Value<String> model;
  final Value<int> promptVersion;
  final Value<int> createdAtMs;
  final Value<int> rowid;
  const AiSummaryTableCompanion({
    this.siteId = const Value.absent(),
    this.threadId = const Value.absent(),
    this.coveredUntilSortKey = const Value.absent(),
    this.coveredPostCount = const Value.absent(),
    this.summaryMd = const Value.absent(),
    this.postIdsBySequenceJson = const Value.absent(),
    this.mode = const Value.absent(),
    this.model = const Value.absent(),
    this.promptVersion = const Value.absent(),
    this.createdAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AiSummaryTableCompanion.insert({
    required String siteId,
    required String threadId,
    required int coveredUntilSortKey,
    required int coveredPostCount,
    required String summaryMd,
    required String postIdsBySequenceJson,
    this.mode = const Value.absent(),
    required String model,
    required int promptVersion,
    required int createdAtMs,
    this.rowid = const Value.absent(),
  }) : siteId = Value(siteId),
       threadId = Value(threadId),
       coveredUntilSortKey = Value(coveredUntilSortKey),
       coveredPostCount = Value(coveredPostCount),
       summaryMd = Value(summaryMd),
       postIdsBySequenceJson = Value(postIdsBySequenceJson),
       model = Value(model),
       promptVersion = Value(promptVersion),
       createdAtMs = Value(createdAtMs);
  static Insertable<AiSummaryRow> custom({
    Expression<String>? siteId,
    Expression<String>? threadId,
    Expression<int>? coveredUntilSortKey,
    Expression<int>? coveredPostCount,
    Expression<String>? summaryMd,
    Expression<String>? postIdsBySequenceJson,
    Expression<String>? mode,
    Expression<String>? model,
    Expression<int>? promptVersion,
    Expression<int>? createdAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (siteId != null) 'site_id': siteId,
      if (threadId != null) 'thread_id': threadId,
      if (coveredUntilSortKey != null)
        'covered_until_sort_key': coveredUntilSortKey,
      if (coveredPostCount != null) 'covered_post_count': coveredPostCount,
      if (summaryMd != null) 'summary_md': summaryMd,
      if (postIdsBySequenceJson != null)
        'post_ids_by_sequence_json': postIdsBySequenceJson,
      if (mode != null) 'mode': mode,
      if (model != null) 'model': model,
      if (promptVersion != null) 'prompt_version': promptVersion,
      if (createdAtMs != null) 'created_at_ms': createdAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AiSummaryTableCompanion copyWith({
    Value<String>? siteId,
    Value<String>? threadId,
    Value<int>? coveredUntilSortKey,
    Value<int>? coveredPostCount,
    Value<String>? summaryMd,
    Value<String>? postIdsBySequenceJson,
    Value<String>? mode,
    Value<String>? model,
    Value<int>? promptVersion,
    Value<int>? createdAtMs,
    Value<int>? rowid,
  }) {
    return AiSummaryTableCompanion(
      siteId: siteId ?? this.siteId,
      threadId: threadId ?? this.threadId,
      coveredUntilSortKey: coveredUntilSortKey ?? this.coveredUntilSortKey,
      coveredPostCount: coveredPostCount ?? this.coveredPostCount,
      summaryMd: summaryMd ?? this.summaryMd,
      postIdsBySequenceJson:
          postIdsBySequenceJson ?? this.postIdsBySequenceJson,
      mode: mode ?? this.mode,
      model: model ?? this.model,
      promptVersion: promptVersion ?? this.promptVersion,
      createdAtMs: createdAtMs ?? this.createdAtMs,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (siteId.present) {
      map['site_id'] = Variable<String>(siteId.value);
    }
    if (threadId.present) {
      map['thread_id'] = Variable<String>(threadId.value);
    }
    if (coveredUntilSortKey.present) {
      map['covered_until_sort_key'] = Variable<int>(coveredUntilSortKey.value);
    }
    if (coveredPostCount.present) {
      map['covered_post_count'] = Variable<int>(coveredPostCount.value);
    }
    if (summaryMd.present) {
      map['summary_md'] = Variable<String>(summaryMd.value);
    }
    if (postIdsBySequenceJson.present) {
      map['post_ids_by_sequence_json'] = Variable<String>(
        postIdsBySequenceJson.value,
      );
    }
    if (mode.present) {
      map['mode'] = Variable<String>(mode.value);
    }
    if (model.present) {
      map['model'] = Variable<String>(model.value);
    }
    if (promptVersion.present) {
      map['prompt_version'] = Variable<int>(promptVersion.value);
    }
    if (createdAtMs.present) {
      map['created_at_ms'] = Variable<int>(createdAtMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AiSummaryTableCompanion(')
          ..write('siteId: $siteId, ')
          ..write('threadId: $threadId, ')
          ..write('coveredUntilSortKey: $coveredUntilSortKey, ')
          ..write('coveredPostCount: $coveredPostCount, ')
          ..write('summaryMd: $summaryMd, ')
          ..write('postIdsBySequenceJson: $postIdsBySequenceJson, ')
          ..write('mode: $mode, ')
          ..write('model: $model, ')
          ..write('promptVersion: $promptVersion, ')
          ..write('createdAtMs: $createdAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AiHotRadarTableTable extends AiHotRadarTable
    with TableInfo<$AiHotRadarTableTable, AiHotRadarRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AiHotRadarTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _siteIdMeta = const VerificationMeta('siteId');
  @override
  late final GeneratedColumn<String> siteId = GeneratedColumn<String>(
    'site_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _boardScopeMeta = const VerificationMeta(
    'boardScope',
  );
  @override
  late final GeneratedColumn<String> boardScope = GeneratedColumn<String>(
    'board_scope',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _generatedAtMsMeta = const VerificationMeta(
    'generatedAtMs',
  );
  @override
  late final GeneratedColumn<int> generatedAtMs = GeneratedColumn<int>(
    'generated_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _itemsJsonMeta = const VerificationMeta(
    'itemsJson',
  );
  @override
  late final GeneratedColumn<String> itemsJson = GeneratedColumn<String>(
    'items_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _modelMeta = const VerificationMeta('model');
  @override
  late final GeneratedColumn<String> model = GeneratedColumn<String>(
    'model',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    siteId,
    boardScope,
    generatedAtMs,
    itemsJson,
    model,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'ai_hot_radar';
  @override
  VerificationContext validateIntegrity(
    Insertable<AiHotRadarRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('site_id')) {
      context.handle(
        _siteIdMeta,
        siteId.isAcceptableOrUnknown(data['site_id']!, _siteIdMeta),
      );
    } else if (isInserting) {
      context.missing(_siteIdMeta);
    }
    if (data.containsKey('board_scope')) {
      context.handle(
        _boardScopeMeta,
        boardScope.isAcceptableOrUnknown(data['board_scope']!, _boardScopeMeta),
      );
    } else if (isInserting) {
      context.missing(_boardScopeMeta);
    }
    if (data.containsKey('generated_at_ms')) {
      context.handle(
        _generatedAtMsMeta,
        generatedAtMs.isAcceptableOrUnknown(
          data['generated_at_ms']!,
          _generatedAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_generatedAtMsMeta);
    }
    if (data.containsKey('items_json')) {
      context.handle(
        _itemsJsonMeta,
        itemsJson.isAcceptableOrUnknown(data['items_json']!, _itemsJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_itemsJsonMeta);
    }
    if (data.containsKey('model')) {
      context.handle(
        _modelMeta,
        model.isAcceptableOrUnknown(data['model']!, _modelMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  AiHotRadarRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AiHotRadarRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      siteId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}site_id'],
      )!,
      boardScope: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}board_scope'],
      )!,
      generatedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}generated_at_ms'],
      )!,
      itemsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}items_json'],
      )!,
      model: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}model'],
      ),
    );
  }

  @override
  $AiHotRadarTableTable createAlias(String alias) {
    return $AiHotRadarTableTable(attachedDatabase, alias);
  }
}

class AiHotRadarRow extends DataClass implements Insertable<AiHotRadarRow> {
  final int id;
  final String siteId;
  final String boardScope;
  final int generatedAtMs;
  final String itemsJson;
  final String? model;
  const AiHotRadarRow({
    required this.id,
    required this.siteId,
    required this.boardScope,
    required this.generatedAtMs,
    required this.itemsJson,
    this.model,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['site_id'] = Variable<String>(siteId);
    map['board_scope'] = Variable<String>(boardScope);
    map['generated_at_ms'] = Variable<int>(generatedAtMs);
    map['items_json'] = Variable<String>(itemsJson);
    if (!nullToAbsent || model != null) {
      map['model'] = Variable<String>(model);
    }
    return map;
  }

  AiHotRadarTableCompanion toCompanion(bool nullToAbsent) {
    return AiHotRadarTableCompanion(
      id: Value(id),
      siteId: Value(siteId),
      boardScope: Value(boardScope),
      generatedAtMs: Value(generatedAtMs),
      itemsJson: Value(itemsJson),
      model: model == null && nullToAbsent
          ? const Value.absent()
          : Value(model),
    );
  }

  factory AiHotRadarRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AiHotRadarRow(
      id: serializer.fromJson<int>(json['id']),
      siteId: serializer.fromJson<String>(json['siteId']),
      boardScope: serializer.fromJson<String>(json['boardScope']),
      generatedAtMs: serializer.fromJson<int>(json['generatedAtMs']),
      itemsJson: serializer.fromJson<String>(json['itemsJson']),
      model: serializer.fromJson<String?>(json['model']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'siteId': serializer.toJson<String>(siteId),
      'boardScope': serializer.toJson<String>(boardScope),
      'generatedAtMs': serializer.toJson<int>(generatedAtMs),
      'itemsJson': serializer.toJson<String>(itemsJson),
      'model': serializer.toJson<String?>(model),
    };
  }

  AiHotRadarRow copyWith({
    int? id,
    String? siteId,
    String? boardScope,
    int? generatedAtMs,
    String? itemsJson,
    Value<String?> model = const Value.absent(),
  }) => AiHotRadarRow(
    id: id ?? this.id,
    siteId: siteId ?? this.siteId,
    boardScope: boardScope ?? this.boardScope,
    generatedAtMs: generatedAtMs ?? this.generatedAtMs,
    itemsJson: itemsJson ?? this.itemsJson,
    model: model.present ? model.value : this.model,
  );
  AiHotRadarRow copyWithCompanion(AiHotRadarTableCompanion data) {
    return AiHotRadarRow(
      id: data.id.present ? data.id.value : this.id,
      siteId: data.siteId.present ? data.siteId.value : this.siteId,
      boardScope: data.boardScope.present
          ? data.boardScope.value
          : this.boardScope,
      generatedAtMs: data.generatedAtMs.present
          ? data.generatedAtMs.value
          : this.generatedAtMs,
      itemsJson: data.itemsJson.present ? data.itemsJson.value : this.itemsJson,
      model: data.model.present ? data.model.value : this.model,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AiHotRadarRow(')
          ..write('id: $id, ')
          ..write('siteId: $siteId, ')
          ..write('boardScope: $boardScope, ')
          ..write('generatedAtMs: $generatedAtMs, ')
          ..write('itemsJson: $itemsJson, ')
          ..write('model: $model')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, siteId, boardScope, generatedAtMs, itemsJson, model);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AiHotRadarRow &&
          other.id == this.id &&
          other.siteId == this.siteId &&
          other.boardScope == this.boardScope &&
          other.generatedAtMs == this.generatedAtMs &&
          other.itemsJson == this.itemsJson &&
          other.model == this.model);
}

class AiHotRadarTableCompanion extends UpdateCompanion<AiHotRadarRow> {
  final Value<int> id;
  final Value<String> siteId;
  final Value<String> boardScope;
  final Value<int> generatedAtMs;
  final Value<String> itemsJson;
  final Value<String?> model;
  const AiHotRadarTableCompanion({
    this.id = const Value.absent(),
    this.siteId = const Value.absent(),
    this.boardScope = const Value.absent(),
    this.generatedAtMs = const Value.absent(),
    this.itemsJson = const Value.absent(),
    this.model = const Value.absent(),
  });
  AiHotRadarTableCompanion.insert({
    this.id = const Value.absent(),
    required String siteId,
    required String boardScope,
    required int generatedAtMs,
    required String itemsJson,
    this.model = const Value.absent(),
  }) : siteId = Value(siteId),
       boardScope = Value(boardScope),
       generatedAtMs = Value(generatedAtMs),
       itemsJson = Value(itemsJson);
  static Insertable<AiHotRadarRow> custom({
    Expression<int>? id,
    Expression<String>? siteId,
    Expression<String>? boardScope,
    Expression<int>? generatedAtMs,
    Expression<String>? itemsJson,
    Expression<String>? model,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (siteId != null) 'site_id': siteId,
      if (boardScope != null) 'board_scope': boardScope,
      if (generatedAtMs != null) 'generated_at_ms': generatedAtMs,
      if (itemsJson != null) 'items_json': itemsJson,
      if (model != null) 'model': model,
    });
  }

  AiHotRadarTableCompanion copyWith({
    Value<int>? id,
    Value<String>? siteId,
    Value<String>? boardScope,
    Value<int>? generatedAtMs,
    Value<String>? itemsJson,
    Value<String?>? model,
  }) {
    return AiHotRadarTableCompanion(
      id: id ?? this.id,
      siteId: siteId ?? this.siteId,
      boardScope: boardScope ?? this.boardScope,
      generatedAtMs: generatedAtMs ?? this.generatedAtMs,
      itemsJson: itemsJson ?? this.itemsJson,
      model: model ?? this.model,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (siteId.present) {
      map['site_id'] = Variable<String>(siteId.value);
    }
    if (boardScope.present) {
      map['board_scope'] = Variable<String>(boardScope.value);
    }
    if (generatedAtMs.present) {
      map['generated_at_ms'] = Variable<int>(generatedAtMs.value);
    }
    if (itemsJson.present) {
      map['items_json'] = Variable<String>(itemsJson.value);
    }
    if (model.present) {
      map['model'] = Variable<String>(model.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AiHotRadarTableCompanion(')
          ..write('id: $id, ')
          ..write('siteId: $siteId, ')
          ..write('boardScope: $boardScope, ')
          ..write('generatedAtMs: $generatedAtMs, ')
          ..write('itemsJson: $itemsJson, ')
          ..write('model: $model')
          ..write(')'))
        .toString();
  }
}

class $AiDailyDigestTableTable extends AiDailyDigestTable
    with TableInfo<$AiDailyDigestTableTable, AiDailyDigestRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AiDailyDigestTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _siteIdMeta = const VerificationMeta('siteId');
  @override
  late final GeneratedColumn<String> siteId = GeneratedColumn<String>(
    'site_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _dateKeyMeta = const VerificationMeta(
    'dateKey',
  );
  @override
  late final GeneratedColumn<String> dateKey = GeneratedColumn<String>(
    'date_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _boardScopeMeta = const VerificationMeta(
    'boardScope',
  );
  @override
  late final GeneratedColumn<String> boardScope = GeneratedColumn<String>(
    'board_scope',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _digestMdMeta = const VerificationMeta(
    'digestMd',
  );
  @override
  late final GeneratedColumn<String> digestMd = GeneratedColumn<String>(
    'digest_md',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _highlightsJsonMeta = const VerificationMeta(
    'highlightsJson',
  );
  @override
  late final GeneratedColumn<String> highlightsJson = GeneratedColumn<String>(
    'highlights_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _coveredThreadCountMeta =
      const VerificationMeta('coveredThreadCount');
  @override
  late final GeneratedColumn<int> coveredThreadCount = GeneratedColumn<int>(
    'covered_thread_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _modelMeta = const VerificationMeta('model');
  @override
  late final GeneratedColumn<String> model = GeneratedColumn<String>(
    'model',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMsMeta = const VerificationMeta(
    'createdAtMs',
  );
  @override
  late final GeneratedColumn<int> createdAtMs = GeneratedColumn<int>(
    'created_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    siteId,
    dateKey,
    boardScope,
    digestMd,
    highlightsJson,
    coveredThreadCount,
    model,
    createdAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'ai_daily_digest';
  @override
  VerificationContext validateIntegrity(
    Insertable<AiDailyDigestRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('site_id')) {
      context.handle(
        _siteIdMeta,
        siteId.isAcceptableOrUnknown(data['site_id']!, _siteIdMeta),
      );
    } else if (isInserting) {
      context.missing(_siteIdMeta);
    }
    if (data.containsKey('date_key')) {
      context.handle(
        _dateKeyMeta,
        dateKey.isAcceptableOrUnknown(data['date_key']!, _dateKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_dateKeyMeta);
    }
    if (data.containsKey('board_scope')) {
      context.handle(
        _boardScopeMeta,
        boardScope.isAcceptableOrUnknown(data['board_scope']!, _boardScopeMeta),
      );
    } else if (isInserting) {
      context.missing(_boardScopeMeta);
    }
    if (data.containsKey('digest_md')) {
      context.handle(
        _digestMdMeta,
        digestMd.isAcceptableOrUnknown(data['digest_md']!, _digestMdMeta),
      );
    } else if (isInserting) {
      context.missing(_digestMdMeta);
    }
    if (data.containsKey('highlights_json')) {
      context.handle(
        _highlightsJsonMeta,
        highlightsJson.isAcceptableOrUnknown(
          data['highlights_json']!,
          _highlightsJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_highlightsJsonMeta);
    }
    if (data.containsKey('covered_thread_count')) {
      context.handle(
        _coveredThreadCountMeta,
        coveredThreadCount.isAcceptableOrUnknown(
          data['covered_thread_count']!,
          _coveredThreadCountMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_coveredThreadCountMeta);
    }
    if (data.containsKey('model')) {
      context.handle(
        _modelMeta,
        model.isAcceptableOrUnknown(data['model']!, _modelMeta),
      );
    } else if (isInserting) {
      context.missing(_modelMeta);
    }
    if (data.containsKey('created_at_ms')) {
      context.handle(
        _createdAtMsMeta,
        createdAtMs.isAcceptableOrUnknown(
          data['created_at_ms']!,
          _createdAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_createdAtMsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {siteId, dateKey, boardScope};
  @override
  AiDailyDigestRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AiDailyDigestRow(
      siteId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}site_id'],
      )!,
      dateKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}date_key'],
      )!,
      boardScope: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}board_scope'],
      )!,
      digestMd: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}digest_md'],
      )!,
      highlightsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}highlights_json'],
      )!,
      coveredThreadCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}covered_thread_count'],
      )!,
      model: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}model'],
      )!,
      createdAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at_ms'],
      )!,
    );
  }

  @override
  $AiDailyDigestTableTable createAlias(String alias) {
    return $AiDailyDigestTableTable(attachedDatabase, alias);
  }
}

class AiDailyDigestRow extends DataClass
    implements Insertable<AiDailyDigestRow> {
  final String siteId;
  final String dateKey;
  final String boardScope;
  final String digestMd;
  final String highlightsJson;
  final int coveredThreadCount;
  final String model;
  final int createdAtMs;
  const AiDailyDigestRow({
    required this.siteId,
    required this.dateKey,
    required this.boardScope,
    required this.digestMd,
    required this.highlightsJson,
    required this.coveredThreadCount,
    required this.model,
    required this.createdAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['site_id'] = Variable<String>(siteId);
    map['date_key'] = Variable<String>(dateKey);
    map['board_scope'] = Variable<String>(boardScope);
    map['digest_md'] = Variable<String>(digestMd);
    map['highlights_json'] = Variable<String>(highlightsJson);
    map['covered_thread_count'] = Variable<int>(coveredThreadCount);
    map['model'] = Variable<String>(model);
    map['created_at_ms'] = Variable<int>(createdAtMs);
    return map;
  }

  AiDailyDigestTableCompanion toCompanion(bool nullToAbsent) {
    return AiDailyDigestTableCompanion(
      siteId: Value(siteId),
      dateKey: Value(dateKey),
      boardScope: Value(boardScope),
      digestMd: Value(digestMd),
      highlightsJson: Value(highlightsJson),
      coveredThreadCount: Value(coveredThreadCount),
      model: Value(model),
      createdAtMs: Value(createdAtMs),
    );
  }

  factory AiDailyDigestRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AiDailyDigestRow(
      siteId: serializer.fromJson<String>(json['siteId']),
      dateKey: serializer.fromJson<String>(json['dateKey']),
      boardScope: serializer.fromJson<String>(json['boardScope']),
      digestMd: serializer.fromJson<String>(json['digestMd']),
      highlightsJson: serializer.fromJson<String>(json['highlightsJson']),
      coveredThreadCount: serializer.fromJson<int>(json['coveredThreadCount']),
      model: serializer.fromJson<String>(json['model']),
      createdAtMs: serializer.fromJson<int>(json['createdAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'siteId': serializer.toJson<String>(siteId),
      'dateKey': serializer.toJson<String>(dateKey),
      'boardScope': serializer.toJson<String>(boardScope),
      'digestMd': serializer.toJson<String>(digestMd),
      'highlightsJson': serializer.toJson<String>(highlightsJson),
      'coveredThreadCount': serializer.toJson<int>(coveredThreadCount),
      'model': serializer.toJson<String>(model),
      'createdAtMs': serializer.toJson<int>(createdAtMs),
    };
  }

  AiDailyDigestRow copyWith({
    String? siteId,
    String? dateKey,
    String? boardScope,
    String? digestMd,
    String? highlightsJson,
    int? coveredThreadCount,
    String? model,
    int? createdAtMs,
  }) => AiDailyDigestRow(
    siteId: siteId ?? this.siteId,
    dateKey: dateKey ?? this.dateKey,
    boardScope: boardScope ?? this.boardScope,
    digestMd: digestMd ?? this.digestMd,
    highlightsJson: highlightsJson ?? this.highlightsJson,
    coveredThreadCount: coveredThreadCount ?? this.coveredThreadCount,
    model: model ?? this.model,
    createdAtMs: createdAtMs ?? this.createdAtMs,
  );
  AiDailyDigestRow copyWithCompanion(AiDailyDigestTableCompanion data) {
    return AiDailyDigestRow(
      siteId: data.siteId.present ? data.siteId.value : this.siteId,
      dateKey: data.dateKey.present ? data.dateKey.value : this.dateKey,
      boardScope: data.boardScope.present
          ? data.boardScope.value
          : this.boardScope,
      digestMd: data.digestMd.present ? data.digestMd.value : this.digestMd,
      highlightsJson: data.highlightsJson.present
          ? data.highlightsJson.value
          : this.highlightsJson,
      coveredThreadCount: data.coveredThreadCount.present
          ? data.coveredThreadCount.value
          : this.coveredThreadCount,
      model: data.model.present ? data.model.value : this.model,
      createdAtMs: data.createdAtMs.present
          ? data.createdAtMs.value
          : this.createdAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AiDailyDigestRow(')
          ..write('siteId: $siteId, ')
          ..write('dateKey: $dateKey, ')
          ..write('boardScope: $boardScope, ')
          ..write('digestMd: $digestMd, ')
          ..write('highlightsJson: $highlightsJson, ')
          ..write('coveredThreadCount: $coveredThreadCount, ')
          ..write('model: $model, ')
          ..write('createdAtMs: $createdAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    siteId,
    dateKey,
    boardScope,
    digestMd,
    highlightsJson,
    coveredThreadCount,
    model,
    createdAtMs,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AiDailyDigestRow &&
          other.siteId == this.siteId &&
          other.dateKey == this.dateKey &&
          other.boardScope == this.boardScope &&
          other.digestMd == this.digestMd &&
          other.highlightsJson == this.highlightsJson &&
          other.coveredThreadCount == this.coveredThreadCount &&
          other.model == this.model &&
          other.createdAtMs == this.createdAtMs);
}

class AiDailyDigestTableCompanion extends UpdateCompanion<AiDailyDigestRow> {
  final Value<String> siteId;
  final Value<String> dateKey;
  final Value<String> boardScope;
  final Value<String> digestMd;
  final Value<String> highlightsJson;
  final Value<int> coveredThreadCount;
  final Value<String> model;
  final Value<int> createdAtMs;
  final Value<int> rowid;
  const AiDailyDigestTableCompanion({
    this.siteId = const Value.absent(),
    this.dateKey = const Value.absent(),
    this.boardScope = const Value.absent(),
    this.digestMd = const Value.absent(),
    this.highlightsJson = const Value.absent(),
    this.coveredThreadCount = const Value.absent(),
    this.model = const Value.absent(),
    this.createdAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AiDailyDigestTableCompanion.insert({
    required String siteId,
    required String dateKey,
    required String boardScope,
    required String digestMd,
    required String highlightsJson,
    required int coveredThreadCount,
    required String model,
    required int createdAtMs,
    this.rowid = const Value.absent(),
  }) : siteId = Value(siteId),
       dateKey = Value(dateKey),
       boardScope = Value(boardScope),
       digestMd = Value(digestMd),
       highlightsJson = Value(highlightsJson),
       coveredThreadCount = Value(coveredThreadCount),
       model = Value(model),
       createdAtMs = Value(createdAtMs);
  static Insertable<AiDailyDigestRow> custom({
    Expression<String>? siteId,
    Expression<String>? dateKey,
    Expression<String>? boardScope,
    Expression<String>? digestMd,
    Expression<String>? highlightsJson,
    Expression<int>? coveredThreadCount,
    Expression<String>? model,
    Expression<int>? createdAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (siteId != null) 'site_id': siteId,
      if (dateKey != null) 'date_key': dateKey,
      if (boardScope != null) 'board_scope': boardScope,
      if (digestMd != null) 'digest_md': digestMd,
      if (highlightsJson != null) 'highlights_json': highlightsJson,
      if (coveredThreadCount != null)
        'covered_thread_count': coveredThreadCount,
      if (model != null) 'model': model,
      if (createdAtMs != null) 'created_at_ms': createdAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AiDailyDigestTableCompanion copyWith({
    Value<String>? siteId,
    Value<String>? dateKey,
    Value<String>? boardScope,
    Value<String>? digestMd,
    Value<String>? highlightsJson,
    Value<int>? coveredThreadCount,
    Value<String>? model,
    Value<int>? createdAtMs,
    Value<int>? rowid,
  }) {
    return AiDailyDigestTableCompanion(
      siteId: siteId ?? this.siteId,
      dateKey: dateKey ?? this.dateKey,
      boardScope: boardScope ?? this.boardScope,
      digestMd: digestMd ?? this.digestMd,
      highlightsJson: highlightsJson ?? this.highlightsJson,
      coveredThreadCount: coveredThreadCount ?? this.coveredThreadCount,
      model: model ?? this.model,
      createdAtMs: createdAtMs ?? this.createdAtMs,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (siteId.present) {
      map['site_id'] = Variable<String>(siteId.value);
    }
    if (dateKey.present) {
      map['date_key'] = Variable<String>(dateKey.value);
    }
    if (boardScope.present) {
      map['board_scope'] = Variable<String>(boardScope.value);
    }
    if (digestMd.present) {
      map['digest_md'] = Variable<String>(digestMd.value);
    }
    if (highlightsJson.present) {
      map['highlights_json'] = Variable<String>(highlightsJson.value);
    }
    if (coveredThreadCount.present) {
      map['covered_thread_count'] = Variable<int>(coveredThreadCount.value);
    }
    if (model.present) {
      map['model'] = Variable<String>(model.value);
    }
    if (createdAtMs.present) {
      map['created_at_ms'] = Variable<int>(createdAtMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AiDailyDigestTableCompanion(')
          ..write('siteId: $siteId, ')
          ..write('dateKey: $dateKey, ')
          ..write('boardScope: $boardScope, ')
          ..write('digestMd: $digestMd, ')
          ..write('highlightsJson: $highlightsJson, ')
          ..write('coveredThreadCount: $coveredThreadCount, ')
          ..write('model: $model, ')
          ..write('createdAtMs: $createdAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LlmUsageLogTableTable extends LlmUsageLogTable
    with TableInfo<$LlmUsageLogTableTable, LlmUsageLogRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LlmUsageLogTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _tsMsMeta = const VerificationMeta('tsMs');
  @override
  late final GeneratedColumn<int> tsMs = GeneratedColumn<int>(
    'ts_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _siteIdMeta = const VerificationMeta('siteId');
  @override
  late final GeneratedColumn<String> siteId = GeneratedColumn<String>(
    'site_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _providerMeta = const VerificationMeta(
    'provider',
  );
  @override
  late final GeneratedColumn<String> provider = GeneratedColumn<String>(
    'provider',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _modelMeta = const VerificationMeta('model');
  @override
  late final GeneratedColumn<String> model = GeneratedColumn<String>(
    'model',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _featureMeta = const VerificationMeta(
    'feature',
  );
  @override
  late final GeneratedColumn<String> feature = GeneratedColumn<String>(
    'feature',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _estimatedPromptTokensMeta =
      const VerificationMeta('estimatedPromptTokens');
  @override
  late final GeneratedColumn<int> estimatedPromptTokens = GeneratedColumn<int>(
    'estimated_prompt_tokens',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _promptTokensMeta = const VerificationMeta(
    'promptTokens',
  );
  @override
  late final GeneratedColumn<int> promptTokens = GeneratedColumn<int>(
    'prompt_tokens',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _completionTokensMeta = const VerificationMeta(
    'completionTokens',
  );
  @override
  late final GeneratedColumn<int> completionTokens = GeneratedColumn<int>(
    'completion_tokens',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _cachedTokensMeta = const VerificationMeta(
    'cachedTokens',
  );
  @override
  late final GeneratedColumn<int> cachedTokens = GeneratedColumn<int>(
    'cached_tokens',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _estimatedCostMeta = const VerificationMeta(
    'estimatedCost',
  );
  @override
  late final GeneratedColumn<double> estimatedCost = GeneratedColumn<double>(
    'estimated_cost',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    tsMs,
    siteId,
    provider,
    model,
    feature,
    estimatedPromptTokens,
    promptTokens,
    completionTokens,
    cachedTokens,
    estimatedCost,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'llm_usage_log';
  @override
  VerificationContext validateIntegrity(
    Insertable<LlmUsageLogRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('ts_ms')) {
      context.handle(
        _tsMsMeta,
        tsMs.isAcceptableOrUnknown(data['ts_ms']!, _tsMsMeta),
      );
    } else if (isInserting) {
      context.missing(_tsMsMeta);
    }
    if (data.containsKey('site_id')) {
      context.handle(
        _siteIdMeta,
        siteId.isAcceptableOrUnknown(data['site_id']!, _siteIdMeta),
      );
    }
    if (data.containsKey('provider')) {
      context.handle(
        _providerMeta,
        provider.isAcceptableOrUnknown(data['provider']!, _providerMeta),
      );
    } else if (isInserting) {
      context.missing(_providerMeta);
    }
    if (data.containsKey('model')) {
      context.handle(
        _modelMeta,
        model.isAcceptableOrUnknown(data['model']!, _modelMeta),
      );
    } else if (isInserting) {
      context.missing(_modelMeta);
    }
    if (data.containsKey('feature')) {
      context.handle(
        _featureMeta,
        feature.isAcceptableOrUnknown(data['feature']!, _featureMeta),
      );
    } else if (isInserting) {
      context.missing(_featureMeta);
    }
    if (data.containsKey('estimated_prompt_tokens')) {
      context.handle(
        _estimatedPromptTokensMeta,
        estimatedPromptTokens.isAcceptableOrUnknown(
          data['estimated_prompt_tokens']!,
          _estimatedPromptTokensMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_estimatedPromptTokensMeta);
    }
    if (data.containsKey('prompt_tokens')) {
      context.handle(
        _promptTokensMeta,
        promptTokens.isAcceptableOrUnknown(
          data['prompt_tokens']!,
          _promptTokensMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_promptTokensMeta);
    }
    if (data.containsKey('completion_tokens')) {
      context.handle(
        _completionTokensMeta,
        completionTokens.isAcceptableOrUnknown(
          data['completion_tokens']!,
          _completionTokensMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_completionTokensMeta);
    }
    if (data.containsKey('cached_tokens')) {
      context.handle(
        _cachedTokensMeta,
        cachedTokens.isAcceptableOrUnknown(
          data['cached_tokens']!,
          _cachedTokensMeta,
        ),
      );
    }
    if (data.containsKey('estimated_cost')) {
      context.handle(
        _estimatedCostMeta,
        estimatedCost.isAcceptableOrUnknown(
          data['estimated_cost']!,
          _estimatedCostMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  LlmUsageLogRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LlmUsageLogRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      tsMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}ts_ms'],
      )!,
      siteId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}site_id'],
      ),
      provider: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}provider'],
      )!,
      model: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}model'],
      )!,
      feature: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}feature'],
      )!,
      estimatedPromptTokens: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}estimated_prompt_tokens'],
      )!,
      promptTokens: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}prompt_tokens'],
      )!,
      completionTokens: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}completion_tokens'],
      )!,
      cachedTokens: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}cached_tokens'],
      ),
      estimatedCost: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}estimated_cost'],
      ),
    );
  }

  @override
  $LlmUsageLogTableTable createAlias(String alias) {
    return $LlmUsageLogTableTable(attachedDatabase, alias);
  }
}

class LlmUsageLogRow extends DataClass implements Insertable<LlmUsageLogRow> {
  final int id;
  final int tsMs;
  final String? siteId;
  final String provider;
  final String model;
  final String feature;
  final int estimatedPromptTokens;
  final int promptTokens;
  final int completionTokens;
  final int? cachedTokens;
  final double? estimatedCost;
  const LlmUsageLogRow({
    required this.id,
    required this.tsMs,
    this.siteId,
    required this.provider,
    required this.model,
    required this.feature,
    required this.estimatedPromptTokens,
    required this.promptTokens,
    required this.completionTokens,
    this.cachedTokens,
    this.estimatedCost,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['ts_ms'] = Variable<int>(tsMs);
    if (!nullToAbsent || siteId != null) {
      map['site_id'] = Variable<String>(siteId);
    }
    map['provider'] = Variable<String>(provider);
    map['model'] = Variable<String>(model);
    map['feature'] = Variable<String>(feature);
    map['estimated_prompt_tokens'] = Variable<int>(estimatedPromptTokens);
    map['prompt_tokens'] = Variable<int>(promptTokens);
    map['completion_tokens'] = Variable<int>(completionTokens);
    if (!nullToAbsent || cachedTokens != null) {
      map['cached_tokens'] = Variable<int>(cachedTokens);
    }
    if (!nullToAbsent || estimatedCost != null) {
      map['estimated_cost'] = Variable<double>(estimatedCost);
    }
    return map;
  }

  LlmUsageLogTableCompanion toCompanion(bool nullToAbsent) {
    return LlmUsageLogTableCompanion(
      id: Value(id),
      tsMs: Value(tsMs),
      siteId: siteId == null && nullToAbsent
          ? const Value.absent()
          : Value(siteId),
      provider: Value(provider),
      model: Value(model),
      feature: Value(feature),
      estimatedPromptTokens: Value(estimatedPromptTokens),
      promptTokens: Value(promptTokens),
      completionTokens: Value(completionTokens),
      cachedTokens: cachedTokens == null && nullToAbsent
          ? const Value.absent()
          : Value(cachedTokens),
      estimatedCost: estimatedCost == null && nullToAbsent
          ? const Value.absent()
          : Value(estimatedCost),
    );
  }

  factory LlmUsageLogRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LlmUsageLogRow(
      id: serializer.fromJson<int>(json['id']),
      tsMs: serializer.fromJson<int>(json['tsMs']),
      siteId: serializer.fromJson<String?>(json['siteId']),
      provider: serializer.fromJson<String>(json['provider']),
      model: serializer.fromJson<String>(json['model']),
      feature: serializer.fromJson<String>(json['feature']),
      estimatedPromptTokens: serializer.fromJson<int>(
        json['estimatedPromptTokens'],
      ),
      promptTokens: serializer.fromJson<int>(json['promptTokens']),
      completionTokens: serializer.fromJson<int>(json['completionTokens']),
      cachedTokens: serializer.fromJson<int?>(json['cachedTokens']),
      estimatedCost: serializer.fromJson<double?>(json['estimatedCost']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'tsMs': serializer.toJson<int>(tsMs),
      'siteId': serializer.toJson<String?>(siteId),
      'provider': serializer.toJson<String>(provider),
      'model': serializer.toJson<String>(model),
      'feature': serializer.toJson<String>(feature),
      'estimatedPromptTokens': serializer.toJson<int>(estimatedPromptTokens),
      'promptTokens': serializer.toJson<int>(promptTokens),
      'completionTokens': serializer.toJson<int>(completionTokens),
      'cachedTokens': serializer.toJson<int?>(cachedTokens),
      'estimatedCost': serializer.toJson<double?>(estimatedCost),
    };
  }

  LlmUsageLogRow copyWith({
    int? id,
    int? tsMs,
    Value<String?> siteId = const Value.absent(),
    String? provider,
    String? model,
    String? feature,
    int? estimatedPromptTokens,
    int? promptTokens,
    int? completionTokens,
    Value<int?> cachedTokens = const Value.absent(),
    Value<double?> estimatedCost = const Value.absent(),
  }) => LlmUsageLogRow(
    id: id ?? this.id,
    tsMs: tsMs ?? this.tsMs,
    siteId: siteId.present ? siteId.value : this.siteId,
    provider: provider ?? this.provider,
    model: model ?? this.model,
    feature: feature ?? this.feature,
    estimatedPromptTokens: estimatedPromptTokens ?? this.estimatedPromptTokens,
    promptTokens: promptTokens ?? this.promptTokens,
    completionTokens: completionTokens ?? this.completionTokens,
    cachedTokens: cachedTokens.present ? cachedTokens.value : this.cachedTokens,
    estimatedCost: estimatedCost.present
        ? estimatedCost.value
        : this.estimatedCost,
  );
  LlmUsageLogRow copyWithCompanion(LlmUsageLogTableCompanion data) {
    return LlmUsageLogRow(
      id: data.id.present ? data.id.value : this.id,
      tsMs: data.tsMs.present ? data.tsMs.value : this.tsMs,
      siteId: data.siteId.present ? data.siteId.value : this.siteId,
      provider: data.provider.present ? data.provider.value : this.provider,
      model: data.model.present ? data.model.value : this.model,
      feature: data.feature.present ? data.feature.value : this.feature,
      estimatedPromptTokens: data.estimatedPromptTokens.present
          ? data.estimatedPromptTokens.value
          : this.estimatedPromptTokens,
      promptTokens: data.promptTokens.present
          ? data.promptTokens.value
          : this.promptTokens,
      completionTokens: data.completionTokens.present
          ? data.completionTokens.value
          : this.completionTokens,
      cachedTokens: data.cachedTokens.present
          ? data.cachedTokens.value
          : this.cachedTokens,
      estimatedCost: data.estimatedCost.present
          ? data.estimatedCost.value
          : this.estimatedCost,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LlmUsageLogRow(')
          ..write('id: $id, ')
          ..write('tsMs: $tsMs, ')
          ..write('siteId: $siteId, ')
          ..write('provider: $provider, ')
          ..write('model: $model, ')
          ..write('feature: $feature, ')
          ..write('estimatedPromptTokens: $estimatedPromptTokens, ')
          ..write('promptTokens: $promptTokens, ')
          ..write('completionTokens: $completionTokens, ')
          ..write('cachedTokens: $cachedTokens, ')
          ..write('estimatedCost: $estimatedCost')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    tsMs,
    siteId,
    provider,
    model,
    feature,
    estimatedPromptTokens,
    promptTokens,
    completionTokens,
    cachedTokens,
    estimatedCost,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LlmUsageLogRow &&
          other.id == this.id &&
          other.tsMs == this.tsMs &&
          other.siteId == this.siteId &&
          other.provider == this.provider &&
          other.model == this.model &&
          other.feature == this.feature &&
          other.estimatedPromptTokens == this.estimatedPromptTokens &&
          other.promptTokens == this.promptTokens &&
          other.completionTokens == this.completionTokens &&
          other.cachedTokens == this.cachedTokens &&
          other.estimatedCost == this.estimatedCost);
}

class LlmUsageLogTableCompanion extends UpdateCompanion<LlmUsageLogRow> {
  final Value<int> id;
  final Value<int> tsMs;
  final Value<String?> siteId;
  final Value<String> provider;
  final Value<String> model;
  final Value<String> feature;
  final Value<int> estimatedPromptTokens;
  final Value<int> promptTokens;
  final Value<int> completionTokens;
  final Value<int?> cachedTokens;
  final Value<double?> estimatedCost;
  const LlmUsageLogTableCompanion({
    this.id = const Value.absent(),
    this.tsMs = const Value.absent(),
    this.siteId = const Value.absent(),
    this.provider = const Value.absent(),
    this.model = const Value.absent(),
    this.feature = const Value.absent(),
    this.estimatedPromptTokens = const Value.absent(),
    this.promptTokens = const Value.absent(),
    this.completionTokens = const Value.absent(),
    this.cachedTokens = const Value.absent(),
    this.estimatedCost = const Value.absent(),
  });
  LlmUsageLogTableCompanion.insert({
    this.id = const Value.absent(),
    required int tsMs,
    this.siteId = const Value.absent(),
    required String provider,
    required String model,
    required String feature,
    required int estimatedPromptTokens,
    required int promptTokens,
    required int completionTokens,
    this.cachedTokens = const Value.absent(),
    this.estimatedCost = const Value.absent(),
  }) : tsMs = Value(tsMs),
       provider = Value(provider),
       model = Value(model),
       feature = Value(feature),
       estimatedPromptTokens = Value(estimatedPromptTokens),
       promptTokens = Value(promptTokens),
       completionTokens = Value(completionTokens);
  static Insertable<LlmUsageLogRow> custom({
    Expression<int>? id,
    Expression<int>? tsMs,
    Expression<String>? siteId,
    Expression<String>? provider,
    Expression<String>? model,
    Expression<String>? feature,
    Expression<int>? estimatedPromptTokens,
    Expression<int>? promptTokens,
    Expression<int>? completionTokens,
    Expression<int>? cachedTokens,
    Expression<double>? estimatedCost,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (tsMs != null) 'ts_ms': tsMs,
      if (siteId != null) 'site_id': siteId,
      if (provider != null) 'provider': provider,
      if (model != null) 'model': model,
      if (feature != null) 'feature': feature,
      if (estimatedPromptTokens != null)
        'estimated_prompt_tokens': estimatedPromptTokens,
      if (promptTokens != null) 'prompt_tokens': promptTokens,
      if (completionTokens != null) 'completion_tokens': completionTokens,
      if (cachedTokens != null) 'cached_tokens': cachedTokens,
      if (estimatedCost != null) 'estimated_cost': estimatedCost,
    });
  }

  LlmUsageLogTableCompanion copyWith({
    Value<int>? id,
    Value<int>? tsMs,
    Value<String?>? siteId,
    Value<String>? provider,
    Value<String>? model,
    Value<String>? feature,
    Value<int>? estimatedPromptTokens,
    Value<int>? promptTokens,
    Value<int>? completionTokens,
    Value<int?>? cachedTokens,
    Value<double?>? estimatedCost,
  }) {
    return LlmUsageLogTableCompanion(
      id: id ?? this.id,
      tsMs: tsMs ?? this.tsMs,
      siteId: siteId ?? this.siteId,
      provider: provider ?? this.provider,
      model: model ?? this.model,
      feature: feature ?? this.feature,
      estimatedPromptTokens:
          estimatedPromptTokens ?? this.estimatedPromptTokens,
      promptTokens: promptTokens ?? this.promptTokens,
      completionTokens: completionTokens ?? this.completionTokens,
      cachedTokens: cachedTokens ?? this.cachedTokens,
      estimatedCost: estimatedCost ?? this.estimatedCost,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (tsMs.present) {
      map['ts_ms'] = Variable<int>(tsMs.value);
    }
    if (siteId.present) {
      map['site_id'] = Variable<String>(siteId.value);
    }
    if (provider.present) {
      map['provider'] = Variable<String>(provider.value);
    }
    if (model.present) {
      map['model'] = Variable<String>(model.value);
    }
    if (feature.present) {
      map['feature'] = Variable<String>(feature.value);
    }
    if (estimatedPromptTokens.present) {
      map['estimated_prompt_tokens'] = Variable<int>(
        estimatedPromptTokens.value,
      );
    }
    if (promptTokens.present) {
      map['prompt_tokens'] = Variable<int>(promptTokens.value);
    }
    if (completionTokens.present) {
      map['completion_tokens'] = Variable<int>(completionTokens.value);
    }
    if (cachedTokens.present) {
      map['cached_tokens'] = Variable<int>(cachedTokens.value);
    }
    if (estimatedCost.present) {
      map['estimated_cost'] = Variable<double>(estimatedCost.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LlmUsageLogTableCompanion(')
          ..write('id: $id, ')
          ..write('tsMs: $tsMs, ')
          ..write('siteId: $siteId, ')
          ..write('provider: $provider, ')
          ..write('model: $model, ')
          ..write('feature: $feature, ')
          ..write('estimatedPromptTokens: $estimatedPromptTokens, ')
          ..write('promptTokens: $promptTokens, ')
          ..write('completionTokens: $completionTokens, ')
          ..write('cachedTokens: $cachedTokens, ')
          ..write('estimatedCost: $estimatedCost')
          ..write(')'))
        .toString();
  }
}

class $ReadingActivityTableTable extends ReadingActivityTable
    with TableInfo<$ReadingActivityTableTable, ReadingActivityRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ReadingActivityTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _siteIdMeta = const VerificationMeta('siteId');
  @override
  late final GeneratedColumn<String> siteId = GeneratedColumn<String>(
    'site_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _dateKeyMeta = const VerificationMeta(
    'dateKey',
  );
  @override
  late final GeneratedColumn<String> dateKey = GeneratedColumn<String>(
    'date_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _hourBucketMeta = const VerificationMeta(
    'hourBucket',
  );
  @override
  late final GeneratedColumn<int> hourBucket = GeneratedColumn<int>(
    'hour_bucket',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _openedCountMeta = const VerificationMeta(
    'openedCount',
  );
  @override
  late final GeneratedColumn<int> openedCount = GeneratedColumn<int>(
    'opened_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _activeSecondsMeta = const VerificationMeta(
    'activeSeconds',
  );
  @override
  late final GeneratedColumn<int> activeSeconds = GeneratedColumn<int>(
    'active_seconds',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [
    siteId,
    dateKey,
    hourBucket,
    openedCount,
    activeSeconds,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'reading_activity';
  @override
  VerificationContext validateIntegrity(
    Insertable<ReadingActivityRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('site_id')) {
      context.handle(
        _siteIdMeta,
        siteId.isAcceptableOrUnknown(data['site_id']!, _siteIdMeta),
      );
    } else if (isInserting) {
      context.missing(_siteIdMeta);
    }
    if (data.containsKey('date_key')) {
      context.handle(
        _dateKeyMeta,
        dateKey.isAcceptableOrUnknown(data['date_key']!, _dateKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_dateKeyMeta);
    }
    if (data.containsKey('hour_bucket')) {
      context.handle(
        _hourBucketMeta,
        hourBucket.isAcceptableOrUnknown(data['hour_bucket']!, _hourBucketMeta),
      );
    } else if (isInserting) {
      context.missing(_hourBucketMeta);
    }
    if (data.containsKey('opened_count')) {
      context.handle(
        _openedCountMeta,
        openedCount.isAcceptableOrUnknown(
          data['opened_count']!,
          _openedCountMeta,
        ),
      );
    }
    if (data.containsKey('active_seconds')) {
      context.handle(
        _activeSecondsMeta,
        activeSeconds.isAcceptableOrUnknown(
          data['active_seconds']!,
          _activeSecondsMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {siteId, dateKey, hourBucket};
  @override
  ReadingActivityRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ReadingActivityRow(
      siteId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}site_id'],
      )!,
      dateKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}date_key'],
      )!,
      hourBucket: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}hour_bucket'],
      )!,
      openedCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}opened_count'],
      )!,
      activeSeconds: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}active_seconds'],
      )!,
    );
  }

  @override
  $ReadingActivityTableTable createAlias(String alias) {
    return $ReadingActivityTableTable(attachedDatabase, alias);
  }
}

class ReadingActivityRow extends DataClass
    implements Insertable<ReadingActivityRow> {
  final String siteId;
  final String dateKey;
  final int hourBucket;
  final int openedCount;
  final int activeSeconds;
  const ReadingActivityRow({
    required this.siteId,
    required this.dateKey,
    required this.hourBucket,
    required this.openedCount,
    required this.activeSeconds,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['site_id'] = Variable<String>(siteId);
    map['date_key'] = Variable<String>(dateKey);
    map['hour_bucket'] = Variable<int>(hourBucket);
    map['opened_count'] = Variable<int>(openedCount);
    map['active_seconds'] = Variable<int>(activeSeconds);
    return map;
  }

  ReadingActivityTableCompanion toCompanion(bool nullToAbsent) {
    return ReadingActivityTableCompanion(
      siteId: Value(siteId),
      dateKey: Value(dateKey),
      hourBucket: Value(hourBucket),
      openedCount: Value(openedCount),
      activeSeconds: Value(activeSeconds),
    );
  }

  factory ReadingActivityRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ReadingActivityRow(
      siteId: serializer.fromJson<String>(json['siteId']),
      dateKey: serializer.fromJson<String>(json['dateKey']),
      hourBucket: serializer.fromJson<int>(json['hourBucket']),
      openedCount: serializer.fromJson<int>(json['openedCount']),
      activeSeconds: serializer.fromJson<int>(json['activeSeconds']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'siteId': serializer.toJson<String>(siteId),
      'dateKey': serializer.toJson<String>(dateKey),
      'hourBucket': serializer.toJson<int>(hourBucket),
      'openedCount': serializer.toJson<int>(openedCount),
      'activeSeconds': serializer.toJson<int>(activeSeconds),
    };
  }

  ReadingActivityRow copyWith({
    String? siteId,
    String? dateKey,
    int? hourBucket,
    int? openedCount,
    int? activeSeconds,
  }) => ReadingActivityRow(
    siteId: siteId ?? this.siteId,
    dateKey: dateKey ?? this.dateKey,
    hourBucket: hourBucket ?? this.hourBucket,
    openedCount: openedCount ?? this.openedCount,
    activeSeconds: activeSeconds ?? this.activeSeconds,
  );
  ReadingActivityRow copyWithCompanion(ReadingActivityTableCompanion data) {
    return ReadingActivityRow(
      siteId: data.siteId.present ? data.siteId.value : this.siteId,
      dateKey: data.dateKey.present ? data.dateKey.value : this.dateKey,
      hourBucket: data.hourBucket.present
          ? data.hourBucket.value
          : this.hourBucket,
      openedCount: data.openedCount.present
          ? data.openedCount.value
          : this.openedCount,
      activeSeconds: data.activeSeconds.present
          ? data.activeSeconds.value
          : this.activeSeconds,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ReadingActivityRow(')
          ..write('siteId: $siteId, ')
          ..write('dateKey: $dateKey, ')
          ..write('hourBucket: $hourBucket, ')
          ..write('openedCount: $openedCount, ')
          ..write('activeSeconds: $activeSeconds')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(siteId, dateKey, hourBucket, openedCount, activeSeconds);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ReadingActivityRow &&
          other.siteId == this.siteId &&
          other.dateKey == this.dateKey &&
          other.hourBucket == this.hourBucket &&
          other.openedCount == this.openedCount &&
          other.activeSeconds == this.activeSeconds);
}

class ReadingActivityTableCompanion
    extends UpdateCompanion<ReadingActivityRow> {
  final Value<String> siteId;
  final Value<String> dateKey;
  final Value<int> hourBucket;
  final Value<int> openedCount;
  final Value<int> activeSeconds;
  final Value<int> rowid;
  const ReadingActivityTableCompanion({
    this.siteId = const Value.absent(),
    this.dateKey = const Value.absent(),
    this.hourBucket = const Value.absent(),
    this.openedCount = const Value.absent(),
    this.activeSeconds = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ReadingActivityTableCompanion.insert({
    required String siteId,
    required String dateKey,
    required int hourBucket,
    this.openedCount = const Value.absent(),
    this.activeSeconds = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : siteId = Value(siteId),
       dateKey = Value(dateKey),
       hourBucket = Value(hourBucket);
  static Insertable<ReadingActivityRow> custom({
    Expression<String>? siteId,
    Expression<String>? dateKey,
    Expression<int>? hourBucket,
    Expression<int>? openedCount,
    Expression<int>? activeSeconds,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (siteId != null) 'site_id': siteId,
      if (dateKey != null) 'date_key': dateKey,
      if (hourBucket != null) 'hour_bucket': hourBucket,
      if (openedCount != null) 'opened_count': openedCount,
      if (activeSeconds != null) 'active_seconds': activeSeconds,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ReadingActivityTableCompanion copyWith({
    Value<String>? siteId,
    Value<String>? dateKey,
    Value<int>? hourBucket,
    Value<int>? openedCount,
    Value<int>? activeSeconds,
    Value<int>? rowid,
  }) {
    return ReadingActivityTableCompanion(
      siteId: siteId ?? this.siteId,
      dateKey: dateKey ?? this.dateKey,
      hourBucket: hourBucket ?? this.hourBucket,
      openedCount: openedCount ?? this.openedCount,
      activeSeconds: activeSeconds ?? this.activeSeconds,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (siteId.present) {
      map['site_id'] = Variable<String>(siteId.value);
    }
    if (dateKey.present) {
      map['date_key'] = Variable<String>(dateKey.value);
    }
    if (hourBucket.present) {
      map['hour_bucket'] = Variable<int>(hourBucket.value);
    }
    if (openedCount.present) {
      map['opened_count'] = Variable<int>(openedCount.value);
    }
    if (activeSeconds.present) {
      map['active_seconds'] = Variable<int>(activeSeconds.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ReadingActivityTableCompanion(')
          ..write('siteId: $siteId, ')
          ..write('dateKey: $dateKey, ')
          ..write('hourBucket: $hourBucket, ')
          ..write('openedCount: $openedCount, ')
          ..write('activeSeconds: $activeSeconds, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $UserProfileCacheTableTable extends UserProfileCacheTable
    with TableInfo<$UserProfileCacheTableTable, UserProfileCacheRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $UserProfileCacheTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _siteIdMeta = const VerificationMeta('siteId');
  @override
  late final GeneratedColumn<String> siteId = GeneratedColumn<String>(
    'site_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _userIdMeta = const VerificationMeta('userId');
  @override
  late final GeneratedColumn<String> userId = GeneratedColumn<String>(
    'user_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _profileJsonMeta = const VerificationMeta(
    'profileJson',
  );
  @override
  late final GeneratedColumn<String> profileJson = GeneratedColumn<String>(
    'profile_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fetchedAtMsMeta = const VerificationMeta(
    'fetchedAtMs',
  );
  @override
  late final GeneratedColumn<int> fetchedAtMs = GeneratedColumn<int>(
    'fetched_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    siteId,
    userId,
    profileJson,
    fetchedAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'user_profile_cache';
  @override
  VerificationContext validateIntegrity(
    Insertable<UserProfileCacheRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('site_id')) {
      context.handle(
        _siteIdMeta,
        siteId.isAcceptableOrUnknown(data['site_id']!, _siteIdMeta),
      );
    } else if (isInserting) {
      context.missing(_siteIdMeta);
    }
    if (data.containsKey('user_id')) {
      context.handle(
        _userIdMeta,
        userId.isAcceptableOrUnknown(data['user_id']!, _userIdMeta),
      );
    } else if (isInserting) {
      context.missing(_userIdMeta);
    }
    if (data.containsKey('profile_json')) {
      context.handle(
        _profileJsonMeta,
        profileJson.isAcceptableOrUnknown(
          data['profile_json']!,
          _profileJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_profileJsonMeta);
    }
    if (data.containsKey('fetched_at_ms')) {
      context.handle(
        _fetchedAtMsMeta,
        fetchedAtMs.isAcceptableOrUnknown(
          data['fetched_at_ms']!,
          _fetchedAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_fetchedAtMsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {siteId, userId};
  @override
  UserProfileCacheRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return UserProfileCacheRow(
      siteId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}site_id'],
      )!,
      userId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}user_id'],
      )!,
      profileJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}profile_json'],
      )!,
      fetchedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}fetched_at_ms'],
      )!,
    );
  }

  @override
  $UserProfileCacheTableTable createAlias(String alias) {
    return $UserProfileCacheTableTable(attachedDatabase, alias);
  }
}

class UserProfileCacheRow extends DataClass
    implements Insertable<UserProfileCacheRow> {
  final String siteId;
  final String userId;
  final String profileJson;
  final int fetchedAtMs;
  const UserProfileCacheRow({
    required this.siteId,
    required this.userId,
    required this.profileJson,
    required this.fetchedAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['site_id'] = Variable<String>(siteId);
    map['user_id'] = Variable<String>(userId);
    map['profile_json'] = Variable<String>(profileJson);
    map['fetched_at_ms'] = Variable<int>(fetchedAtMs);
    return map;
  }

  UserProfileCacheTableCompanion toCompanion(bool nullToAbsent) {
    return UserProfileCacheTableCompanion(
      siteId: Value(siteId),
      userId: Value(userId),
      profileJson: Value(profileJson),
      fetchedAtMs: Value(fetchedAtMs),
    );
  }

  factory UserProfileCacheRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return UserProfileCacheRow(
      siteId: serializer.fromJson<String>(json['siteId']),
      userId: serializer.fromJson<String>(json['userId']),
      profileJson: serializer.fromJson<String>(json['profileJson']),
      fetchedAtMs: serializer.fromJson<int>(json['fetchedAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'siteId': serializer.toJson<String>(siteId),
      'userId': serializer.toJson<String>(userId),
      'profileJson': serializer.toJson<String>(profileJson),
      'fetchedAtMs': serializer.toJson<int>(fetchedAtMs),
    };
  }

  UserProfileCacheRow copyWith({
    String? siteId,
    String? userId,
    String? profileJson,
    int? fetchedAtMs,
  }) => UserProfileCacheRow(
    siteId: siteId ?? this.siteId,
    userId: userId ?? this.userId,
    profileJson: profileJson ?? this.profileJson,
    fetchedAtMs: fetchedAtMs ?? this.fetchedAtMs,
  );
  UserProfileCacheRow copyWithCompanion(UserProfileCacheTableCompanion data) {
    return UserProfileCacheRow(
      siteId: data.siteId.present ? data.siteId.value : this.siteId,
      userId: data.userId.present ? data.userId.value : this.userId,
      profileJson: data.profileJson.present
          ? data.profileJson.value
          : this.profileJson,
      fetchedAtMs: data.fetchedAtMs.present
          ? data.fetchedAtMs.value
          : this.fetchedAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('UserProfileCacheRow(')
          ..write('siteId: $siteId, ')
          ..write('userId: $userId, ')
          ..write('profileJson: $profileJson, ')
          ..write('fetchedAtMs: $fetchedAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(siteId, userId, profileJson, fetchedAtMs);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is UserProfileCacheRow &&
          other.siteId == this.siteId &&
          other.userId == this.userId &&
          other.profileJson == this.profileJson &&
          other.fetchedAtMs == this.fetchedAtMs);
}

class UserProfileCacheTableCompanion
    extends UpdateCompanion<UserProfileCacheRow> {
  final Value<String> siteId;
  final Value<String> userId;
  final Value<String> profileJson;
  final Value<int> fetchedAtMs;
  final Value<int> rowid;
  const UserProfileCacheTableCompanion({
    this.siteId = const Value.absent(),
    this.userId = const Value.absent(),
    this.profileJson = const Value.absent(),
    this.fetchedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  UserProfileCacheTableCompanion.insert({
    required String siteId,
    required String userId,
    required String profileJson,
    required int fetchedAtMs,
    this.rowid = const Value.absent(),
  }) : siteId = Value(siteId),
       userId = Value(userId),
       profileJson = Value(profileJson),
       fetchedAtMs = Value(fetchedAtMs);
  static Insertable<UserProfileCacheRow> custom({
    Expression<String>? siteId,
    Expression<String>? userId,
    Expression<String>? profileJson,
    Expression<int>? fetchedAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (siteId != null) 'site_id': siteId,
      if (userId != null) 'user_id': userId,
      if (profileJson != null) 'profile_json': profileJson,
      if (fetchedAtMs != null) 'fetched_at_ms': fetchedAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  UserProfileCacheTableCompanion copyWith({
    Value<String>? siteId,
    Value<String>? userId,
    Value<String>? profileJson,
    Value<int>? fetchedAtMs,
    Value<int>? rowid,
  }) {
    return UserProfileCacheTableCompanion(
      siteId: siteId ?? this.siteId,
      userId: userId ?? this.userId,
      profileJson: profileJson ?? this.profileJson,
      fetchedAtMs: fetchedAtMs ?? this.fetchedAtMs,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (siteId.present) {
      map['site_id'] = Variable<String>(siteId.value);
    }
    if (userId.present) {
      map['user_id'] = Variable<String>(userId.value);
    }
    if (profileJson.present) {
      map['profile_json'] = Variable<String>(profileJson.value);
    }
    if (fetchedAtMs.present) {
      map['fetched_at_ms'] = Variable<int>(fetchedAtMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('UserProfileCacheTableCompanion(')
          ..write('siteId: $siteId, ')
          ..write('userId: $userId, ')
          ..write('profileJson: $profileJson, ')
          ..write('fetchedAtMs: $fetchedAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $MemberTopicPageTableTable extends MemberTopicPageTable
    with TableInfo<$MemberTopicPageTableTable, MemberTopicPageRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $MemberTopicPageTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _siteIdMeta = const VerificationMeta('siteId');
  @override
  late final GeneratedColumn<String> siteId = GeneratedColumn<String>(
    'site_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _userIdMeta = const VerificationMeta('userId');
  @override
  late final GeneratedColumn<String> userId = GeneratedColumn<String>(
    'user_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pageMeta = const VerificationMeta('page');
  @override
  late final GeneratedColumn<int> page = GeneratedColumn<int>(
    'page',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _resultJsonMeta = const VerificationMeta(
    'resultJson',
  );
  @override
  late final GeneratedColumn<String> resultJson = GeneratedColumn<String>(
    'result_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fetchedAtMsMeta = const VerificationMeta(
    'fetchedAtMs',
  );
  @override
  late final GeneratedColumn<int> fetchedAtMs = GeneratedColumn<int>(
    'fetched_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    siteId,
    userId,
    page,
    resultJson,
    fetchedAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'member_topic_page';
  @override
  VerificationContext validateIntegrity(
    Insertable<MemberTopicPageRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('site_id')) {
      context.handle(
        _siteIdMeta,
        siteId.isAcceptableOrUnknown(data['site_id']!, _siteIdMeta),
      );
    } else if (isInserting) {
      context.missing(_siteIdMeta);
    }
    if (data.containsKey('user_id')) {
      context.handle(
        _userIdMeta,
        userId.isAcceptableOrUnknown(data['user_id']!, _userIdMeta),
      );
    } else if (isInserting) {
      context.missing(_userIdMeta);
    }
    if (data.containsKey('page')) {
      context.handle(
        _pageMeta,
        page.isAcceptableOrUnknown(data['page']!, _pageMeta),
      );
    } else if (isInserting) {
      context.missing(_pageMeta);
    }
    if (data.containsKey('result_json')) {
      context.handle(
        _resultJsonMeta,
        resultJson.isAcceptableOrUnknown(data['result_json']!, _resultJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_resultJsonMeta);
    }
    if (data.containsKey('fetched_at_ms')) {
      context.handle(
        _fetchedAtMsMeta,
        fetchedAtMs.isAcceptableOrUnknown(
          data['fetched_at_ms']!,
          _fetchedAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_fetchedAtMsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {siteId, userId, page};
  @override
  MemberTopicPageRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return MemberTopicPageRow(
      siteId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}site_id'],
      )!,
      userId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}user_id'],
      )!,
      page: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}page'],
      )!,
      resultJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}result_json'],
      )!,
      fetchedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}fetched_at_ms'],
      )!,
    );
  }

  @override
  $MemberTopicPageTableTable createAlias(String alias) {
    return $MemberTopicPageTableTable(attachedDatabase, alias);
  }
}

class MemberTopicPageRow extends DataClass
    implements Insertable<MemberTopicPageRow> {
  final String siteId;
  final String userId;
  final int page;
  final String resultJson;
  final int fetchedAtMs;
  const MemberTopicPageRow({
    required this.siteId,
    required this.userId,
    required this.page,
    required this.resultJson,
    required this.fetchedAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['site_id'] = Variable<String>(siteId);
    map['user_id'] = Variable<String>(userId);
    map['page'] = Variable<int>(page);
    map['result_json'] = Variable<String>(resultJson);
    map['fetched_at_ms'] = Variable<int>(fetchedAtMs);
    return map;
  }

  MemberTopicPageTableCompanion toCompanion(bool nullToAbsent) {
    return MemberTopicPageTableCompanion(
      siteId: Value(siteId),
      userId: Value(userId),
      page: Value(page),
      resultJson: Value(resultJson),
      fetchedAtMs: Value(fetchedAtMs),
    );
  }

  factory MemberTopicPageRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return MemberTopicPageRow(
      siteId: serializer.fromJson<String>(json['siteId']),
      userId: serializer.fromJson<String>(json['userId']),
      page: serializer.fromJson<int>(json['page']),
      resultJson: serializer.fromJson<String>(json['resultJson']),
      fetchedAtMs: serializer.fromJson<int>(json['fetchedAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'siteId': serializer.toJson<String>(siteId),
      'userId': serializer.toJson<String>(userId),
      'page': serializer.toJson<int>(page),
      'resultJson': serializer.toJson<String>(resultJson),
      'fetchedAtMs': serializer.toJson<int>(fetchedAtMs),
    };
  }

  MemberTopicPageRow copyWith({
    String? siteId,
    String? userId,
    int? page,
    String? resultJson,
    int? fetchedAtMs,
  }) => MemberTopicPageRow(
    siteId: siteId ?? this.siteId,
    userId: userId ?? this.userId,
    page: page ?? this.page,
    resultJson: resultJson ?? this.resultJson,
    fetchedAtMs: fetchedAtMs ?? this.fetchedAtMs,
  );
  MemberTopicPageRow copyWithCompanion(MemberTopicPageTableCompanion data) {
    return MemberTopicPageRow(
      siteId: data.siteId.present ? data.siteId.value : this.siteId,
      userId: data.userId.present ? data.userId.value : this.userId,
      page: data.page.present ? data.page.value : this.page,
      resultJson: data.resultJson.present
          ? data.resultJson.value
          : this.resultJson,
      fetchedAtMs: data.fetchedAtMs.present
          ? data.fetchedAtMs.value
          : this.fetchedAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('MemberTopicPageRow(')
          ..write('siteId: $siteId, ')
          ..write('userId: $userId, ')
          ..write('page: $page, ')
          ..write('resultJson: $resultJson, ')
          ..write('fetchedAtMs: $fetchedAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(siteId, userId, page, resultJson, fetchedAtMs);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MemberTopicPageRow &&
          other.siteId == this.siteId &&
          other.userId == this.userId &&
          other.page == this.page &&
          other.resultJson == this.resultJson &&
          other.fetchedAtMs == this.fetchedAtMs);
}

class MemberTopicPageTableCompanion
    extends UpdateCompanion<MemberTopicPageRow> {
  final Value<String> siteId;
  final Value<String> userId;
  final Value<int> page;
  final Value<String> resultJson;
  final Value<int> fetchedAtMs;
  final Value<int> rowid;
  const MemberTopicPageTableCompanion({
    this.siteId = const Value.absent(),
    this.userId = const Value.absent(),
    this.page = const Value.absent(),
    this.resultJson = const Value.absent(),
    this.fetchedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  MemberTopicPageTableCompanion.insert({
    required String siteId,
    required String userId,
    required int page,
    required String resultJson,
    required int fetchedAtMs,
    this.rowid = const Value.absent(),
  }) : siteId = Value(siteId),
       userId = Value(userId),
       page = Value(page),
       resultJson = Value(resultJson),
       fetchedAtMs = Value(fetchedAtMs);
  static Insertable<MemberTopicPageRow> custom({
    Expression<String>? siteId,
    Expression<String>? userId,
    Expression<int>? page,
    Expression<String>? resultJson,
    Expression<int>? fetchedAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (siteId != null) 'site_id': siteId,
      if (userId != null) 'user_id': userId,
      if (page != null) 'page': page,
      if (resultJson != null) 'result_json': resultJson,
      if (fetchedAtMs != null) 'fetched_at_ms': fetchedAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  MemberTopicPageTableCompanion copyWith({
    Value<String>? siteId,
    Value<String>? userId,
    Value<int>? page,
    Value<String>? resultJson,
    Value<int>? fetchedAtMs,
    Value<int>? rowid,
  }) {
    return MemberTopicPageTableCompanion(
      siteId: siteId ?? this.siteId,
      userId: userId ?? this.userId,
      page: page ?? this.page,
      resultJson: resultJson ?? this.resultJson,
      fetchedAtMs: fetchedAtMs ?? this.fetchedAtMs,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (siteId.present) {
      map['site_id'] = Variable<String>(siteId.value);
    }
    if (userId.present) {
      map['user_id'] = Variable<String>(userId.value);
    }
    if (page.present) {
      map['page'] = Variable<int>(page.value);
    }
    if (resultJson.present) {
      map['result_json'] = Variable<String>(resultJson.value);
    }
    if (fetchedAtMs.present) {
      map['fetched_at_ms'] = Variable<int>(fetchedAtMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MemberTopicPageTableCompanion(')
          ..write('siteId: $siteId, ')
          ..write('userId: $userId, ')
          ..write('page: $page, ')
          ..write('resultJson: $resultJson, ')
          ..write('fetchedAtMs: $fetchedAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$DejavuDatabase extends GeneratedDatabase {
  _$DejavuDatabase(QueryExecutor e) : super(e);
  $DejavuDatabaseManager get managers => $DejavuDatabaseManager(this);
  late final $PostCacheTableTable postCacheTable = $PostCacheTableTable(this);
  late final $ThreadPageTableTable threadPageTable = $ThreadPageTableTable(
    this,
  );
  late final $ThreadMetaTableTable threadMetaTable = $ThreadMetaTableTable(
    this,
  );
  late final $ThreadStatSnapshotTableTable threadStatSnapshotTable =
      $ThreadStatSnapshotTableTable(this);
  late final $ReadStateTableTable readStateTable = $ReadStateTableTable(this);
  late final $AiSummaryTableTable aiSummaryTable = $AiSummaryTableTable(this);
  late final $AiHotRadarTableTable aiHotRadarTable = $AiHotRadarTableTable(
    this,
  );
  late final $AiDailyDigestTableTable aiDailyDigestTable =
      $AiDailyDigestTableTable(this);
  late final $LlmUsageLogTableTable llmUsageLogTable = $LlmUsageLogTableTable(
    this,
  );
  late final $ReadingActivityTableTable readingActivityTable =
      $ReadingActivityTableTable(this);
  late final $UserProfileCacheTableTable userProfileCacheTable =
      $UserProfileCacheTableTable(this);
  late final $MemberTopicPageTableTable memberTopicPageTable =
      $MemberTopicPageTableTable(this);
  late final Index postCacheThreadIdx = Index(
    'post_cache_thread_idx',
    'CREATE INDEX post_cache_thread_idx ON post_cache (site_id, thread_id, sort_key)',
  );
  late final Index aiHotRadarLookupIdx = Index(
    'ai_hot_radar_lookup_idx',
    'CREATE INDEX ai_hot_radar_lookup_idx ON ai_hot_radar (site_id, board_scope, generated_at_ms)',
  );
  late final Index llmUsageLogTsIdx = Index(
    'llm_usage_log_ts_idx',
    'CREATE INDEX llm_usage_log_ts_idx ON llm_usage_log (ts_ms)',
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    postCacheTable,
    threadPageTable,
    threadMetaTable,
    threadStatSnapshotTable,
    readStateTable,
    aiSummaryTable,
    aiHotRadarTable,
    aiDailyDigestTable,
    llmUsageLogTable,
    readingActivityTable,
    userProfileCacheTable,
    memberTopicPageTable,
    postCacheThreadIdx,
    aiHotRadarLookupIdx,
    llmUsageLogTsIdx,
  ];
}

typedef $$PostCacheTableTableCreateCompanionBuilder =
    PostCacheTableCompanion Function({
      required String siteId,
      required String postId,
      required String threadId,
      required int sortKey,
      Value<int?> floor,
      required String authorName,
      required String authorId,
      required int postedAtMs,
      Value<int?> editedAtMs,
      Value<String?> editNote,
      Value<String?> clientTag,
      Value<String?> authorPreviewJson,
      required String rawHtml,
      required String contentJson,
      required int parserVersion,
      required String contentHash,
      Value<int?> changedAtMs,
      Value<bool> isDeleted,
      required int fetchedAtMs,
      Value<int> rowid,
    });
typedef $$PostCacheTableTableUpdateCompanionBuilder =
    PostCacheTableCompanion Function({
      Value<String> siteId,
      Value<String> postId,
      Value<String> threadId,
      Value<int> sortKey,
      Value<int?> floor,
      Value<String> authorName,
      Value<String> authorId,
      Value<int> postedAtMs,
      Value<int?> editedAtMs,
      Value<String?> editNote,
      Value<String?> clientTag,
      Value<String?> authorPreviewJson,
      Value<String> rawHtml,
      Value<String> contentJson,
      Value<int> parserVersion,
      Value<String> contentHash,
      Value<int?> changedAtMs,
      Value<bool> isDeleted,
      Value<int> fetchedAtMs,
      Value<int> rowid,
    });

class $$PostCacheTableTableFilterComposer
    extends Composer<_$DejavuDatabase, $PostCacheTableTable> {
  $$PostCacheTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get siteId => $composableBuilder(
    column: $table.siteId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get postId => $composableBuilder(
    column: $table.postId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get threadId => $composableBuilder(
    column: $table.threadId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sortKey => $composableBuilder(
    column: $table.sortKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get floor => $composableBuilder(
    column: $table.floor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get authorName => $composableBuilder(
    column: $table.authorName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get authorId => $composableBuilder(
    column: $table.authorId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get postedAtMs => $composableBuilder(
    column: $table.postedAtMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get editedAtMs => $composableBuilder(
    column: $table.editedAtMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get editNote => $composableBuilder(
    column: $table.editNote,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get clientTag => $composableBuilder(
    column: $table.clientTag,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get authorPreviewJson => $composableBuilder(
    column: $table.authorPreviewJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get rawHtml => $composableBuilder(
    column: $table.rawHtml,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get contentJson => $composableBuilder(
    column: $table.contentJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get parserVersion => $composableBuilder(
    column: $table.parserVersion,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get contentHash => $composableBuilder(
    column: $table.contentHash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get changedAtMs => $composableBuilder(
    column: $table.changedAtMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get fetchedAtMs => $composableBuilder(
    column: $table.fetchedAtMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PostCacheTableTableOrderingComposer
    extends Composer<_$DejavuDatabase, $PostCacheTableTable> {
  $$PostCacheTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get siteId => $composableBuilder(
    column: $table.siteId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get postId => $composableBuilder(
    column: $table.postId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get threadId => $composableBuilder(
    column: $table.threadId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sortKey => $composableBuilder(
    column: $table.sortKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get floor => $composableBuilder(
    column: $table.floor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get authorName => $composableBuilder(
    column: $table.authorName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get authorId => $composableBuilder(
    column: $table.authorId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get postedAtMs => $composableBuilder(
    column: $table.postedAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get editedAtMs => $composableBuilder(
    column: $table.editedAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get editNote => $composableBuilder(
    column: $table.editNote,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get clientTag => $composableBuilder(
    column: $table.clientTag,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get authorPreviewJson => $composableBuilder(
    column: $table.authorPreviewJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get rawHtml => $composableBuilder(
    column: $table.rawHtml,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get contentJson => $composableBuilder(
    column: $table.contentJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get parserVersion => $composableBuilder(
    column: $table.parserVersion,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get contentHash => $composableBuilder(
    column: $table.contentHash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get changedAtMs => $composableBuilder(
    column: $table.changedAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get fetchedAtMs => $composableBuilder(
    column: $table.fetchedAtMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PostCacheTableTableAnnotationComposer
    extends Composer<_$DejavuDatabase, $PostCacheTableTable> {
  $$PostCacheTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get siteId =>
      $composableBuilder(column: $table.siteId, builder: (column) => column);

  GeneratedColumn<String> get postId =>
      $composableBuilder(column: $table.postId, builder: (column) => column);

  GeneratedColumn<String> get threadId =>
      $composableBuilder(column: $table.threadId, builder: (column) => column);

  GeneratedColumn<int> get sortKey =>
      $composableBuilder(column: $table.sortKey, builder: (column) => column);

  GeneratedColumn<int> get floor =>
      $composableBuilder(column: $table.floor, builder: (column) => column);

  GeneratedColumn<String> get authorName => $composableBuilder(
    column: $table.authorName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get authorId =>
      $composableBuilder(column: $table.authorId, builder: (column) => column);

  GeneratedColumn<int> get postedAtMs => $composableBuilder(
    column: $table.postedAtMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get editedAtMs => $composableBuilder(
    column: $table.editedAtMs,
    builder: (column) => column,
  );

  GeneratedColumn<String> get editNote =>
      $composableBuilder(column: $table.editNote, builder: (column) => column);

  GeneratedColumn<String> get clientTag =>
      $composableBuilder(column: $table.clientTag, builder: (column) => column);

  GeneratedColumn<String> get authorPreviewJson => $composableBuilder(
    column: $table.authorPreviewJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get rawHtml =>
      $composableBuilder(column: $table.rawHtml, builder: (column) => column);

  GeneratedColumn<String> get contentJson => $composableBuilder(
    column: $table.contentJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get parserVersion => $composableBuilder(
    column: $table.parserVersion,
    builder: (column) => column,
  );

  GeneratedColumn<String> get contentHash => $composableBuilder(
    column: $table.contentHash,
    builder: (column) => column,
  );

  GeneratedColumn<int> get changedAtMs => $composableBuilder(
    column: $table.changedAtMs,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isDeleted =>
      $composableBuilder(column: $table.isDeleted, builder: (column) => column);

  GeneratedColumn<int> get fetchedAtMs => $composableBuilder(
    column: $table.fetchedAtMs,
    builder: (column) => column,
  );
}

class $$PostCacheTableTableTableManager
    extends
        RootTableManager<
          _$DejavuDatabase,
          $PostCacheTableTable,
          PostCacheRow,
          $$PostCacheTableTableFilterComposer,
          $$PostCacheTableTableOrderingComposer,
          $$PostCacheTableTableAnnotationComposer,
          $$PostCacheTableTableCreateCompanionBuilder,
          $$PostCacheTableTableUpdateCompanionBuilder,
          (
            PostCacheRow,
            BaseReferences<
              _$DejavuDatabase,
              $PostCacheTableTable,
              PostCacheRow
            >,
          ),
          PostCacheRow,
          PrefetchHooks Function()
        > {
  $$PostCacheTableTableTableManager(
    _$DejavuDatabase db,
    $PostCacheTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PostCacheTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PostCacheTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PostCacheTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> siteId = const Value.absent(),
                Value<String> postId = const Value.absent(),
                Value<String> threadId = const Value.absent(),
                Value<int> sortKey = const Value.absent(),
                Value<int?> floor = const Value.absent(),
                Value<String> authorName = const Value.absent(),
                Value<String> authorId = const Value.absent(),
                Value<int> postedAtMs = const Value.absent(),
                Value<int?> editedAtMs = const Value.absent(),
                Value<String?> editNote = const Value.absent(),
                Value<String?> clientTag = const Value.absent(),
                Value<String?> authorPreviewJson = const Value.absent(),
                Value<String> rawHtml = const Value.absent(),
                Value<String> contentJson = const Value.absent(),
                Value<int> parserVersion = const Value.absent(),
                Value<String> contentHash = const Value.absent(),
                Value<int?> changedAtMs = const Value.absent(),
                Value<bool> isDeleted = const Value.absent(),
                Value<int> fetchedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PostCacheTableCompanion(
                siteId: siteId,
                postId: postId,
                threadId: threadId,
                sortKey: sortKey,
                floor: floor,
                authorName: authorName,
                authorId: authorId,
                postedAtMs: postedAtMs,
                editedAtMs: editedAtMs,
                editNote: editNote,
                clientTag: clientTag,
                authorPreviewJson: authorPreviewJson,
                rawHtml: rawHtml,
                contentJson: contentJson,
                parserVersion: parserVersion,
                contentHash: contentHash,
                changedAtMs: changedAtMs,
                isDeleted: isDeleted,
                fetchedAtMs: fetchedAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String siteId,
                required String postId,
                required String threadId,
                required int sortKey,
                Value<int?> floor = const Value.absent(),
                required String authorName,
                required String authorId,
                required int postedAtMs,
                Value<int?> editedAtMs = const Value.absent(),
                Value<String?> editNote = const Value.absent(),
                Value<String?> clientTag = const Value.absent(),
                Value<String?> authorPreviewJson = const Value.absent(),
                required String rawHtml,
                required String contentJson,
                required int parserVersion,
                required String contentHash,
                Value<int?> changedAtMs = const Value.absent(),
                Value<bool> isDeleted = const Value.absent(),
                required int fetchedAtMs,
                Value<int> rowid = const Value.absent(),
              }) => PostCacheTableCompanion.insert(
                siteId: siteId,
                postId: postId,
                threadId: threadId,
                sortKey: sortKey,
                floor: floor,
                authorName: authorName,
                authorId: authorId,
                postedAtMs: postedAtMs,
                editedAtMs: editedAtMs,
                editNote: editNote,
                clientTag: clientTag,
                authorPreviewJson: authorPreviewJson,
                rawHtml: rawHtml,
                contentJson: contentJson,
                parserVersion: parserVersion,
                contentHash: contentHash,
                changedAtMs: changedAtMs,
                isDeleted: isDeleted,
                fetchedAtMs: fetchedAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PostCacheTableTable, PostCacheRow>(table),
                  BaseReferences<
                    _$DejavuDatabase,
                    $PostCacheTableTable,
                    PostCacheRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PostCacheTableTableProcessedTableManager =
    ProcessedTableManager<
      _$DejavuDatabase,
      $PostCacheTableTable,
      PostCacheRow,
      $$PostCacheTableTableFilterComposer,
      $$PostCacheTableTableOrderingComposer,
      $$PostCacheTableTableAnnotationComposer,
      $$PostCacheTableTableCreateCompanionBuilder,
      $$PostCacheTableTableUpdateCompanionBuilder,
      (
        PostCacheRow,
        BaseReferences<_$DejavuDatabase, $PostCacheTableTable, PostCacheRow>,
      ),
      PostCacheRow,
      PrefetchHooks Function()
    >;
typedef $$ThreadPageTableTableCreateCompanionBuilder =
    ThreadPageTableCompanion Function({
      required String siteId,
      required String threadId,
      required int page,
      required int firstSortKey,
      required int lastSortKey,
      required int postCount,
      required int fetchedAtMs,
      Value<int> rowid,
    });
typedef $$ThreadPageTableTableUpdateCompanionBuilder =
    ThreadPageTableCompanion Function({
      Value<String> siteId,
      Value<String> threadId,
      Value<int> page,
      Value<int> firstSortKey,
      Value<int> lastSortKey,
      Value<int> postCount,
      Value<int> fetchedAtMs,
      Value<int> rowid,
    });

class $$ThreadPageTableTableFilterComposer
    extends Composer<_$DejavuDatabase, $ThreadPageTableTable> {
  $$ThreadPageTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get siteId => $composableBuilder(
    column: $table.siteId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get threadId => $composableBuilder(
    column: $table.threadId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get page => $composableBuilder(
    column: $table.page,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get firstSortKey => $composableBuilder(
    column: $table.firstSortKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastSortKey => $composableBuilder(
    column: $table.lastSortKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get postCount => $composableBuilder(
    column: $table.postCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get fetchedAtMs => $composableBuilder(
    column: $table.fetchedAtMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ThreadPageTableTableOrderingComposer
    extends Composer<_$DejavuDatabase, $ThreadPageTableTable> {
  $$ThreadPageTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get siteId => $composableBuilder(
    column: $table.siteId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get threadId => $composableBuilder(
    column: $table.threadId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get page => $composableBuilder(
    column: $table.page,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get firstSortKey => $composableBuilder(
    column: $table.firstSortKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastSortKey => $composableBuilder(
    column: $table.lastSortKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get postCount => $composableBuilder(
    column: $table.postCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get fetchedAtMs => $composableBuilder(
    column: $table.fetchedAtMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ThreadPageTableTableAnnotationComposer
    extends Composer<_$DejavuDatabase, $ThreadPageTableTable> {
  $$ThreadPageTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get siteId =>
      $composableBuilder(column: $table.siteId, builder: (column) => column);

  GeneratedColumn<String> get threadId =>
      $composableBuilder(column: $table.threadId, builder: (column) => column);

  GeneratedColumn<int> get page =>
      $composableBuilder(column: $table.page, builder: (column) => column);

  GeneratedColumn<int> get firstSortKey => $composableBuilder(
    column: $table.firstSortKey,
    builder: (column) => column,
  );

  GeneratedColumn<int> get lastSortKey => $composableBuilder(
    column: $table.lastSortKey,
    builder: (column) => column,
  );

  GeneratedColumn<int> get postCount =>
      $composableBuilder(column: $table.postCount, builder: (column) => column);

  GeneratedColumn<int> get fetchedAtMs => $composableBuilder(
    column: $table.fetchedAtMs,
    builder: (column) => column,
  );
}

class $$ThreadPageTableTableTableManager
    extends
        RootTableManager<
          _$DejavuDatabase,
          $ThreadPageTableTable,
          ThreadPageRow,
          $$ThreadPageTableTableFilterComposer,
          $$ThreadPageTableTableOrderingComposer,
          $$ThreadPageTableTableAnnotationComposer,
          $$ThreadPageTableTableCreateCompanionBuilder,
          $$ThreadPageTableTableUpdateCompanionBuilder,
          (
            ThreadPageRow,
            BaseReferences<
              _$DejavuDatabase,
              $ThreadPageTableTable,
              ThreadPageRow
            >,
          ),
          ThreadPageRow,
          PrefetchHooks Function()
        > {
  $$ThreadPageTableTableTableManager(
    _$DejavuDatabase db,
    $ThreadPageTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ThreadPageTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ThreadPageTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ThreadPageTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> siteId = const Value.absent(),
                Value<String> threadId = const Value.absent(),
                Value<int> page = const Value.absent(),
                Value<int> firstSortKey = const Value.absent(),
                Value<int> lastSortKey = const Value.absent(),
                Value<int> postCount = const Value.absent(),
                Value<int> fetchedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ThreadPageTableCompanion(
                siteId: siteId,
                threadId: threadId,
                page: page,
                firstSortKey: firstSortKey,
                lastSortKey: lastSortKey,
                postCount: postCount,
                fetchedAtMs: fetchedAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String siteId,
                required String threadId,
                required int page,
                required int firstSortKey,
                required int lastSortKey,
                required int postCount,
                required int fetchedAtMs,
                Value<int> rowid = const Value.absent(),
              }) => ThreadPageTableCompanion.insert(
                siteId: siteId,
                threadId: threadId,
                page: page,
                firstSortKey: firstSortKey,
                lastSortKey: lastSortKey,
                postCount: postCount,
                fetchedAtMs: fetchedAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ThreadPageTableTable, ThreadPageRow>(table),
                  BaseReferences<
                    _$DejavuDatabase,
                    $ThreadPageTableTable,
                    ThreadPageRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ThreadPageTableTableProcessedTableManager =
    ProcessedTableManager<
      _$DejavuDatabase,
      $ThreadPageTableTable,
      ThreadPageRow,
      $$ThreadPageTableTableFilterComposer,
      $$ThreadPageTableTableOrderingComposer,
      $$ThreadPageTableTableAnnotationComposer,
      $$ThreadPageTableTableCreateCompanionBuilder,
      $$ThreadPageTableTableUpdateCompanionBuilder,
      (
        ThreadPageRow,
        BaseReferences<_$DejavuDatabase, $ThreadPageTableTable, ThreadPageRow>,
      ),
      ThreadPageRow,
      PrefetchHooks Function()
    >;
typedef $$ThreadMetaTableTableCreateCompanionBuilder =
    ThreadMetaTableCompanion Function({
      required String siteId,
      required String threadId,
      required String boardId,
      required String title,
      Value<String?> typeLabel,
      required String authorName,
      required String authorId,
      required int createdDateMs,
      Value<int> replyCount,
      Value<int> viewCount,
      required int lastPostAtMs,
      required String lastPosterName,
      Value<bool> isSticky,
      Value<bool> hasImage,
      Value<bool> isDigest,
      Value<int?> totalPages,
      Value<int?> listPage,
      Value<int?> listTotalPages,
      Value<int?> listFetchedAtMs,
      required int fetchedAtMs,
      Value<int> rowid,
    });
typedef $$ThreadMetaTableTableUpdateCompanionBuilder =
    ThreadMetaTableCompanion Function({
      Value<String> siteId,
      Value<String> threadId,
      Value<String> boardId,
      Value<String> title,
      Value<String?> typeLabel,
      Value<String> authorName,
      Value<String> authorId,
      Value<int> createdDateMs,
      Value<int> replyCount,
      Value<int> viewCount,
      Value<int> lastPostAtMs,
      Value<String> lastPosterName,
      Value<bool> isSticky,
      Value<bool> hasImage,
      Value<bool> isDigest,
      Value<int?> totalPages,
      Value<int?> listPage,
      Value<int?> listTotalPages,
      Value<int?> listFetchedAtMs,
      Value<int> fetchedAtMs,
      Value<int> rowid,
    });

class $$ThreadMetaTableTableFilterComposer
    extends Composer<_$DejavuDatabase, $ThreadMetaTableTable> {
  $$ThreadMetaTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get siteId => $composableBuilder(
    column: $table.siteId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get threadId => $composableBuilder(
    column: $table.threadId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get boardId => $composableBuilder(
    column: $table.boardId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get typeLabel => $composableBuilder(
    column: $table.typeLabel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get authorName => $composableBuilder(
    column: $table.authorName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get authorId => $composableBuilder(
    column: $table.authorId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdDateMs => $composableBuilder(
    column: $table.createdDateMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get replyCount => $composableBuilder(
    column: $table.replyCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get viewCount => $composableBuilder(
    column: $table.viewCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastPostAtMs => $composableBuilder(
    column: $table.lastPostAtMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastPosterName => $composableBuilder(
    column: $table.lastPosterName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isSticky => $composableBuilder(
    column: $table.isSticky,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get hasImage => $composableBuilder(
    column: $table.hasImage,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isDigest => $composableBuilder(
    column: $table.isDigest,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get totalPages => $composableBuilder(
    column: $table.totalPages,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get listPage => $composableBuilder(
    column: $table.listPage,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get listTotalPages => $composableBuilder(
    column: $table.listTotalPages,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get listFetchedAtMs => $composableBuilder(
    column: $table.listFetchedAtMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get fetchedAtMs => $composableBuilder(
    column: $table.fetchedAtMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ThreadMetaTableTableOrderingComposer
    extends Composer<_$DejavuDatabase, $ThreadMetaTableTable> {
  $$ThreadMetaTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get siteId => $composableBuilder(
    column: $table.siteId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get threadId => $composableBuilder(
    column: $table.threadId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get boardId => $composableBuilder(
    column: $table.boardId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get typeLabel => $composableBuilder(
    column: $table.typeLabel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get authorName => $composableBuilder(
    column: $table.authorName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get authorId => $composableBuilder(
    column: $table.authorId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdDateMs => $composableBuilder(
    column: $table.createdDateMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get replyCount => $composableBuilder(
    column: $table.replyCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get viewCount => $composableBuilder(
    column: $table.viewCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastPostAtMs => $composableBuilder(
    column: $table.lastPostAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastPosterName => $composableBuilder(
    column: $table.lastPosterName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isSticky => $composableBuilder(
    column: $table.isSticky,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get hasImage => $composableBuilder(
    column: $table.hasImage,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isDigest => $composableBuilder(
    column: $table.isDigest,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get totalPages => $composableBuilder(
    column: $table.totalPages,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get listPage => $composableBuilder(
    column: $table.listPage,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get listTotalPages => $composableBuilder(
    column: $table.listTotalPages,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get listFetchedAtMs => $composableBuilder(
    column: $table.listFetchedAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get fetchedAtMs => $composableBuilder(
    column: $table.fetchedAtMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ThreadMetaTableTableAnnotationComposer
    extends Composer<_$DejavuDatabase, $ThreadMetaTableTable> {
  $$ThreadMetaTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get siteId =>
      $composableBuilder(column: $table.siteId, builder: (column) => column);

  GeneratedColumn<String> get threadId =>
      $composableBuilder(column: $table.threadId, builder: (column) => column);

  GeneratedColumn<String> get boardId =>
      $composableBuilder(column: $table.boardId, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get typeLabel =>
      $composableBuilder(column: $table.typeLabel, builder: (column) => column);

  GeneratedColumn<String> get authorName => $composableBuilder(
    column: $table.authorName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get authorId =>
      $composableBuilder(column: $table.authorId, builder: (column) => column);

  GeneratedColumn<int> get createdDateMs => $composableBuilder(
    column: $table.createdDateMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get replyCount => $composableBuilder(
    column: $table.replyCount,
    builder: (column) => column,
  );

  GeneratedColumn<int> get viewCount =>
      $composableBuilder(column: $table.viewCount, builder: (column) => column);

  GeneratedColumn<int> get lastPostAtMs => $composableBuilder(
    column: $table.lastPostAtMs,
    builder: (column) => column,
  );

  GeneratedColumn<String> get lastPosterName => $composableBuilder(
    column: $table.lastPosterName,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isSticky =>
      $composableBuilder(column: $table.isSticky, builder: (column) => column);

  GeneratedColumn<bool> get hasImage =>
      $composableBuilder(column: $table.hasImage, builder: (column) => column);

  GeneratedColumn<bool> get isDigest =>
      $composableBuilder(column: $table.isDigest, builder: (column) => column);

  GeneratedColumn<int> get totalPages => $composableBuilder(
    column: $table.totalPages,
    builder: (column) => column,
  );

  GeneratedColumn<int> get listPage =>
      $composableBuilder(column: $table.listPage, builder: (column) => column);

  GeneratedColumn<int> get listTotalPages => $composableBuilder(
    column: $table.listTotalPages,
    builder: (column) => column,
  );

  GeneratedColumn<int> get listFetchedAtMs => $composableBuilder(
    column: $table.listFetchedAtMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get fetchedAtMs => $composableBuilder(
    column: $table.fetchedAtMs,
    builder: (column) => column,
  );
}

class $$ThreadMetaTableTableTableManager
    extends
        RootTableManager<
          _$DejavuDatabase,
          $ThreadMetaTableTable,
          ThreadMetaRow,
          $$ThreadMetaTableTableFilterComposer,
          $$ThreadMetaTableTableOrderingComposer,
          $$ThreadMetaTableTableAnnotationComposer,
          $$ThreadMetaTableTableCreateCompanionBuilder,
          $$ThreadMetaTableTableUpdateCompanionBuilder,
          (
            ThreadMetaRow,
            BaseReferences<
              _$DejavuDatabase,
              $ThreadMetaTableTable,
              ThreadMetaRow
            >,
          ),
          ThreadMetaRow,
          PrefetchHooks Function()
        > {
  $$ThreadMetaTableTableTableManager(
    _$DejavuDatabase db,
    $ThreadMetaTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ThreadMetaTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ThreadMetaTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ThreadMetaTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> siteId = const Value.absent(),
                Value<String> threadId = const Value.absent(),
                Value<String> boardId = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String?> typeLabel = const Value.absent(),
                Value<String> authorName = const Value.absent(),
                Value<String> authorId = const Value.absent(),
                Value<int> createdDateMs = const Value.absent(),
                Value<int> replyCount = const Value.absent(),
                Value<int> viewCount = const Value.absent(),
                Value<int> lastPostAtMs = const Value.absent(),
                Value<String> lastPosterName = const Value.absent(),
                Value<bool> isSticky = const Value.absent(),
                Value<bool> hasImage = const Value.absent(),
                Value<bool> isDigest = const Value.absent(),
                Value<int?> totalPages = const Value.absent(),
                Value<int?> listPage = const Value.absent(),
                Value<int?> listTotalPages = const Value.absent(),
                Value<int?> listFetchedAtMs = const Value.absent(),
                Value<int> fetchedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ThreadMetaTableCompanion(
                siteId: siteId,
                threadId: threadId,
                boardId: boardId,
                title: title,
                typeLabel: typeLabel,
                authorName: authorName,
                authorId: authorId,
                createdDateMs: createdDateMs,
                replyCount: replyCount,
                viewCount: viewCount,
                lastPostAtMs: lastPostAtMs,
                lastPosterName: lastPosterName,
                isSticky: isSticky,
                hasImage: hasImage,
                isDigest: isDigest,
                totalPages: totalPages,
                listPage: listPage,
                listTotalPages: listTotalPages,
                listFetchedAtMs: listFetchedAtMs,
                fetchedAtMs: fetchedAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String siteId,
                required String threadId,
                required String boardId,
                required String title,
                Value<String?> typeLabel = const Value.absent(),
                required String authorName,
                required String authorId,
                required int createdDateMs,
                Value<int> replyCount = const Value.absent(),
                Value<int> viewCount = const Value.absent(),
                required int lastPostAtMs,
                required String lastPosterName,
                Value<bool> isSticky = const Value.absent(),
                Value<bool> hasImage = const Value.absent(),
                Value<bool> isDigest = const Value.absent(),
                Value<int?> totalPages = const Value.absent(),
                Value<int?> listPage = const Value.absent(),
                Value<int?> listTotalPages = const Value.absent(),
                Value<int?> listFetchedAtMs = const Value.absent(),
                required int fetchedAtMs,
                Value<int> rowid = const Value.absent(),
              }) => ThreadMetaTableCompanion.insert(
                siteId: siteId,
                threadId: threadId,
                boardId: boardId,
                title: title,
                typeLabel: typeLabel,
                authorName: authorName,
                authorId: authorId,
                createdDateMs: createdDateMs,
                replyCount: replyCount,
                viewCount: viewCount,
                lastPostAtMs: lastPostAtMs,
                lastPosterName: lastPosterName,
                isSticky: isSticky,
                hasImage: hasImage,
                isDigest: isDigest,
                totalPages: totalPages,
                listPage: listPage,
                listTotalPages: listTotalPages,
                listFetchedAtMs: listFetchedAtMs,
                fetchedAtMs: fetchedAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ThreadMetaTableTable, ThreadMetaRow>(table),
                  BaseReferences<
                    _$DejavuDatabase,
                    $ThreadMetaTableTable,
                    ThreadMetaRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ThreadMetaTableTableProcessedTableManager =
    ProcessedTableManager<
      _$DejavuDatabase,
      $ThreadMetaTableTable,
      ThreadMetaRow,
      $$ThreadMetaTableTableFilterComposer,
      $$ThreadMetaTableTableOrderingComposer,
      $$ThreadMetaTableTableAnnotationComposer,
      $$ThreadMetaTableTableCreateCompanionBuilder,
      $$ThreadMetaTableTableUpdateCompanionBuilder,
      (
        ThreadMetaRow,
        BaseReferences<_$DejavuDatabase, $ThreadMetaTableTable, ThreadMetaRow>,
      ),
      ThreadMetaRow,
      PrefetchHooks Function()
    >;
typedef $$ThreadStatSnapshotTableTableCreateCompanionBuilder =
    ThreadStatSnapshotTableCompanion Function({
      required String siteId,
      required String threadId,
      required int tsMs,
      required int replyCount,
      required int viewCount,
      Value<int> rowid,
    });
typedef $$ThreadStatSnapshotTableTableUpdateCompanionBuilder =
    ThreadStatSnapshotTableCompanion Function({
      Value<String> siteId,
      Value<String> threadId,
      Value<int> tsMs,
      Value<int> replyCount,
      Value<int> viewCount,
      Value<int> rowid,
    });

class $$ThreadStatSnapshotTableTableFilterComposer
    extends Composer<_$DejavuDatabase, $ThreadStatSnapshotTableTable> {
  $$ThreadStatSnapshotTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get siteId => $composableBuilder(
    column: $table.siteId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get threadId => $composableBuilder(
    column: $table.threadId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get tsMs => $composableBuilder(
    column: $table.tsMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get replyCount => $composableBuilder(
    column: $table.replyCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get viewCount => $composableBuilder(
    column: $table.viewCount,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ThreadStatSnapshotTableTableOrderingComposer
    extends Composer<_$DejavuDatabase, $ThreadStatSnapshotTableTable> {
  $$ThreadStatSnapshotTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get siteId => $composableBuilder(
    column: $table.siteId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get threadId => $composableBuilder(
    column: $table.threadId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get tsMs => $composableBuilder(
    column: $table.tsMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get replyCount => $composableBuilder(
    column: $table.replyCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get viewCount => $composableBuilder(
    column: $table.viewCount,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ThreadStatSnapshotTableTableAnnotationComposer
    extends Composer<_$DejavuDatabase, $ThreadStatSnapshotTableTable> {
  $$ThreadStatSnapshotTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get siteId =>
      $composableBuilder(column: $table.siteId, builder: (column) => column);

  GeneratedColumn<String> get threadId =>
      $composableBuilder(column: $table.threadId, builder: (column) => column);

  GeneratedColumn<int> get tsMs =>
      $composableBuilder(column: $table.tsMs, builder: (column) => column);

  GeneratedColumn<int> get replyCount => $composableBuilder(
    column: $table.replyCount,
    builder: (column) => column,
  );

  GeneratedColumn<int> get viewCount =>
      $composableBuilder(column: $table.viewCount, builder: (column) => column);
}

class $$ThreadStatSnapshotTableTableTableManager
    extends
        RootTableManager<
          _$DejavuDatabase,
          $ThreadStatSnapshotTableTable,
          ThreadStatSnapshotRow,
          $$ThreadStatSnapshotTableTableFilterComposer,
          $$ThreadStatSnapshotTableTableOrderingComposer,
          $$ThreadStatSnapshotTableTableAnnotationComposer,
          $$ThreadStatSnapshotTableTableCreateCompanionBuilder,
          $$ThreadStatSnapshotTableTableUpdateCompanionBuilder,
          (
            ThreadStatSnapshotRow,
            BaseReferences<
              _$DejavuDatabase,
              $ThreadStatSnapshotTableTable,
              ThreadStatSnapshotRow
            >,
          ),
          ThreadStatSnapshotRow,
          PrefetchHooks Function()
        > {
  $$ThreadStatSnapshotTableTableTableManager(
    _$DejavuDatabase db,
    $ThreadStatSnapshotTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ThreadStatSnapshotTableTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$ThreadStatSnapshotTableTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$ThreadStatSnapshotTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> siteId = const Value.absent(),
                Value<String> threadId = const Value.absent(),
                Value<int> tsMs = const Value.absent(),
                Value<int> replyCount = const Value.absent(),
                Value<int> viewCount = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ThreadStatSnapshotTableCompanion(
                siteId: siteId,
                threadId: threadId,
                tsMs: tsMs,
                replyCount: replyCount,
                viewCount: viewCount,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String siteId,
                required String threadId,
                required int tsMs,
                required int replyCount,
                required int viewCount,
                Value<int> rowid = const Value.absent(),
              }) => ThreadStatSnapshotTableCompanion.insert(
                siteId: siteId,
                threadId: threadId,
                tsMs: tsMs,
                replyCount: replyCount,
                viewCount: viewCount,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $ThreadStatSnapshotTableTable,
                    ThreadStatSnapshotRow
                  >(table),
                  BaseReferences<
                    _$DejavuDatabase,
                    $ThreadStatSnapshotTableTable,
                    ThreadStatSnapshotRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ThreadStatSnapshotTableTableProcessedTableManager =
    ProcessedTableManager<
      _$DejavuDatabase,
      $ThreadStatSnapshotTableTable,
      ThreadStatSnapshotRow,
      $$ThreadStatSnapshotTableTableFilterComposer,
      $$ThreadStatSnapshotTableTableOrderingComposer,
      $$ThreadStatSnapshotTableTableAnnotationComposer,
      $$ThreadStatSnapshotTableTableCreateCompanionBuilder,
      $$ThreadStatSnapshotTableTableUpdateCompanionBuilder,
      (
        ThreadStatSnapshotRow,
        BaseReferences<
          _$DejavuDatabase,
          $ThreadStatSnapshotTableTable,
          ThreadStatSnapshotRow
        >,
      ),
      ThreadStatSnapshotRow,
      PrefetchHooks Function()
    >;
typedef $$ReadStateTableTableCreateCompanionBuilder =
    ReadStateTableCompanion Function({
      required String siteId,
      required String threadId,
      Value<String?> lastReadPostId,
      Value<int?> lastReadSortKey,
      required int lastOpenedAtMs,
      Value<int?> lastReadReplyCount,
      Value<int> rowid,
    });
typedef $$ReadStateTableTableUpdateCompanionBuilder =
    ReadStateTableCompanion Function({
      Value<String> siteId,
      Value<String> threadId,
      Value<String?> lastReadPostId,
      Value<int?> lastReadSortKey,
      Value<int> lastOpenedAtMs,
      Value<int?> lastReadReplyCount,
      Value<int> rowid,
    });

class $$ReadStateTableTableFilterComposer
    extends Composer<_$DejavuDatabase, $ReadStateTableTable> {
  $$ReadStateTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get siteId => $composableBuilder(
    column: $table.siteId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get threadId => $composableBuilder(
    column: $table.threadId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastReadPostId => $composableBuilder(
    column: $table.lastReadPostId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastReadSortKey => $composableBuilder(
    column: $table.lastReadSortKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastOpenedAtMs => $composableBuilder(
    column: $table.lastOpenedAtMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastReadReplyCount => $composableBuilder(
    column: $table.lastReadReplyCount,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ReadStateTableTableOrderingComposer
    extends Composer<_$DejavuDatabase, $ReadStateTableTable> {
  $$ReadStateTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get siteId => $composableBuilder(
    column: $table.siteId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get threadId => $composableBuilder(
    column: $table.threadId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastReadPostId => $composableBuilder(
    column: $table.lastReadPostId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastReadSortKey => $composableBuilder(
    column: $table.lastReadSortKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastOpenedAtMs => $composableBuilder(
    column: $table.lastOpenedAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastReadReplyCount => $composableBuilder(
    column: $table.lastReadReplyCount,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ReadStateTableTableAnnotationComposer
    extends Composer<_$DejavuDatabase, $ReadStateTableTable> {
  $$ReadStateTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get siteId =>
      $composableBuilder(column: $table.siteId, builder: (column) => column);

  GeneratedColumn<String> get threadId =>
      $composableBuilder(column: $table.threadId, builder: (column) => column);

  GeneratedColumn<String> get lastReadPostId => $composableBuilder(
    column: $table.lastReadPostId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get lastReadSortKey => $composableBuilder(
    column: $table.lastReadSortKey,
    builder: (column) => column,
  );

  GeneratedColumn<int> get lastOpenedAtMs => $composableBuilder(
    column: $table.lastOpenedAtMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get lastReadReplyCount => $composableBuilder(
    column: $table.lastReadReplyCount,
    builder: (column) => column,
  );
}

class $$ReadStateTableTableTableManager
    extends
        RootTableManager<
          _$DejavuDatabase,
          $ReadStateTableTable,
          ReadStateRow,
          $$ReadStateTableTableFilterComposer,
          $$ReadStateTableTableOrderingComposer,
          $$ReadStateTableTableAnnotationComposer,
          $$ReadStateTableTableCreateCompanionBuilder,
          $$ReadStateTableTableUpdateCompanionBuilder,
          (
            ReadStateRow,
            BaseReferences<
              _$DejavuDatabase,
              $ReadStateTableTable,
              ReadStateRow
            >,
          ),
          ReadStateRow,
          PrefetchHooks Function()
        > {
  $$ReadStateTableTableTableManager(
    _$DejavuDatabase db,
    $ReadStateTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ReadStateTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ReadStateTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ReadStateTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> siteId = const Value.absent(),
                Value<String> threadId = const Value.absent(),
                Value<String?> lastReadPostId = const Value.absent(),
                Value<int?> lastReadSortKey = const Value.absent(),
                Value<int> lastOpenedAtMs = const Value.absent(),
                Value<int?> lastReadReplyCount = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ReadStateTableCompanion(
                siteId: siteId,
                threadId: threadId,
                lastReadPostId: lastReadPostId,
                lastReadSortKey: lastReadSortKey,
                lastOpenedAtMs: lastOpenedAtMs,
                lastReadReplyCount: lastReadReplyCount,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String siteId,
                required String threadId,
                Value<String?> lastReadPostId = const Value.absent(),
                Value<int?> lastReadSortKey = const Value.absent(),
                required int lastOpenedAtMs,
                Value<int?> lastReadReplyCount = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ReadStateTableCompanion.insert(
                siteId: siteId,
                threadId: threadId,
                lastReadPostId: lastReadPostId,
                lastReadSortKey: lastReadSortKey,
                lastOpenedAtMs: lastOpenedAtMs,
                lastReadReplyCount: lastReadReplyCount,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ReadStateTableTable, ReadStateRow>(table),
                  BaseReferences<
                    _$DejavuDatabase,
                    $ReadStateTableTable,
                    ReadStateRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ReadStateTableTableProcessedTableManager =
    ProcessedTableManager<
      _$DejavuDatabase,
      $ReadStateTableTable,
      ReadStateRow,
      $$ReadStateTableTableFilterComposer,
      $$ReadStateTableTableOrderingComposer,
      $$ReadStateTableTableAnnotationComposer,
      $$ReadStateTableTableCreateCompanionBuilder,
      $$ReadStateTableTableUpdateCompanionBuilder,
      (
        ReadStateRow,
        BaseReferences<_$DejavuDatabase, $ReadStateTableTable, ReadStateRow>,
      ),
      ReadStateRow,
      PrefetchHooks Function()
    >;
typedef $$AiSummaryTableTableCreateCompanionBuilder =
    AiSummaryTableCompanion Function({
      required String siteId,
      required String threadId,
      required int coveredUntilSortKey,
      required int coveredPostCount,
      required String summaryMd,
      required String postIdsBySequenceJson,
      Value<String> mode,
      required String model,
      required int promptVersion,
      required int createdAtMs,
      Value<int> rowid,
    });
typedef $$AiSummaryTableTableUpdateCompanionBuilder =
    AiSummaryTableCompanion Function({
      Value<String> siteId,
      Value<String> threadId,
      Value<int> coveredUntilSortKey,
      Value<int> coveredPostCount,
      Value<String> summaryMd,
      Value<String> postIdsBySequenceJson,
      Value<String> mode,
      Value<String> model,
      Value<int> promptVersion,
      Value<int> createdAtMs,
      Value<int> rowid,
    });

class $$AiSummaryTableTableFilterComposer
    extends Composer<_$DejavuDatabase, $AiSummaryTableTable> {
  $$AiSummaryTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get siteId => $composableBuilder(
    column: $table.siteId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get threadId => $composableBuilder(
    column: $table.threadId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get coveredUntilSortKey => $composableBuilder(
    column: $table.coveredUntilSortKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get coveredPostCount => $composableBuilder(
    column: $table.coveredPostCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get summaryMd => $composableBuilder(
    column: $table.summaryMd,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get postIdsBySequenceJson => $composableBuilder(
    column: $table.postIdsBySequenceJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get model => $composableBuilder(
    column: $table.model,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get promptVersion => $composableBuilder(
    column: $table.promptVersion,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AiSummaryTableTableOrderingComposer
    extends Composer<_$DejavuDatabase, $AiSummaryTableTable> {
  $$AiSummaryTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get siteId => $composableBuilder(
    column: $table.siteId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get threadId => $composableBuilder(
    column: $table.threadId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get coveredUntilSortKey => $composableBuilder(
    column: $table.coveredUntilSortKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get coveredPostCount => $composableBuilder(
    column: $table.coveredPostCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get summaryMd => $composableBuilder(
    column: $table.summaryMd,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get postIdsBySequenceJson => $composableBuilder(
    column: $table.postIdsBySequenceJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get model => $composableBuilder(
    column: $table.model,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get promptVersion => $composableBuilder(
    column: $table.promptVersion,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AiSummaryTableTableAnnotationComposer
    extends Composer<_$DejavuDatabase, $AiSummaryTableTable> {
  $$AiSummaryTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get siteId =>
      $composableBuilder(column: $table.siteId, builder: (column) => column);

  GeneratedColumn<String> get threadId =>
      $composableBuilder(column: $table.threadId, builder: (column) => column);

  GeneratedColumn<int> get coveredUntilSortKey => $composableBuilder(
    column: $table.coveredUntilSortKey,
    builder: (column) => column,
  );

  GeneratedColumn<int> get coveredPostCount => $composableBuilder(
    column: $table.coveredPostCount,
    builder: (column) => column,
  );

  GeneratedColumn<String> get summaryMd =>
      $composableBuilder(column: $table.summaryMd, builder: (column) => column);

  GeneratedColumn<String> get postIdsBySequenceJson => $composableBuilder(
    column: $table.postIdsBySequenceJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get mode =>
      $composableBuilder(column: $table.mode, builder: (column) => column);

  GeneratedColumn<String> get model =>
      $composableBuilder(column: $table.model, builder: (column) => column);

  GeneratedColumn<int> get promptVersion => $composableBuilder(
    column: $table.promptVersion,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => column,
  );
}

class $$AiSummaryTableTableTableManager
    extends
        RootTableManager<
          _$DejavuDatabase,
          $AiSummaryTableTable,
          AiSummaryRow,
          $$AiSummaryTableTableFilterComposer,
          $$AiSummaryTableTableOrderingComposer,
          $$AiSummaryTableTableAnnotationComposer,
          $$AiSummaryTableTableCreateCompanionBuilder,
          $$AiSummaryTableTableUpdateCompanionBuilder,
          (
            AiSummaryRow,
            BaseReferences<
              _$DejavuDatabase,
              $AiSummaryTableTable,
              AiSummaryRow
            >,
          ),
          AiSummaryRow,
          PrefetchHooks Function()
        > {
  $$AiSummaryTableTableTableManager(
    _$DejavuDatabase db,
    $AiSummaryTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AiSummaryTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AiSummaryTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AiSummaryTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> siteId = const Value.absent(),
                Value<String> threadId = const Value.absent(),
                Value<int> coveredUntilSortKey = const Value.absent(),
                Value<int> coveredPostCount = const Value.absent(),
                Value<String> summaryMd = const Value.absent(),
                Value<String> postIdsBySequenceJson = const Value.absent(),
                Value<String> mode = const Value.absent(),
                Value<String> model = const Value.absent(),
                Value<int> promptVersion = const Value.absent(),
                Value<int> createdAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AiSummaryTableCompanion(
                siteId: siteId,
                threadId: threadId,
                coveredUntilSortKey: coveredUntilSortKey,
                coveredPostCount: coveredPostCount,
                summaryMd: summaryMd,
                postIdsBySequenceJson: postIdsBySequenceJson,
                mode: mode,
                model: model,
                promptVersion: promptVersion,
                createdAtMs: createdAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String siteId,
                required String threadId,
                required int coveredUntilSortKey,
                required int coveredPostCount,
                required String summaryMd,
                required String postIdsBySequenceJson,
                Value<String> mode = const Value.absent(),
                required String model,
                required int promptVersion,
                required int createdAtMs,
                Value<int> rowid = const Value.absent(),
              }) => AiSummaryTableCompanion.insert(
                siteId: siteId,
                threadId: threadId,
                coveredUntilSortKey: coveredUntilSortKey,
                coveredPostCount: coveredPostCount,
                summaryMd: summaryMd,
                postIdsBySequenceJson: postIdsBySequenceJson,
                mode: mode,
                model: model,
                promptVersion: promptVersion,
                createdAtMs: createdAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AiSummaryTableTable, AiSummaryRow>(table),
                  BaseReferences<
                    _$DejavuDatabase,
                    $AiSummaryTableTable,
                    AiSummaryRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AiSummaryTableTableProcessedTableManager =
    ProcessedTableManager<
      _$DejavuDatabase,
      $AiSummaryTableTable,
      AiSummaryRow,
      $$AiSummaryTableTableFilterComposer,
      $$AiSummaryTableTableOrderingComposer,
      $$AiSummaryTableTableAnnotationComposer,
      $$AiSummaryTableTableCreateCompanionBuilder,
      $$AiSummaryTableTableUpdateCompanionBuilder,
      (
        AiSummaryRow,
        BaseReferences<_$DejavuDatabase, $AiSummaryTableTable, AiSummaryRow>,
      ),
      AiSummaryRow,
      PrefetchHooks Function()
    >;
typedef $$AiHotRadarTableTableCreateCompanionBuilder =
    AiHotRadarTableCompanion Function({
      Value<int> id,
      required String siteId,
      required String boardScope,
      required int generatedAtMs,
      required String itemsJson,
      Value<String?> model,
    });
typedef $$AiHotRadarTableTableUpdateCompanionBuilder =
    AiHotRadarTableCompanion Function({
      Value<int> id,
      Value<String> siteId,
      Value<String> boardScope,
      Value<int> generatedAtMs,
      Value<String> itemsJson,
      Value<String?> model,
    });

class $$AiHotRadarTableTableFilterComposer
    extends Composer<_$DejavuDatabase, $AiHotRadarTableTable> {
  $$AiHotRadarTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get siteId => $composableBuilder(
    column: $table.siteId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get boardScope => $composableBuilder(
    column: $table.boardScope,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get generatedAtMs => $composableBuilder(
    column: $table.generatedAtMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get itemsJson => $composableBuilder(
    column: $table.itemsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get model => $composableBuilder(
    column: $table.model,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AiHotRadarTableTableOrderingComposer
    extends Composer<_$DejavuDatabase, $AiHotRadarTableTable> {
  $$AiHotRadarTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get siteId => $composableBuilder(
    column: $table.siteId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get boardScope => $composableBuilder(
    column: $table.boardScope,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get generatedAtMs => $composableBuilder(
    column: $table.generatedAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get itemsJson => $composableBuilder(
    column: $table.itemsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get model => $composableBuilder(
    column: $table.model,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AiHotRadarTableTableAnnotationComposer
    extends Composer<_$DejavuDatabase, $AiHotRadarTableTable> {
  $$AiHotRadarTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get siteId =>
      $composableBuilder(column: $table.siteId, builder: (column) => column);

  GeneratedColumn<String> get boardScope => $composableBuilder(
    column: $table.boardScope,
    builder: (column) => column,
  );

  GeneratedColumn<int> get generatedAtMs => $composableBuilder(
    column: $table.generatedAtMs,
    builder: (column) => column,
  );

  GeneratedColumn<String> get itemsJson =>
      $composableBuilder(column: $table.itemsJson, builder: (column) => column);

  GeneratedColumn<String> get model =>
      $composableBuilder(column: $table.model, builder: (column) => column);
}

class $$AiHotRadarTableTableTableManager
    extends
        RootTableManager<
          _$DejavuDatabase,
          $AiHotRadarTableTable,
          AiHotRadarRow,
          $$AiHotRadarTableTableFilterComposer,
          $$AiHotRadarTableTableOrderingComposer,
          $$AiHotRadarTableTableAnnotationComposer,
          $$AiHotRadarTableTableCreateCompanionBuilder,
          $$AiHotRadarTableTableUpdateCompanionBuilder,
          (
            AiHotRadarRow,
            BaseReferences<
              _$DejavuDatabase,
              $AiHotRadarTableTable,
              AiHotRadarRow
            >,
          ),
          AiHotRadarRow,
          PrefetchHooks Function()
        > {
  $$AiHotRadarTableTableTableManager(
    _$DejavuDatabase db,
    $AiHotRadarTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AiHotRadarTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AiHotRadarTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AiHotRadarTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> siteId = const Value.absent(),
                Value<String> boardScope = const Value.absent(),
                Value<int> generatedAtMs = const Value.absent(),
                Value<String> itemsJson = const Value.absent(),
                Value<String?> model = const Value.absent(),
              }) => AiHotRadarTableCompanion(
                id: id,
                siteId: siteId,
                boardScope: boardScope,
                generatedAtMs: generatedAtMs,
                itemsJson: itemsJson,
                model: model,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String siteId,
                required String boardScope,
                required int generatedAtMs,
                required String itemsJson,
                Value<String?> model = const Value.absent(),
              }) => AiHotRadarTableCompanion.insert(
                id: id,
                siteId: siteId,
                boardScope: boardScope,
                generatedAtMs: generatedAtMs,
                itemsJson: itemsJson,
                model: model,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AiHotRadarTableTable, AiHotRadarRow>(table),
                  BaseReferences<
                    _$DejavuDatabase,
                    $AiHotRadarTableTable,
                    AiHotRadarRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AiHotRadarTableTableProcessedTableManager =
    ProcessedTableManager<
      _$DejavuDatabase,
      $AiHotRadarTableTable,
      AiHotRadarRow,
      $$AiHotRadarTableTableFilterComposer,
      $$AiHotRadarTableTableOrderingComposer,
      $$AiHotRadarTableTableAnnotationComposer,
      $$AiHotRadarTableTableCreateCompanionBuilder,
      $$AiHotRadarTableTableUpdateCompanionBuilder,
      (
        AiHotRadarRow,
        BaseReferences<_$DejavuDatabase, $AiHotRadarTableTable, AiHotRadarRow>,
      ),
      AiHotRadarRow,
      PrefetchHooks Function()
    >;
typedef $$AiDailyDigestTableTableCreateCompanionBuilder =
    AiDailyDigestTableCompanion Function({
      required String siteId,
      required String dateKey,
      required String boardScope,
      required String digestMd,
      required String highlightsJson,
      required int coveredThreadCount,
      required String model,
      required int createdAtMs,
      Value<int> rowid,
    });
typedef $$AiDailyDigestTableTableUpdateCompanionBuilder =
    AiDailyDigestTableCompanion Function({
      Value<String> siteId,
      Value<String> dateKey,
      Value<String> boardScope,
      Value<String> digestMd,
      Value<String> highlightsJson,
      Value<int> coveredThreadCount,
      Value<String> model,
      Value<int> createdAtMs,
      Value<int> rowid,
    });

class $$AiDailyDigestTableTableFilterComposer
    extends Composer<_$DejavuDatabase, $AiDailyDigestTableTable> {
  $$AiDailyDigestTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get siteId => $composableBuilder(
    column: $table.siteId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get dateKey => $composableBuilder(
    column: $table.dateKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get boardScope => $composableBuilder(
    column: $table.boardScope,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get digestMd => $composableBuilder(
    column: $table.digestMd,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get highlightsJson => $composableBuilder(
    column: $table.highlightsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get coveredThreadCount => $composableBuilder(
    column: $table.coveredThreadCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get model => $composableBuilder(
    column: $table.model,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AiDailyDigestTableTableOrderingComposer
    extends Composer<_$DejavuDatabase, $AiDailyDigestTableTable> {
  $$AiDailyDigestTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get siteId => $composableBuilder(
    column: $table.siteId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get dateKey => $composableBuilder(
    column: $table.dateKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get boardScope => $composableBuilder(
    column: $table.boardScope,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get digestMd => $composableBuilder(
    column: $table.digestMd,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get highlightsJson => $composableBuilder(
    column: $table.highlightsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get coveredThreadCount => $composableBuilder(
    column: $table.coveredThreadCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get model => $composableBuilder(
    column: $table.model,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AiDailyDigestTableTableAnnotationComposer
    extends Composer<_$DejavuDatabase, $AiDailyDigestTableTable> {
  $$AiDailyDigestTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get siteId =>
      $composableBuilder(column: $table.siteId, builder: (column) => column);

  GeneratedColumn<String> get dateKey =>
      $composableBuilder(column: $table.dateKey, builder: (column) => column);

  GeneratedColumn<String> get boardScope => $composableBuilder(
    column: $table.boardScope,
    builder: (column) => column,
  );

  GeneratedColumn<String> get digestMd =>
      $composableBuilder(column: $table.digestMd, builder: (column) => column);

  GeneratedColumn<String> get highlightsJson => $composableBuilder(
    column: $table.highlightsJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get coveredThreadCount => $composableBuilder(
    column: $table.coveredThreadCount,
    builder: (column) => column,
  );

  GeneratedColumn<String> get model =>
      $composableBuilder(column: $table.model, builder: (column) => column);

  GeneratedColumn<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => column,
  );
}

class $$AiDailyDigestTableTableTableManager
    extends
        RootTableManager<
          _$DejavuDatabase,
          $AiDailyDigestTableTable,
          AiDailyDigestRow,
          $$AiDailyDigestTableTableFilterComposer,
          $$AiDailyDigestTableTableOrderingComposer,
          $$AiDailyDigestTableTableAnnotationComposer,
          $$AiDailyDigestTableTableCreateCompanionBuilder,
          $$AiDailyDigestTableTableUpdateCompanionBuilder,
          (
            AiDailyDigestRow,
            BaseReferences<
              _$DejavuDatabase,
              $AiDailyDigestTableTable,
              AiDailyDigestRow
            >,
          ),
          AiDailyDigestRow,
          PrefetchHooks Function()
        > {
  $$AiDailyDigestTableTableTableManager(
    _$DejavuDatabase db,
    $AiDailyDigestTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AiDailyDigestTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AiDailyDigestTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AiDailyDigestTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> siteId = const Value.absent(),
                Value<String> dateKey = const Value.absent(),
                Value<String> boardScope = const Value.absent(),
                Value<String> digestMd = const Value.absent(),
                Value<String> highlightsJson = const Value.absent(),
                Value<int> coveredThreadCount = const Value.absent(),
                Value<String> model = const Value.absent(),
                Value<int> createdAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AiDailyDigestTableCompanion(
                siteId: siteId,
                dateKey: dateKey,
                boardScope: boardScope,
                digestMd: digestMd,
                highlightsJson: highlightsJson,
                coveredThreadCount: coveredThreadCount,
                model: model,
                createdAtMs: createdAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String siteId,
                required String dateKey,
                required String boardScope,
                required String digestMd,
                required String highlightsJson,
                required int coveredThreadCount,
                required String model,
                required int createdAtMs,
                Value<int> rowid = const Value.absent(),
              }) => AiDailyDigestTableCompanion.insert(
                siteId: siteId,
                dateKey: dateKey,
                boardScope: boardScope,
                digestMd: digestMd,
                highlightsJson: highlightsJson,
                coveredThreadCount: coveredThreadCount,
                model: model,
                createdAtMs: createdAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AiDailyDigestTableTable, AiDailyDigestRow>(
                    table,
                  ),
                  BaseReferences<
                    _$DejavuDatabase,
                    $AiDailyDigestTableTable,
                    AiDailyDigestRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AiDailyDigestTableTableProcessedTableManager =
    ProcessedTableManager<
      _$DejavuDatabase,
      $AiDailyDigestTableTable,
      AiDailyDigestRow,
      $$AiDailyDigestTableTableFilterComposer,
      $$AiDailyDigestTableTableOrderingComposer,
      $$AiDailyDigestTableTableAnnotationComposer,
      $$AiDailyDigestTableTableCreateCompanionBuilder,
      $$AiDailyDigestTableTableUpdateCompanionBuilder,
      (
        AiDailyDigestRow,
        BaseReferences<
          _$DejavuDatabase,
          $AiDailyDigestTableTable,
          AiDailyDigestRow
        >,
      ),
      AiDailyDigestRow,
      PrefetchHooks Function()
    >;
typedef $$LlmUsageLogTableTableCreateCompanionBuilder =
    LlmUsageLogTableCompanion Function({
      Value<int> id,
      required int tsMs,
      Value<String?> siteId,
      required String provider,
      required String model,
      required String feature,
      required int estimatedPromptTokens,
      required int promptTokens,
      required int completionTokens,
      Value<int?> cachedTokens,
      Value<double?> estimatedCost,
    });
typedef $$LlmUsageLogTableTableUpdateCompanionBuilder =
    LlmUsageLogTableCompanion Function({
      Value<int> id,
      Value<int> tsMs,
      Value<String?> siteId,
      Value<String> provider,
      Value<String> model,
      Value<String> feature,
      Value<int> estimatedPromptTokens,
      Value<int> promptTokens,
      Value<int> completionTokens,
      Value<int?> cachedTokens,
      Value<double?> estimatedCost,
    });

class $$LlmUsageLogTableTableFilterComposer
    extends Composer<_$DejavuDatabase, $LlmUsageLogTableTable> {
  $$LlmUsageLogTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get tsMs => $composableBuilder(
    column: $table.tsMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get siteId => $composableBuilder(
    column: $table.siteId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get provider => $composableBuilder(
    column: $table.provider,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get model => $composableBuilder(
    column: $table.model,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get feature => $composableBuilder(
    column: $table.feature,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get estimatedPromptTokens => $composableBuilder(
    column: $table.estimatedPromptTokens,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get promptTokens => $composableBuilder(
    column: $table.promptTokens,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get completionTokens => $composableBuilder(
    column: $table.completionTokens,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get cachedTokens => $composableBuilder(
    column: $table.cachedTokens,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get estimatedCost => $composableBuilder(
    column: $table.estimatedCost,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LlmUsageLogTableTableOrderingComposer
    extends Composer<_$DejavuDatabase, $LlmUsageLogTableTable> {
  $$LlmUsageLogTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get tsMs => $composableBuilder(
    column: $table.tsMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get siteId => $composableBuilder(
    column: $table.siteId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get provider => $composableBuilder(
    column: $table.provider,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get model => $composableBuilder(
    column: $table.model,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get feature => $composableBuilder(
    column: $table.feature,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get estimatedPromptTokens => $composableBuilder(
    column: $table.estimatedPromptTokens,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get promptTokens => $composableBuilder(
    column: $table.promptTokens,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get completionTokens => $composableBuilder(
    column: $table.completionTokens,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get cachedTokens => $composableBuilder(
    column: $table.cachedTokens,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get estimatedCost => $composableBuilder(
    column: $table.estimatedCost,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LlmUsageLogTableTableAnnotationComposer
    extends Composer<_$DejavuDatabase, $LlmUsageLogTableTable> {
  $$LlmUsageLogTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get tsMs =>
      $composableBuilder(column: $table.tsMs, builder: (column) => column);

  GeneratedColumn<String> get siteId =>
      $composableBuilder(column: $table.siteId, builder: (column) => column);

  GeneratedColumn<String> get provider =>
      $composableBuilder(column: $table.provider, builder: (column) => column);

  GeneratedColumn<String> get model =>
      $composableBuilder(column: $table.model, builder: (column) => column);

  GeneratedColumn<String> get feature =>
      $composableBuilder(column: $table.feature, builder: (column) => column);

  GeneratedColumn<int> get estimatedPromptTokens => $composableBuilder(
    column: $table.estimatedPromptTokens,
    builder: (column) => column,
  );

  GeneratedColumn<int> get promptTokens => $composableBuilder(
    column: $table.promptTokens,
    builder: (column) => column,
  );

  GeneratedColumn<int> get completionTokens => $composableBuilder(
    column: $table.completionTokens,
    builder: (column) => column,
  );

  GeneratedColumn<int> get cachedTokens => $composableBuilder(
    column: $table.cachedTokens,
    builder: (column) => column,
  );

  GeneratedColumn<double> get estimatedCost => $composableBuilder(
    column: $table.estimatedCost,
    builder: (column) => column,
  );
}

class $$LlmUsageLogTableTableTableManager
    extends
        RootTableManager<
          _$DejavuDatabase,
          $LlmUsageLogTableTable,
          LlmUsageLogRow,
          $$LlmUsageLogTableTableFilterComposer,
          $$LlmUsageLogTableTableOrderingComposer,
          $$LlmUsageLogTableTableAnnotationComposer,
          $$LlmUsageLogTableTableCreateCompanionBuilder,
          $$LlmUsageLogTableTableUpdateCompanionBuilder,
          (
            LlmUsageLogRow,
            BaseReferences<
              _$DejavuDatabase,
              $LlmUsageLogTableTable,
              LlmUsageLogRow
            >,
          ),
          LlmUsageLogRow,
          PrefetchHooks Function()
        > {
  $$LlmUsageLogTableTableTableManager(
    _$DejavuDatabase db,
    $LlmUsageLogTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LlmUsageLogTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LlmUsageLogTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LlmUsageLogTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> tsMs = const Value.absent(),
                Value<String?> siteId = const Value.absent(),
                Value<String> provider = const Value.absent(),
                Value<String> model = const Value.absent(),
                Value<String> feature = const Value.absent(),
                Value<int> estimatedPromptTokens = const Value.absent(),
                Value<int> promptTokens = const Value.absent(),
                Value<int> completionTokens = const Value.absent(),
                Value<int?> cachedTokens = const Value.absent(),
                Value<double?> estimatedCost = const Value.absent(),
              }) => LlmUsageLogTableCompanion(
                id: id,
                tsMs: tsMs,
                siteId: siteId,
                provider: provider,
                model: model,
                feature: feature,
                estimatedPromptTokens: estimatedPromptTokens,
                promptTokens: promptTokens,
                completionTokens: completionTokens,
                cachedTokens: cachedTokens,
                estimatedCost: estimatedCost,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int tsMs,
                Value<String?> siteId = const Value.absent(),
                required String provider,
                required String model,
                required String feature,
                required int estimatedPromptTokens,
                required int promptTokens,
                required int completionTokens,
                Value<int?> cachedTokens = const Value.absent(),
                Value<double?> estimatedCost = const Value.absent(),
              }) => LlmUsageLogTableCompanion.insert(
                id: id,
                tsMs: tsMs,
                siteId: siteId,
                provider: provider,
                model: model,
                feature: feature,
                estimatedPromptTokens: estimatedPromptTokens,
                promptTokens: promptTokens,
                completionTokens: completionTokens,
                cachedTokens: cachedTokens,
                estimatedCost: estimatedCost,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LlmUsageLogTableTable, LlmUsageLogRow>(table),
                  BaseReferences<
                    _$DejavuDatabase,
                    $LlmUsageLogTableTable,
                    LlmUsageLogRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LlmUsageLogTableTableProcessedTableManager =
    ProcessedTableManager<
      _$DejavuDatabase,
      $LlmUsageLogTableTable,
      LlmUsageLogRow,
      $$LlmUsageLogTableTableFilterComposer,
      $$LlmUsageLogTableTableOrderingComposer,
      $$LlmUsageLogTableTableAnnotationComposer,
      $$LlmUsageLogTableTableCreateCompanionBuilder,
      $$LlmUsageLogTableTableUpdateCompanionBuilder,
      (
        LlmUsageLogRow,
        BaseReferences<
          _$DejavuDatabase,
          $LlmUsageLogTableTable,
          LlmUsageLogRow
        >,
      ),
      LlmUsageLogRow,
      PrefetchHooks Function()
    >;
typedef $$ReadingActivityTableTableCreateCompanionBuilder =
    ReadingActivityTableCompanion Function({
      required String siteId,
      required String dateKey,
      required int hourBucket,
      Value<int> openedCount,
      Value<int> activeSeconds,
      Value<int> rowid,
    });
typedef $$ReadingActivityTableTableUpdateCompanionBuilder =
    ReadingActivityTableCompanion Function({
      Value<String> siteId,
      Value<String> dateKey,
      Value<int> hourBucket,
      Value<int> openedCount,
      Value<int> activeSeconds,
      Value<int> rowid,
    });

class $$ReadingActivityTableTableFilterComposer
    extends Composer<_$DejavuDatabase, $ReadingActivityTableTable> {
  $$ReadingActivityTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get siteId => $composableBuilder(
    column: $table.siteId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get dateKey => $composableBuilder(
    column: $table.dateKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get hourBucket => $composableBuilder(
    column: $table.hourBucket,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get openedCount => $composableBuilder(
    column: $table.openedCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get activeSeconds => $composableBuilder(
    column: $table.activeSeconds,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ReadingActivityTableTableOrderingComposer
    extends Composer<_$DejavuDatabase, $ReadingActivityTableTable> {
  $$ReadingActivityTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get siteId => $composableBuilder(
    column: $table.siteId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get dateKey => $composableBuilder(
    column: $table.dateKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get hourBucket => $composableBuilder(
    column: $table.hourBucket,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get openedCount => $composableBuilder(
    column: $table.openedCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get activeSeconds => $composableBuilder(
    column: $table.activeSeconds,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ReadingActivityTableTableAnnotationComposer
    extends Composer<_$DejavuDatabase, $ReadingActivityTableTable> {
  $$ReadingActivityTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get siteId =>
      $composableBuilder(column: $table.siteId, builder: (column) => column);

  GeneratedColumn<String> get dateKey =>
      $composableBuilder(column: $table.dateKey, builder: (column) => column);

  GeneratedColumn<int> get hourBucket => $composableBuilder(
    column: $table.hourBucket,
    builder: (column) => column,
  );

  GeneratedColumn<int> get openedCount => $composableBuilder(
    column: $table.openedCount,
    builder: (column) => column,
  );

  GeneratedColumn<int> get activeSeconds => $composableBuilder(
    column: $table.activeSeconds,
    builder: (column) => column,
  );
}

class $$ReadingActivityTableTableTableManager
    extends
        RootTableManager<
          _$DejavuDatabase,
          $ReadingActivityTableTable,
          ReadingActivityRow,
          $$ReadingActivityTableTableFilterComposer,
          $$ReadingActivityTableTableOrderingComposer,
          $$ReadingActivityTableTableAnnotationComposer,
          $$ReadingActivityTableTableCreateCompanionBuilder,
          $$ReadingActivityTableTableUpdateCompanionBuilder,
          (
            ReadingActivityRow,
            BaseReferences<
              _$DejavuDatabase,
              $ReadingActivityTableTable,
              ReadingActivityRow
            >,
          ),
          ReadingActivityRow,
          PrefetchHooks Function()
        > {
  $$ReadingActivityTableTableTableManager(
    _$DejavuDatabase db,
    $ReadingActivityTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ReadingActivityTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ReadingActivityTableTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$ReadingActivityTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> siteId = const Value.absent(),
                Value<String> dateKey = const Value.absent(),
                Value<int> hourBucket = const Value.absent(),
                Value<int> openedCount = const Value.absent(),
                Value<int> activeSeconds = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ReadingActivityTableCompanion(
                siteId: siteId,
                dateKey: dateKey,
                hourBucket: hourBucket,
                openedCount: openedCount,
                activeSeconds: activeSeconds,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String siteId,
                required String dateKey,
                required int hourBucket,
                Value<int> openedCount = const Value.absent(),
                Value<int> activeSeconds = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ReadingActivityTableCompanion.insert(
                siteId: siteId,
                dateKey: dateKey,
                hourBucket: hourBucket,
                openedCount: openedCount,
                activeSeconds: activeSeconds,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ReadingActivityTableTable, ReadingActivityRow>(
                    table,
                  ),
                  BaseReferences<
                    _$DejavuDatabase,
                    $ReadingActivityTableTable,
                    ReadingActivityRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ReadingActivityTableTableProcessedTableManager =
    ProcessedTableManager<
      _$DejavuDatabase,
      $ReadingActivityTableTable,
      ReadingActivityRow,
      $$ReadingActivityTableTableFilterComposer,
      $$ReadingActivityTableTableOrderingComposer,
      $$ReadingActivityTableTableAnnotationComposer,
      $$ReadingActivityTableTableCreateCompanionBuilder,
      $$ReadingActivityTableTableUpdateCompanionBuilder,
      (
        ReadingActivityRow,
        BaseReferences<
          _$DejavuDatabase,
          $ReadingActivityTableTable,
          ReadingActivityRow
        >,
      ),
      ReadingActivityRow,
      PrefetchHooks Function()
    >;
typedef $$UserProfileCacheTableTableCreateCompanionBuilder =
    UserProfileCacheTableCompanion Function({
      required String siteId,
      required String userId,
      required String profileJson,
      required int fetchedAtMs,
      Value<int> rowid,
    });
typedef $$UserProfileCacheTableTableUpdateCompanionBuilder =
    UserProfileCacheTableCompanion Function({
      Value<String> siteId,
      Value<String> userId,
      Value<String> profileJson,
      Value<int> fetchedAtMs,
      Value<int> rowid,
    });

class $$UserProfileCacheTableTableFilterComposer
    extends Composer<_$DejavuDatabase, $UserProfileCacheTableTable> {
  $$UserProfileCacheTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get siteId => $composableBuilder(
    column: $table.siteId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get userId => $composableBuilder(
    column: $table.userId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get profileJson => $composableBuilder(
    column: $table.profileJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get fetchedAtMs => $composableBuilder(
    column: $table.fetchedAtMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$UserProfileCacheTableTableOrderingComposer
    extends Composer<_$DejavuDatabase, $UserProfileCacheTableTable> {
  $$UserProfileCacheTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get siteId => $composableBuilder(
    column: $table.siteId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get userId => $composableBuilder(
    column: $table.userId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get profileJson => $composableBuilder(
    column: $table.profileJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get fetchedAtMs => $composableBuilder(
    column: $table.fetchedAtMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$UserProfileCacheTableTableAnnotationComposer
    extends Composer<_$DejavuDatabase, $UserProfileCacheTableTable> {
  $$UserProfileCacheTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get siteId =>
      $composableBuilder(column: $table.siteId, builder: (column) => column);

  GeneratedColumn<String> get userId =>
      $composableBuilder(column: $table.userId, builder: (column) => column);

  GeneratedColumn<String> get profileJson => $composableBuilder(
    column: $table.profileJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get fetchedAtMs => $composableBuilder(
    column: $table.fetchedAtMs,
    builder: (column) => column,
  );
}

class $$UserProfileCacheTableTableTableManager
    extends
        RootTableManager<
          _$DejavuDatabase,
          $UserProfileCacheTableTable,
          UserProfileCacheRow,
          $$UserProfileCacheTableTableFilterComposer,
          $$UserProfileCacheTableTableOrderingComposer,
          $$UserProfileCacheTableTableAnnotationComposer,
          $$UserProfileCacheTableTableCreateCompanionBuilder,
          $$UserProfileCacheTableTableUpdateCompanionBuilder,
          (
            UserProfileCacheRow,
            BaseReferences<
              _$DejavuDatabase,
              $UserProfileCacheTableTable,
              UserProfileCacheRow
            >,
          ),
          UserProfileCacheRow,
          PrefetchHooks Function()
        > {
  $$UserProfileCacheTableTableTableManager(
    _$DejavuDatabase db,
    $UserProfileCacheTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$UserProfileCacheTableTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$UserProfileCacheTableTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$UserProfileCacheTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> siteId = const Value.absent(),
                Value<String> userId = const Value.absent(),
                Value<String> profileJson = const Value.absent(),
                Value<int> fetchedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => UserProfileCacheTableCompanion(
                siteId: siteId,
                userId: userId,
                profileJson: profileJson,
                fetchedAtMs: fetchedAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String siteId,
                required String userId,
                required String profileJson,
                required int fetchedAtMs,
                Value<int> rowid = const Value.absent(),
              }) => UserProfileCacheTableCompanion.insert(
                siteId: siteId,
                userId: userId,
                profileJson: profileJson,
                fetchedAtMs: fetchedAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$UserProfileCacheTableTable, UserProfileCacheRow>(
                    table,
                  ),
                  BaseReferences<
                    _$DejavuDatabase,
                    $UserProfileCacheTableTable,
                    UserProfileCacheRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$UserProfileCacheTableTableProcessedTableManager =
    ProcessedTableManager<
      _$DejavuDatabase,
      $UserProfileCacheTableTable,
      UserProfileCacheRow,
      $$UserProfileCacheTableTableFilterComposer,
      $$UserProfileCacheTableTableOrderingComposer,
      $$UserProfileCacheTableTableAnnotationComposer,
      $$UserProfileCacheTableTableCreateCompanionBuilder,
      $$UserProfileCacheTableTableUpdateCompanionBuilder,
      (
        UserProfileCacheRow,
        BaseReferences<
          _$DejavuDatabase,
          $UserProfileCacheTableTable,
          UserProfileCacheRow
        >,
      ),
      UserProfileCacheRow,
      PrefetchHooks Function()
    >;
typedef $$MemberTopicPageTableTableCreateCompanionBuilder =
    MemberTopicPageTableCompanion Function({
      required String siteId,
      required String userId,
      required int page,
      required String resultJson,
      required int fetchedAtMs,
      Value<int> rowid,
    });
typedef $$MemberTopicPageTableTableUpdateCompanionBuilder =
    MemberTopicPageTableCompanion Function({
      Value<String> siteId,
      Value<String> userId,
      Value<int> page,
      Value<String> resultJson,
      Value<int> fetchedAtMs,
      Value<int> rowid,
    });

class $$MemberTopicPageTableTableFilterComposer
    extends Composer<_$DejavuDatabase, $MemberTopicPageTableTable> {
  $$MemberTopicPageTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get siteId => $composableBuilder(
    column: $table.siteId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get userId => $composableBuilder(
    column: $table.userId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get page => $composableBuilder(
    column: $table.page,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get resultJson => $composableBuilder(
    column: $table.resultJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get fetchedAtMs => $composableBuilder(
    column: $table.fetchedAtMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$MemberTopicPageTableTableOrderingComposer
    extends Composer<_$DejavuDatabase, $MemberTopicPageTableTable> {
  $$MemberTopicPageTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get siteId => $composableBuilder(
    column: $table.siteId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get userId => $composableBuilder(
    column: $table.userId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get page => $composableBuilder(
    column: $table.page,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get resultJson => $composableBuilder(
    column: $table.resultJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get fetchedAtMs => $composableBuilder(
    column: $table.fetchedAtMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$MemberTopicPageTableTableAnnotationComposer
    extends Composer<_$DejavuDatabase, $MemberTopicPageTableTable> {
  $$MemberTopicPageTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get siteId =>
      $composableBuilder(column: $table.siteId, builder: (column) => column);

  GeneratedColumn<String> get userId =>
      $composableBuilder(column: $table.userId, builder: (column) => column);

  GeneratedColumn<int> get page =>
      $composableBuilder(column: $table.page, builder: (column) => column);

  GeneratedColumn<String> get resultJson => $composableBuilder(
    column: $table.resultJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get fetchedAtMs => $composableBuilder(
    column: $table.fetchedAtMs,
    builder: (column) => column,
  );
}

class $$MemberTopicPageTableTableTableManager
    extends
        RootTableManager<
          _$DejavuDatabase,
          $MemberTopicPageTableTable,
          MemberTopicPageRow,
          $$MemberTopicPageTableTableFilterComposer,
          $$MemberTopicPageTableTableOrderingComposer,
          $$MemberTopicPageTableTableAnnotationComposer,
          $$MemberTopicPageTableTableCreateCompanionBuilder,
          $$MemberTopicPageTableTableUpdateCompanionBuilder,
          (
            MemberTopicPageRow,
            BaseReferences<
              _$DejavuDatabase,
              $MemberTopicPageTableTable,
              MemberTopicPageRow
            >,
          ),
          MemberTopicPageRow,
          PrefetchHooks Function()
        > {
  $$MemberTopicPageTableTableTableManager(
    _$DejavuDatabase db,
    $MemberTopicPageTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$MemberTopicPageTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$MemberTopicPageTableTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$MemberTopicPageTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> siteId = const Value.absent(),
                Value<String> userId = const Value.absent(),
                Value<int> page = const Value.absent(),
                Value<String> resultJson = const Value.absent(),
                Value<int> fetchedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => MemberTopicPageTableCompanion(
                siteId: siteId,
                userId: userId,
                page: page,
                resultJson: resultJson,
                fetchedAtMs: fetchedAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String siteId,
                required String userId,
                required int page,
                required String resultJson,
                required int fetchedAtMs,
                Value<int> rowid = const Value.absent(),
              }) => MemberTopicPageTableCompanion.insert(
                siteId: siteId,
                userId: userId,
                page: page,
                resultJson: resultJson,
                fetchedAtMs: fetchedAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$MemberTopicPageTableTable, MemberTopicPageRow>(
                    table,
                  ),
                  BaseReferences<
                    _$DejavuDatabase,
                    $MemberTopicPageTableTable,
                    MemberTopicPageRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$MemberTopicPageTableTableProcessedTableManager =
    ProcessedTableManager<
      _$DejavuDatabase,
      $MemberTopicPageTableTable,
      MemberTopicPageRow,
      $$MemberTopicPageTableTableFilterComposer,
      $$MemberTopicPageTableTableOrderingComposer,
      $$MemberTopicPageTableTableAnnotationComposer,
      $$MemberTopicPageTableTableCreateCompanionBuilder,
      $$MemberTopicPageTableTableUpdateCompanionBuilder,
      (
        MemberTopicPageRow,
        BaseReferences<
          _$DejavuDatabase,
          $MemberTopicPageTableTable,
          MemberTopicPageRow
        >,
      ),
      MemberTopicPageRow,
      PrefetchHooks Function()
    >;

class $DejavuDatabaseManager {
  final _$DejavuDatabase _db;
  $DejavuDatabaseManager(this._db);
  $$PostCacheTableTableTableManager get postCacheTable =>
      $$PostCacheTableTableTableManager(_db, _db.postCacheTable);
  $$ThreadPageTableTableTableManager get threadPageTable =>
      $$ThreadPageTableTableTableManager(_db, _db.threadPageTable);
  $$ThreadMetaTableTableTableManager get threadMetaTable =>
      $$ThreadMetaTableTableTableManager(_db, _db.threadMetaTable);
  $$ThreadStatSnapshotTableTableTableManager get threadStatSnapshotTable =>
      $$ThreadStatSnapshotTableTableTableManager(
        _db,
        _db.threadStatSnapshotTable,
      );
  $$ReadStateTableTableTableManager get readStateTable =>
      $$ReadStateTableTableTableManager(_db, _db.readStateTable);
  $$AiSummaryTableTableTableManager get aiSummaryTable =>
      $$AiSummaryTableTableTableManager(_db, _db.aiSummaryTable);
  $$AiHotRadarTableTableTableManager get aiHotRadarTable =>
      $$AiHotRadarTableTableTableManager(_db, _db.aiHotRadarTable);
  $$AiDailyDigestTableTableTableManager get aiDailyDigestTable =>
      $$AiDailyDigestTableTableTableManager(_db, _db.aiDailyDigestTable);
  $$LlmUsageLogTableTableTableManager get llmUsageLogTable =>
      $$LlmUsageLogTableTableTableManager(_db, _db.llmUsageLogTable);
  $$ReadingActivityTableTableTableManager get readingActivityTable =>
      $$ReadingActivityTableTableTableManager(_db, _db.readingActivityTable);
  $$UserProfileCacheTableTableTableManager get userProfileCacheTable =>
      $$UserProfileCacheTableTableTableManager(_db, _db.userProfileCacheTable);
  $$MemberTopicPageTableTableTableManager get memberTopicPageTable =>
      $$MemberTopicPageTableTableTableManager(_db, _db.memberTopicPageTable);
}
