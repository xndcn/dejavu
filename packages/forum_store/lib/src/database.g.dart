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
  static const VerificationMeta _clientTagUrlMeta = const VerificationMeta(
    'clientTagUrl',
  );
  @override
  late final GeneratedColumn<String> clientTagUrl = GeneratedColumn<String>(
    'client_tag_url',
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
  static const VerificationMeta _plainTextMeta = const VerificationMeta(
    'plainText',
  );
  @override
  late final GeneratedColumn<String> plainText = GeneratedColumn<String>(
    'plain_text',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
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
  static const VerificationMeta _canEditMeta = const VerificationMeta(
    'canEdit',
  );
  @override
  late final GeneratedColumn<bool> canEdit = GeneratedColumn<bool>(
    'can_edit',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("can_edit" IN (0, 1))',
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
    clientTagUrl,
    authorPreviewJson,
    rawHtml,
    contentJson,
    plainText,
    parserVersion,
    contentHash,
    changedAtMs,
    isDeleted,
    canEdit,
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
    if (data.containsKey('client_tag_url')) {
      context.handle(
        _clientTagUrlMeta,
        clientTagUrl.isAcceptableOrUnknown(
          data['client_tag_url']!,
          _clientTagUrlMeta,
        ),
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
    if (data.containsKey('plain_text')) {
      context.handle(
        _plainTextMeta,
        plainText.isAcceptableOrUnknown(data['plain_text']!, _plainTextMeta),
      );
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
    if (data.containsKey('can_edit')) {
      context.handle(
        _canEditMeta,
        canEdit.isAcceptableOrUnknown(data['can_edit']!, _canEditMeta),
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
      clientTagUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}client_tag_url'],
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
      plainText: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}plain_text'],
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
      canEdit: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}can_edit'],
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
  final String? clientTagUrl;
  final String? authorPreviewJson;
  final String rawHtml;
  final String contentJson;
  final String plainText;
  final int parserVersion;
  final String contentHash;
  final int? changedAtMs;
  final bool isDeleted;
  final bool canEdit;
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
    this.clientTagUrl,
    this.authorPreviewJson,
    required this.rawHtml,
    required this.contentJson,
    required this.plainText,
    required this.parserVersion,
    required this.contentHash,
    this.changedAtMs,
    required this.isDeleted,
    required this.canEdit,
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
    if (!nullToAbsent || clientTagUrl != null) {
      map['client_tag_url'] = Variable<String>(clientTagUrl);
    }
    if (!nullToAbsent || authorPreviewJson != null) {
      map['author_preview_json'] = Variable<String>(authorPreviewJson);
    }
    map['raw_html'] = Variable<String>(rawHtml);
    map['content_json'] = Variable<String>(contentJson);
    map['plain_text'] = Variable<String>(plainText);
    map['parser_version'] = Variable<int>(parserVersion);
    map['content_hash'] = Variable<String>(contentHash);
    if (!nullToAbsent || changedAtMs != null) {
      map['changed_at_ms'] = Variable<int>(changedAtMs);
    }
    map['is_deleted'] = Variable<bool>(isDeleted);
    map['can_edit'] = Variable<bool>(canEdit);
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
      clientTagUrl: clientTagUrl == null && nullToAbsent
          ? const Value.absent()
          : Value(clientTagUrl),
      authorPreviewJson: authorPreviewJson == null && nullToAbsent
          ? const Value.absent()
          : Value(authorPreviewJson),
      rawHtml: Value(rawHtml),
      contentJson: Value(contentJson),
      plainText: Value(plainText),
      parserVersion: Value(parserVersion),
      contentHash: Value(contentHash),
      changedAtMs: changedAtMs == null && nullToAbsent
          ? const Value.absent()
          : Value(changedAtMs),
      isDeleted: Value(isDeleted),
      canEdit: Value(canEdit),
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
      clientTagUrl: serializer.fromJson<String?>(json['clientTagUrl']),
      authorPreviewJson: serializer.fromJson<String?>(
        json['authorPreviewJson'],
      ),
      rawHtml: serializer.fromJson<String>(json['rawHtml']),
      contentJson: serializer.fromJson<String>(json['contentJson']),
      plainText: serializer.fromJson<String>(json['plainText']),
      parserVersion: serializer.fromJson<int>(json['parserVersion']),
      contentHash: serializer.fromJson<String>(json['contentHash']),
      changedAtMs: serializer.fromJson<int?>(json['changedAtMs']),
      isDeleted: serializer.fromJson<bool>(json['isDeleted']),
      canEdit: serializer.fromJson<bool>(json['canEdit']),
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
      'clientTagUrl': serializer.toJson<String?>(clientTagUrl),
      'authorPreviewJson': serializer.toJson<String?>(authorPreviewJson),
      'rawHtml': serializer.toJson<String>(rawHtml),
      'contentJson': serializer.toJson<String>(contentJson),
      'plainText': serializer.toJson<String>(plainText),
      'parserVersion': serializer.toJson<int>(parserVersion),
      'contentHash': serializer.toJson<String>(contentHash),
      'changedAtMs': serializer.toJson<int?>(changedAtMs),
      'isDeleted': serializer.toJson<bool>(isDeleted),
      'canEdit': serializer.toJson<bool>(canEdit),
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
    Value<String?> clientTagUrl = const Value.absent(),
    Value<String?> authorPreviewJson = const Value.absent(),
    String? rawHtml,
    String? contentJson,
    String? plainText,
    int? parserVersion,
    String? contentHash,
    Value<int?> changedAtMs = const Value.absent(),
    bool? isDeleted,
    bool? canEdit,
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
    clientTagUrl: clientTagUrl.present ? clientTagUrl.value : this.clientTagUrl,
    authorPreviewJson: authorPreviewJson.present
        ? authorPreviewJson.value
        : this.authorPreviewJson,
    rawHtml: rawHtml ?? this.rawHtml,
    contentJson: contentJson ?? this.contentJson,
    plainText: plainText ?? this.plainText,
    parserVersion: parserVersion ?? this.parserVersion,
    contentHash: contentHash ?? this.contentHash,
    changedAtMs: changedAtMs.present ? changedAtMs.value : this.changedAtMs,
    isDeleted: isDeleted ?? this.isDeleted,
    canEdit: canEdit ?? this.canEdit,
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
      clientTagUrl: data.clientTagUrl.present
          ? data.clientTagUrl.value
          : this.clientTagUrl,
      authorPreviewJson: data.authorPreviewJson.present
          ? data.authorPreviewJson.value
          : this.authorPreviewJson,
      rawHtml: data.rawHtml.present ? data.rawHtml.value : this.rawHtml,
      contentJson: data.contentJson.present
          ? data.contentJson.value
          : this.contentJson,
      plainText: data.plainText.present ? data.plainText.value : this.plainText,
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
      canEdit: data.canEdit.present ? data.canEdit.value : this.canEdit,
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
          ..write('clientTagUrl: $clientTagUrl, ')
          ..write('authorPreviewJson: $authorPreviewJson, ')
          ..write('rawHtml: $rawHtml, ')
          ..write('contentJson: $contentJson, ')
          ..write('plainText: $plainText, ')
          ..write('parserVersion: $parserVersion, ')
          ..write('contentHash: $contentHash, ')
          ..write('changedAtMs: $changedAtMs, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('canEdit: $canEdit, ')
          ..write('fetchedAtMs: $fetchedAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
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
    clientTagUrl,
    authorPreviewJson,
    rawHtml,
    contentJson,
    plainText,
    parserVersion,
    contentHash,
    changedAtMs,
    isDeleted,
    canEdit,
    fetchedAtMs,
  ]);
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
          other.clientTagUrl == this.clientTagUrl &&
          other.authorPreviewJson == this.authorPreviewJson &&
          other.rawHtml == this.rawHtml &&
          other.contentJson == this.contentJson &&
          other.plainText == this.plainText &&
          other.parserVersion == this.parserVersion &&
          other.contentHash == this.contentHash &&
          other.changedAtMs == this.changedAtMs &&
          other.isDeleted == this.isDeleted &&
          other.canEdit == this.canEdit &&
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
  final Value<String?> clientTagUrl;
  final Value<String?> authorPreviewJson;
  final Value<String> rawHtml;
  final Value<String> contentJson;
  final Value<String> plainText;
  final Value<int> parserVersion;
  final Value<String> contentHash;
  final Value<int?> changedAtMs;
  final Value<bool> isDeleted;
  final Value<bool> canEdit;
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
    this.clientTagUrl = const Value.absent(),
    this.authorPreviewJson = const Value.absent(),
    this.rawHtml = const Value.absent(),
    this.contentJson = const Value.absent(),
    this.plainText = const Value.absent(),
    this.parserVersion = const Value.absent(),
    this.contentHash = const Value.absent(),
    this.changedAtMs = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.canEdit = const Value.absent(),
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
    this.clientTagUrl = const Value.absent(),
    this.authorPreviewJson = const Value.absent(),
    required String rawHtml,
    required String contentJson,
    this.plainText = const Value.absent(),
    required int parserVersion,
    required String contentHash,
    this.changedAtMs = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.canEdit = const Value.absent(),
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
    Expression<String>? clientTagUrl,
    Expression<String>? authorPreviewJson,
    Expression<String>? rawHtml,
    Expression<String>? contentJson,
    Expression<String>? plainText,
    Expression<int>? parserVersion,
    Expression<String>? contentHash,
    Expression<int>? changedAtMs,
    Expression<bool>? isDeleted,
    Expression<bool>? canEdit,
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
      if (clientTagUrl != null) 'client_tag_url': clientTagUrl,
      if (authorPreviewJson != null) 'author_preview_json': authorPreviewJson,
      if (rawHtml != null) 'raw_html': rawHtml,
      if (contentJson != null) 'content_json': contentJson,
      if (plainText != null) 'plain_text': plainText,
      if (parserVersion != null) 'parser_version': parserVersion,
      if (contentHash != null) 'content_hash': contentHash,
      if (changedAtMs != null) 'changed_at_ms': changedAtMs,
      if (isDeleted != null) 'is_deleted': isDeleted,
      if (canEdit != null) 'can_edit': canEdit,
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
    Value<String?>? clientTagUrl,
    Value<String?>? authorPreviewJson,
    Value<String>? rawHtml,
    Value<String>? contentJson,
    Value<String>? plainText,
    Value<int>? parserVersion,
    Value<String>? contentHash,
    Value<int?>? changedAtMs,
    Value<bool>? isDeleted,
    Value<bool>? canEdit,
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
      clientTagUrl: clientTagUrl ?? this.clientTagUrl,
      authorPreviewJson: authorPreviewJson ?? this.authorPreviewJson,
      rawHtml: rawHtml ?? this.rawHtml,
      contentJson: contentJson ?? this.contentJson,
      plainText: plainText ?? this.plainText,
      parserVersion: parserVersion ?? this.parserVersion,
      contentHash: contentHash ?? this.contentHash,
      changedAtMs: changedAtMs ?? this.changedAtMs,
      isDeleted: isDeleted ?? this.isDeleted,
      canEdit: canEdit ?? this.canEdit,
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
    if (clientTagUrl.present) {
      map['client_tag_url'] = Variable<String>(clientTagUrl.value);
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
    if (plainText.present) {
      map['plain_text'] = Variable<String>(plainText.value);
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
    if (canEdit.present) {
      map['can_edit'] = Variable<bool>(canEdit.value);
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
          ..write('clientTagUrl: $clientTagUrl, ')
          ..write('authorPreviewJson: $authorPreviewJson, ')
          ..write('rawHtml: $rawHtml, ')
          ..write('contentJson: $contentJson, ')
          ..write('plainText: $plainText, ')
          ..write('parserVersion: $parserVersion, ')
          ..write('contentHash: $contentHash, ')
          ..write('changedAtMs: $changedAtMs, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('canEdit: $canEdit, ')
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
  static const VerificationMeta _hasAttachmentMeta = const VerificationMeta(
    'hasAttachment',
  );
  @override
  late final GeneratedColumn<bool> hasAttachment = GeneratedColumn<bool>(
    'has_attachment',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("has_attachment" IN (0, 1))',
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
    hasAttachment,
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
    if (data.containsKey('has_attachment')) {
      context.handle(
        _hasAttachmentMeta,
        hasAttachment.isAcceptableOrUnknown(
          data['has_attachment']!,
          _hasAttachmentMeta,
        ),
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
      hasAttachment: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}has_attachment'],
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
  final bool hasAttachment;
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
    required this.hasAttachment,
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
    map['has_attachment'] = Variable<bool>(hasAttachment);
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
      hasAttachment: Value(hasAttachment),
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
      hasAttachment: serializer.fromJson<bool>(json['hasAttachment']),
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
      'hasAttachment': serializer.toJson<bool>(hasAttachment),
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
    bool? hasAttachment,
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
    hasAttachment: hasAttachment ?? this.hasAttachment,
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
      hasAttachment: data.hasAttachment.present
          ? data.hasAttachment.value
          : this.hasAttachment,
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
          ..write('hasAttachment: $hasAttachment, ')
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
  int get hashCode => Object.hashAll([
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
    hasAttachment,
    isDigest,
    totalPages,
    listPage,
    listTotalPages,
    listFetchedAtMs,
    fetchedAtMs,
  ]);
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
          other.hasAttachment == this.hasAttachment &&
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
  final Value<bool> hasAttachment;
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
    this.hasAttachment = const Value.absent(),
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
    this.hasAttachment = const Value.absent(),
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
    Expression<bool>? hasAttachment,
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
      if (hasAttachment != null) 'has_attachment': hasAttachment,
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
    Value<bool>? hasAttachment,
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
      hasAttachment: hasAttachment ?? this.hasAttachment,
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
    if (hasAttachment.present) {
      map['has_attachment'] = Variable<bool>(hasAttachment.value);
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
          ..write('hasAttachment: $hasAttachment, ')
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
    threadId,
    lastReadPostId,
    lastReadSortKey,
    lastOpenedAtMs,
    lastReadReplyCount,
    activeSeconds,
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
      activeSeconds: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}active_seconds'],
      )!,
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
  final int activeSeconds;
  const ReadStateRow({
    required this.siteId,
    required this.threadId,
    this.lastReadPostId,
    this.lastReadSortKey,
    required this.lastOpenedAtMs,
    this.lastReadReplyCount,
    required this.activeSeconds,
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
    map['active_seconds'] = Variable<int>(activeSeconds);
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
      activeSeconds: Value(activeSeconds),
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
      activeSeconds: serializer.fromJson<int>(json['activeSeconds']),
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
      'activeSeconds': serializer.toJson<int>(activeSeconds),
    };
  }

  ReadStateRow copyWith({
    String? siteId,
    String? threadId,
    Value<String?> lastReadPostId = const Value.absent(),
    Value<int?> lastReadSortKey = const Value.absent(),
    int? lastOpenedAtMs,
    Value<int?> lastReadReplyCount = const Value.absent(),
    int? activeSeconds,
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
    activeSeconds: activeSeconds ?? this.activeSeconds,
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
      activeSeconds: data.activeSeconds.present
          ? data.activeSeconds.value
          : this.activeSeconds,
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
          ..write('lastReadReplyCount: $lastReadReplyCount, ')
          ..write('activeSeconds: $activeSeconds')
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
    activeSeconds,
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
          other.lastReadReplyCount == this.lastReadReplyCount &&
          other.activeSeconds == this.activeSeconds);
}

class ReadStateTableCompanion extends UpdateCompanion<ReadStateRow> {
  final Value<String> siteId;
  final Value<String> threadId;
  final Value<String?> lastReadPostId;
  final Value<int?> lastReadSortKey;
  final Value<int> lastOpenedAtMs;
  final Value<int?> lastReadReplyCount;
  final Value<int> activeSeconds;
  final Value<int> rowid;
  const ReadStateTableCompanion({
    this.siteId = const Value.absent(),
    this.threadId = const Value.absent(),
    this.lastReadPostId = const Value.absent(),
    this.lastReadSortKey = const Value.absent(),
    this.lastOpenedAtMs = const Value.absent(),
    this.lastReadReplyCount = const Value.absent(),
    this.activeSeconds = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ReadStateTableCompanion.insert({
    required String siteId,
    required String threadId,
    this.lastReadPostId = const Value.absent(),
    this.lastReadSortKey = const Value.absent(),
    required int lastOpenedAtMs,
    this.lastReadReplyCount = const Value.absent(),
    this.activeSeconds = const Value.absent(),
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
    Expression<int>? activeSeconds,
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
      if (activeSeconds != null) 'active_seconds': activeSeconds,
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
    Value<int>? activeSeconds,
    Value<int>? rowid,
  }) {
    return ReadStateTableCompanion(
      siteId: siteId ?? this.siteId,
      threadId: threadId ?? this.threadId,
      lastReadPostId: lastReadPostId ?? this.lastReadPostId,
      lastReadSortKey: lastReadSortKey ?? this.lastReadSortKey,
      lastOpenedAtMs: lastOpenedAtMs ?? this.lastOpenedAtMs,
      lastReadReplyCount: lastReadReplyCount ?? this.lastReadReplyCount,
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
    return (StringBuffer('ReadStateTableCompanion(')
          ..write('siteId: $siteId, ')
          ..write('threadId: $threadId, ')
          ..write('lastReadPostId: $lastReadPostId, ')
          ..write('lastReadSortKey: $lastReadSortKey, ')
          ..write('lastOpenedAtMs: $lastOpenedAtMs, ')
          ..write('lastReadReplyCount: $lastReadReplyCount, ')
          ..write('activeSeconds: $activeSeconds, ')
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
  static const VerificationMeta _citationsJsonMeta = const VerificationMeta(
    'citationsJson',
  );
  @override
  late final GeneratedColumn<String> citationsJson = GeneratedColumn<String>(
    'citations_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('[]'),
  );
  static const VerificationMeta _suggestedFollowupsJsonMeta =
      const VerificationMeta('suggestedFollowupsJson');
  @override
  late final GeneratedColumn<String> suggestedFollowupsJson =
      GeneratedColumn<String>(
        'suggested_followups_json',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
        defaultValue: const Constant('[]'),
      );
  static const VerificationMeta _auditSummaryMeta = const VerificationMeta(
    'auditSummary',
  );
  @override
  late final GeneratedColumn<String> auditSummary = GeneratedColumn<String>(
    'audit_summary',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _stepsJsonMeta = const VerificationMeta(
    'stepsJson',
  );
  @override
  late final GeneratedColumn<String> stepsJson = GeneratedColumn<String>(
    'steps_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('[]'),
  );
  static const VerificationMeta _elapsedMsMeta = const VerificationMeta(
    'elapsedMs',
  );
  @override
  late final GeneratedColumn<int> elapsedMs = GeneratedColumn<int>(
    'elapsed_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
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
  static const VerificationMeta _promptHashMeta = const VerificationMeta(
    'promptHash',
  );
  @override
  late final GeneratedColumn<String> promptHash = GeneratedColumn<String>(
    'prompt_hash',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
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
    citationsJson,
    suggestedFollowupsJson,
    auditSummary,
    stepsJson,
    elapsedMs,
    mode,
    model,
    promptHash,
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
    if (data.containsKey('citations_json')) {
      context.handle(
        _citationsJsonMeta,
        citationsJson.isAcceptableOrUnknown(
          data['citations_json']!,
          _citationsJsonMeta,
        ),
      );
    }
    if (data.containsKey('suggested_followups_json')) {
      context.handle(
        _suggestedFollowupsJsonMeta,
        suggestedFollowupsJson.isAcceptableOrUnknown(
          data['suggested_followups_json']!,
          _suggestedFollowupsJsonMeta,
        ),
      );
    }
    if (data.containsKey('audit_summary')) {
      context.handle(
        _auditSummaryMeta,
        auditSummary.isAcceptableOrUnknown(
          data['audit_summary']!,
          _auditSummaryMeta,
        ),
      );
    }
    if (data.containsKey('steps_json')) {
      context.handle(
        _stepsJsonMeta,
        stepsJson.isAcceptableOrUnknown(data['steps_json']!, _stepsJsonMeta),
      );
    }
    if (data.containsKey('elapsed_ms')) {
      context.handle(
        _elapsedMsMeta,
        elapsedMs.isAcceptableOrUnknown(data['elapsed_ms']!, _elapsedMsMeta),
      );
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
    if (data.containsKey('prompt_hash')) {
      context.handle(
        _promptHashMeta,
        promptHash.isAcceptableOrUnknown(data['prompt_hash']!, _promptHashMeta),
      );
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
  Set<GeneratedColumn> get $primaryKey => {siteId, threadId, mode};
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
      citationsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}citations_json'],
      )!,
      suggestedFollowupsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}suggested_followups_json'],
      )!,
      auditSummary: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}audit_summary'],
      )!,
      stepsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}steps_json'],
      )!,
      elapsedMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}elapsed_ms'],
      )!,
      mode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mode'],
      )!,
      model: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}model'],
      )!,
      promptHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}prompt_hash'],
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
  final String citationsJson;
  final String suggestedFollowupsJson;
  final String auditSummary;
  final String stepsJson;
  final int elapsedMs;
  final String mode;
  final String model;
  final String promptHash;
  final int promptVersion;
  final int createdAtMs;
  const AiSummaryRow({
    required this.siteId,
    required this.threadId,
    required this.coveredUntilSortKey,
    required this.coveredPostCount,
    required this.summaryMd,
    required this.postIdsBySequenceJson,
    required this.citationsJson,
    required this.suggestedFollowupsJson,
    required this.auditSummary,
    required this.stepsJson,
    required this.elapsedMs,
    required this.mode,
    required this.model,
    required this.promptHash,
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
    map['citations_json'] = Variable<String>(citationsJson);
    map['suggested_followups_json'] = Variable<String>(suggestedFollowupsJson);
    map['audit_summary'] = Variable<String>(auditSummary);
    map['steps_json'] = Variable<String>(stepsJson);
    map['elapsed_ms'] = Variable<int>(elapsedMs);
    map['mode'] = Variable<String>(mode);
    map['model'] = Variable<String>(model);
    map['prompt_hash'] = Variable<String>(promptHash);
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
      citationsJson: Value(citationsJson),
      suggestedFollowupsJson: Value(suggestedFollowupsJson),
      auditSummary: Value(auditSummary),
      stepsJson: Value(stepsJson),
      elapsedMs: Value(elapsedMs),
      mode: Value(mode),
      model: Value(model),
      promptHash: Value(promptHash),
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
      citationsJson: serializer.fromJson<String>(json['citationsJson']),
      suggestedFollowupsJson: serializer.fromJson<String>(
        json['suggestedFollowupsJson'],
      ),
      auditSummary: serializer.fromJson<String>(json['auditSummary']),
      stepsJson: serializer.fromJson<String>(json['stepsJson']),
      elapsedMs: serializer.fromJson<int>(json['elapsedMs']),
      mode: serializer.fromJson<String>(json['mode']),
      model: serializer.fromJson<String>(json['model']),
      promptHash: serializer.fromJson<String>(json['promptHash']),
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
      'citationsJson': serializer.toJson<String>(citationsJson),
      'suggestedFollowupsJson': serializer.toJson<String>(
        suggestedFollowupsJson,
      ),
      'auditSummary': serializer.toJson<String>(auditSummary),
      'stepsJson': serializer.toJson<String>(stepsJson),
      'elapsedMs': serializer.toJson<int>(elapsedMs),
      'mode': serializer.toJson<String>(mode),
      'model': serializer.toJson<String>(model),
      'promptHash': serializer.toJson<String>(promptHash),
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
    String? citationsJson,
    String? suggestedFollowupsJson,
    String? auditSummary,
    String? stepsJson,
    int? elapsedMs,
    String? mode,
    String? model,
    String? promptHash,
    int? promptVersion,
    int? createdAtMs,
  }) => AiSummaryRow(
    siteId: siteId ?? this.siteId,
    threadId: threadId ?? this.threadId,
    coveredUntilSortKey: coveredUntilSortKey ?? this.coveredUntilSortKey,
    coveredPostCount: coveredPostCount ?? this.coveredPostCount,
    summaryMd: summaryMd ?? this.summaryMd,
    postIdsBySequenceJson: postIdsBySequenceJson ?? this.postIdsBySequenceJson,
    citationsJson: citationsJson ?? this.citationsJson,
    suggestedFollowupsJson:
        suggestedFollowupsJson ?? this.suggestedFollowupsJson,
    auditSummary: auditSummary ?? this.auditSummary,
    stepsJson: stepsJson ?? this.stepsJson,
    elapsedMs: elapsedMs ?? this.elapsedMs,
    mode: mode ?? this.mode,
    model: model ?? this.model,
    promptHash: promptHash ?? this.promptHash,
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
      citationsJson: data.citationsJson.present
          ? data.citationsJson.value
          : this.citationsJson,
      suggestedFollowupsJson: data.suggestedFollowupsJson.present
          ? data.suggestedFollowupsJson.value
          : this.suggestedFollowupsJson,
      auditSummary: data.auditSummary.present
          ? data.auditSummary.value
          : this.auditSummary,
      stepsJson: data.stepsJson.present ? data.stepsJson.value : this.stepsJson,
      elapsedMs: data.elapsedMs.present ? data.elapsedMs.value : this.elapsedMs,
      mode: data.mode.present ? data.mode.value : this.mode,
      model: data.model.present ? data.model.value : this.model,
      promptHash: data.promptHash.present
          ? data.promptHash.value
          : this.promptHash,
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
          ..write('citationsJson: $citationsJson, ')
          ..write('suggestedFollowupsJson: $suggestedFollowupsJson, ')
          ..write('auditSummary: $auditSummary, ')
          ..write('stepsJson: $stepsJson, ')
          ..write('elapsedMs: $elapsedMs, ')
          ..write('mode: $mode, ')
          ..write('model: $model, ')
          ..write('promptHash: $promptHash, ')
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
    citationsJson,
    suggestedFollowupsJson,
    auditSummary,
    stepsJson,
    elapsedMs,
    mode,
    model,
    promptHash,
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
          other.citationsJson == this.citationsJson &&
          other.suggestedFollowupsJson == this.suggestedFollowupsJson &&
          other.auditSummary == this.auditSummary &&
          other.stepsJson == this.stepsJson &&
          other.elapsedMs == this.elapsedMs &&
          other.mode == this.mode &&
          other.model == this.model &&
          other.promptHash == this.promptHash &&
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
  final Value<String> citationsJson;
  final Value<String> suggestedFollowupsJson;
  final Value<String> auditSummary;
  final Value<String> stepsJson;
  final Value<int> elapsedMs;
  final Value<String> mode;
  final Value<String> model;
  final Value<String> promptHash;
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
    this.citationsJson = const Value.absent(),
    this.suggestedFollowupsJson = const Value.absent(),
    this.auditSummary = const Value.absent(),
    this.stepsJson = const Value.absent(),
    this.elapsedMs = const Value.absent(),
    this.mode = const Value.absent(),
    this.model = const Value.absent(),
    this.promptHash = const Value.absent(),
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
    this.citationsJson = const Value.absent(),
    this.suggestedFollowupsJson = const Value.absent(),
    this.auditSummary = const Value.absent(),
    this.stepsJson = const Value.absent(),
    this.elapsedMs = const Value.absent(),
    this.mode = const Value.absent(),
    required String model,
    this.promptHash = const Value.absent(),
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
    Expression<String>? citationsJson,
    Expression<String>? suggestedFollowupsJson,
    Expression<String>? auditSummary,
    Expression<String>? stepsJson,
    Expression<int>? elapsedMs,
    Expression<String>? mode,
    Expression<String>? model,
    Expression<String>? promptHash,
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
      if (citationsJson != null) 'citations_json': citationsJson,
      if (suggestedFollowupsJson != null)
        'suggested_followups_json': suggestedFollowupsJson,
      if (auditSummary != null) 'audit_summary': auditSummary,
      if (stepsJson != null) 'steps_json': stepsJson,
      if (elapsedMs != null) 'elapsed_ms': elapsedMs,
      if (mode != null) 'mode': mode,
      if (model != null) 'model': model,
      if (promptHash != null) 'prompt_hash': promptHash,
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
    Value<String>? citationsJson,
    Value<String>? suggestedFollowupsJson,
    Value<String>? auditSummary,
    Value<String>? stepsJson,
    Value<int>? elapsedMs,
    Value<String>? mode,
    Value<String>? model,
    Value<String>? promptHash,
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
      citationsJson: citationsJson ?? this.citationsJson,
      suggestedFollowupsJson:
          suggestedFollowupsJson ?? this.suggestedFollowupsJson,
      auditSummary: auditSummary ?? this.auditSummary,
      stepsJson: stepsJson ?? this.stepsJson,
      elapsedMs: elapsedMs ?? this.elapsedMs,
      mode: mode ?? this.mode,
      model: model ?? this.model,
      promptHash: promptHash ?? this.promptHash,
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
    if (citationsJson.present) {
      map['citations_json'] = Variable<String>(citationsJson.value);
    }
    if (suggestedFollowupsJson.present) {
      map['suggested_followups_json'] = Variable<String>(
        suggestedFollowupsJson.value,
      );
    }
    if (auditSummary.present) {
      map['audit_summary'] = Variable<String>(auditSummary.value);
    }
    if (stepsJson.present) {
      map['steps_json'] = Variable<String>(stepsJson.value);
    }
    if (elapsedMs.present) {
      map['elapsed_ms'] = Variable<int>(elapsedMs.value);
    }
    if (mode.present) {
      map['mode'] = Variable<String>(mode.value);
    }
    if (model.present) {
      map['model'] = Variable<String>(model.value);
    }
    if (promptHash.present) {
      map['prompt_hash'] = Variable<String>(promptHash.value);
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
          ..write('citationsJson: $citationsJson, ')
          ..write('suggestedFollowupsJson: $suggestedFollowupsJson, ')
          ..write('auditSummary: $auditSummary, ')
          ..write('stepsJson: $stepsJson, ')
          ..write('elapsedMs: $elapsedMs, ')
          ..write('mode: $mode, ')
          ..write('model: $model, ')
          ..write('promptHash: $promptHash, ')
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

class $DailyReadLogTableTable extends DailyReadLogTable
    with TableInfo<$DailyReadLogTableTable, DailyReadLogRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DailyReadLogTableTable(this.attachedDatabase, [this._alias]);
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
  static const VerificationMeta _firstOpenedAtMsMeta = const VerificationMeta(
    'firstOpenedAtMs',
  );
  @override
  late final GeneratedColumn<int> firstOpenedAtMs = GeneratedColumn<int>(
    'first_opened_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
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
  static const VerificationMeta _lastReplyCountSeenMeta =
      const VerificationMeta('lastReplyCountSeen');
  @override
  late final GeneratedColumn<int> lastReplyCountSeen = GeneratedColumn<int>(
    'last_reply_count_seen',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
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
    threadId,
    firstOpenedAtMs,
    lastOpenedAtMs,
    lastReplyCountSeen,
    lastReadPostId,
    activeSeconds,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'daily_read_log';
  @override
  VerificationContext validateIntegrity(
    Insertable<DailyReadLogRow> instance, {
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
    if (data.containsKey('thread_id')) {
      context.handle(
        _threadIdMeta,
        threadId.isAcceptableOrUnknown(data['thread_id']!, _threadIdMeta),
      );
    } else if (isInserting) {
      context.missing(_threadIdMeta);
    }
    if (data.containsKey('first_opened_at_ms')) {
      context.handle(
        _firstOpenedAtMsMeta,
        firstOpenedAtMs.isAcceptableOrUnknown(
          data['first_opened_at_ms']!,
          _firstOpenedAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_firstOpenedAtMsMeta);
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
    if (data.containsKey('last_reply_count_seen')) {
      context.handle(
        _lastReplyCountSeenMeta,
        lastReplyCountSeen.isAcceptableOrUnknown(
          data['last_reply_count_seen']!,
          _lastReplyCountSeenMeta,
        ),
      );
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
  Set<GeneratedColumn> get $primaryKey => {siteId, dateKey, threadId};
  @override
  DailyReadLogRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DailyReadLogRow(
      siteId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}site_id'],
      )!,
      dateKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}date_key'],
      )!,
      threadId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}thread_id'],
      )!,
      firstOpenedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}first_opened_at_ms'],
      )!,
      lastOpenedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_opened_at_ms'],
      )!,
      lastReplyCountSeen: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_reply_count_seen'],
      ),
      lastReadPostId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_read_post_id'],
      ),
      activeSeconds: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}active_seconds'],
      )!,
    );
  }

  @override
  $DailyReadLogTableTable createAlias(String alias) {
    return $DailyReadLogTableTable(attachedDatabase, alias);
  }
}

class DailyReadLogRow extends DataClass implements Insertable<DailyReadLogRow> {
  final String siteId;
  final String dateKey;
  final String threadId;
  final int firstOpenedAtMs;
  final int lastOpenedAtMs;
  final int? lastReplyCountSeen;
  final String? lastReadPostId;
  final int activeSeconds;
  const DailyReadLogRow({
    required this.siteId,
    required this.dateKey,
    required this.threadId,
    required this.firstOpenedAtMs,
    required this.lastOpenedAtMs,
    this.lastReplyCountSeen,
    this.lastReadPostId,
    required this.activeSeconds,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['site_id'] = Variable<String>(siteId);
    map['date_key'] = Variable<String>(dateKey);
    map['thread_id'] = Variable<String>(threadId);
    map['first_opened_at_ms'] = Variable<int>(firstOpenedAtMs);
    map['last_opened_at_ms'] = Variable<int>(lastOpenedAtMs);
    if (!nullToAbsent || lastReplyCountSeen != null) {
      map['last_reply_count_seen'] = Variable<int>(lastReplyCountSeen);
    }
    if (!nullToAbsent || lastReadPostId != null) {
      map['last_read_post_id'] = Variable<String>(lastReadPostId);
    }
    map['active_seconds'] = Variable<int>(activeSeconds);
    return map;
  }

  DailyReadLogTableCompanion toCompanion(bool nullToAbsent) {
    return DailyReadLogTableCompanion(
      siteId: Value(siteId),
      dateKey: Value(dateKey),
      threadId: Value(threadId),
      firstOpenedAtMs: Value(firstOpenedAtMs),
      lastOpenedAtMs: Value(lastOpenedAtMs),
      lastReplyCountSeen: lastReplyCountSeen == null && nullToAbsent
          ? const Value.absent()
          : Value(lastReplyCountSeen),
      lastReadPostId: lastReadPostId == null && nullToAbsent
          ? const Value.absent()
          : Value(lastReadPostId),
      activeSeconds: Value(activeSeconds),
    );
  }

  factory DailyReadLogRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DailyReadLogRow(
      siteId: serializer.fromJson<String>(json['siteId']),
      dateKey: serializer.fromJson<String>(json['dateKey']),
      threadId: serializer.fromJson<String>(json['threadId']),
      firstOpenedAtMs: serializer.fromJson<int>(json['firstOpenedAtMs']),
      lastOpenedAtMs: serializer.fromJson<int>(json['lastOpenedAtMs']),
      lastReplyCountSeen: serializer.fromJson<int?>(json['lastReplyCountSeen']),
      lastReadPostId: serializer.fromJson<String?>(json['lastReadPostId']),
      activeSeconds: serializer.fromJson<int>(json['activeSeconds']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'siteId': serializer.toJson<String>(siteId),
      'dateKey': serializer.toJson<String>(dateKey),
      'threadId': serializer.toJson<String>(threadId),
      'firstOpenedAtMs': serializer.toJson<int>(firstOpenedAtMs),
      'lastOpenedAtMs': serializer.toJson<int>(lastOpenedAtMs),
      'lastReplyCountSeen': serializer.toJson<int?>(lastReplyCountSeen),
      'lastReadPostId': serializer.toJson<String?>(lastReadPostId),
      'activeSeconds': serializer.toJson<int>(activeSeconds),
    };
  }

  DailyReadLogRow copyWith({
    String? siteId,
    String? dateKey,
    String? threadId,
    int? firstOpenedAtMs,
    int? lastOpenedAtMs,
    Value<int?> lastReplyCountSeen = const Value.absent(),
    Value<String?> lastReadPostId = const Value.absent(),
    int? activeSeconds,
  }) => DailyReadLogRow(
    siteId: siteId ?? this.siteId,
    dateKey: dateKey ?? this.dateKey,
    threadId: threadId ?? this.threadId,
    firstOpenedAtMs: firstOpenedAtMs ?? this.firstOpenedAtMs,
    lastOpenedAtMs: lastOpenedAtMs ?? this.lastOpenedAtMs,
    lastReplyCountSeen: lastReplyCountSeen.present
        ? lastReplyCountSeen.value
        : this.lastReplyCountSeen,
    lastReadPostId: lastReadPostId.present
        ? lastReadPostId.value
        : this.lastReadPostId,
    activeSeconds: activeSeconds ?? this.activeSeconds,
  );
  DailyReadLogRow copyWithCompanion(DailyReadLogTableCompanion data) {
    return DailyReadLogRow(
      siteId: data.siteId.present ? data.siteId.value : this.siteId,
      dateKey: data.dateKey.present ? data.dateKey.value : this.dateKey,
      threadId: data.threadId.present ? data.threadId.value : this.threadId,
      firstOpenedAtMs: data.firstOpenedAtMs.present
          ? data.firstOpenedAtMs.value
          : this.firstOpenedAtMs,
      lastOpenedAtMs: data.lastOpenedAtMs.present
          ? data.lastOpenedAtMs.value
          : this.lastOpenedAtMs,
      lastReplyCountSeen: data.lastReplyCountSeen.present
          ? data.lastReplyCountSeen.value
          : this.lastReplyCountSeen,
      lastReadPostId: data.lastReadPostId.present
          ? data.lastReadPostId.value
          : this.lastReadPostId,
      activeSeconds: data.activeSeconds.present
          ? data.activeSeconds.value
          : this.activeSeconds,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DailyReadLogRow(')
          ..write('siteId: $siteId, ')
          ..write('dateKey: $dateKey, ')
          ..write('threadId: $threadId, ')
          ..write('firstOpenedAtMs: $firstOpenedAtMs, ')
          ..write('lastOpenedAtMs: $lastOpenedAtMs, ')
          ..write('lastReplyCountSeen: $lastReplyCountSeen, ')
          ..write('lastReadPostId: $lastReadPostId, ')
          ..write('activeSeconds: $activeSeconds')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    siteId,
    dateKey,
    threadId,
    firstOpenedAtMs,
    lastOpenedAtMs,
    lastReplyCountSeen,
    lastReadPostId,
    activeSeconds,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DailyReadLogRow &&
          other.siteId == this.siteId &&
          other.dateKey == this.dateKey &&
          other.threadId == this.threadId &&
          other.firstOpenedAtMs == this.firstOpenedAtMs &&
          other.lastOpenedAtMs == this.lastOpenedAtMs &&
          other.lastReplyCountSeen == this.lastReplyCountSeen &&
          other.lastReadPostId == this.lastReadPostId &&
          other.activeSeconds == this.activeSeconds);
}

class DailyReadLogTableCompanion extends UpdateCompanion<DailyReadLogRow> {
  final Value<String> siteId;
  final Value<String> dateKey;
  final Value<String> threadId;
  final Value<int> firstOpenedAtMs;
  final Value<int> lastOpenedAtMs;
  final Value<int?> lastReplyCountSeen;
  final Value<String?> lastReadPostId;
  final Value<int> activeSeconds;
  final Value<int> rowid;
  const DailyReadLogTableCompanion({
    this.siteId = const Value.absent(),
    this.dateKey = const Value.absent(),
    this.threadId = const Value.absent(),
    this.firstOpenedAtMs = const Value.absent(),
    this.lastOpenedAtMs = const Value.absent(),
    this.lastReplyCountSeen = const Value.absent(),
    this.lastReadPostId = const Value.absent(),
    this.activeSeconds = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DailyReadLogTableCompanion.insert({
    required String siteId,
    required String dateKey,
    required String threadId,
    required int firstOpenedAtMs,
    required int lastOpenedAtMs,
    this.lastReplyCountSeen = const Value.absent(),
    this.lastReadPostId = const Value.absent(),
    this.activeSeconds = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : siteId = Value(siteId),
       dateKey = Value(dateKey),
       threadId = Value(threadId),
       firstOpenedAtMs = Value(firstOpenedAtMs),
       lastOpenedAtMs = Value(lastOpenedAtMs);
  static Insertable<DailyReadLogRow> custom({
    Expression<String>? siteId,
    Expression<String>? dateKey,
    Expression<String>? threadId,
    Expression<int>? firstOpenedAtMs,
    Expression<int>? lastOpenedAtMs,
    Expression<int>? lastReplyCountSeen,
    Expression<String>? lastReadPostId,
    Expression<int>? activeSeconds,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (siteId != null) 'site_id': siteId,
      if (dateKey != null) 'date_key': dateKey,
      if (threadId != null) 'thread_id': threadId,
      if (firstOpenedAtMs != null) 'first_opened_at_ms': firstOpenedAtMs,
      if (lastOpenedAtMs != null) 'last_opened_at_ms': lastOpenedAtMs,
      if (lastReplyCountSeen != null)
        'last_reply_count_seen': lastReplyCountSeen,
      if (lastReadPostId != null) 'last_read_post_id': lastReadPostId,
      if (activeSeconds != null) 'active_seconds': activeSeconds,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DailyReadLogTableCompanion copyWith({
    Value<String>? siteId,
    Value<String>? dateKey,
    Value<String>? threadId,
    Value<int>? firstOpenedAtMs,
    Value<int>? lastOpenedAtMs,
    Value<int?>? lastReplyCountSeen,
    Value<String?>? lastReadPostId,
    Value<int>? activeSeconds,
    Value<int>? rowid,
  }) {
    return DailyReadLogTableCompanion(
      siteId: siteId ?? this.siteId,
      dateKey: dateKey ?? this.dateKey,
      threadId: threadId ?? this.threadId,
      firstOpenedAtMs: firstOpenedAtMs ?? this.firstOpenedAtMs,
      lastOpenedAtMs: lastOpenedAtMs ?? this.lastOpenedAtMs,
      lastReplyCountSeen: lastReplyCountSeen ?? this.lastReplyCountSeen,
      lastReadPostId: lastReadPostId ?? this.lastReadPostId,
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
    if (threadId.present) {
      map['thread_id'] = Variable<String>(threadId.value);
    }
    if (firstOpenedAtMs.present) {
      map['first_opened_at_ms'] = Variable<int>(firstOpenedAtMs.value);
    }
    if (lastOpenedAtMs.present) {
      map['last_opened_at_ms'] = Variable<int>(lastOpenedAtMs.value);
    }
    if (lastReplyCountSeen.present) {
      map['last_reply_count_seen'] = Variable<int>(lastReplyCountSeen.value);
    }
    if (lastReadPostId.present) {
      map['last_read_post_id'] = Variable<String>(lastReadPostId.value);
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
    return (StringBuffer('DailyReadLogTableCompanion(')
          ..write('siteId: $siteId, ')
          ..write('dateKey: $dateKey, ')
          ..write('threadId: $threadId, ')
          ..write('firstOpenedAtMs: $firstOpenedAtMs, ')
          ..write('lastOpenedAtMs: $lastOpenedAtMs, ')
          ..write('lastReplyCountSeen: $lastReplyCountSeen, ')
          ..write('lastReadPostId: $lastReadPostId, ')
          ..write('activeSeconds: $activeSeconds, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AiThreadQaSessionTableTable extends AiThreadQaSessionTable
    with TableInfo<$AiThreadQaSessionTableTable, AiThreadQaSessionRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AiThreadQaSessionTableTable(this.attachedDatabase, [this._alias]);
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
  static const VerificationMeta _turnsJsonMeta = const VerificationMeta(
    'turnsJson',
  );
  @override
  late final GeneratedColumn<String> turnsJson = GeneratedColumn<String>(
    'turns_json',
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
  static const VerificationMeta _suggestedFollowupsJsonMeta =
      const VerificationMeta('suggestedFollowupsJson');
  @override
  late final GeneratedColumn<String> suggestedFollowupsJson =
      GeneratedColumn<String>(
        'suggested_followups_json',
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
  static const VerificationMeta _modelMeta = const VerificationMeta('model');
  @override
  late final GeneratedColumn<String> model = GeneratedColumn<String>(
    'model',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _promptHashMeta = const VerificationMeta(
    'promptHash',
  );
  @override
  late final GeneratedColumn<String> promptHash = GeneratedColumn<String>(
    'prompt_hash',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMsMeta = const VerificationMeta(
    'updatedAtMs',
  );
  @override
  late final GeneratedColumn<int> updatedAtMs = GeneratedColumn<int>(
    'updated_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    siteId,
    threadId,
    turnsJson,
    postIdsBySequenceJson,
    suggestedFollowupsJson,
    coveredUntilSortKey,
    model,
    promptHash,
    updatedAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'ai_thread_qa_session';
  @override
  VerificationContext validateIntegrity(
    Insertable<AiThreadQaSessionRow> instance, {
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
    if (data.containsKey('turns_json')) {
      context.handle(
        _turnsJsonMeta,
        turnsJson.isAcceptableOrUnknown(data['turns_json']!, _turnsJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_turnsJsonMeta);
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
    if (data.containsKey('suggested_followups_json')) {
      context.handle(
        _suggestedFollowupsJsonMeta,
        suggestedFollowupsJson.isAcceptableOrUnknown(
          data['suggested_followups_json']!,
          _suggestedFollowupsJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_suggestedFollowupsJsonMeta);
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
    if (data.containsKey('model')) {
      context.handle(
        _modelMeta,
        model.isAcceptableOrUnknown(data['model']!, _modelMeta),
      );
    } else if (isInserting) {
      context.missing(_modelMeta);
    }
    if (data.containsKey('prompt_hash')) {
      context.handle(
        _promptHashMeta,
        promptHash.isAcceptableOrUnknown(data['prompt_hash']!, _promptHashMeta),
      );
    } else if (isInserting) {
      context.missing(_promptHashMeta);
    }
    if (data.containsKey('updated_at_ms')) {
      context.handle(
        _updatedAtMsMeta,
        updatedAtMs.isAcceptableOrUnknown(
          data['updated_at_ms']!,
          _updatedAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {siteId, threadId};
  @override
  AiThreadQaSessionRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AiThreadQaSessionRow(
      siteId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}site_id'],
      )!,
      threadId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}thread_id'],
      )!,
      turnsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}turns_json'],
      )!,
      postIdsBySequenceJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}post_ids_by_sequence_json'],
      )!,
      suggestedFollowupsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}suggested_followups_json'],
      )!,
      coveredUntilSortKey: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}covered_until_sort_key'],
      )!,
      model: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}model'],
      )!,
      promptHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}prompt_hash'],
      )!,
      updatedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at_ms'],
      )!,
    );
  }

  @override
  $AiThreadQaSessionTableTable createAlias(String alias) {
    return $AiThreadQaSessionTableTable(attachedDatabase, alias);
  }
}

class AiThreadQaSessionRow extends DataClass
    implements Insertable<AiThreadQaSessionRow> {
  final String siteId;
  final String threadId;
  final String turnsJson;
  final String postIdsBySequenceJson;
  final String suggestedFollowupsJson;
  final int coveredUntilSortKey;
  final String model;
  final String promptHash;
  final int updatedAtMs;
  const AiThreadQaSessionRow({
    required this.siteId,
    required this.threadId,
    required this.turnsJson,
    required this.postIdsBySequenceJson,
    required this.suggestedFollowupsJson,
    required this.coveredUntilSortKey,
    required this.model,
    required this.promptHash,
    required this.updatedAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['site_id'] = Variable<String>(siteId);
    map['thread_id'] = Variable<String>(threadId);
    map['turns_json'] = Variable<String>(turnsJson);
    map['post_ids_by_sequence_json'] = Variable<String>(postIdsBySequenceJson);
    map['suggested_followups_json'] = Variable<String>(suggestedFollowupsJson);
    map['covered_until_sort_key'] = Variable<int>(coveredUntilSortKey);
    map['model'] = Variable<String>(model);
    map['prompt_hash'] = Variable<String>(promptHash);
    map['updated_at_ms'] = Variable<int>(updatedAtMs);
    return map;
  }

  AiThreadQaSessionTableCompanion toCompanion(bool nullToAbsent) {
    return AiThreadQaSessionTableCompanion(
      siteId: Value(siteId),
      threadId: Value(threadId),
      turnsJson: Value(turnsJson),
      postIdsBySequenceJson: Value(postIdsBySequenceJson),
      suggestedFollowupsJson: Value(suggestedFollowupsJson),
      coveredUntilSortKey: Value(coveredUntilSortKey),
      model: Value(model),
      promptHash: Value(promptHash),
      updatedAtMs: Value(updatedAtMs),
    );
  }

  factory AiThreadQaSessionRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AiThreadQaSessionRow(
      siteId: serializer.fromJson<String>(json['siteId']),
      threadId: serializer.fromJson<String>(json['threadId']),
      turnsJson: serializer.fromJson<String>(json['turnsJson']),
      postIdsBySequenceJson: serializer.fromJson<String>(
        json['postIdsBySequenceJson'],
      ),
      suggestedFollowupsJson: serializer.fromJson<String>(
        json['suggestedFollowupsJson'],
      ),
      coveredUntilSortKey: serializer.fromJson<int>(
        json['coveredUntilSortKey'],
      ),
      model: serializer.fromJson<String>(json['model']),
      promptHash: serializer.fromJson<String>(json['promptHash']),
      updatedAtMs: serializer.fromJson<int>(json['updatedAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'siteId': serializer.toJson<String>(siteId),
      'threadId': serializer.toJson<String>(threadId),
      'turnsJson': serializer.toJson<String>(turnsJson),
      'postIdsBySequenceJson': serializer.toJson<String>(postIdsBySequenceJson),
      'suggestedFollowupsJson': serializer.toJson<String>(
        suggestedFollowupsJson,
      ),
      'coveredUntilSortKey': serializer.toJson<int>(coveredUntilSortKey),
      'model': serializer.toJson<String>(model),
      'promptHash': serializer.toJson<String>(promptHash),
      'updatedAtMs': serializer.toJson<int>(updatedAtMs),
    };
  }

  AiThreadQaSessionRow copyWith({
    String? siteId,
    String? threadId,
    String? turnsJson,
    String? postIdsBySequenceJson,
    String? suggestedFollowupsJson,
    int? coveredUntilSortKey,
    String? model,
    String? promptHash,
    int? updatedAtMs,
  }) => AiThreadQaSessionRow(
    siteId: siteId ?? this.siteId,
    threadId: threadId ?? this.threadId,
    turnsJson: turnsJson ?? this.turnsJson,
    postIdsBySequenceJson: postIdsBySequenceJson ?? this.postIdsBySequenceJson,
    suggestedFollowupsJson:
        suggestedFollowupsJson ?? this.suggestedFollowupsJson,
    coveredUntilSortKey: coveredUntilSortKey ?? this.coveredUntilSortKey,
    model: model ?? this.model,
    promptHash: promptHash ?? this.promptHash,
    updatedAtMs: updatedAtMs ?? this.updatedAtMs,
  );
  AiThreadQaSessionRow copyWithCompanion(AiThreadQaSessionTableCompanion data) {
    return AiThreadQaSessionRow(
      siteId: data.siteId.present ? data.siteId.value : this.siteId,
      threadId: data.threadId.present ? data.threadId.value : this.threadId,
      turnsJson: data.turnsJson.present ? data.turnsJson.value : this.turnsJson,
      postIdsBySequenceJson: data.postIdsBySequenceJson.present
          ? data.postIdsBySequenceJson.value
          : this.postIdsBySequenceJson,
      suggestedFollowupsJson: data.suggestedFollowupsJson.present
          ? data.suggestedFollowupsJson.value
          : this.suggestedFollowupsJson,
      coveredUntilSortKey: data.coveredUntilSortKey.present
          ? data.coveredUntilSortKey.value
          : this.coveredUntilSortKey,
      model: data.model.present ? data.model.value : this.model,
      promptHash: data.promptHash.present
          ? data.promptHash.value
          : this.promptHash,
      updatedAtMs: data.updatedAtMs.present
          ? data.updatedAtMs.value
          : this.updatedAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AiThreadQaSessionRow(')
          ..write('siteId: $siteId, ')
          ..write('threadId: $threadId, ')
          ..write('turnsJson: $turnsJson, ')
          ..write('postIdsBySequenceJson: $postIdsBySequenceJson, ')
          ..write('suggestedFollowupsJson: $suggestedFollowupsJson, ')
          ..write('coveredUntilSortKey: $coveredUntilSortKey, ')
          ..write('model: $model, ')
          ..write('promptHash: $promptHash, ')
          ..write('updatedAtMs: $updatedAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    siteId,
    threadId,
    turnsJson,
    postIdsBySequenceJson,
    suggestedFollowupsJson,
    coveredUntilSortKey,
    model,
    promptHash,
    updatedAtMs,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AiThreadQaSessionRow &&
          other.siteId == this.siteId &&
          other.threadId == this.threadId &&
          other.turnsJson == this.turnsJson &&
          other.postIdsBySequenceJson == this.postIdsBySequenceJson &&
          other.suggestedFollowupsJson == this.suggestedFollowupsJson &&
          other.coveredUntilSortKey == this.coveredUntilSortKey &&
          other.model == this.model &&
          other.promptHash == this.promptHash &&
          other.updatedAtMs == this.updatedAtMs);
}

class AiThreadQaSessionTableCompanion
    extends UpdateCompanion<AiThreadQaSessionRow> {
  final Value<String> siteId;
  final Value<String> threadId;
  final Value<String> turnsJson;
  final Value<String> postIdsBySequenceJson;
  final Value<String> suggestedFollowupsJson;
  final Value<int> coveredUntilSortKey;
  final Value<String> model;
  final Value<String> promptHash;
  final Value<int> updatedAtMs;
  final Value<int> rowid;
  const AiThreadQaSessionTableCompanion({
    this.siteId = const Value.absent(),
    this.threadId = const Value.absent(),
    this.turnsJson = const Value.absent(),
    this.postIdsBySequenceJson = const Value.absent(),
    this.suggestedFollowupsJson = const Value.absent(),
    this.coveredUntilSortKey = const Value.absent(),
    this.model = const Value.absent(),
    this.promptHash = const Value.absent(),
    this.updatedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AiThreadQaSessionTableCompanion.insert({
    required String siteId,
    required String threadId,
    required String turnsJson,
    required String postIdsBySequenceJson,
    required String suggestedFollowupsJson,
    required int coveredUntilSortKey,
    required String model,
    required String promptHash,
    required int updatedAtMs,
    this.rowid = const Value.absent(),
  }) : siteId = Value(siteId),
       threadId = Value(threadId),
       turnsJson = Value(turnsJson),
       postIdsBySequenceJson = Value(postIdsBySequenceJson),
       suggestedFollowupsJson = Value(suggestedFollowupsJson),
       coveredUntilSortKey = Value(coveredUntilSortKey),
       model = Value(model),
       promptHash = Value(promptHash),
       updatedAtMs = Value(updatedAtMs);
  static Insertable<AiThreadQaSessionRow> custom({
    Expression<String>? siteId,
    Expression<String>? threadId,
    Expression<String>? turnsJson,
    Expression<String>? postIdsBySequenceJson,
    Expression<String>? suggestedFollowupsJson,
    Expression<int>? coveredUntilSortKey,
    Expression<String>? model,
    Expression<String>? promptHash,
    Expression<int>? updatedAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (siteId != null) 'site_id': siteId,
      if (threadId != null) 'thread_id': threadId,
      if (turnsJson != null) 'turns_json': turnsJson,
      if (postIdsBySequenceJson != null)
        'post_ids_by_sequence_json': postIdsBySequenceJson,
      if (suggestedFollowupsJson != null)
        'suggested_followups_json': suggestedFollowupsJson,
      if (coveredUntilSortKey != null)
        'covered_until_sort_key': coveredUntilSortKey,
      if (model != null) 'model': model,
      if (promptHash != null) 'prompt_hash': promptHash,
      if (updatedAtMs != null) 'updated_at_ms': updatedAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AiThreadQaSessionTableCompanion copyWith({
    Value<String>? siteId,
    Value<String>? threadId,
    Value<String>? turnsJson,
    Value<String>? postIdsBySequenceJson,
    Value<String>? suggestedFollowupsJson,
    Value<int>? coveredUntilSortKey,
    Value<String>? model,
    Value<String>? promptHash,
    Value<int>? updatedAtMs,
    Value<int>? rowid,
  }) {
    return AiThreadQaSessionTableCompanion(
      siteId: siteId ?? this.siteId,
      threadId: threadId ?? this.threadId,
      turnsJson: turnsJson ?? this.turnsJson,
      postIdsBySequenceJson:
          postIdsBySequenceJson ?? this.postIdsBySequenceJson,
      suggestedFollowupsJson:
          suggestedFollowupsJson ?? this.suggestedFollowupsJson,
      coveredUntilSortKey: coveredUntilSortKey ?? this.coveredUntilSortKey,
      model: model ?? this.model,
      promptHash: promptHash ?? this.promptHash,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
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
    if (turnsJson.present) {
      map['turns_json'] = Variable<String>(turnsJson.value);
    }
    if (postIdsBySequenceJson.present) {
      map['post_ids_by_sequence_json'] = Variable<String>(
        postIdsBySequenceJson.value,
      );
    }
    if (suggestedFollowupsJson.present) {
      map['suggested_followups_json'] = Variable<String>(
        suggestedFollowupsJson.value,
      );
    }
    if (coveredUntilSortKey.present) {
      map['covered_until_sort_key'] = Variable<int>(coveredUntilSortKey.value);
    }
    if (model.present) {
      map['model'] = Variable<String>(model.value);
    }
    if (promptHash.present) {
      map['prompt_hash'] = Variable<String>(promptHash.value);
    }
    if (updatedAtMs.present) {
      map['updated_at_ms'] = Variable<int>(updatedAtMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AiThreadQaSessionTableCompanion(')
          ..write('siteId: $siteId, ')
          ..write('threadId: $threadId, ')
          ..write('turnsJson: $turnsJson, ')
          ..write('postIdsBySequenceJson: $postIdsBySequenceJson, ')
          ..write('suggestedFollowupsJson: $suggestedFollowupsJson, ')
          ..write('coveredUntilSortKey: $coveredUntilSortKey, ')
          ..write('model: $model, ')
          ..write('promptHash: $promptHash, ')
          ..write('updatedAtMs: $updatedAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AiPromptOverrideTableTable extends AiPromptOverrideTable
    with TableInfo<$AiPromptOverrideTableTable, AiPromptOverrideRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AiPromptOverrideTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _promptKeyMeta = const VerificationMeta(
    'promptKey',
  );
  @override
  late final GeneratedColumn<String> promptKey = GeneratedColumn<String>(
    'prompt_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _customInstructionMeta = const VerificationMeta(
    'customInstruction',
  );
  @override
  late final GeneratedColumn<String> customInstruction =
      GeneratedColumn<String>(
        'custom_instruction',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _fullOverrideMeta = const VerificationMeta(
    'fullOverride',
  );
  @override
  late final GeneratedColumn<bool> fullOverride = GeneratedColumn<bool>(
    'full_override',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("full_override" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _fullSystemPromptMeta = const VerificationMeta(
    'fullSystemPrompt',
  );
  @override
  late final GeneratedColumn<String> fullSystemPrompt = GeneratedColumn<String>(
    'full_system_prompt',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _updatedAtMsMeta = const VerificationMeta(
    'updatedAtMs',
  );
  @override
  late final GeneratedColumn<int> updatedAtMs = GeneratedColumn<int>(
    'updated_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    promptKey,
    customInstruction,
    fullOverride,
    fullSystemPrompt,
    updatedAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'ai_prompt_override';
  @override
  VerificationContext validateIntegrity(
    Insertable<AiPromptOverrideRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('prompt_key')) {
      context.handle(
        _promptKeyMeta,
        promptKey.isAcceptableOrUnknown(data['prompt_key']!, _promptKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_promptKeyMeta);
    }
    if (data.containsKey('custom_instruction')) {
      context.handle(
        _customInstructionMeta,
        customInstruction.isAcceptableOrUnknown(
          data['custom_instruction']!,
          _customInstructionMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_customInstructionMeta);
    }
    if (data.containsKey('full_override')) {
      context.handle(
        _fullOverrideMeta,
        fullOverride.isAcceptableOrUnknown(
          data['full_override']!,
          _fullOverrideMeta,
        ),
      );
    }
    if (data.containsKey('full_system_prompt')) {
      context.handle(
        _fullSystemPromptMeta,
        fullSystemPrompt.isAcceptableOrUnknown(
          data['full_system_prompt']!,
          _fullSystemPromptMeta,
        ),
      );
    }
    if (data.containsKey('updated_at_ms')) {
      context.handle(
        _updatedAtMsMeta,
        updatedAtMs.isAcceptableOrUnknown(
          data['updated_at_ms']!,
          _updatedAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {promptKey};
  @override
  AiPromptOverrideRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AiPromptOverrideRow(
      promptKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}prompt_key'],
      )!,
      customInstruction: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}custom_instruction'],
      )!,
      fullOverride: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}full_override'],
      )!,
      fullSystemPrompt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}full_system_prompt'],
      ),
      updatedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at_ms'],
      )!,
    );
  }

  @override
  $AiPromptOverrideTableTable createAlias(String alias) {
    return $AiPromptOverrideTableTable(attachedDatabase, alias);
  }
}

class AiPromptOverrideRow extends DataClass
    implements Insertable<AiPromptOverrideRow> {
  final String promptKey;
  final String customInstruction;
  final bool fullOverride;
  final String? fullSystemPrompt;
  final int updatedAtMs;
  const AiPromptOverrideRow({
    required this.promptKey,
    required this.customInstruction,
    required this.fullOverride,
    this.fullSystemPrompt,
    required this.updatedAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['prompt_key'] = Variable<String>(promptKey);
    map['custom_instruction'] = Variable<String>(customInstruction);
    map['full_override'] = Variable<bool>(fullOverride);
    if (!nullToAbsent || fullSystemPrompt != null) {
      map['full_system_prompt'] = Variable<String>(fullSystemPrompt);
    }
    map['updated_at_ms'] = Variable<int>(updatedAtMs);
    return map;
  }

  AiPromptOverrideTableCompanion toCompanion(bool nullToAbsent) {
    return AiPromptOverrideTableCompanion(
      promptKey: Value(promptKey),
      customInstruction: Value(customInstruction),
      fullOverride: Value(fullOverride),
      fullSystemPrompt: fullSystemPrompt == null && nullToAbsent
          ? const Value.absent()
          : Value(fullSystemPrompt),
      updatedAtMs: Value(updatedAtMs),
    );
  }

  factory AiPromptOverrideRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AiPromptOverrideRow(
      promptKey: serializer.fromJson<String>(json['promptKey']),
      customInstruction: serializer.fromJson<String>(json['customInstruction']),
      fullOverride: serializer.fromJson<bool>(json['fullOverride']),
      fullSystemPrompt: serializer.fromJson<String?>(json['fullSystemPrompt']),
      updatedAtMs: serializer.fromJson<int>(json['updatedAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'promptKey': serializer.toJson<String>(promptKey),
      'customInstruction': serializer.toJson<String>(customInstruction),
      'fullOverride': serializer.toJson<bool>(fullOverride),
      'fullSystemPrompt': serializer.toJson<String?>(fullSystemPrompt),
      'updatedAtMs': serializer.toJson<int>(updatedAtMs),
    };
  }

  AiPromptOverrideRow copyWith({
    String? promptKey,
    String? customInstruction,
    bool? fullOverride,
    Value<String?> fullSystemPrompt = const Value.absent(),
    int? updatedAtMs,
  }) => AiPromptOverrideRow(
    promptKey: promptKey ?? this.promptKey,
    customInstruction: customInstruction ?? this.customInstruction,
    fullOverride: fullOverride ?? this.fullOverride,
    fullSystemPrompt: fullSystemPrompt.present
        ? fullSystemPrompt.value
        : this.fullSystemPrompt,
    updatedAtMs: updatedAtMs ?? this.updatedAtMs,
  );
  AiPromptOverrideRow copyWithCompanion(AiPromptOverrideTableCompanion data) {
    return AiPromptOverrideRow(
      promptKey: data.promptKey.present ? data.promptKey.value : this.promptKey,
      customInstruction: data.customInstruction.present
          ? data.customInstruction.value
          : this.customInstruction,
      fullOverride: data.fullOverride.present
          ? data.fullOverride.value
          : this.fullOverride,
      fullSystemPrompt: data.fullSystemPrompt.present
          ? data.fullSystemPrompt.value
          : this.fullSystemPrompt,
      updatedAtMs: data.updatedAtMs.present
          ? data.updatedAtMs.value
          : this.updatedAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AiPromptOverrideRow(')
          ..write('promptKey: $promptKey, ')
          ..write('customInstruction: $customInstruction, ')
          ..write('fullOverride: $fullOverride, ')
          ..write('fullSystemPrompt: $fullSystemPrompt, ')
          ..write('updatedAtMs: $updatedAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    promptKey,
    customInstruction,
    fullOverride,
    fullSystemPrompt,
    updatedAtMs,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AiPromptOverrideRow &&
          other.promptKey == this.promptKey &&
          other.customInstruction == this.customInstruction &&
          other.fullOverride == this.fullOverride &&
          other.fullSystemPrompt == this.fullSystemPrompt &&
          other.updatedAtMs == this.updatedAtMs);
}

class AiPromptOverrideTableCompanion
    extends UpdateCompanion<AiPromptOverrideRow> {
  final Value<String> promptKey;
  final Value<String> customInstruction;
  final Value<bool> fullOverride;
  final Value<String?> fullSystemPrompt;
  final Value<int> updatedAtMs;
  final Value<int> rowid;
  const AiPromptOverrideTableCompanion({
    this.promptKey = const Value.absent(),
    this.customInstruction = const Value.absent(),
    this.fullOverride = const Value.absent(),
    this.fullSystemPrompt = const Value.absent(),
    this.updatedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AiPromptOverrideTableCompanion.insert({
    required String promptKey,
    required String customInstruction,
    this.fullOverride = const Value.absent(),
    this.fullSystemPrompt = const Value.absent(),
    required int updatedAtMs,
    this.rowid = const Value.absent(),
  }) : promptKey = Value(promptKey),
       customInstruction = Value(customInstruction),
       updatedAtMs = Value(updatedAtMs);
  static Insertable<AiPromptOverrideRow> custom({
    Expression<String>? promptKey,
    Expression<String>? customInstruction,
    Expression<bool>? fullOverride,
    Expression<String>? fullSystemPrompt,
    Expression<int>? updatedAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (promptKey != null) 'prompt_key': promptKey,
      if (customInstruction != null) 'custom_instruction': customInstruction,
      if (fullOverride != null) 'full_override': fullOverride,
      if (fullSystemPrompt != null) 'full_system_prompt': fullSystemPrompt,
      if (updatedAtMs != null) 'updated_at_ms': updatedAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AiPromptOverrideTableCompanion copyWith({
    Value<String>? promptKey,
    Value<String>? customInstruction,
    Value<bool>? fullOverride,
    Value<String?>? fullSystemPrompt,
    Value<int>? updatedAtMs,
    Value<int>? rowid,
  }) {
    return AiPromptOverrideTableCompanion(
      promptKey: promptKey ?? this.promptKey,
      customInstruction: customInstruction ?? this.customInstruction,
      fullOverride: fullOverride ?? this.fullOverride,
      fullSystemPrompt: fullSystemPrompt ?? this.fullSystemPrompt,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (promptKey.present) {
      map['prompt_key'] = Variable<String>(promptKey.value);
    }
    if (customInstruction.present) {
      map['custom_instruction'] = Variable<String>(customInstruction.value);
    }
    if (fullOverride.present) {
      map['full_override'] = Variable<bool>(fullOverride.value);
    }
    if (fullSystemPrompt.present) {
      map['full_system_prompt'] = Variable<String>(fullSystemPrompt.value);
    }
    if (updatedAtMs.present) {
      map['updated_at_ms'] = Variable<int>(updatedAtMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AiPromptOverrideTableCompanion(')
          ..write('promptKey: $promptKey, ')
          ..write('customInstruction: $customInstruction, ')
          ..write('fullOverride: $fullOverride, ')
          ..write('fullSystemPrompt: $fullSystemPrompt, ')
          ..write('updatedAtMs: $updatedAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AiWatchlistTopicTableTable extends AiWatchlistTopicTable
    with TableInfo<$AiWatchlistTopicTableTable, AiWatchlistTopicRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AiWatchlistTopicTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _siteIdMeta = const VerificationMeta('siteId');
  @override
  late final GeneratedColumn<String> siteId = GeneratedColumn<String>(
    'site_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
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
  static const VerificationMeta _keywordsJsonMeta = const VerificationMeta(
    'keywordsJson',
  );
  @override
  late final GeneratedColumn<String> keywordsJson = GeneratedColumn<String>(
    'keywords_json',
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
  static const VerificationMeta _enabledMeta = const VerificationMeta(
    'enabled',
  );
  @override
  late final GeneratedColumn<bool> enabled = GeneratedColumn<bool>(
    'enabled',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("enabled" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  static const VerificationMeta _sortOrderMeta = const VerificationMeta(
    'sortOrder',
  );
  @override
  late final GeneratedColumn<int> sortOrder = GeneratedColumn<int>(
    'sort_order',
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
    id,
    title,
    keywordsJson,
    boardScope,
    enabled,
    sortOrder,
    createdAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'ai_watchlist_topic';
  @override
  VerificationContext validateIntegrity(
    Insertable<AiWatchlistTopicRow> instance, {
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
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('keywords_json')) {
      context.handle(
        _keywordsJsonMeta,
        keywordsJson.isAcceptableOrUnknown(
          data['keywords_json']!,
          _keywordsJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_keywordsJsonMeta);
    }
    if (data.containsKey('board_scope')) {
      context.handle(
        _boardScopeMeta,
        boardScope.isAcceptableOrUnknown(data['board_scope']!, _boardScopeMeta),
      );
    } else if (isInserting) {
      context.missing(_boardScopeMeta);
    }
    if (data.containsKey('enabled')) {
      context.handle(
        _enabledMeta,
        enabled.isAcceptableOrUnknown(data['enabled']!, _enabledMeta),
      );
    }
    if (data.containsKey('sort_order')) {
      context.handle(
        _sortOrderMeta,
        sortOrder.isAcceptableOrUnknown(data['sort_order']!, _sortOrderMeta),
      );
    } else if (isInserting) {
      context.missing(_sortOrderMeta);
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
  Set<GeneratedColumn> get $primaryKey => {siteId, id};
  @override
  AiWatchlistTopicRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AiWatchlistTopicRow(
      siteId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}site_id'],
      )!,
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      keywordsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}keywords_json'],
      )!,
      boardScope: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}board_scope'],
      )!,
      enabled: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}enabled'],
      )!,
      sortOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sort_order'],
      )!,
      createdAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at_ms'],
      )!,
    );
  }

  @override
  $AiWatchlistTopicTableTable createAlias(String alias) {
    return $AiWatchlistTopicTableTable(attachedDatabase, alias);
  }
}

class AiWatchlistTopicRow extends DataClass
    implements Insertable<AiWatchlistTopicRow> {
  final String siteId;
  final String id;
  final String title;
  final String keywordsJson;
  final String boardScope;
  final bool enabled;
  final int sortOrder;
  final int createdAtMs;
  const AiWatchlistTopicRow({
    required this.siteId,
    required this.id,
    required this.title,
    required this.keywordsJson,
    required this.boardScope,
    required this.enabled,
    required this.sortOrder,
    required this.createdAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['site_id'] = Variable<String>(siteId);
    map['id'] = Variable<String>(id);
    map['title'] = Variable<String>(title);
    map['keywords_json'] = Variable<String>(keywordsJson);
    map['board_scope'] = Variable<String>(boardScope);
    map['enabled'] = Variable<bool>(enabled);
    map['sort_order'] = Variable<int>(sortOrder);
    map['created_at_ms'] = Variable<int>(createdAtMs);
    return map;
  }

  AiWatchlistTopicTableCompanion toCompanion(bool nullToAbsent) {
    return AiWatchlistTopicTableCompanion(
      siteId: Value(siteId),
      id: Value(id),
      title: Value(title),
      keywordsJson: Value(keywordsJson),
      boardScope: Value(boardScope),
      enabled: Value(enabled),
      sortOrder: Value(sortOrder),
      createdAtMs: Value(createdAtMs),
    );
  }

  factory AiWatchlistTopicRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AiWatchlistTopicRow(
      siteId: serializer.fromJson<String>(json['siteId']),
      id: serializer.fromJson<String>(json['id']),
      title: serializer.fromJson<String>(json['title']),
      keywordsJson: serializer.fromJson<String>(json['keywordsJson']),
      boardScope: serializer.fromJson<String>(json['boardScope']),
      enabled: serializer.fromJson<bool>(json['enabled']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
      createdAtMs: serializer.fromJson<int>(json['createdAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'siteId': serializer.toJson<String>(siteId),
      'id': serializer.toJson<String>(id),
      'title': serializer.toJson<String>(title),
      'keywordsJson': serializer.toJson<String>(keywordsJson),
      'boardScope': serializer.toJson<String>(boardScope),
      'enabled': serializer.toJson<bool>(enabled),
      'sortOrder': serializer.toJson<int>(sortOrder),
      'createdAtMs': serializer.toJson<int>(createdAtMs),
    };
  }

  AiWatchlistTopicRow copyWith({
    String? siteId,
    String? id,
    String? title,
    String? keywordsJson,
    String? boardScope,
    bool? enabled,
    int? sortOrder,
    int? createdAtMs,
  }) => AiWatchlistTopicRow(
    siteId: siteId ?? this.siteId,
    id: id ?? this.id,
    title: title ?? this.title,
    keywordsJson: keywordsJson ?? this.keywordsJson,
    boardScope: boardScope ?? this.boardScope,
    enabled: enabled ?? this.enabled,
    sortOrder: sortOrder ?? this.sortOrder,
    createdAtMs: createdAtMs ?? this.createdAtMs,
  );
  AiWatchlistTopicRow copyWithCompanion(AiWatchlistTopicTableCompanion data) {
    return AiWatchlistTopicRow(
      siteId: data.siteId.present ? data.siteId.value : this.siteId,
      id: data.id.present ? data.id.value : this.id,
      title: data.title.present ? data.title.value : this.title,
      keywordsJson: data.keywordsJson.present
          ? data.keywordsJson.value
          : this.keywordsJson,
      boardScope: data.boardScope.present
          ? data.boardScope.value
          : this.boardScope,
      enabled: data.enabled.present ? data.enabled.value : this.enabled,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
      createdAtMs: data.createdAtMs.present
          ? data.createdAtMs.value
          : this.createdAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AiWatchlistTopicRow(')
          ..write('siteId: $siteId, ')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('keywordsJson: $keywordsJson, ')
          ..write('boardScope: $boardScope, ')
          ..write('enabled: $enabled, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('createdAtMs: $createdAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    siteId,
    id,
    title,
    keywordsJson,
    boardScope,
    enabled,
    sortOrder,
    createdAtMs,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AiWatchlistTopicRow &&
          other.siteId == this.siteId &&
          other.id == this.id &&
          other.title == this.title &&
          other.keywordsJson == this.keywordsJson &&
          other.boardScope == this.boardScope &&
          other.enabled == this.enabled &&
          other.sortOrder == this.sortOrder &&
          other.createdAtMs == this.createdAtMs);
}

class AiWatchlistTopicTableCompanion
    extends UpdateCompanion<AiWatchlistTopicRow> {
  final Value<String> siteId;
  final Value<String> id;
  final Value<String> title;
  final Value<String> keywordsJson;
  final Value<String> boardScope;
  final Value<bool> enabled;
  final Value<int> sortOrder;
  final Value<int> createdAtMs;
  final Value<int> rowid;
  const AiWatchlistTopicTableCompanion({
    this.siteId = const Value.absent(),
    this.id = const Value.absent(),
    this.title = const Value.absent(),
    this.keywordsJson = const Value.absent(),
    this.boardScope = const Value.absent(),
    this.enabled = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.createdAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AiWatchlistTopicTableCompanion.insert({
    required String siteId,
    required String id,
    required String title,
    required String keywordsJson,
    required String boardScope,
    this.enabled = const Value.absent(),
    required int sortOrder,
    required int createdAtMs,
    this.rowid = const Value.absent(),
  }) : siteId = Value(siteId),
       id = Value(id),
       title = Value(title),
       keywordsJson = Value(keywordsJson),
       boardScope = Value(boardScope),
       sortOrder = Value(sortOrder),
       createdAtMs = Value(createdAtMs);
  static Insertable<AiWatchlistTopicRow> custom({
    Expression<String>? siteId,
    Expression<String>? id,
    Expression<String>? title,
    Expression<String>? keywordsJson,
    Expression<String>? boardScope,
    Expression<bool>? enabled,
    Expression<int>? sortOrder,
    Expression<int>? createdAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (siteId != null) 'site_id': siteId,
      if (id != null) 'id': id,
      if (title != null) 'title': title,
      if (keywordsJson != null) 'keywords_json': keywordsJson,
      if (boardScope != null) 'board_scope': boardScope,
      if (enabled != null) 'enabled': enabled,
      if (sortOrder != null) 'sort_order': sortOrder,
      if (createdAtMs != null) 'created_at_ms': createdAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AiWatchlistTopicTableCompanion copyWith({
    Value<String>? siteId,
    Value<String>? id,
    Value<String>? title,
    Value<String>? keywordsJson,
    Value<String>? boardScope,
    Value<bool>? enabled,
    Value<int>? sortOrder,
    Value<int>? createdAtMs,
    Value<int>? rowid,
  }) {
    return AiWatchlistTopicTableCompanion(
      siteId: siteId ?? this.siteId,
      id: id ?? this.id,
      title: title ?? this.title,
      keywordsJson: keywordsJson ?? this.keywordsJson,
      boardScope: boardScope ?? this.boardScope,
      enabled: enabled ?? this.enabled,
      sortOrder: sortOrder ?? this.sortOrder,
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
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (keywordsJson.present) {
      map['keywords_json'] = Variable<String>(keywordsJson.value);
    }
    if (boardScope.present) {
      map['board_scope'] = Variable<String>(boardScope.value);
    }
    if (enabled.present) {
      map['enabled'] = Variable<bool>(enabled.value);
    }
    if (sortOrder.present) {
      map['sort_order'] = Variable<int>(sortOrder.value);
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
    return (StringBuffer('AiWatchlistTopicTableCompanion(')
          ..write('siteId: $siteId, ')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('keywordsJson: $keywordsJson, ')
          ..write('boardScope: $boardScope, ')
          ..write('enabled: $enabled, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('createdAtMs: $createdAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AiDailyRecapTableTable extends AiDailyRecapTable
    with TableInfo<$AiDailyRecapTableTable, AiDailyRecapRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AiDailyRecapTableTable(this.attachedDatabase, [this._alias]);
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
  static const VerificationMeta _recapMdMeta = const VerificationMeta(
    'recapMd',
  );
  @override
  late final GeneratedColumn<String> recapMd = GeneratedColumn<String>(
    'recap_md',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _readHighlightsJsonMeta =
      const VerificationMeta('readHighlightsJson');
  @override
  late final GeneratedColumn<String> readHighlightsJson =
      GeneratedColumn<String>(
        'read_highlights_json',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _missedHighlightsJsonMeta =
      const VerificationMeta('missedHighlightsJson');
  @override
  late final GeneratedColumn<String> missedHighlightsJson =
      GeneratedColumn<String>(
        'missed_highlights_json',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _followupAlertsJsonMeta =
      const VerificationMeta('followupAlertsJson');
  @override
  late final GeneratedColumn<String> followupAlertsJson =
      GeneratedColumn<String>(
        'followup_alerts_json',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _statsJsonMeta = const VerificationMeta(
    'statsJson',
  );
  @override
  late final GeneratedColumn<String> statsJson = GeneratedColumn<String>(
    'stats_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _webCitationsJsonMeta = const VerificationMeta(
    'webCitationsJson',
  );
  @override
  late final GeneratedColumn<String> webCitationsJson = GeneratedColumn<String>(
    'web_citations_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('[]'),
  );
  static const VerificationMeta _auditSummaryMeta = const VerificationMeta(
    'auditSummary',
  );
  @override
  late final GeneratedColumn<String> auditSummary = GeneratedColumn<String>(
    'audit_summary',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _stepsJsonMeta = const VerificationMeta(
    'stepsJson',
  );
  @override
  late final GeneratedColumn<String> stepsJson = GeneratedColumn<String>(
    'steps_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('[]'),
  );
  static const VerificationMeta _elapsedMsMeta = const VerificationMeta(
    'elapsedMs',
  );
  @override
  late final GeneratedColumn<int> elapsedMs = GeneratedColumn<int>(
    'elapsed_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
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
  static const VerificationMeta _promptHashMeta = const VerificationMeta(
    'promptHash',
  );
  @override
  late final GeneratedColumn<String> promptHash = GeneratedColumn<String>(
    'prompt_hash',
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
    recapMd,
    readHighlightsJson,
    missedHighlightsJson,
    followupAlertsJson,
    statsJson,
    webCitationsJson,
    auditSummary,
    stepsJson,
    elapsedMs,
    model,
    promptHash,
    createdAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'ai_daily_recap';
  @override
  VerificationContext validateIntegrity(
    Insertable<AiDailyRecapRow> instance, {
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
    if (data.containsKey('recap_md')) {
      context.handle(
        _recapMdMeta,
        recapMd.isAcceptableOrUnknown(data['recap_md']!, _recapMdMeta),
      );
    } else if (isInserting) {
      context.missing(_recapMdMeta);
    }
    if (data.containsKey('read_highlights_json')) {
      context.handle(
        _readHighlightsJsonMeta,
        readHighlightsJson.isAcceptableOrUnknown(
          data['read_highlights_json']!,
          _readHighlightsJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_readHighlightsJsonMeta);
    }
    if (data.containsKey('missed_highlights_json')) {
      context.handle(
        _missedHighlightsJsonMeta,
        missedHighlightsJson.isAcceptableOrUnknown(
          data['missed_highlights_json']!,
          _missedHighlightsJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_missedHighlightsJsonMeta);
    }
    if (data.containsKey('followup_alerts_json')) {
      context.handle(
        _followupAlertsJsonMeta,
        followupAlertsJson.isAcceptableOrUnknown(
          data['followup_alerts_json']!,
          _followupAlertsJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_followupAlertsJsonMeta);
    }
    if (data.containsKey('stats_json')) {
      context.handle(
        _statsJsonMeta,
        statsJson.isAcceptableOrUnknown(data['stats_json']!, _statsJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_statsJsonMeta);
    }
    if (data.containsKey('web_citations_json')) {
      context.handle(
        _webCitationsJsonMeta,
        webCitationsJson.isAcceptableOrUnknown(
          data['web_citations_json']!,
          _webCitationsJsonMeta,
        ),
      );
    }
    if (data.containsKey('audit_summary')) {
      context.handle(
        _auditSummaryMeta,
        auditSummary.isAcceptableOrUnknown(
          data['audit_summary']!,
          _auditSummaryMeta,
        ),
      );
    }
    if (data.containsKey('steps_json')) {
      context.handle(
        _stepsJsonMeta,
        stepsJson.isAcceptableOrUnknown(data['steps_json']!, _stepsJsonMeta),
      );
    }
    if (data.containsKey('elapsed_ms')) {
      context.handle(
        _elapsedMsMeta,
        elapsedMs.isAcceptableOrUnknown(data['elapsed_ms']!, _elapsedMsMeta),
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
    if (data.containsKey('prompt_hash')) {
      context.handle(
        _promptHashMeta,
        promptHash.isAcceptableOrUnknown(data['prompt_hash']!, _promptHashMeta),
      );
    } else if (isInserting) {
      context.missing(_promptHashMeta);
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
  Set<GeneratedColumn> get $primaryKey => {siteId, dateKey};
  @override
  AiDailyRecapRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AiDailyRecapRow(
      siteId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}site_id'],
      )!,
      dateKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}date_key'],
      )!,
      recapMd: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}recap_md'],
      )!,
      readHighlightsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}read_highlights_json'],
      )!,
      missedHighlightsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}missed_highlights_json'],
      )!,
      followupAlertsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}followup_alerts_json'],
      )!,
      statsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}stats_json'],
      )!,
      webCitationsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}web_citations_json'],
      )!,
      auditSummary: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}audit_summary'],
      )!,
      stepsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}steps_json'],
      )!,
      elapsedMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}elapsed_ms'],
      )!,
      model: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}model'],
      )!,
      promptHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}prompt_hash'],
      )!,
      createdAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at_ms'],
      )!,
    );
  }

  @override
  $AiDailyRecapTableTable createAlias(String alias) {
    return $AiDailyRecapTableTable(attachedDatabase, alias);
  }
}

class AiDailyRecapRow extends DataClass implements Insertable<AiDailyRecapRow> {
  final String siteId;
  final String dateKey;
  final String recapMd;
  final String readHighlightsJson;
  final String missedHighlightsJson;
  final String followupAlertsJson;
  final String statsJson;
  final String webCitationsJson;
  final String auditSummary;
  final String stepsJson;
  final int elapsedMs;
  final String model;
  final String promptHash;
  final int createdAtMs;
  const AiDailyRecapRow({
    required this.siteId,
    required this.dateKey,
    required this.recapMd,
    required this.readHighlightsJson,
    required this.missedHighlightsJson,
    required this.followupAlertsJson,
    required this.statsJson,
    required this.webCitationsJson,
    required this.auditSummary,
    required this.stepsJson,
    required this.elapsedMs,
    required this.model,
    required this.promptHash,
    required this.createdAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['site_id'] = Variable<String>(siteId);
    map['date_key'] = Variable<String>(dateKey);
    map['recap_md'] = Variable<String>(recapMd);
    map['read_highlights_json'] = Variable<String>(readHighlightsJson);
    map['missed_highlights_json'] = Variable<String>(missedHighlightsJson);
    map['followup_alerts_json'] = Variable<String>(followupAlertsJson);
    map['stats_json'] = Variable<String>(statsJson);
    map['web_citations_json'] = Variable<String>(webCitationsJson);
    map['audit_summary'] = Variable<String>(auditSummary);
    map['steps_json'] = Variable<String>(stepsJson);
    map['elapsed_ms'] = Variable<int>(elapsedMs);
    map['model'] = Variable<String>(model);
    map['prompt_hash'] = Variable<String>(promptHash);
    map['created_at_ms'] = Variable<int>(createdAtMs);
    return map;
  }

  AiDailyRecapTableCompanion toCompanion(bool nullToAbsent) {
    return AiDailyRecapTableCompanion(
      siteId: Value(siteId),
      dateKey: Value(dateKey),
      recapMd: Value(recapMd),
      readHighlightsJson: Value(readHighlightsJson),
      missedHighlightsJson: Value(missedHighlightsJson),
      followupAlertsJson: Value(followupAlertsJson),
      statsJson: Value(statsJson),
      webCitationsJson: Value(webCitationsJson),
      auditSummary: Value(auditSummary),
      stepsJson: Value(stepsJson),
      elapsedMs: Value(elapsedMs),
      model: Value(model),
      promptHash: Value(promptHash),
      createdAtMs: Value(createdAtMs),
    );
  }

  factory AiDailyRecapRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AiDailyRecapRow(
      siteId: serializer.fromJson<String>(json['siteId']),
      dateKey: serializer.fromJson<String>(json['dateKey']),
      recapMd: serializer.fromJson<String>(json['recapMd']),
      readHighlightsJson: serializer.fromJson<String>(
        json['readHighlightsJson'],
      ),
      missedHighlightsJson: serializer.fromJson<String>(
        json['missedHighlightsJson'],
      ),
      followupAlertsJson: serializer.fromJson<String>(
        json['followupAlertsJson'],
      ),
      statsJson: serializer.fromJson<String>(json['statsJson']),
      webCitationsJson: serializer.fromJson<String>(json['webCitationsJson']),
      auditSummary: serializer.fromJson<String>(json['auditSummary']),
      stepsJson: serializer.fromJson<String>(json['stepsJson']),
      elapsedMs: serializer.fromJson<int>(json['elapsedMs']),
      model: serializer.fromJson<String>(json['model']),
      promptHash: serializer.fromJson<String>(json['promptHash']),
      createdAtMs: serializer.fromJson<int>(json['createdAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'siteId': serializer.toJson<String>(siteId),
      'dateKey': serializer.toJson<String>(dateKey),
      'recapMd': serializer.toJson<String>(recapMd),
      'readHighlightsJson': serializer.toJson<String>(readHighlightsJson),
      'missedHighlightsJson': serializer.toJson<String>(missedHighlightsJson),
      'followupAlertsJson': serializer.toJson<String>(followupAlertsJson),
      'statsJson': serializer.toJson<String>(statsJson),
      'webCitationsJson': serializer.toJson<String>(webCitationsJson),
      'auditSummary': serializer.toJson<String>(auditSummary),
      'stepsJson': serializer.toJson<String>(stepsJson),
      'elapsedMs': serializer.toJson<int>(elapsedMs),
      'model': serializer.toJson<String>(model),
      'promptHash': serializer.toJson<String>(promptHash),
      'createdAtMs': serializer.toJson<int>(createdAtMs),
    };
  }

  AiDailyRecapRow copyWith({
    String? siteId,
    String? dateKey,
    String? recapMd,
    String? readHighlightsJson,
    String? missedHighlightsJson,
    String? followupAlertsJson,
    String? statsJson,
    String? webCitationsJson,
    String? auditSummary,
    String? stepsJson,
    int? elapsedMs,
    String? model,
    String? promptHash,
    int? createdAtMs,
  }) => AiDailyRecapRow(
    siteId: siteId ?? this.siteId,
    dateKey: dateKey ?? this.dateKey,
    recapMd: recapMd ?? this.recapMd,
    readHighlightsJson: readHighlightsJson ?? this.readHighlightsJson,
    missedHighlightsJson: missedHighlightsJson ?? this.missedHighlightsJson,
    followupAlertsJson: followupAlertsJson ?? this.followupAlertsJson,
    statsJson: statsJson ?? this.statsJson,
    webCitationsJson: webCitationsJson ?? this.webCitationsJson,
    auditSummary: auditSummary ?? this.auditSummary,
    stepsJson: stepsJson ?? this.stepsJson,
    elapsedMs: elapsedMs ?? this.elapsedMs,
    model: model ?? this.model,
    promptHash: promptHash ?? this.promptHash,
    createdAtMs: createdAtMs ?? this.createdAtMs,
  );
  AiDailyRecapRow copyWithCompanion(AiDailyRecapTableCompanion data) {
    return AiDailyRecapRow(
      siteId: data.siteId.present ? data.siteId.value : this.siteId,
      dateKey: data.dateKey.present ? data.dateKey.value : this.dateKey,
      recapMd: data.recapMd.present ? data.recapMd.value : this.recapMd,
      readHighlightsJson: data.readHighlightsJson.present
          ? data.readHighlightsJson.value
          : this.readHighlightsJson,
      missedHighlightsJson: data.missedHighlightsJson.present
          ? data.missedHighlightsJson.value
          : this.missedHighlightsJson,
      followupAlertsJson: data.followupAlertsJson.present
          ? data.followupAlertsJson.value
          : this.followupAlertsJson,
      statsJson: data.statsJson.present ? data.statsJson.value : this.statsJson,
      webCitationsJson: data.webCitationsJson.present
          ? data.webCitationsJson.value
          : this.webCitationsJson,
      auditSummary: data.auditSummary.present
          ? data.auditSummary.value
          : this.auditSummary,
      stepsJson: data.stepsJson.present ? data.stepsJson.value : this.stepsJson,
      elapsedMs: data.elapsedMs.present ? data.elapsedMs.value : this.elapsedMs,
      model: data.model.present ? data.model.value : this.model,
      promptHash: data.promptHash.present
          ? data.promptHash.value
          : this.promptHash,
      createdAtMs: data.createdAtMs.present
          ? data.createdAtMs.value
          : this.createdAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AiDailyRecapRow(')
          ..write('siteId: $siteId, ')
          ..write('dateKey: $dateKey, ')
          ..write('recapMd: $recapMd, ')
          ..write('readHighlightsJson: $readHighlightsJson, ')
          ..write('missedHighlightsJson: $missedHighlightsJson, ')
          ..write('followupAlertsJson: $followupAlertsJson, ')
          ..write('statsJson: $statsJson, ')
          ..write('webCitationsJson: $webCitationsJson, ')
          ..write('auditSummary: $auditSummary, ')
          ..write('stepsJson: $stepsJson, ')
          ..write('elapsedMs: $elapsedMs, ')
          ..write('model: $model, ')
          ..write('promptHash: $promptHash, ')
          ..write('createdAtMs: $createdAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    siteId,
    dateKey,
    recapMd,
    readHighlightsJson,
    missedHighlightsJson,
    followupAlertsJson,
    statsJson,
    webCitationsJson,
    auditSummary,
    stepsJson,
    elapsedMs,
    model,
    promptHash,
    createdAtMs,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AiDailyRecapRow &&
          other.siteId == this.siteId &&
          other.dateKey == this.dateKey &&
          other.recapMd == this.recapMd &&
          other.readHighlightsJson == this.readHighlightsJson &&
          other.missedHighlightsJson == this.missedHighlightsJson &&
          other.followupAlertsJson == this.followupAlertsJson &&
          other.statsJson == this.statsJson &&
          other.webCitationsJson == this.webCitationsJson &&
          other.auditSummary == this.auditSummary &&
          other.stepsJson == this.stepsJson &&
          other.elapsedMs == this.elapsedMs &&
          other.model == this.model &&
          other.promptHash == this.promptHash &&
          other.createdAtMs == this.createdAtMs);
}

class AiDailyRecapTableCompanion extends UpdateCompanion<AiDailyRecapRow> {
  final Value<String> siteId;
  final Value<String> dateKey;
  final Value<String> recapMd;
  final Value<String> readHighlightsJson;
  final Value<String> missedHighlightsJson;
  final Value<String> followupAlertsJson;
  final Value<String> statsJson;
  final Value<String> webCitationsJson;
  final Value<String> auditSummary;
  final Value<String> stepsJson;
  final Value<int> elapsedMs;
  final Value<String> model;
  final Value<String> promptHash;
  final Value<int> createdAtMs;
  final Value<int> rowid;
  const AiDailyRecapTableCompanion({
    this.siteId = const Value.absent(),
    this.dateKey = const Value.absent(),
    this.recapMd = const Value.absent(),
    this.readHighlightsJson = const Value.absent(),
    this.missedHighlightsJson = const Value.absent(),
    this.followupAlertsJson = const Value.absent(),
    this.statsJson = const Value.absent(),
    this.webCitationsJson = const Value.absent(),
    this.auditSummary = const Value.absent(),
    this.stepsJson = const Value.absent(),
    this.elapsedMs = const Value.absent(),
    this.model = const Value.absent(),
    this.promptHash = const Value.absent(),
    this.createdAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AiDailyRecapTableCompanion.insert({
    required String siteId,
    required String dateKey,
    required String recapMd,
    required String readHighlightsJson,
    required String missedHighlightsJson,
    required String followupAlertsJson,
    required String statsJson,
    this.webCitationsJson = const Value.absent(),
    this.auditSummary = const Value.absent(),
    this.stepsJson = const Value.absent(),
    this.elapsedMs = const Value.absent(),
    required String model,
    required String promptHash,
    required int createdAtMs,
    this.rowid = const Value.absent(),
  }) : siteId = Value(siteId),
       dateKey = Value(dateKey),
       recapMd = Value(recapMd),
       readHighlightsJson = Value(readHighlightsJson),
       missedHighlightsJson = Value(missedHighlightsJson),
       followupAlertsJson = Value(followupAlertsJson),
       statsJson = Value(statsJson),
       model = Value(model),
       promptHash = Value(promptHash),
       createdAtMs = Value(createdAtMs);
  static Insertable<AiDailyRecapRow> custom({
    Expression<String>? siteId,
    Expression<String>? dateKey,
    Expression<String>? recapMd,
    Expression<String>? readHighlightsJson,
    Expression<String>? missedHighlightsJson,
    Expression<String>? followupAlertsJson,
    Expression<String>? statsJson,
    Expression<String>? webCitationsJson,
    Expression<String>? auditSummary,
    Expression<String>? stepsJson,
    Expression<int>? elapsedMs,
    Expression<String>? model,
    Expression<String>? promptHash,
    Expression<int>? createdAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (siteId != null) 'site_id': siteId,
      if (dateKey != null) 'date_key': dateKey,
      if (recapMd != null) 'recap_md': recapMd,
      if (readHighlightsJson != null)
        'read_highlights_json': readHighlightsJson,
      if (missedHighlightsJson != null)
        'missed_highlights_json': missedHighlightsJson,
      if (followupAlertsJson != null)
        'followup_alerts_json': followupAlertsJson,
      if (statsJson != null) 'stats_json': statsJson,
      if (webCitationsJson != null) 'web_citations_json': webCitationsJson,
      if (auditSummary != null) 'audit_summary': auditSummary,
      if (stepsJson != null) 'steps_json': stepsJson,
      if (elapsedMs != null) 'elapsed_ms': elapsedMs,
      if (model != null) 'model': model,
      if (promptHash != null) 'prompt_hash': promptHash,
      if (createdAtMs != null) 'created_at_ms': createdAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AiDailyRecapTableCompanion copyWith({
    Value<String>? siteId,
    Value<String>? dateKey,
    Value<String>? recapMd,
    Value<String>? readHighlightsJson,
    Value<String>? missedHighlightsJson,
    Value<String>? followupAlertsJson,
    Value<String>? statsJson,
    Value<String>? webCitationsJson,
    Value<String>? auditSummary,
    Value<String>? stepsJson,
    Value<int>? elapsedMs,
    Value<String>? model,
    Value<String>? promptHash,
    Value<int>? createdAtMs,
    Value<int>? rowid,
  }) {
    return AiDailyRecapTableCompanion(
      siteId: siteId ?? this.siteId,
      dateKey: dateKey ?? this.dateKey,
      recapMd: recapMd ?? this.recapMd,
      readHighlightsJson: readHighlightsJson ?? this.readHighlightsJson,
      missedHighlightsJson: missedHighlightsJson ?? this.missedHighlightsJson,
      followupAlertsJson: followupAlertsJson ?? this.followupAlertsJson,
      statsJson: statsJson ?? this.statsJson,
      webCitationsJson: webCitationsJson ?? this.webCitationsJson,
      auditSummary: auditSummary ?? this.auditSummary,
      stepsJson: stepsJson ?? this.stepsJson,
      elapsedMs: elapsedMs ?? this.elapsedMs,
      model: model ?? this.model,
      promptHash: promptHash ?? this.promptHash,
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
    if (recapMd.present) {
      map['recap_md'] = Variable<String>(recapMd.value);
    }
    if (readHighlightsJson.present) {
      map['read_highlights_json'] = Variable<String>(readHighlightsJson.value);
    }
    if (missedHighlightsJson.present) {
      map['missed_highlights_json'] = Variable<String>(
        missedHighlightsJson.value,
      );
    }
    if (followupAlertsJson.present) {
      map['followup_alerts_json'] = Variable<String>(followupAlertsJson.value);
    }
    if (statsJson.present) {
      map['stats_json'] = Variable<String>(statsJson.value);
    }
    if (webCitationsJson.present) {
      map['web_citations_json'] = Variable<String>(webCitationsJson.value);
    }
    if (auditSummary.present) {
      map['audit_summary'] = Variable<String>(auditSummary.value);
    }
    if (stepsJson.present) {
      map['steps_json'] = Variable<String>(stepsJson.value);
    }
    if (elapsedMs.present) {
      map['elapsed_ms'] = Variable<int>(elapsedMs.value);
    }
    if (model.present) {
      map['model'] = Variable<String>(model.value);
    }
    if (promptHash.present) {
      map['prompt_hash'] = Variable<String>(promptHash.value);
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
    return (StringBuffer('AiDailyRecapTableCompanion(')
          ..write('siteId: $siteId, ')
          ..write('dateKey: $dateKey, ')
          ..write('recapMd: $recapMd, ')
          ..write('readHighlightsJson: $readHighlightsJson, ')
          ..write('missedHighlightsJson: $missedHighlightsJson, ')
          ..write('followupAlertsJson: $followupAlertsJson, ')
          ..write('statsJson: $statsJson, ')
          ..write('webCitationsJson: $webCitationsJson, ')
          ..write('auditSummary: $auditSummary, ')
          ..write('stepsJson: $stepsJson, ')
          ..write('elapsedMs: $elapsedMs, ')
          ..write('model: $model, ')
          ..write('promptHash: $promptHash, ')
          ..write('createdAtMs: $createdAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AiTopicBroadsheetTableTable extends AiTopicBroadsheetTable
    with TableInfo<$AiTopicBroadsheetTableTable, AiTopicBroadsheetRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AiTopicBroadsheetTableTable(this.attachedDatabase, [this._alias]);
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
  static const VerificationMeta _broadsheetMdMeta = const VerificationMeta(
    'broadsheetMd',
  );
  @override
  late final GeneratedColumn<String> broadsheetMd = GeneratedColumn<String>(
    'broadsheet_md',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _topicsJsonMeta = const VerificationMeta(
    'topicsJson',
  );
  @override
  late final GeneratedColumn<String> topicsJson = GeneratedColumn<String>(
    'topics_json',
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
  static const VerificationMeta _promptHashMeta = const VerificationMeta(
    'promptHash',
  );
  @override
  late final GeneratedColumn<String> promptHash = GeneratedColumn<String>(
    'prompt_hash',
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
    broadsheetMd,
    topicsJson,
    coveredThreadCount,
    model,
    promptHash,
    createdAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'ai_topic_broadsheet';
  @override
  VerificationContext validateIntegrity(
    Insertable<AiTopicBroadsheetRow> instance, {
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
    if (data.containsKey('broadsheet_md')) {
      context.handle(
        _broadsheetMdMeta,
        broadsheetMd.isAcceptableOrUnknown(
          data['broadsheet_md']!,
          _broadsheetMdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_broadsheetMdMeta);
    }
    if (data.containsKey('topics_json')) {
      context.handle(
        _topicsJsonMeta,
        topicsJson.isAcceptableOrUnknown(data['topics_json']!, _topicsJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_topicsJsonMeta);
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
    if (data.containsKey('prompt_hash')) {
      context.handle(
        _promptHashMeta,
        promptHash.isAcceptableOrUnknown(data['prompt_hash']!, _promptHashMeta),
      );
    } else if (isInserting) {
      context.missing(_promptHashMeta);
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
  Set<GeneratedColumn> get $primaryKey => {siteId, dateKey};
  @override
  AiTopicBroadsheetRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AiTopicBroadsheetRow(
      siteId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}site_id'],
      )!,
      dateKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}date_key'],
      )!,
      broadsheetMd: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}broadsheet_md'],
      )!,
      topicsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}topics_json'],
      )!,
      coveredThreadCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}covered_thread_count'],
      )!,
      model: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}model'],
      )!,
      promptHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}prompt_hash'],
      )!,
      createdAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at_ms'],
      )!,
    );
  }

  @override
  $AiTopicBroadsheetTableTable createAlias(String alias) {
    return $AiTopicBroadsheetTableTable(attachedDatabase, alias);
  }
}

class AiTopicBroadsheetRow extends DataClass
    implements Insertable<AiTopicBroadsheetRow> {
  final String siteId;
  final String dateKey;
  final String broadsheetMd;
  final String topicsJson;
  final int coveredThreadCount;
  final String model;
  final String promptHash;
  final int createdAtMs;
  const AiTopicBroadsheetRow({
    required this.siteId,
    required this.dateKey,
    required this.broadsheetMd,
    required this.topicsJson,
    required this.coveredThreadCount,
    required this.model,
    required this.promptHash,
    required this.createdAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['site_id'] = Variable<String>(siteId);
    map['date_key'] = Variable<String>(dateKey);
    map['broadsheet_md'] = Variable<String>(broadsheetMd);
    map['topics_json'] = Variable<String>(topicsJson);
    map['covered_thread_count'] = Variable<int>(coveredThreadCount);
    map['model'] = Variable<String>(model);
    map['prompt_hash'] = Variable<String>(promptHash);
    map['created_at_ms'] = Variable<int>(createdAtMs);
    return map;
  }

  AiTopicBroadsheetTableCompanion toCompanion(bool nullToAbsent) {
    return AiTopicBroadsheetTableCompanion(
      siteId: Value(siteId),
      dateKey: Value(dateKey),
      broadsheetMd: Value(broadsheetMd),
      topicsJson: Value(topicsJson),
      coveredThreadCount: Value(coveredThreadCount),
      model: Value(model),
      promptHash: Value(promptHash),
      createdAtMs: Value(createdAtMs),
    );
  }

  factory AiTopicBroadsheetRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AiTopicBroadsheetRow(
      siteId: serializer.fromJson<String>(json['siteId']),
      dateKey: serializer.fromJson<String>(json['dateKey']),
      broadsheetMd: serializer.fromJson<String>(json['broadsheetMd']),
      topicsJson: serializer.fromJson<String>(json['topicsJson']),
      coveredThreadCount: serializer.fromJson<int>(json['coveredThreadCount']),
      model: serializer.fromJson<String>(json['model']),
      promptHash: serializer.fromJson<String>(json['promptHash']),
      createdAtMs: serializer.fromJson<int>(json['createdAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'siteId': serializer.toJson<String>(siteId),
      'dateKey': serializer.toJson<String>(dateKey),
      'broadsheetMd': serializer.toJson<String>(broadsheetMd),
      'topicsJson': serializer.toJson<String>(topicsJson),
      'coveredThreadCount': serializer.toJson<int>(coveredThreadCount),
      'model': serializer.toJson<String>(model),
      'promptHash': serializer.toJson<String>(promptHash),
      'createdAtMs': serializer.toJson<int>(createdAtMs),
    };
  }

  AiTopicBroadsheetRow copyWith({
    String? siteId,
    String? dateKey,
    String? broadsheetMd,
    String? topicsJson,
    int? coveredThreadCount,
    String? model,
    String? promptHash,
    int? createdAtMs,
  }) => AiTopicBroadsheetRow(
    siteId: siteId ?? this.siteId,
    dateKey: dateKey ?? this.dateKey,
    broadsheetMd: broadsheetMd ?? this.broadsheetMd,
    topicsJson: topicsJson ?? this.topicsJson,
    coveredThreadCount: coveredThreadCount ?? this.coveredThreadCount,
    model: model ?? this.model,
    promptHash: promptHash ?? this.promptHash,
    createdAtMs: createdAtMs ?? this.createdAtMs,
  );
  AiTopicBroadsheetRow copyWithCompanion(AiTopicBroadsheetTableCompanion data) {
    return AiTopicBroadsheetRow(
      siteId: data.siteId.present ? data.siteId.value : this.siteId,
      dateKey: data.dateKey.present ? data.dateKey.value : this.dateKey,
      broadsheetMd: data.broadsheetMd.present
          ? data.broadsheetMd.value
          : this.broadsheetMd,
      topicsJson: data.topicsJson.present
          ? data.topicsJson.value
          : this.topicsJson,
      coveredThreadCount: data.coveredThreadCount.present
          ? data.coveredThreadCount.value
          : this.coveredThreadCount,
      model: data.model.present ? data.model.value : this.model,
      promptHash: data.promptHash.present
          ? data.promptHash.value
          : this.promptHash,
      createdAtMs: data.createdAtMs.present
          ? data.createdAtMs.value
          : this.createdAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AiTopicBroadsheetRow(')
          ..write('siteId: $siteId, ')
          ..write('dateKey: $dateKey, ')
          ..write('broadsheetMd: $broadsheetMd, ')
          ..write('topicsJson: $topicsJson, ')
          ..write('coveredThreadCount: $coveredThreadCount, ')
          ..write('model: $model, ')
          ..write('promptHash: $promptHash, ')
          ..write('createdAtMs: $createdAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    siteId,
    dateKey,
    broadsheetMd,
    topicsJson,
    coveredThreadCount,
    model,
    promptHash,
    createdAtMs,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AiTopicBroadsheetRow &&
          other.siteId == this.siteId &&
          other.dateKey == this.dateKey &&
          other.broadsheetMd == this.broadsheetMd &&
          other.topicsJson == this.topicsJson &&
          other.coveredThreadCount == this.coveredThreadCount &&
          other.model == this.model &&
          other.promptHash == this.promptHash &&
          other.createdAtMs == this.createdAtMs);
}

class AiTopicBroadsheetTableCompanion
    extends UpdateCompanion<AiTopicBroadsheetRow> {
  final Value<String> siteId;
  final Value<String> dateKey;
  final Value<String> broadsheetMd;
  final Value<String> topicsJson;
  final Value<int> coveredThreadCount;
  final Value<String> model;
  final Value<String> promptHash;
  final Value<int> createdAtMs;
  final Value<int> rowid;
  const AiTopicBroadsheetTableCompanion({
    this.siteId = const Value.absent(),
    this.dateKey = const Value.absent(),
    this.broadsheetMd = const Value.absent(),
    this.topicsJson = const Value.absent(),
    this.coveredThreadCount = const Value.absent(),
    this.model = const Value.absent(),
    this.promptHash = const Value.absent(),
    this.createdAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AiTopicBroadsheetTableCompanion.insert({
    required String siteId,
    required String dateKey,
    required String broadsheetMd,
    required String topicsJson,
    required int coveredThreadCount,
    required String model,
    required String promptHash,
    required int createdAtMs,
    this.rowid = const Value.absent(),
  }) : siteId = Value(siteId),
       dateKey = Value(dateKey),
       broadsheetMd = Value(broadsheetMd),
       topicsJson = Value(topicsJson),
       coveredThreadCount = Value(coveredThreadCount),
       model = Value(model),
       promptHash = Value(promptHash),
       createdAtMs = Value(createdAtMs);
  static Insertable<AiTopicBroadsheetRow> custom({
    Expression<String>? siteId,
    Expression<String>? dateKey,
    Expression<String>? broadsheetMd,
    Expression<String>? topicsJson,
    Expression<int>? coveredThreadCount,
    Expression<String>? model,
    Expression<String>? promptHash,
    Expression<int>? createdAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (siteId != null) 'site_id': siteId,
      if (dateKey != null) 'date_key': dateKey,
      if (broadsheetMd != null) 'broadsheet_md': broadsheetMd,
      if (topicsJson != null) 'topics_json': topicsJson,
      if (coveredThreadCount != null)
        'covered_thread_count': coveredThreadCount,
      if (model != null) 'model': model,
      if (promptHash != null) 'prompt_hash': promptHash,
      if (createdAtMs != null) 'created_at_ms': createdAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AiTopicBroadsheetTableCompanion copyWith({
    Value<String>? siteId,
    Value<String>? dateKey,
    Value<String>? broadsheetMd,
    Value<String>? topicsJson,
    Value<int>? coveredThreadCount,
    Value<String>? model,
    Value<String>? promptHash,
    Value<int>? createdAtMs,
    Value<int>? rowid,
  }) {
    return AiTopicBroadsheetTableCompanion(
      siteId: siteId ?? this.siteId,
      dateKey: dateKey ?? this.dateKey,
      broadsheetMd: broadsheetMd ?? this.broadsheetMd,
      topicsJson: topicsJson ?? this.topicsJson,
      coveredThreadCount: coveredThreadCount ?? this.coveredThreadCount,
      model: model ?? this.model,
      promptHash: promptHash ?? this.promptHash,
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
    if (broadsheetMd.present) {
      map['broadsheet_md'] = Variable<String>(broadsheetMd.value);
    }
    if (topicsJson.present) {
      map['topics_json'] = Variable<String>(topicsJson.value);
    }
    if (coveredThreadCount.present) {
      map['covered_thread_count'] = Variable<int>(coveredThreadCount.value);
    }
    if (model.present) {
      map['model'] = Variable<String>(model.value);
    }
    if (promptHash.present) {
      map['prompt_hash'] = Variable<String>(promptHash.value);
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
    return (StringBuffer('AiTopicBroadsheetTableCompanion(')
          ..write('siteId: $siteId, ')
          ..write('dateKey: $dateKey, ')
          ..write('broadsheetMd: $broadsheetMd, ')
          ..write('topicsJson: $topicsJson, ')
          ..write('coveredThreadCount: $coveredThreadCount, ')
          ..write('model: $model, ')
          ..write('promptHash: $promptHash, ')
          ..write('createdAtMs: $createdAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AiWatchlistBriefingTableTable extends AiWatchlistBriefingTable
    with TableInfo<$AiWatchlistBriefingTableTable, AiWatchlistBriefingRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AiWatchlistBriefingTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _siteIdMeta = const VerificationMeta('siteId');
  @override
  late final GeneratedColumn<String> siteId = GeneratedColumn<String>(
    'site_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _briefingMdMeta = const VerificationMeta(
    'briefingMd',
  );
  @override
  late final GeneratedColumn<String> briefingMd = GeneratedColumn<String>(
    'briefing_md',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _hitsJsonMeta = const VerificationMeta(
    'hitsJson',
  );
  @override
  late final GeneratedColumn<String> hitsJson = GeneratedColumn<String>(
    'hits_json',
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
  static const VerificationMeta _promptHashMeta = const VerificationMeta(
    'promptHash',
  );
  @override
  late final GeneratedColumn<String> promptHash = GeneratedColumn<String>(
    'prompt_hash',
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
    briefingMd,
    hitsJson,
    model,
    promptHash,
    createdAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'ai_watchlist_briefing';
  @override
  VerificationContext validateIntegrity(
    Insertable<AiWatchlistBriefingRow> instance, {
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
    if (data.containsKey('briefing_md')) {
      context.handle(
        _briefingMdMeta,
        briefingMd.isAcceptableOrUnknown(data['briefing_md']!, _briefingMdMeta),
      );
    } else if (isInserting) {
      context.missing(_briefingMdMeta);
    }
    if (data.containsKey('hits_json')) {
      context.handle(
        _hitsJsonMeta,
        hitsJson.isAcceptableOrUnknown(data['hits_json']!, _hitsJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_hitsJsonMeta);
    }
    if (data.containsKey('model')) {
      context.handle(
        _modelMeta,
        model.isAcceptableOrUnknown(data['model']!, _modelMeta),
      );
    } else if (isInserting) {
      context.missing(_modelMeta);
    }
    if (data.containsKey('prompt_hash')) {
      context.handle(
        _promptHashMeta,
        promptHash.isAcceptableOrUnknown(data['prompt_hash']!, _promptHashMeta),
      );
    } else if (isInserting) {
      context.missing(_promptHashMeta);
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
  Set<GeneratedColumn> get $primaryKey => {siteId};
  @override
  AiWatchlistBriefingRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AiWatchlistBriefingRow(
      siteId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}site_id'],
      )!,
      briefingMd: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}briefing_md'],
      )!,
      hitsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}hits_json'],
      )!,
      model: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}model'],
      )!,
      promptHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}prompt_hash'],
      )!,
      createdAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at_ms'],
      )!,
    );
  }

  @override
  $AiWatchlistBriefingTableTable createAlias(String alias) {
    return $AiWatchlistBriefingTableTable(attachedDatabase, alias);
  }
}

class AiWatchlistBriefingRow extends DataClass
    implements Insertable<AiWatchlistBriefingRow> {
  final String siteId;
  final String briefingMd;
  final String hitsJson;
  final String model;
  final String promptHash;
  final int createdAtMs;
  const AiWatchlistBriefingRow({
    required this.siteId,
    required this.briefingMd,
    required this.hitsJson,
    required this.model,
    required this.promptHash,
    required this.createdAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['site_id'] = Variable<String>(siteId);
    map['briefing_md'] = Variable<String>(briefingMd);
    map['hits_json'] = Variable<String>(hitsJson);
    map['model'] = Variable<String>(model);
    map['prompt_hash'] = Variable<String>(promptHash);
    map['created_at_ms'] = Variable<int>(createdAtMs);
    return map;
  }

  AiWatchlistBriefingTableCompanion toCompanion(bool nullToAbsent) {
    return AiWatchlistBriefingTableCompanion(
      siteId: Value(siteId),
      briefingMd: Value(briefingMd),
      hitsJson: Value(hitsJson),
      model: Value(model),
      promptHash: Value(promptHash),
      createdAtMs: Value(createdAtMs),
    );
  }

  factory AiWatchlistBriefingRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AiWatchlistBriefingRow(
      siteId: serializer.fromJson<String>(json['siteId']),
      briefingMd: serializer.fromJson<String>(json['briefingMd']),
      hitsJson: serializer.fromJson<String>(json['hitsJson']),
      model: serializer.fromJson<String>(json['model']),
      promptHash: serializer.fromJson<String>(json['promptHash']),
      createdAtMs: serializer.fromJson<int>(json['createdAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'siteId': serializer.toJson<String>(siteId),
      'briefingMd': serializer.toJson<String>(briefingMd),
      'hitsJson': serializer.toJson<String>(hitsJson),
      'model': serializer.toJson<String>(model),
      'promptHash': serializer.toJson<String>(promptHash),
      'createdAtMs': serializer.toJson<int>(createdAtMs),
    };
  }

  AiWatchlistBriefingRow copyWith({
    String? siteId,
    String? briefingMd,
    String? hitsJson,
    String? model,
    String? promptHash,
    int? createdAtMs,
  }) => AiWatchlistBriefingRow(
    siteId: siteId ?? this.siteId,
    briefingMd: briefingMd ?? this.briefingMd,
    hitsJson: hitsJson ?? this.hitsJson,
    model: model ?? this.model,
    promptHash: promptHash ?? this.promptHash,
    createdAtMs: createdAtMs ?? this.createdAtMs,
  );
  AiWatchlistBriefingRow copyWithCompanion(
    AiWatchlistBriefingTableCompanion data,
  ) {
    return AiWatchlistBriefingRow(
      siteId: data.siteId.present ? data.siteId.value : this.siteId,
      briefingMd: data.briefingMd.present
          ? data.briefingMd.value
          : this.briefingMd,
      hitsJson: data.hitsJson.present ? data.hitsJson.value : this.hitsJson,
      model: data.model.present ? data.model.value : this.model,
      promptHash: data.promptHash.present
          ? data.promptHash.value
          : this.promptHash,
      createdAtMs: data.createdAtMs.present
          ? data.createdAtMs.value
          : this.createdAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AiWatchlistBriefingRow(')
          ..write('siteId: $siteId, ')
          ..write('briefingMd: $briefingMd, ')
          ..write('hitsJson: $hitsJson, ')
          ..write('model: $model, ')
          ..write('promptHash: $promptHash, ')
          ..write('createdAtMs: $createdAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(siteId, briefingMd, hitsJson, model, promptHash, createdAtMs);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AiWatchlistBriefingRow &&
          other.siteId == this.siteId &&
          other.briefingMd == this.briefingMd &&
          other.hitsJson == this.hitsJson &&
          other.model == this.model &&
          other.promptHash == this.promptHash &&
          other.createdAtMs == this.createdAtMs);
}

class AiWatchlistBriefingTableCompanion
    extends UpdateCompanion<AiWatchlistBriefingRow> {
  final Value<String> siteId;
  final Value<String> briefingMd;
  final Value<String> hitsJson;
  final Value<String> model;
  final Value<String> promptHash;
  final Value<int> createdAtMs;
  final Value<int> rowid;
  const AiWatchlistBriefingTableCompanion({
    this.siteId = const Value.absent(),
    this.briefingMd = const Value.absent(),
    this.hitsJson = const Value.absent(),
    this.model = const Value.absent(),
    this.promptHash = const Value.absent(),
    this.createdAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AiWatchlistBriefingTableCompanion.insert({
    required String siteId,
    required String briefingMd,
    required String hitsJson,
    required String model,
    required String promptHash,
    required int createdAtMs,
    this.rowid = const Value.absent(),
  }) : siteId = Value(siteId),
       briefingMd = Value(briefingMd),
       hitsJson = Value(hitsJson),
       model = Value(model),
       promptHash = Value(promptHash),
       createdAtMs = Value(createdAtMs);
  static Insertable<AiWatchlistBriefingRow> custom({
    Expression<String>? siteId,
    Expression<String>? briefingMd,
    Expression<String>? hitsJson,
    Expression<String>? model,
    Expression<String>? promptHash,
    Expression<int>? createdAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (siteId != null) 'site_id': siteId,
      if (briefingMd != null) 'briefing_md': briefingMd,
      if (hitsJson != null) 'hits_json': hitsJson,
      if (model != null) 'model': model,
      if (promptHash != null) 'prompt_hash': promptHash,
      if (createdAtMs != null) 'created_at_ms': createdAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AiWatchlistBriefingTableCompanion copyWith({
    Value<String>? siteId,
    Value<String>? briefingMd,
    Value<String>? hitsJson,
    Value<String>? model,
    Value<String>? promptHash,
    Value<int>? createdAtMs,
    Value<int>? rowid,
  }) {
    return AiWatchlistBriefingTableCompanion(
      siteId: siteId ?? this.siteId,
      briefingMd: briefingMd ?? this.briefingMd,
      hitsJson: hitsJson ?? this.hitsJson,
      model: model ?? this.model,
      promptHash: promptHash ?? this.promptHash,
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
    if (briefingMd.present) {
      map['briefing_md'] = Variable<String>(briefingMd.value);
    }
    if (hitsJson.present) {
      map['hits_json'] = Variable<String>(hitsJson.value);
    }
    if (model.present) {
      map['model'] = Variable<String>(model.value);
    }
    if (promptHash.present) {
      map['prompt_hash'] = Variable<String>(promptHash.value);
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
    return (StringBuffer('AiWatchlistBriefingTableCompanion(')
          ..write('siteId: $siteId, ')
          ..write('briefingMd: $briefingMd, ')
          ..write('hitsJson: $hitsJson, ')
          ..write('model: $model, ')
          ..write('promptHash: $promptHash, ')
          ..write('createdAtMs: $createdAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AiLivingArtifactTableTable extends AiLivingArtifactTable
    with TableInfo<$AiLivingArtifactTableTable, AiLivingArtifactRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AiLivingArtifactTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _siteIdMeta = const VerificationMeta('siteId');
  @override
  late final GeneratedColumn<String> siteId = GeneratedColumn<String>(
    'site_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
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
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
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
  static const VerificationMeta _briefMeta = const VerificationMeta('brief');
  @override
  late final GeneratedColumn<String> brief = GeneratedColumn<String>(
    'brief',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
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
    requiredDuringInsert: false,
    defaultValue: const Constant('all'),
  );
  static const VerificationMeta _pinnedMeta = const VerificationMeta('pinned');
  @override
  late final GeneratedColumn<bool> pinned = GeneratedColumn<bool>(
    'pinned',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("pinned" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _watermarkMsMeta = const VerificationMeta(
    'watermarkMs',
  );
  @override
  late final GeneratedColumn<int> watermarkMs = GeneratedColumn<int>(
    'watermark_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _unreadDeltaCountMeta = const VerificationMeta(
    'unreadDeltaCount',
  );
  @override
  late final GeneratedColumn<int> unreadDeltaCount = GeneratedColumn<int>(
    'unread_delta_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _payloadJsonMeta = const VerificationMeta(
    'payloadJson',
  );
  @override
  late final GeneratedColumn<String> payloadJson = GeneratedColumn<String>(
    'payload_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('{}'),
  );
  static const VerificationMeta _qaTurnsJsonMeta = const VerificationMeta(
    'qaTurnsJson',
  );
  @override
  late final GeneratedColumn<String> qaTurnsJson = GeneratedColumn<String>(
    'qa_turns_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('[]'),
  );
  static const VerificationMeta _promptHashMeta = const VerificationMeta(
    'promptHash',
  );
  @override
  late final GeneratedColumn<String> promptHash = GeneratedColumn<String>(
    'prompt_hash',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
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
  static const VerificationMeta _updatedAtMsMeta = const VerificationMeta(
    'updatedAtMs',
  );
  @override
  late final GeneratedColumn<int> updatedAtMs = GeneratedColumn<int>(
    'updated_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    siteId,
    id,
    kind,
    dateKey,
    title,
    brief,
    boardScope,
    pinned,
    watermarkMs,
    unreadDeltaCount,
    payloadJson,
    qaTurnsJson,
    promptHash,
    createdAtMs,
    updatedAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'ai_living_artifact';
  @override
  VerificationContext validateIntegrity(
    Insertable<AiLivingArtifactRow> instance, {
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
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('date_key')) {
      context.handle(
        _dateKeyMeta,
        dateKey.isAcceptableOrUnknown(data['date_key']!, _dateKeyMeta),
      );
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('brief')) {
      context.handle(
        _briefMeta,
        brief.isAcceptableOrUnknown(data['brief']!, _briefMeta),
      );
    }
    if (data.containsKey('board_scope')) {
      context.handle(
        _boardScopeMeta,
        boardScope.isAcceptableOrUnknown(data['board_scope']!, _boardScopeMeta),
      );
    }
    if (data.containsKey('pinned')) {
      context.handle(
        _pinnedMeta,
        pinned.isAcceptableOrUnknown(data['pinned']!, _pinnedMeta),
      );
    }
    if (data.containsKey('watermark_ms')) {
      context.handle(
        _watermarkMsMeta,
        watermarkMs.isAcceptableOrUnknown(
          data['watermark_ms']!,
          _watermarkMsMeta,
        ),
      );
    }
    if (data.containsKey('unread_delta_count')) {
      context.handle(
        _unreadDeltaCountMeta,
        unreadDeltaCount.isAcceptableOrUnknown(
          data['unread_delta_count']!,
          _unreadDeltaCountMeta,
        ),
      );
    }
    if (data.containsKey('payload_json')) {
      context.handle(
        _payloadJsonMeta,
        payloadJson.isAcceptableOrUnknown(
          data['payload_json']!,
          _payloadJsonMeta,
        ),
      );
    }
    if (data.containsKey('qa_turns_json')) {
      context.handle(
        _qaTurnsJsonMeta,
        qaTurnsJson.isAcceptableOrUnknown(
          data['qa_turns_json']!,
          _qaTurnsJsonMeta,
        ),
      );
    }
    if (data.containsKey('prompt_hash')) {
      context.handle(
        _promptHashMeta,
        promptHash.isAcceptableOrUnknown(data['prompt_hash']!, _promptHashMeta),
      );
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
    if (data.containsKey('updated_at_ms')) {
      context.handle(
        _updatedAtMsMeta,
        updatedAtMs.isAcceptableOrUnknown(
          data['updated_at_ms']!,
          _updatedAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {siteId, id};
  @override
  AiLivingArtifactRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AiLivingArtifactRow(
      siteId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}site_id'],
      )!,
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      dateKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}date_key'],
      ),
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      brief: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}brief'],
      )!,
      boardScope: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}board_scope'],
      )!,
      pinned: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}pinned'],
      )!,
      watermarkMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}watermark_ms'],
      )!,
      unreadDeltaCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}unread_delta_count'],
      )!,
      payloadJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload_json'],
      )!,
      qaTurnsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}qa_turns_json'],
      )!,
      promptHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}prompt_hash'],
      )!,
      createdAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at_ms'],
      )!,
      updatedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at_ms'],
      )!,
    );
  }

  @override
  $AiLivingArtifactTableTable createAlias(String alias) {
    return $AiLivingArtifactTableTable(attachedDatabase, alias);
  }
}

class AiLivingArtifactRow extends DataClass
    implements Insertable<AiLivingArtifactRow> {
  final String siteId;
  final String id;
  final String kind;
  final String? dateKey;
  final String title;
  final String brief;
  final String boardScope;
  final bool pinned;
  final int watermarkMs;
  final int unreadDeltaCount;
  final String payloadJson;
  final String qaTurnsJson;
  final String promptHash;
  final int createdAtMs;
  final int updatedAtMs;
  const AiLivingArtifactRow({
    required this.siteId,
    required this.id,
    required this.kind,
    this.dateKey,
    required this.title,
    required this.brief,
    required this.boardScope,
    required this.pinned,
    required this.watermarkMs,
    required this.unreadDeltaCount,
    required this.payloadJson,
    required this.qaTurnsJson,
    required this.promptHash,
    required this.createdAtMs,
    required this.updatedAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['site_id'] = Variable<String>(siteId);
    map['id'] = Variable<String>(id);
    map['kind'] = Variable<String>(kind);
    if (!nullToAbsent || dateKey != null) {
      map['date_key'] = Variable<String>(dateKey);
    }
    map['title'] = Variable<String>(title);
    map['brief'] = Variable<String>(brief);
    map['board_scope'] = Variable<String>(boardScope);
    map['pinned'] = Variable<bool>(pinned);
    map['watermark_ms'] = Variable<int>(watermarkMs);
    map['unread_delta_count'] = Variable<int>(unreadDeltaCount);
    map['payload_json'] = Variable<String>(payloadJson);
    map['qa_turns_json'] = Variable<String>(qaTurnsJson);
    map['prompt_hash'] = Variable<String>(promptHash);
    map['created_at_ms'] = Variable<int>(createdAtMs);
    map['updated_at_ms'] = Variable<int>(updatedAtMs);
    return map;
  }

  AiLivingArtifactTableCompanion toCompanion(bool nullToAbsent) {
    return AiLivingArtifactTableCompanion(
      siteId: Value(siteId),
      id: Value(id),
      kind: Value(kind),
      dateKey: dateKey == null && nullToAbsent
          ? const Value.absent()
          : Value(dateKey),
      title: Value(title),
      brief: Value(brief),
      boardScope: Value(boardScope),
      pinned: Value(pinned),
      watermarkMs: Value(watermarkMs),
      unreadDeltaCount: Value(unreadDeltaCount),
      payloadJson: Value(payloadJson),
      qaTurnsJson: Value(qaTurnsJson),
      promptHash: Value(promptHash),
      createdAtMs: Value(createdAtMs),
      updatedAtMs: Value(updatedAtMs),
    );
  }

  factory AiLivingArtifactRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AiLivingArtifactRow(
      siteId: serializer.fromJson<String>(json['siteId']),
      id: serializer.fromJson<String>(json['id']),
      kind: serializer.fromJson<String>(json['kind']),
      dateKey: serializer.fromJson<String?>(json['dateKey']),
      title: serializer.fromJson<String>(json['title']),
      brief: serializer.fromJson<String>(json['brief']),
      boardScope: serializer.fromJson<String>(json['boardScope']),
      pinned: serializer.fromJson<bool>(json['pinned']),
      watermarkMs: serializer.fromJson<int>(json['watermarkMs']),
      unreadDeltaCount: serializer.fromJson<int>(json['unreadDeltaCount']),
      payloadJson: serializer.fromJson<String>(json['payloadJson']),
      qaTurnsJson: serializer.fromJson<String>(json['qaTurnsJson']),
      promptHash: serializer.fromJson<String>(json['promptHash']),
      createdAtMs: serializer.fromJson<int>(json['createdAtMs']),
      updatedAtMs: serializer.fromJson<int>(json['updatedAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'siteId': serializer.toJson<String>(siteId),
      'id': serializer.toJson<String>(id),
      'kind': serializer.toJson<String>(kind),
      'dateKey': serializer.toJson<String?>(dateKey),
      'title': serializer.toJson<String>(title),
      'brief': serializer.toJson<String>(brief),
      'boardScope': serializer.toJson<String>(boardScope),
      'pinned': serializer.toJson<bool>(pinned),
      'watermarkMs': serializer.toJson<int>(watermarkMs),
      'unreadDeltaCount': serializer.toJson<int>(unreadDeltaCount),
      'payloadJson': serializer.toJson<String>(payloadJson),
      'qaTurnsJson': serializer.toJson<String>(qaTurnsJson),
      'promptHash': serializer.toJson<String>(promptHash),
      'createdAtMs': serializer.toJson<int>(createdAtMs),
      'updatedAtMs': serializer.toJson<int>(updatedAtMs),
    };
  }

  AiLivingArtifactRow copyWith({
    String? siteId,
    String? id,
    String? kind,
    Value<String?> dateKey = const Value.absent(),
    String? title,
    String? brief,
    String? boardScope,
    bool? pinned,
    int? watermarkMs,
    int? unreadDeltaCount,
    String? payloadJson,
    String? qaTurnsJson,
    String? promptHash,
    int? createdAtMs,
    int? updatedAtMs,
  }) => AiLivingArtifactRow(
    siteId: siteId ?? this.siteId,
    id: id ?? this.id,
    kind: kind ?? this.kind,
    dateKey: dateKey.present ? dateKey.value : this.dateKey,
    title: title ?? this.title,
    brief: brief ?? this.brief,
    boardScope: boardScope ?? this.boardScope,
    pinned: pinned ?? this.pinned,
    watermarkMs: watermarkMs ?? this.watermarkMs,
    unreadDeltaCount: unreadDeltaCount ?? this.unreadDeltaCount,
    payloadJson: payloadJson ?? this.payloadJson,
    qaTurnsJson: qaTurnsJson ?? this.qaTurnsJson,
    promptHash: promptHash ?? this.promptHash,
    createdAtMs: createdAtMs ?? this.createdAtMs,
    updatedAtMs: updatedAtMs ?? this.updatedAtMs,
  );
  AiLivingArtifactRow copyWithCompanion(AiLivingArtifactTableCompanion data) {
    return AiLivingArtifactRow(
      siteId: data.siteId.present ? data.siteId.value : this.siteId,
      id: data.id.present ? data.id.value : this.id,
      kind: data.kind.present ? data.kind.value : this.kind,
      dateKey: data.dateKey.present ? data.dateKey.value : this.dateKey,
      title: data.title.present ? data.title.value : this.title,
      brief: data.brief.present ? data.brief.value : this.brief,
      boardScope: data.boardScope.present
          ? data.boardScope.value
          : this.boardScope,
      pinned: data.pinned.present ? data.pinned.value : this.pinned,
      watermarkMs: data.watermarkMs.present
          ? data.watermarkMs.value
          : this.watermarkMs,
      unreadDeltaCount: data.unreadDeltaCount.present
          ? data.unreadDeltaCount.value
          : this.unreadDeltaCount,
      payloadJson: data.payloadJson.present
          ? data.payloadJson.value
          : this.payloadJson,
      qaTurnsJson: data.qaTurnsJson.present
          ? data.qaTurnsJson.value
          : this.qaTurnsJson,
      promptHash: data.promptHash.present
          ? data.promptHash.value
          : this.promptHash,
      createdAtMs: data.createdAtMs.present
          ? data.createdAtMs.value
          : this.createdAtMs,
      updatedAtMs: data.updatedAtMs.present
          ? data.updatedAtMs.value
          : this.updatedAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AiLivingArtifactRow(')
          ..write('siteId: $siteId, ')
          ..write('id: $id, ')
          ..write('kind: $kind, ')
          ..write('dateKey: $dateKey, ')
          ..write('title: $title, ')
          ..write('brief: $brief, ')
          ..write('boardScope: $boardScope, ')
          ..write('pinned: $pinned, ')
          ..write('watermarkMs: $watermarkMs, ')
          ..write('unreadDeltaCount: $unreadDeltaCount, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('qaTurnsJson: $qaTurnsJson, ')
          ..write('promptHash: $promptHash, ')
          ..write('createdAtMs: $createdAtMs, ')
          ..write('updatedAtMs: $updatedAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    siteId,
    id,
    kind,
    dateKey,
    title,
    brief,
    boardScope,
    pinned,
    watermarkMs,
    unreadDeltaCount,
    payloadJson,
    qaTurnsJson,
    promptHash,
    createdAtMs,
    updatedAtMs,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AiLivingArtifactRow &&
          other.siteId == this.siteId &&
          other.id == this.id &&
          other.kind == this.kind &&
          other.dateKey == this.dateKey &&
          other.title == this.title &&
          other.brief == this.brief &&
          other.boardScope == this.boardScope &&
          other.pinned == this.pinned &&
          other.watermarkMs == this.watermarkMs &&
          other.unreadDeltaCount == this.unreadDeltaCount &&
          other.payloadJson == this.payloadJson &&
          other.qaTurnsJson == this.qaTurnsJson &&
          other.promptHash == this.promptHash &&
          other.createdAtMs == this.createdAtMs &&
          other.updatedAtMs == this.updatedAtMs);
}

class AiLivingArtifactTableCompanion
    extends UpdateCompanion<AiLivingArtifactRow> {
  final Value<String> siteId;
  final Value<String> id;
  final Value<String> kind;
  final Value<String?> dateKey;
  final Value<String> title;
  final Value<String> brief;
  final Value<String> boardScope;
  final Value<bool> pinned;
  final Value<int> watermarkMs;
  final Value<int> unreadDeltaCount;
  final Value<String> payloadJson;
  final Value<String> qaTurnsJson;
  final Value<String> promptHash;
  final Value<int> createdAtMs;
  final Value<int> updatedAtMs;
  final Value<int> rowid;
  const AiLivingArtifactTableCompanion({
    this.siteId = const Value.absent(),
    this.id = const Value.absent(),
    this.kind = const Value.absent(),
    this.dateKey = const Value.absent(),
    this.title = const Value.absent(),
    this.brief = const Value.absent(),
    this.boardScope = const Value.absent(),
    this.pinned = const Value.absent(),
    this.watermarkMs = const Value.absent(),
    this.unreadDeltaCount = const Value.absent(),
    this.payloadJson = const Value.absent(),
    this.qaTurnsJson = const Value.absent(),
    this.promptHash = const Value.absent(),
    this.createdAtMs = const Value.absent(),
    this.updatedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AiLivingArtifactTableCompanion.insert({
    required String siteId,
    required String id,
    required String kind,
    this.dateKey = const Value.absent(),
    required String title,
    this.brief = const Value.absent(),
    this.boardScope = const Value.absent(),
    this.pinned = const Value.absent(),
    this.watermarkMs = const Value.absent(),
    this.unreadDeltaCount = const Value.absent(),
    this.payloadJson = const Value.absent(),
    this.qaTurnsJson = const Value.absent(),
    this.promptHash = const Value.absent(),
    required int createdAtMs,
    required int updatedAtMs,
    this.rowid = const Value.absent(),
  }) : siteId = Value(siteId),
       id = Value(id),
       kind = Value(kind),
       title = Value(title),
       createdAtMs = Value(createdAtMs),
       updatedAtMs = Value(updatedAtMs);
  static Insertable<AiLivingArtifactRow> custom({
    Expression<String>? siteId,
    Expression<String>? id,
    Expression<String>? kind,
    Expression<String>? dateKey,
    Expression<String>? title,
    Expression<String>? brief,
    Expression<String>? boardScope,
    Expression<bool>? pinned,
    Expression<int>? watermarkMs,
    Expression<int>? unreadDeltaCount,
    Expression<String>? payloadJson,
    Expression<String>? qaTurnsJson,
    Expression<String>? promptHash,
    Expression<int>? createdAtMs,
    Expression<int>? updatedAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (siteId != null) 'site_id': siteId,
      if (id != null) 'id': id,
      if (kind != null) 'kind': kind,
      if (dateKey != null) 'date_key': dateKey,
      if (title != null) 'title': title,
      if (brief != null) 'brief': brief,
      if (boardScope != null) 'board_scope': boardScope,
      if (pinned != null) 'pinned': pinned,
      if (watermarkMs != null) 'watermark_ms': watermarkMs,
      if (unreadDeltaCount != null) 'unread_delta_count': unreadDeltaCount,
      if (payloadJson != null) 'payload_json': payloadJson,
      if (qaTurnsJson != null) 'qa_turns_json': qaTurnsJson,
      if (promptHash != null) 'prompt_hash': promptHash,
      if (createdAtMs != null) 'created_at_ms': createdAtMs,
      if (updatedAtMs != null) 'updated_at_ms': updatedAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AiLivingArtifactTableCompanion copyWith({
    Value<String>? siteId,
    Value<String>? id,
    Value<String>? kind,
    Value<String?>? dateKey,
    Value<String>? title,
    Value<String>? brief,
    Value<String>? boardScope,
    Value<bool>? pinned,
    Value<int>? watermarkMs,
    Value<int>? unreadDeltaCount,
    Value<String>? payloadJson,
    Value<String>? qaTurnsJson,
    Value<String>? promptHash,
    Value<int>? createdAtMs,
    Value<int>? updatedAtMs,
    Value<int>? rowid,
  }) {
    return AiLivingArtifactTableCompanion(
      siteId: siteId ?? this.siteId,
      id: id ?? this.id,
      kind: kind ?? this.kind,
      dateKey: dateKey ?? this.dateKey,
      title: title ?? this.title,
      brief: brief ?? this.brief,
      boardScope: boardScope ?? this.boardScope,
      pinned: pinned ?? this.pinned,
      watermarkMs: watermarkMs ?? this.watermarkMs,
      unreadDeltaCount: unreadDeltaCount ?? this.unreadDeltaCount,
      payloadJson: payloadJson ?? this.payloadJson,
      qaTurnsJson: qaTurnsJson ?? this.qaTurnsJson,
      promptHash: promptHash ?? this.promptHash,
      createdAtMs: createdAtMs ?? this.createdAtMs,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (siteId.present) {
      map['site_id'] = Variable<String>(siteId.value);
    }
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (dateKey.present) {
      map['date_key'] = Variable<String>(dateKey.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (brief.present) {
      map['brief'] = Variable<String>(brief.value);
    }
    if (boardScope.present) {
      map['board_scope'] = Variable<String>(boardScope.value);
    }
    if (pinned.present) {
      map['pinned'] = Variable<bool>(pinned.value);
    }
    if (watermarkMs.present) {
      map['watermark_ms'] = Variable<int>(watermarkMs.value);
    }
    if (unreadDeltaCount.present) {
      map['unread_delta_count'] = Variable<int>(unreadDeltaCount.value);
    }
    if (payloadJson.present) {
      map['payload_json'] = Variable<String>(payloadJson.value);
    }
    if (qaTurnsJson.present) {
      map['qa_turns_json'] = Variable<String>(qaTurnsJson.value);
    }
    if (promptHash.present) {
      map['prompt_hash'] = Variable<String>(promptHash.value);
    }
    if (createdAtMs.present) {
      map['created_at_ms'] = Variable<int>(createdAtMs.value);
    }
    if (updatedAtMs.present) {
      map['updated_at_ms'] = Variable<int>(updatedAtMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AiLivingArtifactTableCompanion(')
          ..write('siteId: $siteId, ')
          ..write('id: $id, ')
          ..write('kind: $kind, ')
          ..write('dateKey: $dateKey, ')
          ..write('title: $title, ')
          ..write('brief: $brief, ')
          ..write('boardScope: $boardScope, ')
          ..write('pinned: $pinned, ')
          ..write('watermarkMs: $watermarkMs, ')
          ..write('unreadDeltaCount: $unreadDeltaCount, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('qaTurnsJson: $qaTurnsJson, ')
          ..write('promptHash: $promptHash, ')
          ..write('createdAtMs: $createdAtMs, ')
          ..write('updatedAtMs: $updatedAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ForumFavoriteThreadTableTable extends ForumFavoriteThreadTable
    with TableInfo<$ForumFavoriteThreadTableTable, ForumFavoriteThreadRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ForumFavoriteThreadTableTable(this.attachedDatabase, [this._alias]);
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
  static const VerificationMeta _favIdMeta = const VerificationMeta('favId');
  @override
  late final GeneratedColumn<String> favId = GeneratedColumn<String>(
    'fav_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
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
  static const VerificationMeta _boardNameMeta = const VerificationMeta(
    'boardName',
  );
  @override
  late final GeneratedColumn<String> boardName = GeneratedColumn<String>(
    'board_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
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
  static const VerificationMeta _lastPostAtMsMeta = const VerificationMeta(
    'lastPostAtMs',
  );
  @override
  late final GeneratedColumn<int> lastPostAtMs = GeneratedColumn<int>(
    'last_post_at_ms',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastPosterMeta = const VerificationMeta(
    'lastPoster',
  );
  @override
  late final GeneratedColumn<String> lastPoster = GeneratedColumn<String>(
    'last_poster',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _pageOrderMeta = const VerificationMeta(
    'pageOrder',
  );
  @override
  late final GeneratedColumn<int> pageOrder = GeneratedColumn<int>(
    'page_order',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _syncedAtMsMeta = const VerificationMeta(
    'syncedAtMs',
  );
  @override
  late final GeneratedColumn<int> syncedAtMs = GeneratedColumn<int>(
    'synced_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    siteId,
    threadId,
    favId,
    title,
    boardId,
    boardName,
    replyCount,
    lastPostAtMs,
    lastPoster,
    pageOrder,
    syncedAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'forum_favorite_thread';
  @override
  VerificationContext validateIntegrity(
    Insertable<ForumFavoriteThreadRow> instance, {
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
    if (data.containsKey('fav_id')) {
      context.handle(
        _favIdMeta,
        favId.isAcceptableOrUnknown(data['fav_id']!, _favIdMeta),
      );
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('board_id')) {
      context.handle(
        _boardIdMeta,
        boardId.isAcceptableOrUnknown(data['board_id']!, _boardIdMeta),
      );
    } else if (isInserting) {
      context.missing(_boardIdMeta);
    }
    if (data.containsKey('board_name')) {
      context.handle(
        _boardNameMeta,
        boardName.isAcceptableOrUnknown(data['board_name']!, _boardNameMeta),
      );
    } else if (isInserting) {
      context.missing(_boardNameMeta);
    }
    if (data.containsKey('reply_count')) {
      context.handle(
        _replyCountMeta,
        replyCount.isAcceptableOrUnknown(data['reply_count']!, _replyCountMeta),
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
    }
    if (data.containsKey('last_poster')) {
      context.handle(
        _lastPosterMeta,
        lastPoster.isAcceptableOrUnknown(data['last_poster']!, _lastPosterMeta),
      );
    }
    if (data.containsKey('page_order')) {
      context.handle(
        _pageOrderMeta,
        pageOrder.isAcceptableOrUnknown(data['page_order']!, _pageOrderMeta),
      );
    }
    if (data.containsKey('synced_at_ms')) {
      context.handle(
        _syncedAtMsMeta,
        syncedAtMs.isAcceptableOrUnknown(
          data['synced_at_ms']!,
          _syncedAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_syncedAtMsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {siteId, threadId};
  @override
  ForumFavoriteThreadRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ForumFavoriteThreadRow(
      siteId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}site_id'],
      )!,
      threadId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}thread_id'],
      )!,
      favId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}fav_id'],
      ),
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      boardId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}board_id'],
      )!,
      boardName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}board_name'],
      )!,
      replyCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}reply_count'],
      )!,
      lastPostAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_post_at_ms'],
      ),
      lastPoster: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_poster'],
      ),
      pageOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}page_order'],
      )!,
      syncedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}synced_at_ms'],
      )!,
    );
  }

  @override
  $ForumFavoriteThreadTableTable createAlias(String alias) {
    return $ForumFavoriteThreadTableTable(attachedDatabase, alias);
  }
}

class ForumFavoriteThreadRow extends DataClass
    implements Insertable<ForumFavoriteThreadRow> {
  final String siteId;
  final String threadId;
  final String? favId;
  final String title;
  final String boardId;
  final String boardName;
  final int replyCount;
  final int? lastPostAtMs;
  final String? lastPoster;
  final int pageOrder;
  final int syncedAtMs;
  const ForumFavoriteThreadRow({
    required this.siteId,
    required this.threadId,
    this.favId,
    required this.title,
    required this.boardId,
    required this.boardName,
    required this.replyCount,
    this.lastPostAtMs,
    this.lastPoster,
    required this.pageOrder,
    required this.syncedAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['site_id'] = Variable<String>(siteId);
    map['thread_id'] = Variable<String>(threadId);
    if (!nullToAbsent || favId != null) {
      map['fav_id'] = Variable<String>(favId);
    }
    map['title'] = Variable<String>(title);
    map['board_id'] = Variable<String>(boardId);
    map['board_name'] = Variable<String>(boardName);
    map['reply_count'] = Variable<int>(replyCount);
    if (!nullToAbsent || lastPostAtMs != null) {
      map['last_post_at_ms'] = Variable<int>(lastPostAtMs);
    }
    if (!nullToAbsent || lastPoster != null) {
      map['last_poster'] = Variable<String>(lastPoster);
    }
    map['page_order'] = Variable<int>(pageOrder);
    map['synced_at_ms'] = Variable<int>(syncedAtMs);
    return map;
  }

  ForumFavoriteThreadTableCompanion toCompanion(bool nullToAbsent) {
    return ForumFavoriteThreadTableCompanion(
      siteId: Value(siteId),
      threadId: Value(threadId),
      favId: favId == null && nullToAbsent
          ? const Value.absent()
          : Value(favId),
      title: Value(title),
      boardId: Value(boardId),
      boardName: Value(boardName),
      replyCount: Value(replyCount),
      lastPostAtMs: lastPostAtMs == null && nullToAbsent
          ? const Value.absent()
          : Value(lastPostAtMs),
      lastPoster: lastPoster == null && nullToAbsent
          ? const Value.absent()
          : Value(lastPoster),
      pageOrder: Value(pageOrder),
      syncedAtMs: Value(syncedAtMs),
    );
  }

  factory ForumFavoriteThreadRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ForumFavoriteThreadRow(
      siteId: serializer.fromJson<String>(json['siteId']),
      threadId: serializer.fromJson<String>(json['threadId']),
      favId: serializer.fromJson<String?>(json['favId']),
      title: serializer.fromJson<String>(json['title']),
      boardId: serializer.fromJson<String>(json['boardId']),
      boardName: serializer.fromJson<String>(json['boardName']),
      replyCount: serializer.fromJson<int>(json['replyCount']),
      lastPostAtMs: serializer.fromJson<int?>(json['lastPostAtMs']),
      lastPoster: serializer.fromJson<String?>(json['lastPoster']),
      pageOrder: serializer.fromJson<int>(json['pageOrder']),
      syncedAtMs: serializer.fromJson<int>(json['syncedAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'siteId': serializer.toJson<String>(siteId),
      'threadId': serializer.toJson<String>(threadId),
      'favId': serializer.toJson<String?>(favId),
      'title': serializer.toJson<String>(title),
      'boardId': serializer.toJson<String>(boardId),
      'boardName': serializer.toJson<String>(boardName),
      'replyCount': serializer.toJson<int>(replyCount),
      'lastPostAtMs': serializer.toJson<int?>(lastPostAtMs),
      'lastPoster': serializer.toJson<String?>(lastPoster),
      'pageOrder': serializer.toJson<int>(pageOrder),
      'syncedAtMs': serializer.toJson<int>(syncedAtMs),
    };
  }

  ForumFavoriteThreadRow copyWith({
    String? siteId,
    String? threadId,
    Value<String?> favId = const Value.absent(),
    String? title,
    String? boardId,
    String? boardName,
    int? replyCount,
    Value<int?> lastPostAtMs = const Value.absent(),
    Value<String?> lastPoster = const Value.absent(),
    int? pageOrder,
    int? syncedAtMs,
  }) => ForumFavoriteThreadRow(
    siteId: siteId ?? this.siteId,
    threadId: threadId ?? this.threadId,
    favId: favId.present ? favId.value : this.favId,
    title: title ?? this.title,
    boardId: boardId ?? this.boardId,
    boardName: boardName ?? this.boardName,
    replyCount: replyCount ?? this.replyCount,
    lastPostAtMs: lastPostAtMs.present ? lastPostAtMs.value : this.lastPostAtMs,
    lastPoster: lastPoster.present ? lastPoster.value : this.lastPoster,
    pageOrder: pageOrder ?? this.pageOrder,
    syncedAtMs: syncedAtMs ?? this.syncedAtMs,
  );
  ForumFavoriteThreadRow copyWithCompanion(
    ForumFavoriteThreadTableCompanion data,
  ) {
    return ForumFavoriteThreadRow(
      siteId: data.siteId.present ? data.siteId.value : this.siteId,
      threadId: data.threadId.present ? data.threadId.value : this.threadId,
      favId: data.favId.present ? data.favId.value : this.favId,
      title: data.title.present ? data.title.value : this.title,
      boardId: data.boardId.present ? data.boardId.value : this.boardId,
      boardName: data.boardName.present ? data.boardName.value : this.boardName,
      replyCount: data.replyCount.present
          ? data.replyCount.value
          : this.replyCount,
      lastPostAtMs: data.lastPostAtMs.present
          ? data.lastPostAtMs.value
          : this.lastPostAtMs,
      lastPoster: data.lastPoster.present
          ? data.lastPoster.value
          : this.lastPoster,
      pageOrder: data.pageOrder.present ? data.pageOrder.value : this.pageOrder,
      syncedAtMs: data.syncedAtMs.present
          ? data.syncedAtMs.value
          : this.syncedAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ForumFavoriteThreadRow(')
          ..write('siteId: $siteId, ')
          ..write('threadId: $threadId, ')
          ..write('favId: $favId, ')
          ..write('title: $title, ')
          ..write('boardId: $boardId, ')
          ..write('boardName: $boardName, ')
          ..write('replyCount: $replyCount, ')
          ..write('lastPostAtMs: $lastPostAtMs, ')
          ..write('lastPoster: $lastPoster, ')
          ..write('pageOrder: $pageOrder, ')
          ..write('syncedAtMs: $syncedAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    siteId,
    threadId,
    favId,
    title,
    boardId,
    boardName,
    replyCount,
    lastPostAtMs,
    lastPoster,
    pageOrder,
    syncedAtMs,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ForumFavoriteThreadRow &&
          other.siteId == this.siteId &&
          other.threadId == this.threadId &&
          other.favId == this.favId &&
          other.title == this.title &&
          other.boardId == this.boardId &&
          other.boardName == this.boardName &&
          other.replyCount == this.replyCount &&
          other.lastPostAtMs == this.lastPostAtMs &&
          other.lastPoster == this.lastPoster &&
          other.pageOrder == this.pageOrder &&
          other.syncedAtMs == this.syncedAtMs);
}

class ForumFavoriteThreadTableCompanion
    extends UpdateCompanion<ForumFavoriteThreadRow> {
  final Value<String> siteId;
  final Value<String> threadId;
  final Value<String?> favId;
  final Value<String> title;
  final Value<String> boardId;
  final Value<String> boardName;
  final Value<int> replyCount;
  final Value<int?> lastPostAtMs;
  final Value<String?> lastPoster;
  final Value<int> pageOrder;
  final Value<int> syncedAtMs;
  final Value<int> rowid;
  const ForumFavoriteThreadTableCompanion({
    this.siteId = const Value.absent(),
    this.threadId = const Value.absent(),
    this.favId = const Value.absent(),
    this.title = const Value.absent(),
    this.boardId = const Value.absent(),
    this.boardName = const Value.absent(),
    this.replyCount = const Value.absent(),
    this.lastPostAtMs = const Value.absent(),
    this.lastPoster = const Value.absent(),
    this.pageOrder = const Value.absent(),
    this.syncedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ForumFavoriteThreadTableCompanion.insert({
    required String siteId,
    required String threadId,
    this.favId = const Value.absent(),
    required String title,
    required String boardId,
    required String boardName,
    this.replyCount = const Value.absent(),
    this.lastPostAtMs = const Value.absent(),
    this.lastPoster = const Value.absent(),
    this.pageOrder = const Value.absent(),
    required int syncedAtMs,
    this.rowid = const Value.absent(),
  }) : siteId = Value(siteId),
       threadId = Value(threadId),
       title = Value(title),
       boardId = Value(boardId),
       boardName = Value(boardName),
       syncedAtMs = Value(syncedAtMs);
  static Insertable<ForumFavoriteThreadRow> custom({
    Expression<String>? siteId,
    Expression<String>? threadId,
    Expression<String>? favId,
    Expression<String>? title,
    Expression<String>? boardId,
    Expression<String>? boardName,
    Expression<int>? replyCount,
    Expression<int>? lastPostAtMs,
    Expression<String>? lastPoster,
    Expression<int>? pageOrder,
    Expression<int>? syncedAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (siteId != null) 'site_id': siteId,
      if (threadId != null) 'thread_id': threadId,
      if (favId != null) 'fav_id': favId,
      if (title != null) 'title': title,
      if (boardId != null) 'board_id': boardId,
      if (boardName != null) 'board_name': boardName,
      if (replyCount != null) 'reply_count': replyCount,
      if (lastPostAtMs != null) 'last_post_at_ms': lastPostAtMs,
      if (lastPoster != null) 'last_poster': lastPoster,
      if (pageOrder != null) 'page_order': pageOrder,
      if (syncedAtMs != null) 'synced_at_ms': syncedAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ForumFavoriteThreadTableCompanion copyWith({
    Value<String>? siteId,
    Value<String>? threadId,
    Value<String?>? favId,
    Value<String>? title,
    Value<String>? boardId,
    Value<String>? boardName,
    Value<int>? replyCount,
    Value<int?>? lastPostAtMs,
    Value<String?>? lastPoster,
    Value<int>? pageOrder,
    Value<int>? syncedAtMs,
    Value<int>? rowid,
  }) {
    return ForumFavoriteThreadTableCompanion(
      siteId: siteId ?? this.siteId,
      threadId: threadId ?? this.threadId,
      favId: favId ?? this.favId,
      title: title ?? this.title,
      boardId: boardId ?? this.boardId,
      boardName: boardName ?? this.boardName,
      replyCount: replyCount ?? this.replyCount,
      lastPostAtMs: lastPostAtMs ?? this.lastPostAtMs,
      lastPoster: lastPoster ?? this.lastPoster,
      pageOrder: pageOrder ?? this.pageOrder,
      syncedAtMs: syncedAtMs ?? this.syncedAtMs,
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
    if (favId.present) {
      map['fav_id'] = Variable<String>(favId.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (boardId.present) {
      map['board_id'] = Variable<String>(boardId.value);
    }
    if (boardName.present) {
      map['board_name'] = Variable<String>(boardName.value);
    }
    if (replyCount.present) {
      map['reply_count'] = Variable<int>(replyCount.value);
    }
    if (lastPostAtMs.present) {
      map['last_post_at_ms'] = Variable<int>(lastPostAtMs.value);
    }
    if (lastPoster.present) {
      map['last_poster'] = Variable<String>(lastPoster.value);
    }
    if (pageOrder.present) {
      map['page_order'] = Variable<int>(pageOrder.value);
    }
    if (syncedAtMs.present) {
      map['synced_at_ms'] = Variable<int>(syncedAtMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ForumFavoriteThreadTableCompanion(')
          ..write('siteId: $siteId, ')
          ..write('threadId: $threadId, ')
          ..write('favId: $favId, ')
          ..write('title: $title, ')
          ..write('boardId: $boardId, ')
          ..write('boardName: $boardName, ')
          ..write('replyCount: $replyCount, ')
          ..write('lastPostAtMs: $lastPostAtMs, ')
          ..write('lastPoster: $lastPoster, ')
          ..write('pageOrder: $pageOrder, ')
          ..write('syncedAtMs: $syncedAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LocalPostNoteTableTable extends LocalPostNoteTable
    with TableInfo<$LocalPostNoteTableTable, LocalPostNoteRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalPostNoteTableTable(this.attachedDatabase, [this._alias]);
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
  static const VerificationMeta _postIdMeta = const VerificationMeta('postId');
  @override
  late final GeneratedColumn<String> postId = GeneratedColumn<String>(
    'post_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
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
  static const VerificationMeta _pageMeta = const VerificationMeta('page');
  @override
  late final GeneratedColumn<int> page = GeneratedColumn<int>(
    'page',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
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
  static const VerificationMeta _boardNameMeta = const VerificationMeta(
    'boardName',
  );
  @override
  late final GeneratedColumn<String> boardName = GeneratedColumn<String>(
    'board_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _threadTitleMeta = const VerificationMeta(
    'threadTitle',
  );
  @override
  late final GeneratedColumn<String> threadTitle = GeneratedColumn<String>(
    'thread_title',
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
  static const VerificationMeta _isOpMeta = const VerificationMeta('isOp');
  @override
  late final GeneratedColumn<bool> isOp = GeneratedColumn<bool>(
    'is_op',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_op" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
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
  static const VerificationMeta _savedAtMsMeta = const VerificationMeta(
    'savedAtMs',
  );
  @override
  late final GeneratedColumn<int> savedAtMs = GeneratedColumn<int>(
    'saved_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMsMeta = const VerificationMeta(
    'updatedAtMs',
  );
  @override
  late final GeneratedColumn<int> updatedAtMs = GeneratedColumn<int>(
    'updated_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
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
  static const VerificationMeta _rawHtmlMeta = const VerificationMeta(
    'rawHtml',
  );
  @override
  late final GeneratedColumn<String> rawHtml = GeneratedColumn<String>(
    'raw_html',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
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
    requiredDuringInsert: false,
    defaultValue: const Constant(1),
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
  static const VerificationMeta _plainTextMeta = const VerificationMeta(
    'plainText',
  );
  @override
  late final GeneratedColumn<String> plainText = GeneratedColumn<String>(
    'plain_text',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _noteTextMeta = const VerificationMeta(
    'noteText',
  );
  @override
  late final GeneratedColumn<String> noteText = GeneratedColumn<String>(
    'note_text',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _explicitBookmarkMeta = const VerificationMeta(
    'explicitBookmark',
  );
  @override
  late final GeneratedColumn<bool> explicitBookmark = GeneratedColumn<bool>(
    'explicit_bookmark',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("explicit_bookmark" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  static const VerificationMeta _imageCountMeta = const VerificationMeta(
    'imageCount',
  );
  @override
  late final GeneratedColumn<int> imageCount = GeneratedColumn<int>(
    'image_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _coverImageUrlMeta = const VerificationMeta(
    'coverImageUrl',
  );
  @override
  late final GeneratedColumn<String> coverImageUrl = GeneratedColumn<String>(
    'cover_image_url',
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
  static const VerificationMeta _liveStatusMeta = const VerificationMeta(
    'liveStatus',
  );
  @override
  late final GeneratedColumn<String> liveStatus = GeneratedColumn<String>(
    'live_status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('ok'),
  );
  static const VerificationMeta _liveCheckedAtMsMeta = const VerificationMeta(
    'liveCheckedAtMs',
  );
  @override
  late final GeneratedColumn<int> liveCheckedAtMs = GeneratedColumn<int>(
    'live_checked_at_ms',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    siteId,
    threadId,
    postId,
    floor,
    page,
    boardId,
    boardName,
    threadTitle,
    authorId,
    authorName,
    isOp,
    postedAtMs,
    savedAtMs,
    updatedAtMs,
    contentJson,
    rawHtml,
    parserVersion,
    contentHash,
    plainText,
    noteText,
    explicitBookmark,
    imageCount,
    coverImageUrl,
    clientTag,
    liveStatus,
    liveCheckedAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_post_note';
  @override
  VerificationContext validateIntegrity(
    Insertable<LocalPostNoteRow> instance, {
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
    if (data.containsKey('post_id')) {
      context.handle(
        _postIdMeta,
        postId.isAcceptableOrUnknown(data['post_id']!, _postIdMeta),
      );
    } else if (isInserting) {
      context.missing(_postIdMeta);
    }
    if (data.containsKey('floor')) {
      context.handle(
        _floorMeta,
        floor.isAcceptableOrUnknown(data['floor']!, _floorMeta),
      );
    }
    if (data.containsKey('page')) {
      context.handle(
        _pageMeta,
        page.isAcceptableOrUnknown(data['page']!, _pageMeta),
      );
    }
    if (data.containsKey('board_id')) {
      context.handle(
        _boardIdMeta,
        boardId.isAcceptableOrUnknown(data['board_id']!, _boardIdMeta),
      );
    } else if (isInserting) {
      context.missing(_boardIdMeta);
    }
    if (data.containsKey('board_name')) {
      context.handle(
        _boardNameMeta,
        boardName.isAcceptableOrUnknown(data['board_name']!, _boardNameMeta),
      );
    } else if (isInserting) {
      context.missing(_boardNameMeta);
    }
    if (data.containsKey('thread_title')) {
      context.handle(
        _threadTitleMeta,
        threadTitle.isAcceptableOrUnknown(
          data['thread_title']!,
          _threadTitleMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_threadTitleMeta);
    }
    if (data.containsKey('author_id')) {
      context.handle(
        _authorIdMeta,
        authorId.isAcceptableOrUnknown(data['author_id']!, _authorIdMeta),
      );
    } else if (isInserting) {
      context.missing(_authorIdMeta);
    }
    if (data.containsKey('author_name')) {
      context.handle(
        _authorNameMeta,
        authorName.isAcceptableOrUnknown(data['author_name']!, _authorNameMeta),
      );
    } else if (isInserting) {
      context.missing(_authorNameMeta);
    }
    if (data.containsKey('is_op')) {
      context.handle(
        _isOpMeta,
        isOp.isAcceptableOrUnknown(data['is_op']!, _isOpMeta),
      );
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
    if (data.containsKey('saved_at_ms')) {
      context.handle(
        _savedAtMsMeta,
        savedAtMs.isAcceptableOrUnknown(data['saved_at_ms']!, _savedAtMsMeta),
      );
    } else if (isInserting) {
      context.missing(_savedAtMsMeta);
    }
    if (data.containsKey('updated_at_ms')) {
      context.handle(
        _updatedAtMsMeta,
        updatedAtMs.isAcceptableOrUnknown(
          data['updated_at_ms']!,
          _updatedAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMsMeta);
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
    if (data.containsKey('raw_html')) {
      context.handle(
        _rawHtmlMeta,
        rawHtml.isAcceptableOrUnknown(data['raw_html']!, _rawHtmlMeta),
      );
    }
    if (data.containsKey('parser_version')) {
      context.handle(
        _parserVersionMeta,
        parserVersion.isAcceptableOrUnknown(
          data['parser_version']!,
          _parserVersionMeta,
        ),
      );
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
    if (data.containsKey('plain_text')) {
      context.handle(
        _plainTextMeta,
        plainText.isAcceptableOrUnknown(data['plain_text']!, _plainTextMeta),
      );
    } else if (isInserting) {
      context.missing(_plainTextMeta);
    }
    if (data.containsKey('note_text')) {
      context.handle(
        _noteTextMeta,
        noteText.isAcceptableOrUnknown(data['note_text']!, _noteTextMeta),
      );
    }
    if (data.containsKey('explicit_bookmark')) {
      context.handle(
        _explicitBookmarkMeta,
        explicitBookmark.isAcceptableOrUnknown(
          data['explicit_bookmark']!,
          _explicitBookmarkMeta,
        ),
      );
    }
    if (data.containsKey('image_count')) {
      context.handle(
        _imageCountMeta,
        imageCount.isAcceptableOrUnknown(data['image_count']!, _imageCountMeta),
      );
    }
    if (data.containsKey('cover_image_url')) {
      context.handle(
        _coverImageUrlMeta,
        coverImageUrl.isAcceptableOrUnknown(
          data['cover_image_url']!,
          _coverImageUrlMeta,
        ),
      );
    }
    if (data.containsKey('client_tag')) {
      context.handle(
        _clientTagMeta,
        clientTag.isAcceptableOrUnknown(data['client_tag']!, _clientTagMeta),
      );
    }
    if (data.containsKey('live_status')) {
      context.handle(
        _liveStatusMeta,
        liveStatus.isAcceptableOrUnknown(data['live_status']!, _liveStatusMeta),
      );
    }
    if (data.containsKey('live_checked_at_ms')) {
      context.handle(
        _liveCheckedAtMsMeta,
        liveCheckedAtMs.isAcceptableOrUnknown(
          data['live_checked_at_ms']!,
          _liveCheckedAtMsMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {siteId, postId};
  @override
  LocalPostNoteRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalPostNoteRow(
      siteId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}site_id'],
      )!,
      threadId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}thread_id'],
      )!,
      postId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}post_id'],
      )!,
      floor: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}floor'],
      ),
      page: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}page'],
      ),
      boardId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}board_id'],
      )!,
      boardName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}board_name'],
      )!,
      threadTitle: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}thread_title'],
      )!,
      authorId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}author_id'],
      )!,
      authorName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}author_name'],
      )!,
      isOp: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_op'],
      )!,
      postedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}posted_at_ms'],
      )!,
      savedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}saved_at_ms'],
      )!,
      updatedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at_ms'],
      )!,
      contentJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}content_json'],
      )!,
      rawHtml: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}raw_html'],
      )!,
      parserVersion: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}parser_version'],
      )!,
      contentHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}content_hash'],
      )!,
      plainText: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}plain_text'],
      )!,
      noteText: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}note_text'],
      )!,
      explicitBookmark: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}explicit_bookmark'],
      )!,
      imageCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}image_count'],
      )!,
      coverImageUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cover_image_url'],
      ),
      clientTag: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}client_tag'],
      ),
      liveStatus: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}live_status'],
      )!,
      liveCheckedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}live_checked_at_ms'],
      ),
    );
  }

  @override
  $LocalPostNoteTableTable createAlias(String alias) {
    return $LocalPostNoteTableTable(attachedDatabase, alias);
  }
}

class LocalPostNoteRow extends DataClass
    implements Insertable<LocalPostNoteRow> {
  final String siteId;
  final String threadId;
  final String postId;
  final int? floor;
  final int? page;
  final String boardId;
  final String boardName;
  final String threadTitle;
  final String authorId;
  final String authorName;
  final bool isOp;
  final int postedAtMs;
  final int savedAtMs;
  final int updatedAtMs;
  final String contentJson;
  final String rawHtml;
  final int parserVersion;
  final String contentHash;
  final String plainText;
  final String noteText;
  final bool explicitBookmark;
  final int imageCount;
  final String? coverImageUrl;
  final String? clientTag;
  final String liveStatus;
  final int? liveCheckedAtMs;
  const LocalPostNoteRow({
    required this.siteId,
    required this.threadId,
    required this.postId,
    this.floor,
    this.page,
    required this.boardId,
    required this.boardName,
    required this.threadTitle,
    required this.authorId,
    required this.authorName,
    required this.isOp,
    required this.postedAtMs,
    required this.savedAtMs,
    required this.updatedAtMs,
    required this.contentJson,
    required this.rawHtml,
    required this.parserVersion,
    required this.contentHash,
    required this.plainText,
    required this.noteText,
    required this.explicitBookmark,
    required this.imageCount,
    this.coverImageUrl,
    this.clientTag,
    required this.liveStatus,
    this.liveCheckedAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['site_id'] = Variable<String>(siteId);
    map['thread_id'] = Variable<String>(threadId);
    map['post_id'] = Variable<String>(postId);
    if (!nullToAbsent || floor != null) {
      map['floor'] = Variable<int>(floor);
    }
    if (!nullToAbsent || page != null) {
      map['page'] = Variable<int>(page);
    }
    map['board_id'] = Variable<String>(boardId);
    map['board_name'] = Variable<String>(boardName);
    map['thread_title'] = Variable<String>(threadTitle);
    map['author_id'] = Variable<String>(authorId);
    map['author_name'] = Variable<String>(authorName);
    map['is_op'] = Variable<bool>(isOp);
    map['posted_at_ms'] = Variable<int>(postedAtMs);
    map['saved_at_ms'] = Variable<int>(savedAtMs);
    map['updated_at_ms'] = Variable<int>(updatedAtMs);
    map['content_json'] = Variable<String>(contentJson);
    map['raw_html'] = Variable<String>(rawHtml);
    map['parser_version'] = Variable<int>(parserVersion);
    map['content_hash'] = Variable<String>(contentHash);
    map['plain_text'] = Variable<String>(plainText);
    map['note_text'] = Variable<String>(noteText);
    map['explicit_bookmark'] = Variable<bool>(explicitBookmark);
    map['image_count'] = Variable<int>(imageCount);
    if (!nullToAbsent || coverImageUrl != null) {
      map['cover_image_url'] = Variable<String>(coverImageUrl);
    }
    if (!nullToAbsent || clientTag != null) {
      map['client_tag'] = Variable<String>(clientTag);
    }
    map['live_status'] = Variable<String>(liveStatus);
    if (!nullToAbsent || liveCheckedAtMs != null) {
      map['live_checked_at_ms'] = Variable<int>(liveCheckedAtMs);
    }
    return map;
  }

  LocalPostNoteTableCompanion toCompanion(bool nullToAbsent) {
    return LocalPostNoteTableCompanion(
      siteId: Value(siteId),
      threadId: Value(threadId),
      postId: Value(postId),
      floor: floor == null && nullToAbsent
          ? const Value.absent()
          : Value(floor),
      page: page == null && nullToAbsent ? const Value.absent() : Value(page),
      boardId: Value(boardId),
      boardName: Value(boardName),
      threadTitle: Value(threadTitle),
      authorId: Value(authorId),
      authorName: Value(authorName),
      isOp: Value(isOp),
      postedAtMs: Value(postedAtMs),
      savedAtMs: Value(savedAtMs),
      updatedAtMs: Value(updatedAtMs),
      contentJson: Value(contentJson),
      rawHtml: Value(rawHtml),
      parserVersion: Value(parserVersion),
      contentHash: Value(contentHash),
      plainText: Value(plainText),
      noteText: Value(noteText),
      explicitBookmark: Value(explicitBookmark),
      imageCount: Value(imageCount),
      coverImageUrl: coverImageUrl == null && nullToAbsent
          ? const Value.absent()
          : Value(coverImageUrl),
      clientTag: clientTag == null && nullToAbsent
          ? const Value.absent()
          : Value(clientTag),
      liveStatus: Value(liveStatus),
      liveCheckedAtMs: liveCheckedAtMs == null && nullToAbsent
          ? const Value.absent()
          : Value(liveCheckedAtMs),
    );
  }

  factory LocalPostNoteRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalPostNoteRow(
      siteId: serializer.fromJson<String>(json['siteId']),
      threadId: serializer.fromJson<String>(json['threadId']),
      postId: serializer.fromJson<String>(json['postId']),
      floor: serializer.fromJson<int?>(json['floor']),
      page: serializer.fromJson<int?>(json['page']),
      boardId: serializer.fromJson<String>(json['boardId']),
      boardName: serializer.fromJson<String>(json['boardName']),
      threadTitle: serializer.fromJson<String>(json['threadTitle']),
      authorId: serializer.fromJson<String>(json['authorId']),
      authorName: serializer.fromJson<String>(json['authorName']),
      isOp: serializer.fromJson<bool>(json['isOp']),
      postedAtMs: serializer.fromJson<int>(json['postedAtMs']),
      savedAtMs: serializer.fromJson<int>(json['savedAtMs']),
      updatedAtMs: serializer.fromJson<int>(json['updatedAtMs']),
      contentJson: serializer.fromJson<String>(json['contentJson']),
      rawHtml: serializer.fromJson<String>(json['rawHtml']),
      parserVersion: serializer.fromJson<int>(json['parserVersion']),
      contentHash: serializer.fromJson<String>(json['contentHash']),
      plainText: serializer.fromJson<String>(json['plainText']),
      noteText: serializer.fromJson<String>(json['noteText']),
      explicitBookmark: serializer.fromJson<bool>(json['explicitBookmark']),
      imageCount: serializer.fromJson<int>(json['imageCount']),
      coverImageUrl: serializer.fromJson<String?>(json['coverImageUrl']),
      clientTag: serializer.fromJson<String?>(json['clientTag']),
      liveStatus: serializer.fromJson<String>(json['liveStatus']),
      liveCheckedAtMs: serializer.fromJson<int?>(json['liveCheckedAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'siteId': serializer.toJson<String>(siteId),
      'threadId': serializer.toJson<String>(threadId),
      'postId': serializer.toJson<String>(postId),
      'floor': serializer.toJson<int?>(floor),
      'page': serializer.toJson<int?>(page),
      'boardId': serializer.toJson<String>(boardId),
      'boardName': serializer.toJson<String>(boardName),
      'threadTitle': serializer.toJson<String>(threadTitle),
      'authorId': serializer.toJson<String>(authorId),
      'authorName': serializer.toJson<String>(authorName),
      'isOp': serializer.toJson<bool>(isOp),
      'postedAtMs': serializer.toJson<int>(postedAtMs),
      'savedAtMs': serializer.toJson<int>(savedAtMs),
      'updatedAtMs': serializer.toJson<int>(updatedAtMs),
      'contentJson': serializer.toJson<String>(contentJson),
      'rawHtml': serializer.toJson<String>(rawHtml),
      'parserVersion': serializer.toJson<int>(parserVersion),
      'contentHash': serializer.toJson<String>(contentHash),
      'plainText': serializer.toJson<String>(plainText),
      'noteText': serializer.toJson<String>(noteText),
      'explicitBookmark': serializer.toJson<bool>(explicitBookmark),
      'imageCount': serializer.toJson<int>(imageCount),
      'coverImageUrl': serializer.toJson<String?>(coverImageUrl),
      'clientTag': serializer.toJson<String?>(clientTag),
      'liveStatus': serializer.toJson<String>(liveStatus),
      'liveCheckedAtMs': serializer.toJson<int?>(liveCheckedAtMs),
    };
  }

  LocalPostNoteRow copyWith({
    String? siteId,
    String? threadId,
    String? postId,
    Value<int?> floor = const Value.absent(),
    Value<int?> page = const Value.absent(),
    String? boardId,
    String? boardName,
    String? threadTitle,
    String? authorId,
    String? authorName,
    bool? isOp,
    int? postedAtMs,
    int? savedAtMs,
    int? updatedAtMs,
    String? contentJson,
    String? rawHtml,
    int? parserVersion,
    String? contentHash,
    String? plainText,
    String? noteText,
    bool? explicitBookmark,
    int? imageCount,
    Value<String?> coverImageUrl = const Value.absent(),
    Value<String?> clientTag = const Value.absent(),
    String? liveStatus,
    Value<int?> liveCheckedAtMs = const Value.absent(),
  }) => LocalPostNoteRow(
    siteId: siteId ?? this.siteId,
    threadId: threadId ?? this.threadId,
    postId: postId ?? this.postId,
    floor: floor.present ? floor.value : this.floor,
    page: page.present ? page.value : this.page,
    boardId: boardId ?? this.boardId,
    boardName: boardName ?? this.boardName,
    threadTitle: threadTitle ?? this.threadTitle,
    authorId: authorId ?? this.authorId,
    authorName: authorName ?? this.authorName,
    isOp: isOp ?? this.isOp,
    postedAtMs: postedAtMs ?? this.postedAtMs,
    savedAtMs: savedAtMs ?? this.savedAtMs,
    updatedAtMs: updatedAtMs ?? this.updatedAtMs,
    contentJson: contentJson ?? this.contentJson,
    rawHtml: rawHtml ?? this.rawHtml,
    parserVersion: parserVersion ?? this.parserVersion,
    contentHash: contentHash ?? this.contentHash,
    plainText: plainText ?? this.plainText,
    noteText: noteText ?? this.noteText,
    explicitBookmark: explicitBookmark ?? this.explicitBookmark,
    imageCount: imageCount ?? this.imageCount,
    coverImageUrl: coverImageUrl.present
        ? coverImageUrl.value
        : this.coverImageUrl,
    clientTag: clientTag.present ? clientTag.value : this.clientTag,
    liveStatus: liveStatus ?? this.liveStatus,
    liveCheckedAtMs: liveCheckedAtMs.present
        ? liveCheckedAtMs.value
        : this.liveCheckedAtMs,
  );
  LocalPostNoteRow copyWithCompanion(LocalPostNoteTableCompanion data) {
    return LocalPostNoteRow(
      siteId: data.siteId.present ? data.siteId.value : this.siteId,
      threadId: data.threadId.present ? data.threadId.value : this.threadId,
      postId: data.postId.present ? data.postId.value : this.postId,
      floor: data.floor.present ? data.floor.value : this.floor,
      page: data.page.present ? data.page.value : this.page,
      boardId: data.boardId.present ? data.boardId.value : this.boardId,
      boardName: data.boardName.present ? data.boardName.value : this.boardName,
      threadTitle: data.threadTitle.present
          ? data.threadTitle.value
          : this.threadTitle,
      authorId: data.authorId.present ? data.authorId.value : this.authorId,
      authorName: data.authorName.present
          ? data.authorName.value
          : this.authorName,
      isOp: data.isOp.present ? data.isOp.value : this.isOp,
      postedAtMs: data.postedAtMs.present
          ? data.postedAtMs.value
          : this.postedAtMs,
      savedAtMs: data.savedAtMs.present ? data.savedAtMs.value : this.savedAtMs,
      updatedAtMs: data.updatedAtMs.present
          ? data.updatedAtMs.value
          : this.updatedAtMs,
      contentJson: data.contentJson.present
          ? data.contentJson.value
          : this.contentJson,
      rawHtml: data.rawHtml.present ? data.rawHtml.value : this.rawHtml,
      parserVersion: data.parserVersion.present
          ? data.parserVersion.value
          : this.parserVersion,
      contentHash: data.contentHash.present
          ? data.contentHash.value
          : this.contentHash,
      plainText: data.plainText.present ? data.plainText.value : this.plainText,
      noteText: data.noteText.present ? data.noteText.value : this.noteText,
      explicitBookmark: data.explicitBookmark.present
          ? data.explicitBookmark.value
          : this.explicitBookmark,
      imageCount: data.imageCount.present
          ? data.imageCount.value
          : this.imageCount,
      coverImageUrl: data.coverImageUrl.present
          ? data.coverImageUrl.value
          : this.coverImageUrl,
      clientTag: data.clientTag.present ? data.clientTag.value : this.clientTag,
      liveStatus: data.liveStatus.present
          ? data.liveStatus.value
          : this.liveStatus,
      liveCheckedAtMs: data.liveCheckedAtMs.present
          ? data.liveCheckedAtMs.value
          : this.liveCheckedAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalPostNoteRow(')
          ..write('siteId: $siteId, ')
          ..write('threadId: $threadId, ')
          ..write('postId: $postId, ')
          ..write('floor: $floor, ')
          ..write('page: $page, ')
          ..write('boardId: $boardId, ')
          ..write('boardName: $boardName, ')
          ..write('threadTitle: $threadTitle, ')
          ..write('authorId: $authorId, ')
          ..write('authorName: $authorName, ')
          ..write('isOp: $isOp, ')
          ..write('postedAtMs: $postedAtMs, ')
          ..write('savedAtMs: $savedAtMs, ')
          ..write('updatedAtMs: $updatedAtMs, ')
          ..write('contentJson: $contentJson, ')
          ..write('rawHtml: $rawHtml, ')
          ..write('parserVersion: $parserVersion, ')
          ..write('contentHash: $contentHash, ')
          ..write('plainText: $plainText, ')
          ..write('noteText: $noteText, ')
          ..write('explicitBookmark: $explicitBookmark, ')
          ..write('imageCount: $imageCount, ')
          ..write('coverImageUrl: $coverImageUrl, ')
          ..write('clientTag: $clientTag, ')
          ..write('liveStatus: $liveStatus, ')
          ..write('liveCheckedAtMs: $liveCheckedAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
    siteId,
    threadId,
    postId,
    floor,
    page,
    boardId,
    boardName,
    threadTitle,
    authorId,
    authorName,
    isOp,
    postedAtMs,
    savedAtMs,
    updatedAtMs,
    contentJson,
    rawHtml,
    parserVersion,
    contentHash,
    plainText,
    noteText,
    explicitBookmark,
    imageCount,
    coverImageUrl,
    clientTag,
    liveStatus,
    liveCheckedAtMs,
  ]);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalPostNoteRow &&
          other.siteId == this.siteId &&
          other.threadId == this.threadId &&
          other.postId == this.postId &&
          other.floor == this.floor &&
          other.page == this.page &&
          other.boardId == this.boardId &&
          other.boardName == this.boardName &&
          other.threadTitle == this.threadTitle &&
          other.authorId == this.authorId &&
          other.authorName == this.authorName &&
          other.isOp == this.isOp &&
          other.postedAtMs == this.postedAtMs &&
          other.savedAtMs == this.savedAtMs &&
          other.updatedAtMs == this.updatedAtMs &&
          other.contentJson == this.contentJson &&
          other.rawHtml == this.rawHtml &&
          other.parserVersion == this.parserVersion &&
          other.contentHash == this.contentHash &&
          other.plainText == this.plainText &&
          other.noteText == this.noteText &&
          other.explicitBookmark == this.explicitBookmark &&
          other.imageCount == this.imageCount &&
          other.coverImageUrl == this.coverImageUrl &&
          other.clientTag == this.clientTag &&
          other.liveStatus == this.liveStatus &&
          other.liveCheckedAtMs == this.liveCheckedAtMs);
}

class LocalPostNoteTableCompanion extends UpdateCompanion<LocalPostNoteRow> {
  final Value<String> siteId;
  final Value<String> threadId;
  final Value<String> postId;
  final Value<int?> floor;
  final Value<int?> page;
  final Value<String> boardId;
  final Value<String> boardName;
  final Value<String> threadTitle;
  final Value<String> authorId;
  final Value<String> authorName;
  final Value<bool> isOp;
  final Value<int> postedAtMs;
  final Value<int> savedAtMs;
  final Value<int> updatedAtMs;
  final Value<String> contentJson;
  final Value<String> rawHtml;
  final Value<int> parserVersion;
  final Value<String> contentHash;
  final Value<String> plainText;
  final Value<String> noteText;
  final Value<bool> explicitBookmark;
  final Value<int> imageCount;
  final Value<String?> coverImageUrl;
  final Value<String?> clientTag;
  final Value<String> liveStatus;
  final Value<int?> liveCheckedAtMs;
  final Value<int> rowid;
  const LocalPostNoteTableCompanion({
    this.siteId = const Value.absent(),
    this.threadId = const Value.absent(),
    this.postId = const Value.absent(),
    this.floor = const Value.absent(),
    this.page = const Value.absent(),
    this.boardId = const Value.absent(),
    this.boardName = const Value.absent(),
    this.threadTitle = const Value.absent(),
    this.authorId = const Value.absent(),
    this.authorName = const Value.absent(),
    this.isOp = const Value.absent(),
    this.postedAtMs = const Value.absent(),
    this.savedAtMs = const Value.absent(),
    this.updatedAtMs = const Value.absent(),
    this.contentJson = const Value.absent(),
    this.rawHtml = const Value.absent(),
    this.parserVersion = const Value.absent(),
    this.contentHash = const Value.absent(),
    this.plainText = const Value.absent(),
    this.noteText = const Value.absent(),
    this.explicitBookmark = const Value.absent(),
    this.imageCount = const Value.absent(),
    this.coverImageUrl = const Value.absent(),
    this.clientTag = const Value.absent(),
    this.liveStatus = const Value.absent(),
    this.liveCheckedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalPostNoteTableCompanion.insert({
    required String siteId,
    required String threadId,
    required String postId,
    this.floor = const Value.absent(),
    this.page = const Value.absent(),
    required String boardId,
    required String boardName,
    required String threadTitle,
    required String authorId,
    required String authorName,
    this.isOp = const Value.absent(),
    required int postedAtMs,
    required int savedAtMs,
    required int updatedAtMs,
    required String contentJson,
    this.rawHtml = const Value.absent(),
    this.parserVersion = const Value.absent(),
    required String contentHash,
    required String plainText,
    this.noteText = const Value.absent(),
    this.explicitBookmark = const Value.absent(),
    this.imageCount = const Value.absent(),
    this.coverImageUrl = const Value.absent(),
    this.clientTag = const Value.absent(),
    this.liveStatus = const Value.absent(),
    this.liveCheckedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : siteId = Value(siteId),
       threadId = Value(threadId),
       postId = Value(postId),
       boardId = Value(boardId),
       boardName = Value(boardName),
       threadTitle = Value(threadTitle),
       authorId = Value(authorId),
       authorName = Value(authorName),
       postedAtMs = Value(postedAtMs),
       savedAtMs = Value(savedAtMs),
       updatedAtMs = Value(updatedAtMs),
       contentJson = Value(contentJson),
       contentHash = Value(contentHash),
       plainText = Value(plainText);
  static Insertable<LocalPostNoteRow> custom({
    Expression<String>? siteId,
    Expression<String>? threadId,
    Expression<String>? postId,
    Expression<int>? floor,
    Expression<int>? page,
    Expression<String>? boardId,
    Expression<String>? boardName,
    Expression<String>? threadTitle,
    Expression<String>? authorId,
    Expression<String>? authorName,
    Expression<bool>? isOp,
    Expression<int>? postedAtMs,
    Expression<int>? savedAtMs,
    Expression<int>? updatedAtMs,
    Expression<String>? contentJson,
    Expression<String>? rawHtml,
    Expression<int>? parserVersion,
    Expression<String>? contentHash,
    Expression<String>? plainText,
    Expression<String>? noteText,
    Expression<bool>? explicitBookmark,
    Expression<int>? imageCount,
    Expression<String>? coverImageUrl,
    Expression<String>? clientTag,
    Expression<String>? liveStatus,
    Expression<int>? liveCheckedAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (siteId != null) 'site_id': siteId,
      if (threadId != null) 'thread_id': threadId,
      if (postId != null) 'post_id': postId,
      if (floor != null) 'floor': floor,
      if (page != null) 'page': page,
      if (boardId != null) 'board_id': boardId,
      if (boardName != null) 'board_name': boardName,
      if (threadTitle != null) 'thread_title': threadTitle,
      if (authorId != null) 'author_id': authorId,
      if (authorName != null) 'author_name': authorName,
      if (isOp != null) 'is_op': isOp,
      if (postedAtMs != null) 'posted_at_ms': postedAtMs,
      if (savedAtMs != null) 'saved_at_ms': savedAtMs,
      if (updatedAtMs != null) 'updated_at_ms': updatedAtMs,
      if (contentJson != null) 'content_json': contentJson,
      if (rawHtml != null) 'raw_html': rawHtml,
      if (parserVersion != null) 'parser_version': parserVersion,
      if (contentHash != null) 'content_hash': contentHash,
      if (plainText != null) 'plain_text': plainText,
      if (noteText != null) 'note_text': noteText,
      if (explicitBookmark != null) 'explicit_bookmark': explicitBookmark,
      if (imageCount != null) 'image_count': imageCount,
      if (coverImageUrl != null) 'cover_image_url': coverImageUrl,
      if (clientTag != null) 'client_tag': clientTag,
      if (liveStatus != null) 'live_status': liveStatus,
      if (liveCheckedAtMs != null) 'live_checked_at_ms': liveCheckedAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalPostNoteTableCompanion copyWith({
    Value<String>? siteId,
    Value<String>? threadId,
    Value<String>? postId,
    Value<int?>? floor,
    Value<int?>? page,
    Value<String>? boardId,
    Value<String>? boardName,
    Value<String>? threadTitle,
    Value<String>? authorId,
    Value<String>? authorName,
    Value<bool>? isOp,
    Value<int>? postedAtMs,
    Value<int>? savedAtMs,
    Value<int>? updatedAtMs,
    Value<String>? contentJson,
    Value<String>? rawHtml,
    Value<int>? parserVersion,
    Value<String>? contentHash,
    Value<String>? plainText,
    Value<String>? noteText,
    Value<bool>? explicitBookmark,
    Value<int>? imageCount,
    Value<String?>? coverImageUrl,
    Value<String?>? clientTag,
    Value<String>? liveStatus,
    Value<int?>? liveCheckedAtMs,
    Value<int>? rowid,
  }) {
    return LocalPostNoteTableCompanion(
      siteId: siteId ?? this.siteId,
      threadId: threadId ?? this.threadId,
      postId: postId ?? this.postId,
      floor: floor ?? this.floor,
      page: page ?? this.page,
      boardId: boardId ?? this.boardId,
      boardName: boardName ?? this.boardName,
      threadTitle: threadTitle ?? this.threadTitle,
      authorId: authorId ?? this.authorId,
      authorName: authorName ?? this.authorName,
      isOp: isOp ?? this.isOp,
      postedAtMs: postedAtMs ?? this.postedAtMs,
      savedAtMs: savedAtMs ?? this.savedAtMs,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      contentJson: contentJson ?? this.contentJson,
      rawHtml: rawHtml ?? this.rawHtml,
      parserVersion: parserVersion ?? this.parserVersion,
      contentHash: contentHash ?? this.contentHash,
      plainText: plainText ?? this.plainText,
      noteText: noteText ?? this.noteText,
      explicitBookmark: explicitBookmark ?? this.explicitBookmark,
      imageCount: imageCount ?? this.imageCount,
      coverImageUrl: coverImageUrl ?? this.coverImageUrl,
      clientTag: clientTag ?? this.clientTag,
      liveStatus: liveStatus ?? this.liveStatus,
      liveCheckedAtMs: liveCheckedAtMs ?? this.liveCheckedAtMs,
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
    if (postId.present) {
      map['post_id'] = Variable<String>(postId.value);
    }
    if (floor.present) {
      map['floor'] = Variable<int>(floor.value);
    }
    if (page.present) {
      map['page'] = Variable<int>(page.value);
    }
    if (boardId.present) {
      map['board_id'] = Variable<String>(boardId.value);
    }
    if (boardName.present) {
      map['board_name'] = Variable<String>(boardName.value);
    }
    if (threadTitle.present) {
      map['thread_title'] = Variable<String>(threadTitle.value);
    }
    if (authorId.present) {
      map['author_id'] = Variable<String>(authorId.value);
    }
    if (authorName.present) {
      map['author_name'] = Variable<String>(authorName.value);
    }
    if (isOp.present) {
      map['is_op'] = Variable<bool>(isOp.value);
    }
    if (postedAtMs.present) {
      map['posted_at_ms'] = Variable<int>(postedAtMs.value);
    }
    if (savedAtMs.present) {
      map['saved_at_ms'] = Variable<int>(savedAtMs.value);
    }
    if (updatedAtMs.present) {
      map['updated_at_ms'] = Variable<int>(updatedAtMs.value);
    }
    if (contentJson.present) {
      map['content_json'] = Variable<String>(contentJson.value);
    }
    if (rawHtml.present) {
      map['raw_html'] = Variable<String>(rawHtml.value);
    }
    if (parserVersion.present) {
      map['parser_version'] = Variable<int>(parserVersion.value);
    }
    if (contentHash.present) {
      map['content_hash'] = Variable<String>(contentHash.value);
    }
    if (plainText.present) {
      map['plain_text'] = Variable<String>(plainText.value);
    }
    if (noteText.present) {
      map['note_text'] = Variable<String>(noteText.value);
    }
    if (explicitBookmark.present) {
      map['explicit_bookmark'] = Variable<bool>(explicitBookmark.value);
    }
    if (imageCount.present) {
      map['image_count'] = Variable<int>(imageCount.value);
    }
    if (coverImageUrl.present) {
      map['cover_image_url'] = Variable<String>(coverImageUrl.value);
    }
    if (clientTag.present) {
      map['client_tag'] = Variable<String>(clientTag.value);
    }
    if (liveStatus.present) {
      map['live_status'] = Variable<String>(liveStatus.value);
    }
    if (liveCheckedAtMs.present) {
      map['live_checked_at_ms'] = Variable<int>(liveCheckedAtMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalPostNoteTableCompanion(')
          ..write('siteId: $siteId, ')
          ..write('threadId: $threadId, ')
          ..write('postId: $postId, ')
          ..write('floor: $floor, ')
          ..write('page: $page, ')
          ..write('boardId: $boardId, ')
          ..write('boardName: $boardName, ')
          ..write('threadTitle: $threadTitle, ')
          ..write('authorId: $authorId, ')
          ..write('authorName: $authorName, ')
          ..write('isOp: $isOp, ')
          ..write('postedAtMs: $postedAtMs, ')
          ..write('savedAtMs: $savedAtMs, ')
          ..write('updatedAtMs: $updatedAtMs, ')
          ..write('contentJson: $contentJson, ')
          ..write('rawHtml: $rawHtml, ')
          ..write('parserVersion: $parserVersion, ')
          ..write('contentHash: $contentHash, ')
          ..write('plainText: $plainText, ')
          ..write('noteText: $noteText, ')
          ..write('explicitBookmark: $explicitBookmark, ')
          ..write('imageCount: $imageCount, ')
          ..write('coverImageUrl: $coverImageUrl, ')
          ..write('clientTag: $clientTag, ')
          ..write('liveStatus: $liveStatus, ')
          ..write('liveCheckedAtMs: $liveCheckedAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LocalPostHighlightTableTable extends LocalPostHighlightTable
    with TableInfo<$LocalPostHighlightTableTable, LocalPostHighlightRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalPostHighlightTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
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
  static const VerificationMeta _postIdMeta = const VerificationMeta('postId');
  @override
  late final GeneratedColumn<String> postId = GeneratedColumn<String>(
    'post_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _colorMeta = const VerificationMeta('color');
  @override
  late final GeneratedColumn<String> color = GeneratedColumn<String>(
    'color',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _blockIndexMeta = const VerificationMeta(
    'blockIndex',
  );
  @override
  late final GeneratedColumn<int> blockIndex = GeneratedColumn<int>(
    'block_index',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _startOffsetMeta = const VerificationMeta(
    'startOffset',
  );
  @override
  late final GeneratedColumn<int> startOffset = GeneratedColumn<int>(
    'start_offset',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _endOffsetMeta = const VerificationMeta(
    'endOffset',
  );
  @override
  late final GeneratedColumn<int> endOffset = GeneratedColumn<int>(
    'end_offset',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _exactTextMeta = const VerificationMeta(
    'exactText',
  );
  @override
  late final GeneratedColumn<String> exactText = GeneratedColumn<String>(
    'exact_text',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _prefixMeta = const VerificationMeta('prefix');
  @override
  late final GeneratedColumn<String> prefix = GeneratedColumn<String>(
    'prefix',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _suffixMeta = const VerificationMeta('suffix');
  @override
  late final GeneratedColumn<String> suffix = GeneratedColumn<String>(
    'suffix',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _noteTextMeta = const VerificationMeta(
    'noteText',
  );
  @override
  late final GeneratedColumn<String> noteText = GeneratedColumn<String>(
    'note_text',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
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
  static const VerificationMeta _updatedAtMsMeta = const VerificationMeta(
    'updatedAtMs',
  );
  @override
  late final GeneratedColumn<int> updatedAtMs = GeneratedColumn<int>(
    'updated_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    siteId,
    threadId,
    postId,
    color,
    blockIndex,
    startOffset,
    endOffset,
    exactText,
    prefix,
    suffix,
    noteText,
    createdAtMs,
    updatedAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_post_highlight';
  @override
  VerificationContext validateIntegrity(
    Insertable<LocalPostHighlightRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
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
    if (data.containsKey('post_id')) {
      context.handle(
        _postIdMeta,
        postId.isAcceptableOrUnknown(data['post_id']!, _postIdMeta),
      );
    } else if (isInserting) {
      context.missing(_postIdMeta);
    }
    if (data.containsKey('color')) {
      context.handle(
        _colorMeta,
        color.isAcceptableOrUnknown(data['color']!, _colorMeta),
      );
    } else if (isInserting) {
      context.missing(_colorMeta);
    }
    if (data.containsKey('block_index')) {
      context.handle(
        _blockIndexMeta,
        blockIndex.isAcceptableOrUnknown(data['block_index']!, _blockIndexMeta),
      );
    } else if (isInserting) {
      context.missing(_blockIndexMeta);
    }
    if (data.containsKey('start_offset')) {
      context.handle(
        _startOffsetMeta,
        startOffset.isAcceptableOrUnknown(
          data['start_offset']!,
          _startOffsetMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_startOffsetMeta);
    }
    if (data.containsKey('end_offset')) {
      context.handle(
        _endOffsetMeta,
        endOffset.isAcceptableOrUnknown(data['end_offset']!, _endOffsetMeta),
      );
    } else if (isInserting) {
      context.missing(_endOffsetMeta);
    }
    if (data.containsKey('exact_text')) {
      context.handle(
        _exactTextMeta,
        exactText.isAcceptableOrUnknown(data['exact_text']!, _exactTextMeta),
      );
    } else if (isInserting) {
      context.missing(_exactTextMeta);
    }
    if (data.containsKey('prefix')) {
      context.handle(
        _prefixMeta,
        prefix.isAcceptableOrUnknown(data['prefix']!, _prefixMeta),
      );
    }
    if (data.containsKey('suffix')) {
      context.handle(
        _suffixMeta,
        suffix.isAcceptableOrUnknown(data['suffix']!, _suffixMeta),
      );
    }
    if (data.containsKey('note_text')) {
      context.handle(
        _noteTextMeta,
        noteText.isAcceptableOrUnknown(data['note_text']!, _noteTextMeta),
      );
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
    if (data.containsKey('updated_at_ms')) {
      context.handle(
        _updatedAtMsMeta,
        updatedAtMs.isAcceptableOrUnknown(
          data['updated_at_ms']!,
          _updatedAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  LocalPostHighlightRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalPostHighlightRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      siteId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}site_id'],
      )!,
      threadId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}thread_id'],
      )!,
      postId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}post_id'],
      )!,
      color: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}color'],
      )!,
      blockIndex: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}block_index'],
      )!,
      startOffset: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}start_offset'],
      )!,
      endOffset: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}end_offset'],
      )!,
      exactText: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}exact_text'],
      )!,
      prefix: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}prefix'],
      )!,
      suffix: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}suffix'],
      )!,
      noteText: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}note_text'],
      )!,
      createdAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at_ms'],
      )!,
      updatedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at_ms'],
      )!,
    );
  }

  @override
  $LocalPostHighlightTableTable createAlias(String alias) {
    return $LocalPostHighlightTableTable(attachedDatabase, alias);
  }
}

class LocalPostHighlightRow extends DataClass
    implements Insertable<LocalPostHighlightRow> {
  final String id;
  final String siteId;
  final String threadId;
  final String postId;
  final String color;
  final int blockIndex;
  final int startOffset;
  final int endOffset;
  final String exactText;
  final String prefix;
  final String suffix;
  final String noteText;
  final int createdAtMs;
  final int updatedAtMs;
  const LocalPostHighlightRow({
    required this.id,
    required this.siteId,
    required this.threadId,
    required this.postId,
    required this.color,
    required this.blockIndex,
    required this.startOffset,
    required this.endOffset,
    required this.exactText,
    required this.prefix,
    required this.suffix,
    required this.noteText,
    required this.createdAtMs,
    required this.updatedAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['site_id'] = Variable<String>(siteId);
    map['thread_id'] = Variable<String>(threadId);
    map['post_id'] = Variable<String>(postId);
    map['color'] = Variable<String>(color);
    map['block_index'] = Variable<int>(blockIndex);
    map['start_offset'] = Variable<int>(startOffset);
    map['end_offset'] = Variable<int>(endOffset);
    map['exact_text'] = Variable<String>(exactText);
    map['prefix'] = Variable<String>(prefix);
    map['suffix'] = Variable<String>(suffix);
    map['note_text'] = Variable<String>(noteText);
    map['created_at_ms'] = Variable<int>(createdAtMs);
    map['updated_at_ms'] = Variable<int>(updatedAtMs);
    return map;
  }

  LocalPostHighlightTableCompanion toCompanion(bool nullToAbsent) {
    return LocalPostHighlightTableCompanion(
      id: Value(id),
      siteId: Value(siteId),
      threadId: Value(threadId),
      postId: Value(postId),
      color: Value(color),
      blockIndex: Value(blockIndex),
      startOffset: Value(startOffset),
      endOffset: Value(endOffset),
      exactText: Value(exactText),
      prefix: Value(prefix),
      suffix: Value(suffix),
      noteText: Value(noteText),
      createdAtMs: Value(createdAtMs),
      updatedAtMs: Value(updatedAtMs),
    );
  }

  factory LocalPostHighlightRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalPostHighlightRow(
      id: serializer.fromJson<String>(json['id']),
      siteId: serializer.fromJson<String>(json['siteId']),
      threadId: serializer.fromJson<String>(json['threadId']),
      postId: serializer.fromJson<String>(json['postId']),
      color: serializer.fromJson<String>(json['color']),
      blockIndex: serializer.fromJson<int>(json['blockIndex']),
      startOffset: serializer.fromJson<int>(json['startOffset']),
      endOffset: serializer.fromJson<int>(json['endOffset']),
      exactText: serializer.fromJson<String>(json['exactText']),
      prefix: serializer.fromJson<String>(json['prefix']),
      suffix: serializer.fromJson<String>(json['suffix']),
      noteText: serializer.fromJson<String>(json['noteText']),
      createdAtMs: serializer.fromJson<int>(json['createdAtMs']),
      updatedAtMs: serializer.fromJson<int>(json['updatedAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'siteId': serializer.toJson<String>(siteId),
      'threadId': serializer.toJson<String>(threadId),
      'postId': serializer.toJson<String>(postId),
      'color': serializer.toJson<String>(color),
      'blockIndex': serializer.toJson<int>(blockIndex),
      'startOffset': serializer.toJson<int>(startOffset),
      'endOffset': serializer.toJson<int>(endOffset),
      'exactText': serializer.toJson<String>(exactText),
      'prefix': serializer.toJson<String>(prefix),
      'suffix': serializer.toJson<String>(suffix),
      'noteText': serializer.toJson<String>(noteText),
      'createdAtMs': serializer.toJson<int>(createdAtMs),
      'updatedAtMs': serializer.toJson<int>(updatedAtMs),
    };
  }

  LocalPostHighlightRow copyWith({
    String? id,
    String? siteId,
    String? threadId,
    String? postId,
    String? color,
    int? blockIndex,
    int? startOffset,
    int? endOffset,
    String? exactText,
    String? prefix,
    String? suffix,
    String? noteText,
    int? createdAtMs,
    int? updatedAtMs,
  }) => LocalPostHighlightRow(
    id: id ?? this.id,
    siteId: siteId ?? this.siteId,
    threadId: threadId ?? this.threadId,
    postId: postId ?? this.postId,
    color: color ?? this.color,
    blockIndex: blockIndex ?? this.blockIndex,
    startOffset: startOffset ?? this.startOffset,
    endOffset: endOffset ?? this.endOffset,
    exactText: exactText ?? this.exactText,
    prefix: prefix ?? this.prefix,
    suffix: suffix ?? this.suffix,
    noteText: noteText ?? this.noteText,
    createdAtMs: createdAtMs ?? this.createdAtMs,
    updatedAtMs: updatedAtMs ?? this.updatedAtMs,
  );
  LocalPostHighlightRow copyWithCompanion(
    LocalPostHighlightTableCompanion data,
  ) {
    return LocalPostHighlightRow(
      id: data.id.present ? data.id.value : this.id,
      siteId: data.siteId.present ? data.siteId.value : this.siteId,
      threadId: data.threadId.present ? data.threadId.value : this.threadId,
      postId: data.postId.present ? data.postId.value : this.postId,
      color: data.color.present ? data.color.value : this.color,
      blockIndex: data.blockIndex.present
          ? data.blockIndex.value
          : this.blockIndex,
      startOffset: data.startOffset.present
          ? data.startOffset.value
          : this.startOffset,
      endOffset: data.endOffset.present ? data.endOffset.value : this.endOffset,
      exactText: data.exactText.present ? data.exactText.value : this.exactText,
      prefix: data.prefix.present ? data.prefix.value : this.prefix,
      suffix: data.suffix.present ? data.suffix.value : this.suffix,
      noteText: data.noteText.present ? data.noteText.value : this.noteText,
      createdAtMs: data.createdAtMs.present
          ? data.createdAtMs.value
          : this.createdAtMs,
      updatedAtMs: data.updatedAtMs.present
          ? data.updatedAtMs.value
          : this.updatedAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalPostHighlightRow(')
          ..write('id: $id, ')
          ..write('siteId: $siteId, ')
          ..write('threadId: $threadId, ')
          ..write('postId: $postId, ')
          ..write('color: $color, ')
          ..write('blockIndex: $blockIndex, ')
          ..write('startOffset: $startOffset, ')
          ..write('endOffset: $endOffset, ')
          ..write('exactText: $exactText, ')
          ..write('prefix: $prefix, ')
          ..write('suffix: $suffix, ')
          ..write('noteText: $noteText, ')
          ..write('createdAtMs: $createdAtMs, ')
          ..write('updatedAtMs: $updatedAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    siteId,
    threadId,
    postId,
    color,
    blockIndex,
    startOffset,
    endOffset,
    exactText,
    prefix,
    suffix,
    noteText,
    createdAtMs,
    updatedAtMs,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalPostHighlightRow &&
          other.id == this.id &&
          other.siteId == this.siteId &&
          other.threadId == this.threadId &&
          other.postId == this.postId &&
          other.color == this.color &&
          other.blockIndex == this.blockIndex &&
          other.startOffset == this.startOffset &&
          other.endOffset == this.endOffset &&
          other.exactText == this.exactText &&
          other.prefix == this.prefix &&
          other.suffix == this.suffix &&
          other.noteText == this.noteText &&
          other.createdAtMs == this.createdAtMs &&
          other.updatedAtMs == this.updatedAtMs);
}

class LocalPostHighlightTableCompanion
    extends UpdateCompanion<LocalPostHighlightRow> {
  final Value<String> id;
  final Value<String> siteId;
  final Value<String> threadId;
  final Value<String> postId;
  final Value<String> color;
  final Value<int> blockIndex;
  final Value<int> startOffset;
  final Value<int> endOffset;
  final Value<String> exactText;
  final Value<String> prefix;
  final Value<String> suffix;
  final Value<String> noteText;
  final Value<int> createdAtMs;
  final Value<int> updatedAtMs;
  final Value<int> rowid;
  const LocalPostHighlightTableCompanion({
    this.id = const Value.absent(),
    this.siteId = const Value.absent(),
    this.threadId = const Value.absent(),
    this.postId = const Value.absent(),
    this.color = const Value.absent(),
    this.blockIndex = const Value.absent(),
    this.startOffset = const Value.absent(),
    this.endOffset = const Value.absent(),
    this.exactText = const Value.absent(),
    this.prefix = const Value.absent(),
    this.suffix = const Value.absent(),
    this.noteText = const Value.absent(),
    this.createdAtMs = const Value.absent(),
    this.updatedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalPostHighlightTableCompanion.insert({
    required String id,
    required String siteId,
    required String threadId,
    required String postId,
    required String color,
    required int blockIndex,
    required int startOffset,
    required int endOffset,
    required String exactText,
    this.prefix = const Value.absent(),
    this.suffix = const Value.absent(),
    this.noteText = const Value.absent(),
    required int createdAtMs,
    required int updatedAtMs,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       siteId = Value(siteId),
       threadId = Value(threadId),
       postId = Value(postId),
       color = Value(color),
       blockIndex = Value(blockIndex),
       startOffset = Value(startOffset),
       endOffset = Value(endOffset),
       exactText = Value(exactText),
       createdAtMs = Value(createdAtMs),
       updatedAtMs = Value(updatedAtMs);
  static Insertable<LocalPostHighlightRow> custom({
    Expression<String>? id,
    Expression<String>? siteId,
    Expression<String>? threadId,
    Expression<String>? postId,
    Expression<String>? color,
    Expression<int>? blockIndex,
    Expression<int>? startOffset,
    Expression<int>? endOffset,
    Expression<String>? exactText,
    Expression<String>? prefix,
    Expression<String>? suffix,
    Expression<String>? noteText,
    Expression<int>? createdAtMs,
    Expression<int>? updatedAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (siteId != null) 'site_id': siteId,
      if (threadId != null) 'thread_id': threadId,
      if (postId != null) 'post_id': postId,
      if (color != null) 'color': color,
      if (blockIndex != null) 'block_index': blockIndex,
      if (startOffset != null) 'start_offset': startOffset,
      if (endOffset != null) 'end_offset': endOffset,
      if (exactText != null) 'exact_text': exactText,
      if (prefix != null) 'prefix': prefix,
      if (suffix != null) 'suffix': suffix,
      if (noteText != null) 'note_text': noteText,
      if (createdAtMs != null) 'created_at_ms': createdAtMs,
      if (updatedAtMs != null) 'updated_at_ms': updatedAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalPostHighlightTableCompanion copyWith({
    Value<String>? id,
    Value<String>? siteId,
    Value<String>? threadId,
    Value<String>? postId,
    Value<String>? color,
    Value<int>? blockIndex,
    Value<int>? startOffset,
    Value<int>? endOffset,
    Value<String>? exactText,
    Value<String>? prefix,
    Value<String>? suffix,
    Value<String>? noteText,
    Value<int>? createdAtMs,
    Value<int>? updatedAtMs,
    Value<int>? rowid,
  }) {
    return LocalPostHighlightTableCompanion(
      id: id ?? this.id,
      siteId: siteId ?? this.siteId,
      threadId: threadId ?? this.threadId,
      postId: postId ?? this.postId,
      color: color ?? this.color,
      blockIndex: blockIndex ?? this.blockIndex,
      startOffset: startOffset ?? this.startOffset,
      endOffset: endOffset ?? this.endOffset,
      exactText: exactText ?? this.exactText,
      prefix: prefix ?? this.prefix,
      suffix: suffix ?? this.suffix,
      noteText: noteText ?? this.noteText,
      createdAtMs: createdAtMs ?? this.createdAtMs,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (siteId.present) {
      map['site_id'] = Variable<String>(siteId.value);
    }
    if (threadId.present) {
      map['thread_id'] = Variable<String>(threadId.value);
    }
    if (postId.present) {
      map['post_id'] = Variable<String>(postId.value);
    }
    if (color.present) {
      map['color'] = Variable<String>(color.value);
    }
    if (blockIndex.present) {
      map['block_index'] = Variable<int>(blockIndex.value);
    }
    if (startOffset.present) {
      map['start_offset'] = Variable<int>(startOffset.value);
    }
    if (endOffset.present) {
      map['end_offset'] = Variable<int>(endOffset.value);
    }
    if (exactText.present) {
      map['exact_text'] = Variable<String>(exactText.value);
    }
    if (prefix.present) {
      map['prefix'] = Variable<String>(prefix.value);
    }
    if (suffix.present) {
      map['suffix'] = Variable<String>(suffix.value);
    }
    if (noteText.present) {
      map['note_text'] = Variable<String>(noteText.value);
    }
    if (createdAtMs.present) {
      map['created_at_ms'] = Variable<int>(createdAtMs.value);
    }
    if (updatedAtMs.present) {
      map['updated_at_ms'] = Variable<int>(updatedAtMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalPostHighlightTableCompanion(')
          ..write('id: $id, ')
          ..write('siteId: $siteId, ')
          ..write('threadId: $threadId, ')
          ..write('postId: $postId, ')
          ..write('color: $color, ')
          ..write('blockIndex: $blockIndex, ')
          ..write('startOffset: $startOffset, ')
          ..write('endOffset: $endOffset, ')
          ..write('exactText: $exactText, ')
          ..write('prefix: $prefix, ')
          ..write('suffix: $suffix, ')
          ..write('noteText: $noteText, ')
          ..write('createdAtMs: $createdAtMs, ')
          ..write('updatedAtMs: $updatedAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ComposeDraftTableTable extends ComposeDraftTable
    with TableInfo<$ComposeDraftTableTable, ComposeDraftRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ComposeDraftTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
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
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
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
  static const VerificationMeta _boardNameMeta = const VerificationMeta(
    'boardName',
  );
  @override
  late final GeneratedColumn<String> boardName = GeneratedColumn<String>(
    'board_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _threadIdMeta = const VerificationMeta(
    'threadId',
  );
  @override
  late final GeneratedColumn<String> threadId = GeneratedColumn<String>(
    'thread_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _threadTitleMeta = const VerificationMeta(
    'threadTitle',
  );
  @override
  late final GeneratedColumn<String> threadTitle = GeneratedColumn<String>(
    'thread_title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _typeIdMeta = const VerificationMeta('typeId');
  @override
  late final GeneratedColumn<String> typeId = GeneratedColumn<String>(
    'type_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _subjectMeta = const VerificationMeta(
    'subject',
  );
  @override
  late final GeneratedColumn<String> subject = GeneratedColumn<String>(
    'subject',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _markdownBodyMeta = const VerificationMeta(
    'markdownBody',
  );
  @override
  late final GeneratedColumn<String> markdownBody = GeneratedColumn<String>(
    'markdown_body',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _targetPostIdMeta = const VerificationMeta(
    'targetPostId',
  );
  @override
  late final GeneratedColumn<String> targetPostId = GeneratedColumn<String>(
    'target_post_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _targetFloorMeta = const VerificationMeta(
    'targetFloor',
  );
  @override
  late final GeneratedColumn<int> targetFloor = GeneratedColumn<int>(
    'target_floor',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _targetAuthorMeta = const VerificationMeta(
    'targetAuthor',
  );
  @override
  late final GeneratedColumn<String> targetAuthor = GeneratedColumn<String>(
    'target_author',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _targetTimeTextMeta = const VerificationMeta(
    'targetTimeText',
  );
  @override
  late final GeneratedColumn<String> targetTimeText = GeneratedColumn<String>(
    'target_time_text',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _targetExcerptMeta = const VerificationMeta(
    'targetExcerpt',
  );
  @override
  late final GeneratedColumn<String> targetExcerpt = GeneratedColumn<String>(
    'target_excerpt',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _targetModeMeta = const VerificationMeta(
    'targetMode',
  );
  @override
  late final GeneratedColumn<String> targetMode = GeneratedColumn<String>(
    'target_mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('reply'),
  );
  static const VerificationMeta _attachmentsJsonMeta = const VerificationMeta(
    'attachmentsJson',
  );
  @override
  late final GeneratedColumn<String> attachmentsJson = GeneratedColumn<String>(
    'attachments_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('[]'),
  );
  static const VerificationMeta _optionsJsonMeta = const VerificationMeta(
    'optionsJson',
  );
  @override
  late final GeneratedColumn<String> optionsJson = GeneratedColumn<String>(
    'options_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('{}'),
  );
  static const VerificationMeta _updatedAtMsMeta = const VerificationMeta(
    'updatedAtMs',
  );
  @override
  late final GeneratedColumn<int> updatedAtMs = GeneratedColumn<int>(
    'updated_at_ms',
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
    id,
    siteId,
    kind,
    boardId,
    boardName,
    threadId,
    threadTitle,
    typeId,
    subject,
    markdownBody,
    targetPostId,
    targetFloor,
    targetAuthor,
    targetTimeText,
    targetExcerpt,
    targetMode,
    attachmentsJson,
    optionsJson,
    updatedAtMs,
    createdAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'compose_draft';
  @override
  VerificationContext validateIntegrity(
    Insertable<ComposeDraftRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('site_id')) {
      context.handle(
        _siteIdMeta,
        siteId.isAcceptableOrUnknown(data['site_id']!, _siteIdMeta),
      );
    } else if (isInserting) {
      context.missing(_siteIdMeta);
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('board_id')) {
      context.handle(
        _boardIdMeta,
        boardId.isAcceptableOrUnknown(data['board_id']!, _boardIdMeta),
      );
    } else if (isInserting) {
      context.missing(_boardIdMeta);
    }
    if (data.containsKey('board_name')) {
      context.handle(
        _boardNameMeta,
        boardName.isAcceptableOrUnknown(data['board_name']!, _boardNameMeta),
      );
    }
    if (data.containsKey('thread_id')) {
      context.handle(
        _threadIdMeta,
        threadId.isAcceptableOrUnknown(data['thread_id']!, _threadIdMeta),
      );
    }
    if (data.containsKey('thread_title')) {
      context.handle(
        _threadTitleMeta,
        threadTitle.isAcceptableOrUnknown(
          data['thread_title']!,
          _threadTitleMeta,
        ),
      );
    }
    if (data.containsKey('type_id')) {
      context.handle(
        _typeIdMeta,
        typeId.isAcceptableOrUnknown(data['type_id']!, _typeIdMeta),
      );
    }
    if (data.containsKey('subject')) {
      context.handle(
        _subjectMeta,
        subject.isAcceptableOrUnknown(data['subject']!, _subjectMeta),
      );
    }
    if (data.containsKey('markdown_body')) {
      context.handle(
        _markdownBodyMeta,
        markdownBody.isAcceptableOrUnknown(
          data['markdown_body']!,
          _markdownBodyMeta,
        ),
      );
    }
    if (data.containsKey('target_post_id')) {
      context.handle(
        _targetPostIdMeta,
        targetPostId.isAcceptableOrUnknown(
          data['target_post_id']!,
          _targetPostIdMeta,
        ),
      );
    }
    if (data.containsKey('target_floor')) {
      context.handle(
        _targetFloorMeta,
        targetFloor.isAcceptableOrUnknown(
          data['target_floor']!,
          _targetFloorMeta,
        ),
      );
    }
    if (data.containsKey('target_author')) {
      context.handle(
        _targetAuthorMeta,
        targetAuthor.isAcceptableOrUnknown(
          data['target_author']!,
          _targetAuthorMeta,
        ),
      );
    }
    if (data.containsKey('target_time_text')) {
      context.handle(
        _targetTimeTextMeta,
        targetTimeText.isAcceptableOrUnknown(
          data['target_time_text']!,
          _targetTimeTextMeta,
        ),
      );
    }
    if (data.containsKey('target_excerpt')) {
      context.handle(
        _targetExcerptMeta,
        targetExcerpt.isAcceptableOrUnknown(
          data['target_excerpt']!,
          _targetExcerptMeta,
        ),
      );
    }
    if (data.containsKey('target_mode')) {
      context.handle(
        _targetModeMeta,
        targetMode.isAcceptableOrUnknown(data['target_mode']!, _targetModeMeta),
      );
    }
    if (data.containsKey('attachments_json')) {
      context.handle(
        _attachmentsJsonMeta,
        attachmentsJson.isAcceptableOrUnknown(
          data['attachments_json']!,
          _attachmentsJsonMeta,
        ),
      );
    }
    if (data.containsKey('options_json')) {
      context.handle(
        _optionsJsonMeta,
        optionsJson.isAcceptableOrUnknown(
          data['options_json']!,
          _optionsJsonMeta,
        ),
      );
    }
    if (data.containsKey('updated_at_ms')) {
      context.handle(
        _updatedAtMsMeta,
        updatedAtMs.isAcceptableOrUnknown(
          data['updated_at_ms']!,
          _updatedAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMsMeta);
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
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ComposeDraftRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ComposeDraftRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      siteId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}site_id'],
      )!,
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      boardId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}board_id'],
      )!,
      boardName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}board_name'],
      )!,
      threadId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}thread_id'],
      ),
      threadTitle: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}thread_title'],
      )!,
      typeId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}type_id'],
      ),
      subject: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}subject'],
      )!,
      markdownBody: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}markdown_body'],
      )!,
      targetPostId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}target_post_id'],
      ),
      targetFloor: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}target_floor'],
      ),
      targetAuthor: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}target_author'],
      ),
      targetTimeText: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}target_time_text'],
      ),
      targetExcerpt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}target_excerpt'],
      )!,
      targetMode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}target_mode'],
      )!,
      attachmentsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}attachments_json'],
      )!,
      optionsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}options_json'],
      )!,
      updatedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at_ms'],
      )!,
      createdAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at_ms'],
      )!,
    );
  }

  @override
  $ComposeDraftTableTable createAlias(String alias) {
    return $ComposeDraftTableTable(attachedDatabase, alias);
  }
}

class ComposeDraftRow extends DataClass implements Insertable<ComposeDraftRow> {
  final String id;
  final String siteId;
  final String kind;
  final String boardId;
  final String boardName;
  final String? threadId;
  final String threadTitle;
  final String? typeId;
  final String subject;
  final String markdownBody;
  final String? targetPostId;
  final int? targetFloor;
  final String? targetAuthor;
  final String? targetTimeText;
  final String targetExcerpt;
  final String targetMode;
  final String attachmentsJson;
  final String optionsJson;
  final int updatedAtMs;
  final int createdAtMs;
  const ComposeDraftRow({
    required this.id,
    required this.siteId,
    required this.kind,
    required this.boardId,
    required this.boardName,
    this.threadId,
    required this.threadTitle,
    this.typeId,
    required this.subject,
    required this.markdownBody,
    this.targetPostId,
    this.targetFloor,
    this.targetAuthor,
    this.targetTimeText,
    required this.targetExcerpt,
    required this.targetMode,
    required this.attachmentsJson,
    required this.optionsJson,
    required this.updatedAtMs,
    required this.createdAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['site_id'] = Variable<String>(siteId);
    map['kind'] = Variable<String>(kind);
    map['board_id'] = Variable<String>(boardId);
    map['board_name'] = Variable<String>(boardName);
    if (!nullToAbsent || threadId != null) {
      map['thread_id'] = Variable<String>(threadId);
    }
    map['thread_title'] = Variable<String>(threadTitle);
    if (!nullToAbsent || typeId != null) {
      map['type_id'] = Variable<String>(typeId);
    }
    map['subject'] = Variable<String>(subject);
    map['markdown_body'] = Variable<String>(markdownBody);
    if (!nullToAbsent || targetPostId != null) {
      map['target_post_id'] = Variable<String>(targetPostId);
    }
    if (!nullToAbsent || targetFloor != null) {
      map['target_floor'] = Variable<int>(targetFloor);
    }
    if (!nullToAbsent || targetAuthor != null) {
      map['target_author'] = Variable<String>(targetAuthor);
    }
    if (!nullToAbsent || targetTimeText != null) {
      map['target_time_text'] = Variable<String>(targetTimeText);
    }
    map['target_excerpt'] = Variable<String>(targetExcerpt);
    map['target_mode'] = Variable<String>(targetMode);
    map['attachments_json'] = Variable<String>(attachmentsJson);
    map['options_json'] = Variable<String>(optionsJson);
    map['updated_at_ms'] = Variable<int>(updatedAtMs);
    map['created_at_ms'] = Variable<int>(createdAtMs);
    return map;
  }

  ComposeDraftTableCompanion toCompanion(bool nullToAbsent) {
    return ComposeDraftTableCompanion(
      id: Value(id),
      siteId: Value(siteId),
      kind: Value(kind),
      boardId: Value(boardId),
      boardName: Value(boardName),
      threadId: threadId == null && nullToAbsent
          ? const Value.absent()
          : Value(threadId),
      threadTitle: Value(threadTitle),
      typeId: typeId == null && nullToAbsent
          ? const Value.absent()
          : Value(typeId),
      subject: Value(subject),
      markdownBody: Value(markdownBody),
      targetPostId: targetPostId == null && nullToAbsent
          ? const Value.absent()
          : Value(targetPostId),
      targetFloor: targetFloor == null && nullToAbsent
          ? const Value.absent()
          : Value(targetFloor),
      targetAuthor: targetAuthor == null && nullToAbsent
          ? const Value.absent()
          : Value(targetAuthor),
      targetTimeText: targetTimeText == null && nullToAbsent
          ? const Value.absent()
          : Value(targetTimeText),
      targetExcerpt: Value(targetExcerpt),
      targetMode: Value(targetMode),
      attachmentsJson: Value(attachmentsJson),
      optionsJson: Value(optionsJson),
      updatedAtMs: Value(updatedAtMs),
      createdAtMs: Value(createdAtMs),
    );
  }

  factory ComposeDraftRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ComposeDraftRow(
      id: serializer.fromJson<String>(json['id']),
      siteId: serializer.fromJson<String>(json['siteId']),
      kind: serializer.fromJson<String>(json['kind']),
      boardId: serializer.fromJson<String>(json['boardId']),
      boardName: serializer.fromJson<String>(json['boardName']),
      threadId: serializer.fromJson<String?>(json['threadId']),
      threadTitle: serializer.fromJson<String>(json['threadTitle']),
      typeId: serializer.fromJson<String?>(json['typeId']),
      subject: serializer.fromJson<String>(json['subject']),
      markdownBody: serializer.fromJson<String>(json['markdownBody']),
      targetPostId: serializer.fromJson<String?>(json['targetPostId']),
      targetFloor: serializer.fromJson<int?>(json['targetFloor']),
      targetAuthor: serializer.fromJson<String?>(json['targetAuthor']),
      targetTimeText: serializer.fromJson<String?>(json['targetTimeText']),
      targetExcerpt: serializer.fromJson<String>(json['targetExcerpt']),
      targetMode: serializer.fromJson<String>(json['targetMode']),
      attachmentsJson: serializer.fromJson<String>(json['attachmentsJson']),
      optionsJson: serializer.fromJson<String>(json['optionsJson']),
      updatedAtMs: serializer.fromJson<int>(json['updatedAtMs']),
      createdAtMs: serializer.fromJson<int>(json['createdAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'siteId': serializer.toJson<String>(siteId),
      'kind': serializer.toJson<String>(kind),
      'boardId': serializer.toJson<String>(boardId),
      'boardName': serializer.toJson<String>(boardName),
      'threadId': serializer.toJson<String?>(threadId),
      'threadTitle': serializer.toJson<String>(threadTitle),
      'typeId': serializer.toJson<String?>(typeId),
      'subject': serializer.toJson<String>(subject),
      'markdownBody': serializer.toJson<String>(markdownBody),
      'targetPostId': serializer.toJson<String?>(targetPostId),
      'targetFloor': serializer.toJson<int?>(targetFloor),
      'targetAuthor': serializer.toJson<String?>(targetAuthor),
      'targetTimeText': serializer.toJson<String?>(targetTimeText),
      'targetExcerpt': serializer.toJson<String>(targetExcerpt),
      'targetMode': serializer.toJson<String>(targetMode),
      'attachmentsJson': serializer.toJson<String>(attachmentsJson),
      'optionsJson': serializer.toJson<String>(optionsJson),
      'updatedAtMs': serializer.toJson<int>(updatedAtMs),
      'createdAtMs': serializer.toJson<int>(createdAtMs),
    };
  }

  ComposeDraftRow copyWith({
    String? id,
    String? siteId,
    String? kind,
    String? boardId,
    String? boardName,
    Value<String?> threadId = const Value.absent(),
    String? threadTitle,
    Value<String?> typeId = const Value.absent(),
    String? subject,
    String? markdownBody,
    Value<String?> targetPostId = const Value.absent(),
    Value<int?> targetFloor = const Value.absent(),
    Value<String?> targetAuthor = const Value.absent(),
    Value<String?> targetTimeText = const Value.absent(),
    String? targetExcerpt,
    String? targetMode,
    String? attachmentsJson,
    String? optionsJson,
    int? updatedAtMs,
    int? createdAtMs,
  }) => ComposeDraftRow(
    id: id ?? this.id,
    siteId: siteId ?? this.siteId,
    kind: kind ?? this.kind,
    boardId: boardId ?? this.boardId,
    boardName: boardName ?? this.boardName,
    threadId: threadId.present ? threadId.value : this.threadId,
    threadTitle: threadTitle ?? this.threadTitle,
    typeId: typeId.present ? typeId.value : this.typeId,
    subject: subject ?? this.subject,
    markdownBody: markdownBody ?? this.markdownBody,
    targetPostId: targetPostId.present ? targetPostId.value : this.targetPostId,
    targetFloor: targetFloor.present ? targetFloor.value : this.targetFloor,
    targetAuthor: targetAuthor.present ? targetAuthor.value : this.targetAuthor,
    targetTimeText: targetTimeText.present
        ? targetTimeText.value
        : this.targetTimeText,
    targetExcerpt: targetExcerpt ?? this.targetExcerpt,
    targetMode: targetMode ?? this.targetMode,
    attachmentsJson: attachmentsJson ?? this.attachmentsJson,
    optionsJson: optionsJson ?? this.optionsJson,
    updatedAtMs: updatedAtMs ?? this.updatedAtMs,
    createdAtMs: createdAtMs ?? this.createdAtMs,
  );
  ComposeDraftRow copyWithCompanion(ComposeDraftTableCompanion data) {
    return ComposeDraftRow(
      id: data.id.present ? data.id.value : this.id,
      siteId: data.siteId.present ? data.siteId.value : this.siteId,
      kind: data.kind.present ? data.kind.value : this.kind,
      boardId: data.boardId.present ? data.boardId.value : this.boardId,
      boardName: data.boardName.present ? data.boardName.value : this.boardName,
      threadId: data.threadId.present ? data.threadId.value : this.threadId,
      threadTitle: data.threadTitle.present
          ? data.threadTitle.value
          : this.threadTitle,
      typeId: data.typeId.present ? data.typeId.value : this.typeId,
      subject: data.subject.present ? data.subject.value : this.subject,
      markdownBody: data.markdownBody.present
          ? data.markdownBody.value
          : this.markdownBody,
      targetPostId: data.targetPostId.present
          ? data.targetPostId.value
          : this.targetPostId,
      targetFloor: data.targetFloor.present
          ? data.targetFloor.value
          : this.targetFloor,
      targetAuthor: data.targetAuthor.present
          ? data.targetAuthor.value
          : this.targetAuthor,
      targetTimeText: data.targetTimeText.present
          ? data.targetTimeText.value
          : this.targetTimeText,
      targetExcerpt: data.targetExcerpt.present
          ? data.targetExcerpt.value
          : this.targetExcerpt,
      targetMode: data.targetMode.present
          ? data.targetMode.value
          : this.targetMode,
      attachmentsJson: data.attachmentsJson.present
          ? data.attachmentsJson.value
          : this.attachmentsJson,
      optionsJson: data.optionsJson.present
          ? data.optionsJson.value
          : this.optionsJson,
      updatedAtMs: data.updatedAtMs.present
          ? data.updatedAtMs.value
          : this.updatedAtMs,
      createdAtMs: data.createdAtMs.present
          ? data.createdAtMs.value
          : this.createdAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ComposeDraftRow(')
          ..write('id: $id, ')
          ..write('siteId: $siteId, ')
          ..write('kind: $kind, ')
          ..write('boardId: $boardId, ')
          ..write('boardName: $boardName, ')
          ..write('threadId: $threadId, ')
          ..write('threadTitle: $threadTitle, ')
          ..write('typeId: $typeId, ')
          ..write('subject: $subject, ')
          ..write('markdownBody: $markdownBody, ')
          ..write('targetPostId: $targetPostId, ')
          ..write('targetFloor: $targetFloor, ')
          ..write('targetAuthor: $targetAuthor, ')
          ..write('targetTimeText: $targetTimeText, ')
          ..write('targetExcerpt: $targetExcerpt, ')
          ..write('targetMode: $targetMode, ')
          ..write('attachmentsJson: $attachmentsJson, ')
          ..write('optionsJson: $optionsJson, ')
          ..write('updatedAtMs: $updatedAtMs, ')
          ..write('createdAtMs: $createdAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    siteId,
    kind,
    boardId,
    boardName,
    threadId,
    threadTitle,
    typeId,
    subject,
    markdownBody,
    targetPostId,
    targetFloor,
    targetAuthor,
    targetTimeText,
    targetExcerpt,
    targetMode,
    attachmentsJson,
    optionsJson,
    updatedAtMs,
    createdAtMs,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ComposeDraftRow &&
          other.id == this.id &&
          other.siteId == this.siteId &&
          other.kind == this.kind &&
          other.boardId == this.boardId &&
          other.boardName == this.boardName &&
          other.threadId == this.threadId &&
          other.threadTitle == this.threadTitle &&
          other.typeId == this.typeId &&
          other.subject == this.subject &&
          other.markdownBody == this.markdownBody &&
          other.targetPostId == this.targetPostId &&
          other.targetFloor == this.targetFloor &&
          other.targetAuthor == this.targetAuthor &&
          other.targetTimeText == this.targetTimeText &&
          other.targetExcerpt == this.targetExcerpt &&
          other.targetMode == this.targetMode &&
          other.attachmentsJson == this.attachmentsJson &&
          other.optionsJson == this.optionsJson &&
          other.updatedAtMs == this.updatedAtMs &&
          other.createdAtMs == this.createdAtMs);
}

class ComposeDraftTableCompanion extends UpdateCompanion<ComposeDraftRow> {
  final Value<String> id;
  final Value<String> siteId;
  final Value<String> kind;
  final Value<String> boardId;
  final Value<String> boardName;
  final Value<String?> threadId;
  final Value<String> threadTitle;
  final Value<String?> typeId;
  final Value<String> subject;
  final Value<String> markdownBody;
  final Value<String?> targetPostId;
  final Value<int?> targetFloor;
  final Value<String?> targetAuthor;
  final Value<String?> targetTimeText;
  final Value<String> targetExcerpt;
  final Value<String> targetMode;
  final Value<String> attachmentsJson;
  final Value<String> optionsJson;
  final Value<int> updatedAtMs;
  final Value<int> createdAtMs;
  final Value<int> rowid;
  const ComposeDraftTableCompanion({
    this.id = const Value.absent(),
    this.siteId = const Value.absent(),
    this.kind = const Value.absent(),
    this.boardId = const Value.absent(),
    this.boardName = const Value.absent(),
    this.threadId = const Value.absent(),
    this.threadTitle = const Value.absent(),
    this.typeId = const Value.absent(),
    this.subject = const Value.absent(),
    this.markdownBody = const Value.absent(),
    this.targetPostId = const Value.absent(),
    this.targetFloor = const Value.absent(),
    this.targetAuthor = const Value.absent(),
    this.targetTimeText = const Value.absent(),
    this.targetExcerpt = const Value.absent(),
    this.targetMode = const Value.absent(),
    this.attachmentsJson = const Value.absent(),
    this.optionsJson = const Value.absent(),
    this.updatedAtMs = const Value.absent(),
    this.createdAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ComposeDraftTableCompanion.insert({
    required String id,
    required String siteId,
    required String kind,
    required String boardId,
    this.boardName = const Value.absent(),
    this.threadId = const Value.absent(),
    this.threadTitle = const Value.absent(),
    this.typeId = const Value.absent(),
    this.subject = const Value.absent(),
    this.markdownBody = const Value.absent(),
    this.targetPostId = const Value.absent(),
    this.targetFloor = const Value.absent(),
    this.targetAuthor = const Value.absent(),
    this.targetTimeText = const Value.absent(),
    this.targetExcerpt = const Value.absent(),
    this.targetMode = const Value.absent(),
    this.attachmentsJson = const Value.absent(),
    this.optionsJson = const Value.absent(),
    required int updatedAtMs,
    required int createdAtMs,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       siteId = Value(siteId),
       kind = Value(kind),
       boardId = Value(boardId),
       updatedAtMs = Value(updatedAtMs),
       createdAtMs = Value(createdAtMs);
  static Insertable<ComposeDraftRow> custom({
    Expression<String>? id,
    Expression<String>? siteId,
    Expression<String>? kind,
    Expression<String>? boardId,
    Expression<String>? boardName,
    Expression<String>? threadId,
    Expression<String>? threadTitle,
    Expression<String>? typeId,
    Expression<String>? subject,
    Expression<String>? markdownBody,
    Expression<String>? targetPostId,
    Expression<int>? targetFloor,
    Expression<String>? targetAuthor,
    Expression<String>? targetTimeText,
    Expression<String>? targetExcerpt,
    Expression<String>? targetMode,
    Expression<String>? attachmentsJson,
    Expression<String>? optionsJson,
    Expression<int>? updatedAtMs,
    Expression<int>? createdAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (siteId != null) 'site_id': siteId,
      if (kind != null) 'kind': kind,
      if (boardId != null) 'board_id': boardId,
      if (boardName != null) 'board_name': boardName,
      if (threadId != null) 'thread_id': threadId,
      if (threadTitle != null) 'thread_title': threadTitle,
      if (typeId != null) 'type_id': typeId,
      if (subject != null) 'subject': subject,
      if (markdownBody != null) 'markdown_body': markdownBody,
      if (targetPostId != null) 'target_post_id': targetPostId,
      if (targetFloor != null) 'target_floor': targetFloor,
      if (targetAuthor != null) 'target_author': targetAuthor,
      if (targetTimeText != null) 'target_time_text': targetTimeText,
      if (targetExcerpt != null) 'target_excerpt': targetExcerpt,
      if (targetMode != null) 'target_mode': targetMode,
      if (attachmentsJson != null) 'attachments_json': attachmentsJson,
      if (optionsJson != null) 'options_json': optionsJson,
      if (updatedAtMs != null) 'updated_at_ms': updatedAtMs,
      if (createdAtMs != null) 'created_at_ms': createdAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ComposeDraftTableCompanion copyWith({
    Value<String>? id,
    Value<String>? siteId,
    Value<String>? kind,
    Value<String>? boardId,
    Value<String>? boardName,
    Value<String?>? threadId,
    Value<String>? threadTitle,
    Value<String?>? typeId,
    Value<String>? subject,
    Value<String>? markdownBody,
    Value<String?>? targetPostId,
    Value<int?>? targetFloor,
    Value<String?>? targetAuthor,
    Value<String?>? targetTimeText,
    Value<String>? targetExcerpt,
    Value<String>? targetMode,
    Value<String>? attachmentsJson,
    Value<String>? optionsJson,
    Value<int>? updatedAtMs,
    Value<int>? createdAtMs,
    Value<int>? rowid,
  }) {
    return ComposeDraftTableCompanion(
      id: id ?? this.id,
      siteId: siteId ?? this.siteId,
      kind: kind ?? this.kind,
      boardId: boardId ?? this.boardId,
      boardName: boardName ?? this.boardName,
      threadId: threadId ?? this.threadId,
      threadTitle: threadTitle ?? this.threadTitle,
      typeId: typeId ?? this.typeId,
      subject: subject ?? this.subject,
      markdownBody: markdownBody ?? this.markdownBody,
      targetPostId: targetPostId ?? this.targetPostId,
      targetFloor: targetFloor ?? this.targetFloor,
      targetAuthor: targetAuthor ?? this.targetAuthor,
      targetTimeText: targetTimeText ?? this.targetTimeText,
      targetExcerpt: targetExcerpt ?? this.targetExcerpt,
      targetMode: targetMode ?? this.targetMode,
      attachmentsJson: attachmentsJson ?? this.attachmentsJson,
      optionsJson: optionsJson ?? this.optionsJson,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      createdAtMs: createdAtMs ?? this.createdAtMs,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (siteId.present) {
      map['site_id'] = Variable<String>(siteId.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (boardId.present) {
      map['board_id'] = Variable<String>(boardId.value);
    }
    if (boardName.present) {
      map['board_name'] = Variable<String>(boardName.value);
    }
    if (threadId.present) {
      map['thread_id'] = Variable<String>(threadId.value);
    }
    if (threadTitle.present) {
      map['thread_title'] = Variable<String>(threadTitle.value);
    }
    if (typeId.present) {
      map['type_id'] = Variable<String>(typeId.value);
    }
    if (subject.present) {
      map['subject'] = Variable<String>(subject.value);
    }
    if (markdownBody.present) {
      map['markdown_body'] = Variable<String>(markdownBody.value);
    }
    if (targetPostId.present) {
      map['target_post_id'] = Variable<String>(targetPostId.value);
    }
    if (targetFloor.present) {
      map['target_floor'] = Variable<int>(targetFloor.value);
    }
    if (targetAuthor.present) {
      map['target_author'] = Variable<String>(targetAuthor.value);
    }
    if (targetTimeText.present) {
      map['target_time_text'] = Variable<String>(targetTimeText.value);
    }
    if (targetExcerpt.present) {
      map['target_excerpt'] = Variable<String>(targetExcerpt.value);
    }
    if (targetMode.present) {
      map['target_mode'] = Variable<String>(targetMode.value);
    }
    if (attachmentsJson.present) {
      map['attachments_json'] = Variable<String>(attachmentsJson.value);
    }
    if (optionsJson.present) {
      map['options_json'] = Variable<String>(optionsJson.value);
    }
    if (updatedAtMs.present) {
      map['updated_at_ms'] = Variable<int>(updatedAtMs.value);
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
    return (StringBuffer('ComposeDraftTableCompanion(')
          ..write('id: $id, ')
          ..write('siteId: $siteId, ')
          ..write('kind: $kind, ')
          ..write('boardId: $boardId, ')
          ..write('boardName: $boardName, ')
          ..write('threadId: $threadId, ')
          ..write('threadTitle: $threadTitle, ')
          ..write('typeId: $typeId, ')
          ..write('subject: $subject, ')
          ..write('markdownBody: $markdownBody, ')
          ..write('targetPostId: $targetPostId, ')
          ..write('targetFloor: $targetFloor, ')
          ..write('targetAuthor: $targetAuthor, ')
          ..write('targetTimeText: $targetTimeText, ')
          ..write('targetExcerpt: $targetExcerpt, ')
          ..write('targetMode: $targetMode, ')
          ..write('attachmentsJson: $attachmentsJson, ')
          ..write('optionsJson: $optionsJson, ')
          ..write('updatedAtMs: $updatedAtMs, ')
          ..write('createdAtMs: $createdAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $MyThreadMirrorTableTable extends MyThreadMirrorTable
    with TableInfo<$MyThreadMirrorTableTable, MyThreadMirrorRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $MyThreadMirrorTableTable(this.attachedDatabase, [this._alias]);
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
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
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
  static const VerificationMeta _boardNameMeta = const VerificationMeta(
    'boardName',
  );
  @override
  late final GeneratedColumn<String> boardName = GeneratedColumn<String>(
    'board_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('common'),
  );
  static const VerificationMeta _statusLabelMeta = const VerificationMeta(
    'statusLabel',
  );
  @override
  late final GeneratedColumn<String> statusLabel = GeneratedColumn<String>(
    'status_label',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('正常'),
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
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _lastPostAtMsMeta = const VerificationMeta(
    'lastPostAtMs',
  );
  @override
  late final GeneratedColumn<int> lastPostAtMs = GeneratedColumn<int>(
    'last_post_at_ms',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _isLockedMeta = const VerificationMeta(
    'isLocked',
  );
  @override
  late final GeneratedColumn<bool> isLocked = GeneratedColumn<bool>(
    'is_locked',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_locked" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _pageOrderMeta = const VerificationMeta(
    'pageOrder',
  );
  @override
  late final GeneratedColumn<int> pageOrder = GeneratedColumn<int>(
    'page_order',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _syncedAtMsMeta = const VerificationMeta(
    'syncedAtMs',
  );
  @override
  late final GeneratedColumn<int> syncedAtMs = GeneratedColumn<int>(
    'synced_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    siteId,
    threadId,
    title,
    boardId,
    boardName,
    status,
    statusLabel,
    lastPosterName,
    lastPostAtMs,
    isLocked,
    pageOrder,
    syncedAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'my_thread_mirror';
  @override
  VerificationContext validateIntegrity(
    Insertable<MyThreadMirrorRow> instance, {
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
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('board_id')) {
      context.handle(
        _boardIdMeta,
        boardId.isAcceptableOrUnknown(data['board_id']!, _boardIdMeta),
      );
    } else if (isInserting) {
      context.missing(_boardIdMeta);
    }
    if (data.containsKey('board_name')) {
      context.handle(
        _boardNameMeta,
        boardName.isAcceptableOrUnknown(data['board_name']!, _boardNameMeta),
      );
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    }
    if (data.containsKey('status_label')) {
      context.handle(
        _statusLabelMeta,
        statusLabel.isAcceptableOrUnknown(
          data['status_label']!,
          _statusLabelMeta,
        ),
      );
    }
    if (data.containsKey('last_poster_name')) {
      context.handle(
        _lastPosterNameMeta,
        lastPosterName.isAcceptableOrUnknown(
          data['last_poster_name']!,
          _lastPosterNameMeta,
        ),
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
    }
    if (data.containsKey('is_locked')) {
      context.handle(
        _isLockedMeta,
        isLocked.isAcceptableOrUnknown(data['is_locked']!, _isLockedMeta),
      );
    }
    if (data.containsKey('page_order')) {
      context.handle(
        _pageOrderMeta,
        pageOrder.isAcceptableOrUnknown(data['page_order']!, _pageOrderMeta),
      );
    }
    if (data.containsKey('synced_at_ms')) {
      context.handle(
        _syncedAtMsMeta,
        syncedAtMs.isAcceptableOrUnknown(
          data['synced_at_ms']!,
          _syncedAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_syncedAtMsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {siteId, threadId};
  @override
  MyThreadMirrorRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return MyThreadMirrorRow(
      siteId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}site_id'],
      )!,
      threadId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}thread_id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      boardId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}board_id'],
      )!,
      boardName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}board_name'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      statusLabel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status_label'],
      )!,
      lastPosterName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_poster_name'],
      )!,
      lastPostAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_post_at_ms'],
      ),
      isLocked: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_locked'],
      )!,
      pageOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}page_order'],
      )!,
      syncedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}synced_at_ms'],
      )!,
    );
  }

  @override
  $MyThreadMirrorTableTable createAlias(String alias) {
    return $MyThreadMirrorTableTable(attachedDatabase, alias);
  }
}

class MyThreadMirrorRow extends DataClass
    implements Insertable<MyThreadMirrorRow> {
  final String siteId;
  final String threadId;
  final String title;
  final String boardId;
  final String boardName;
  final String status;
  final String statusLabel;
  final String lastPosterName;
  final int? lastPostAtMs;
  final bool isLocked;
  final int pageOrder;
  final int syncedAtMs;
  const MyThreadMirrorRow({
    required this.siteId,
    required this.threadId,
    required this.title,
    required this.boardId,
    required this.boardName,
    required this.status,
    required this.statusLabel,
    required this.lastPosterName,
    this.lastPostAtMs,
    required this.isLocked,
    required this.pageOrder,
    required this.syncedAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['site_id'] = Variable<String>(siteId);
    map['thread_id'] = Variable<String>(threadId);
    map['title'] = Variable<String>(title);
    map['board_id'] = Variable<String>(boardId);
    map['board_name'] = Variable<String>(boardName);
    map['status'] = Variable<String>(status);
    map['status_label'] = Variable<String>(statusLabel);
    map['last_poster_name'] = Variable<String>(lastPosterName);
    if (!nullToAbsent || lastPostAtMs != null) {
      map['last_post_at_ms'] = Variable<int>(lastPostAtMs);
    }
    map['is_locked'] = Variable<bool>(isLocked);
    map['page_order'] = Variable<int>(pageOrder);
    map['synced_at_ms'] = Variable<int>(syncedAtMs);
    return map;
  }

  MyThreadMirrorTableCompanion toCompanion(bool nullToAbsent) {
    return MyThreadMirrorTableCompanion(
      siteId: Value(siteId),
      threadId: Value(threadId),
      title: Value(title),
      boardId: Value(boardId),
      boardName: Value(boardName),
      status: Value(status),
      statusLabel: Value(statusLabel),
      lastPosterName: Value(lastPosterName),
      lastPostAtMs: lastPostAtMs == null && nullToAbsent
          ? const Value.absent()
          : Value(lastPostAtMs),
      isLocked: Value(isLocked),
      pageOrder: Value(pageOrder),
      syncedAtMs: Value(syncedAtMs),
    );
  }

  factory MyThreadMirrorRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return MyThreadMirrorRow(
      siteId: serializer.fromJson<String>(json['siteId']),
      threadId: serializer.fromJson<String>(json['threadId']),
      title: serializer.fromJson<String>(json['title']),
      boardId: serializer.fromJson<String>(json['boardId']),
      boardName: serializer.fromJson<String>(json['boardName']),
      status: serializer.fromJson<String>(json['status']),
      statusLabel: serializer.fromJson<String>(json['statusLabel']),
      lastPosterName: serializer.fromJson<String>(json['lastPosterName']),
      lastPostAtMs: serializer.fromJson<int?>(json['lastPostAtMs']),
      isLocked: serializer.fromJson<bool>(json['isLocked']),
      pageOrder: serializer.fromJson<int>(json['pageOrder']),
      syncedAtMs: serializer.fromJson<int>(json['syncedAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'siteId': serializer.toJson<String>(siteId),
      'threadId': serializer.toJson<String>(threadId),
      'title': serializer.toJson<String>(title),
      'boardId': serializer.toJson<String>(boardId),
      'boardName': serializer.toJson<String>(boardName),
      'status': serializer.toJson<String>(status),
      'statusLabel': serializer.toJson<String>(statusLabel),
      'lastPosterName': serializer.toJson<String>(lastPosterName),
      'lastPostAtMs': serializer.toJson<int?>(lastPostAtMs),
      'isLocked': serializer.toJson<bool>(isLocked),
      'pageOrder': serializer.toJson<int>(pageOrder),
      'syncedAtMs': serializer.toJson<int>(syncedAtMs),
    };
  }

  MyThreadMirrorRow copyWith({
    String? siteId,
    String? threadId,
    String? title,
    String? boardId,
    String? boardName,
    String? status,
    String? statusLabel,
    String? lastPosterName,
    Value<int?> lastPostAtMs = const Value.absent(),
    bool? isLocked,
    int? pageOrder,
    int? syncedAtMs,
  }) => MyThreadMirrorRow(
    siteId: siteId ?? this.siteId,
    threadId: threadId ?? this.threadId,
    title: title ?? this.title,
    boardId: boardId ?? this.boardId,
    boardName: boardName ?? this.boardName,
    status: status ?? this.status,
    statusLabel: statusLabel ?? this.statusLabel,
    lastPosterName: lastPosterName ?? this.lastPosterName,
    lastPostAtMs: lastPostAtMs.present ? lastPostAtMs.value : this.lastPostAtMs,
    isLocked: isLocked ?? this.isLocked,
    pageOrder: pageOrder ?? this.pageOrder,
    syncedAtMs: syncedAtMs ?? this.syncedAtMs,
  );
  MyThreadMirrorRow copyWithCompanion(MyThreadMirrorTableCompanion data) {
    return MyThreadMirrorRow(
      siteId: data.siteId.present ? data.siteId.value : this.siteId,
      threadId: data.threadId.present ? data.threadId.value : this.threadId,
      title: data.title.present ? data.title.value : this.title,
      boardId: data.boardId.present ? data.boardId.value : this.boardId,
      boardName: data.boardName.present ? data.boardName.value : this.boardName,
      status: data.status.present ? data.status.value : this.status,
      statusLabel: data.statusLabel.present
          ? data.statusLabel.value
          : this.statusLabel,
      lastPosterName: data.lastPosterName.present
          ? data.lastPosterName.value
          : this.lastPosterName,
      lastPostAtMs: data.lastPostAtMs.present
          ? data.lastPostAtMs.value
          : this.lastPostAtMs,
      isLocked: data.isLocked.present ? data.isLocked.value : this.isLocked,
      pageOrder: data.pageOrder.present ? data.pageOrder.value : this.pageOrder,
      syncedAtMs: data.syncedAtMs.present
          ? data.syncedAtMs.value
          : this.syncedAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('MyThreadMirrorRow(')
          ..write('siteId: $siteId, ')
          ..write('threadId: $threadId, ')
          ..write('title: $title, ')
          ..write('boardId: $boardId, ')
          ..write('boardName: $boardName, ')
          ..write('status: $status, ')
          ..write('statusLabel: $statusLabel, ')
          ..write('lastPosterName: $lastPosterName, ')
          ..write('lastPostAtMs: $lastPostAtMs, ')
          ..write('isLocked: $isLocked, ')
          ..write('pageOrder: $pageOrder, ')
          ..write('syncedAtMs: $syncedAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    siteId,
    threadId,
    title,
    boardId,
    boardName,
    status,
    statusLabel,
    lastPosterName,
    lastPostAtMs,
    isLocked,
    pageOrder,
    syncedAtMs,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MyThreadMirrorRow &&
          other.siteId == this.siteId &&
          other.threadId == this.threadId &&
          other.title == this.title &&
          other.boardId == this.boardId &&
          other.boardName == this.boardName &&
          other.status == this.status &&
          other.statusLabel == this.statusLabel &&
          other.lastPosterName == this.lastPosterName &&
          other.lastPostAtMs == this.lastPostAtMs &&
          other.isLocked == this.isLocked &&
          other.pageOrder == this.pageOrder &&
          other.syncedAtMs == this.syncedAtMs);
}

class MyThreadMirrorTableCompanion extends UpdateCompanion<MyThreadMirrorRow> {
  final Value<String> siteId;
  final Value<String> threadId;
  final Value<String> title;
  final Value<String> boardId;
  final Value<String> boardName;
  final Value<String> status;
  final Value<String> statusLabel;
  final Value<String> lastPosterName;
  final Value<int?> lastPostAtMs;
  final Value<bool> isLocked;
  final Value<int> pageOrder;
  final Value<int> syncedAtMs;
  final Value<int> rowid;
  const MyThreadMirrorTableCompanion({
    this.siteId = const Value.absent(),
    this.threadId = const Value.absent(),
    this.title = const Value.absent(),
    this.boardId = const Value.absent(),
    this.boardName = const Value.absent(),
    this.status = const Value.absent(),
    this.statusLabel = const Value.absent(),
    this.lastPosterName = const Value.absent(),
    this.lastPostAtMs = const Value.absent(),
    this.isLocked = const Value.absent(),
    this.pageOrder = const Value.absent(),
    this.syncedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  MyThreadMirrorTableCompanion.insert({
    required String siteId,
    required String threadId,
    required String title,
    required String boardId,
    this.boardName = const Value.absent(),
    this.status = const Value.absent(),
    this.statusLabel = const Value.absent(),
    this.lastPosterName = const Value.absent(),
    this.lastPostAtMs = const Value.absent(),
    this.isLocked = const Value.absent(),
    this.pageOrder = const Value.absent(),
    required int syncedAtMs,
    this.rowid = const Value.absent(),
  }) : siteId = Value(siteId),
       threadId = Value(threadId),
       title = Value(title),
       boardId = Value(boardId),
       syncedAtMs = Value(syncedAtMs);
  static Insertable<MyThreadMirrorRow> custom({
    Expression<String>? siteId,
    Expression<String>? threadId,
    Expression<String>? title,
    Expression<String>? boardId,
    Expression<String>? boardName,
    Expression<String>? status,
    Expression<String>? statusLabel,
    Expression<String>? lastPosterName,
    Expression<int>? lastPostAtMs,
    Expression<bool>? isLocked,
    Expression<int>? pageOrder,
    Expression<int>? syncedAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (siteId != null) 'site_id': siteId,
      if (threadId != null) 'thread_id': threadId,
      if (title != null) 'title': title,
      if (boardId != null) 'board_id': boardId,
      if (boardName != null) 'board_name': boardName,
      if (status != null) 'status': status,
      if (statusLabel != null) 'status_label': statusLabel,
      if (lastPosterName != null) 'last_poster_name': lastPosterName,
      if (lastPostAtMs != null) 'last_post_at_ms': lastPostAtMs,
      if (isLocked != null) 'is_locked': isLocked,
      if (pageOrder != null) 'page_order': pageOrder,
      if (syncedAtMs != null) 'synced_at_ms': syncedAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  MyThreadMirrorTableCompanion copyWith({
    Value<String>? siteId,
    Value<String>? threadId,
    Value<String>? title,
    Value<String>? boardId,
    Value<String>? boardName,
    Value<String>? status,
    Value<String>? statusLabel,
    Value<String>? lastPosterName,
    Value<int?>? lastPostAtMs,
    Value<bool>? isLocked,
    Value<int>? pageOrder,
    Value<int>? syncedAtMs,
    Value<int>? rowid,
  }) {
    return MyThreadMirrorTableCompanion(
      siteId: siteId ?? this.siteId,
      threadId: threadId ?? this.threadId,
      title: title ?? this.title,
      boardId: boardId ?? this.boardId,
      boardName: boardName ?? this.boardName,
      status: status ?? this.status,
      statusLabel: statusLabel ?? this.statusLabel,
      lastPosterName: lastPosterName ?? this.lastPosterName,
      lastPostAtMs: lastPostAtMs ?? this.lastPostAtMs,
      isLocked: isLocked ?? this.isLocked,
      pageOrder: pageOrder ?? this.pageOrder,
      syncedAtMs: syncedAtMs ?? this.syncedAtMs,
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
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (boardId.present) {
      map['board_id'] = Variable<String>(boardId.value);
    }
    if (boardName.present) {
      map['board_name'] = Variable<String>(boardName.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (statusLabel.present) {
      map['status_label'] = Variable<String>(statusLabel.value);
    }
    if (lastPosterName.present) {
      map['last_poster_name'] = Variable<String>(lastPosterName.value);
    }
    if (lastPostAtMs.present) {
      map['last_post_at_ms'] = Variable<int>(lastPostAtMs.value);
    }
    if (isLocked.present) {
      map['is_locked'] = Variable<bool>(isLocked.value);
    }
    if (pageOrder.present) {
      map['page_order'] = Variable<int>(pageOrder.value);
    }
    if (syncedAtMs.present) {
      map['synced_at_ms'] = Variable<int>(syncedAtMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MyThreadMirrorTableCompanion(')
          ..write('siteId: $siteId, ')
          ..write('threadId: $threadId, ')
          ..write('title: $title, ')
          ..write('boardId: $boardId, ')
          ..write('boardName: $boardName, ')
          ..write('status: $status, ')
          ..write('statusLabel: $statusLabel, ')
          ..write('lastPosterName: $lastPosterName, ')
          ..write('lastPostAtMs: $lastPostAtMs, ')
          ..write('isLocked: $isLocked, ')
          ..write('pageOrder: $pageOrder, ')
          ..write('syncedAtMs: $syncedAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $MyPostMirrorTableTable extends MyPostMirrorTable
    with TableInfo<$MyPostMirrorTableTable, MyPostMirrorRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $MyPostMirrorTableTable(this.attachedDatabase, [this._alias]);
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
  static const VerificationMeta _threadTitleMeta = const VerificationMeta(
    'threadTitle',
  );
  @override
  late final GeneratedColumn<String> threadTitle = GeneratedColumn<String>(
    'thread_title',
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
  static const VerificationMeta _boardNameMeta = const VerificationMeta(
    'boardName',
  );
  @override
  late final GeneratedColumn<String> boardName = GeneratedColumn<String>(
    'board_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _excerptMeta = const VerificationMeta(
    'excerpt',
  );
  @override
  late final GeneratedColumn<String> excerpt = GeneratedColumn<String>(
    'excerpt',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('common'),
  );
  static const VerificationMeta _statusLabelMeta = const VerificationMeta(
    'statusLabel',
  );
  @override
  late final GeneratedColumn<String> statusLabel = GeneratedColumn<String>(
    'status_label',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('正常'),
  );
  static const VerificationMeta _postedAtMsMeta = const VerificationMeta(
    'postedAtMs',
  );
  @override
  late final GeneratedColumn<int> postedAtMs = GeneratedColumn<int>(
    'posted_at_ms',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _isLockedMeta = const VerificationMeta(
    'isLocked',
  );
  @override
  late final GeneratedColumn<bool> isLocked = GeneratedColumn<bool>(
    'is_locked',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_locked" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _pageOrderMeta = const VerificationMeta(
    'pageOrder',
  );
  @override
  late final GeneratedColumn<int> pageOrder = GeneratedColumn<int>(
    'page_order',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _syncedAtMsMeta = const VerificationMeta(
    'syncedAtMs',
  );
  @override
  late final GeneratedColumn<int> syncedAtMs = GeneratedColumn<int>(
    'synced_at_ms',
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
    threadTitle,
    boardId,
    boardName,
    excerpt,
    status,
    statusLabel,
    postedAtMs,
    isLocked,
    pageOrder,
    syncedAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'my_post_mirror';
  @override
  VerificationContext validateIntegrity(
    Insertable<MyPostMirrorRow> instance, {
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
    if (data.containsKey('thread_title')) {
      context.handle(
        _threadTitleMeta,
        threadTitle.isAcceptableOrUnknown(
          data['thread_title']!,
          _threadTitleMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_threadTitleMeta);
    }
    if (data.containsKey('board_id')) {
      context.handle(
        _boardIdMeta,
        boardId.isAcceptableOrUnknown(data['board_id']!, _boardIdMeta),
      );
    } else if (isInserting) {
      context.missing(_boardIdMeta);
    }
    if (data.containsKey('board_name')) {
      context.handle(
        _boardNameMeta,
        boardName.isAcceptableOrUnknown(data['board_name']!, _boardNameMeta),
      );
    }
    if (data.containsKey('excerpt')) {
      context.handle(
        _excerptMeta,
        excerpt.isAcceptableOrUnknown(data['excerpt']!, _excerptMeta),
      );
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    }
    if (data.containsKey('status_label')) {
      context.handle(
        _statusLabelMeta,
        statusLabel.isAcceptableOrUnknown(
          data['status_label']!,
          _statusLabelMeta,
        ),
      );
    }
    if (data.containsKey('posted_at_ms')) {
      context.handle(
        _postedAtMsMeta,
        postedAtMs.isAcceptableOrUnknown(
          data['posted_at_ms']!,
          _postedAtMsMeta,
        ),
      );
    }
    if (data.containsKey('is_locked')) {
      context.handle(
        _isLockedMeta,
        isLocked.isAcceptableOrUnknown(data['is_locked']!, _isLockedMeta),
      );
    }
    if (data.containsKey('page_order')) {
      context.handle(
        _pageOrderMeta,
        pageOrder.isAcceptableOrUnknown(data['page_order']!, _pageOrderMeta),
      );
    }
    if (data.containsKey('synced_at_ms')) {
      context.handle(
        _syncedAtMsMeta,
        syncedAtMs.isAcceptableOrUnknown(
          data['synced_at_ms']!,
          _syncedAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_syncedAtMsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {siteId, postId};
  @override
  MyPostMirrorRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return MyPostMirrorRow(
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
      threadTitle: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}thread_title'],
      )!,
      boardId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}board_id'],
      )!,
      boardName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}board_name'],
      )!,
      excerpt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}excerpt'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      statusLabel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status_label'],
      )!,
      postedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}posted_at_ms'],
      ),
      isLocked: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_locked'],
      )!,
      pageOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}page_order'],
      )!,
      syncedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}synced_at_ms'],
      )!,
    );
  }

  @override
  $MyPostMirrorTableTable createAlias(String alias) {
    return $MyPostMirrorTableTable(attachedDatabase, alias);
  }
}

class MyPostMirrorRow extends DataClass implements Insertable<MyPostMirrorRow> {
  final String siteId;
  final String postId;
  final String threadId;
  final String threadTitle;
  final String boardId;
  final String boardName;
  final String excerpt;
  final String status;
  final String statusLabel;
  final int? postedAtMs;
  final bool isLocked;
  final int pageOrder;
  final int syncedAtMs;
  const MyPostMirrorRow({
    required this.siteId,
    required this.postId,
    required this.threadId,
    required this.threadTitle,
    required this.boardId,
    required this.boardName,
    required this.excerpt,
    required this.status,
    required this.statusLabel,
    this.postedAtMs,
    required this.isLocked,
    required this.pageOrder,
    required this.syncedAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['site_id'] = Variable<String>(siteId);
    map['post_id'] = Variable<String>(postId);
    map['thread_id'] = Variable<String>(threadId);
    map['thread_title'] = Variable<String>(threadTitle);
    map['board_id'] = Variable<String>(boardId);
    map['board_name'] = Variable<String>(boardName);
    map['excerpt'] = Variable<String>(excerpt);
    map['status'] = Variable<String>(status);
    map['status_label'] = Variable<String>(statusLabel);
    if (!nullToAbsent || postedAtMs != null) {
      map['posted_at_ms'] = Variable<int>(postedAtMs);
    }
    map['is_locked'] = Variable<bool>(isLocked);
    map['page_order'] = Variable<int>(pageOrder);
    map['synced_at_ms'] = Variable<int>(syncedAtMs);
    return map;
  }

  MyPostMirrorTableCompanion toCompanion(bool nullToAbsent) {
    return MyPostMirrorTableCompanion(
      siteId: Value(siteId),
      postId: Value(postId),
      threadId: Value(threadId),
      threadTitle: Value(threadTitle),
      boardId: Value(boardId),
      boardName: Value(boardName),
      excerpt: Value(excerpt),
      status: Value(status),
      statusLabel: Value(statusLabel),
      postedAtMs: postedAtMs == null && nullToAbsent
          ? const Value.absent()
          : Value(postedAtMs),
      isLocked: Value(isLocked),
      pageOrder: Value(pageOrder),
      syncedAtMs: Value(syncedAtMs),
    );
  }

  factory MyPostMirrorRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return MyPostMirrorRow(
      siteId: serializer.fromJson<String>(json['siteId']),
      postId: serializer.fromJson<String>(json['postId']),
      threadId: serializer.fromJson<String>(json['threadId']),
      threadTitle: serializer.fromJson<String>(json['threadTitle']),
      boardId: serializer.fromJson<String>(json['boardId']),
      boardName: serializer.fromJson<String>(json['boardName']),
      excerpt: serializer.fromJson<String>(json['excerpt']),
      status: serializer.fromJson<String>(json['status']),
      statusLabel: serializer.fromJson<String>(json['statusLabel']),
      postedAtMs: serializer.fromJson<int?>(json['postedAtMs']),
      isLocked: serializer.fromJson<bool>(json['isLocked']),
      pageOrder: serializer.fromJson<int>(json['pageOrder']),
      syncedAtMs: serializer.fromJson<int>(json['syncedAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'siteId': serializer.toJson<String>(siteId),
      'postId': serializer.toJson<String>(postId),
      'threadId': serializer.toJson<String>(threadId),
      'threadTitle': serializer.toJson<String>(threadTitle),
      'boardId': serializer.toJson<String>(boardId),
      'boardName': serializer.toJson<String>(boardName),
      'excerpt': serializer.toJson<String>(excerpt),
      'status': serializer.toJson<String>(status),
      'statusLabel': serializer.toJson<String>(statusLabel),
      'postedAtMs': serializer.toJson<int?>(postedAtMs),
      'isLocked': serializer.toJson<bool>(isLocked),
      'pageOrder': serializer.toJson<int>(pageOrder),
      'syncedAtMs': serializer.toJson<int>(syncedAtMs),
    };
  }

  MyPostMirrorRow copyWith({
    String? siteId,
    String? postId,
    String? threadId,
    String? threadTitle,
    String? boardId,
    String? boardName,
    String? excerpt,
    String? status,
    String? statusLabel,
    Value<int?> postedAtMs = const Value.absent(),
    bool? isLocked,
    int? pageOrder,
    int? syncedAtMs,
  }) => MyPostMirrorRow(
    siteId: siteId ?? this.siteId,
    postId: postId ?? this.postId,
    threadId: threadId ?? this.threadId,
    threadTitle: threadTitle ?? this.threadTitle,
    boardId: boardId ?? this.boardId,
    boardName: boardName ?? this.boardName,
    excerpt: excerpt ?? this.excerpt,
    status: status ?? this.status,
    statusLabel: statusLabel ?? this.statusLabel,
    postedAtMs: postedAtMs.present ? postedAtMs.value : this.postedAtMs,
    isLocked: isLocked ?? this.isLocked,
    pageOrder: pageOrder ?? this.pageOrder,
    syncedAtMs: syncedAtMs ?? this.syncedAtMs,
  );
  MyPostMirrorRow copyWithCompanion(MyPostMirrorTableCompanion data) {
    return MyPostMirrorRow(
      siteId: data.siteId.present ? data.siteId.value : this.siteId,
      postId: data.postId.present ? data.postId.value : this.postId,
      threadId: data.threadId.present ? data.threadId.value : this.threadId,
      threadTitle: data.threadTitle.present
          ? data.threadTitle.value
          : this.threadTitle,
      boardId: data.boardId.present ? data.boardId.value : this.boardId,
      boardName: data.boardName.present ? data.boardName.value : this.boardName,
      excerpt: data.excerpt.present ? data.excerpt.value : this.excerpt,
      status: data.status.present ? data.status.value : this.status,
      statusLabel: data.statusLabel.present
          ? data.statusLabel.value
          : this.statusLabel,
      postedAtMs: data.postedAtMs.present
          ? data.postedAtMs.value
          : this.postedAtMs,
      isLocked: data.isLocked.present ? data.isLocked.value : this.isLocked,
      pageOrder: data.pageOrder.present ? data.pageOrder.value : this.pageOrder,
      syncedAtMs: data.syncedAtMs.present
          ? data.syncedAtMs.value
          : this.syncedAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('MyPostMirrorRow(')
          ..write('siteId: $siteId, ')
          ..write('postId: $postId, ')
          ..write('threadId: $threadId, ')
          ..write('threadTitle: $threadTitle, ')
          ..write('boardId: $boardId, ')
          ..write('boardName: $boardName, ')
          ..write('excerpt: $excerpt, ')
          ..write('status: $status, ')
          ..write('statusLabel: $statusLabel, ')
          ..write('postedAtMs: $postedAtMs, ')
          ..write('isLocked: $isLocked, ')
          ..write('pageOrder: $pageOrder, ')
          ..write('syncedAtMs: $syncedAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    siteId,
    postId,
    threadId,
    threadTitle,
    boardId,
    boardName,
    excerpt,
    status,
    statusLabel,
    postedAtMs,
    isLocked,
    pageOrder,
    syncedAtMs,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MyPostMirrorRow &&
          other.siteId == this.siteId &&
          other.postId == this.postId &&
          other.threadId == this.threadId &&
          other.threadTitle == this.threadTitle &&
          other.boardId == this.boardId &&
          other.boardName == this.boardName &&
          other.excerpt == this.excerpt &&
          other.status == this.status &&
          other.statusLabel == this.statusLabel &&
          other.postedAtMs == this.postedAtMs &&
          other.isLocked == this.isLocked &&
          other.pageOrder == this.pageOrder &&
          other.syncedAtMs == this.syncedAtMs);
}

class MyPostMirrorTableCompanion extends UpdateCompanion<MyPostMirrorRow> {
  final Value<String> siteId;
  final Value<String> postId;
  final Value<String> threadId;
  final Value<String> threadTitle;
  final Value<String> boardId;
  final Value<String> boardName;
  final Value<String> excerpt;
  final Value<String> status;
  final Value<String> statusLabel;
  final Value<int?> postedAtMs;
  final Value<bool> isLocked;
  final Value<int> pageOrder;
  final Value<int> syncedAtMs;
  final Value<int> rowid;
  const MyPostMirrorTableCompanion({
    this.siteId = const Value.absent(),
    this.postId = const Value.absent(),
    this.threadId = const Value.absent(),
    this.threadTitle = const Value.absent(),
    this.boardId = const Value.absent(),
    this.boardName = const Value.absent(),
    this.excerpt = const Value.absent(),
    this.status = const Value.absent(),
    this.statusLabel = const Value.absent(),
    this.postedAtMs = const Value.absent(),
    this.isLocked = const Value.absent(),
    this.pageOrder = const Value.absent(),
    this.syncedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  MyPostMirrorTableCompanion.insert({
    required String siteId,
    required String postId,
    required String threadId,
    required String threadTitle,
    required String boardId,
    this.boardName = const Value.absent(),
    this.excerpt = const Value.absent(),
    this.status = const Value.absent(),
    this.statusLabel = const Value.absent(),
    this.postedAtMs = const Value.absent(),
    this.isLocked = const Value.absent(),
    this.pageOrder = const Value.absent(),
    required int syncedAtMs,
    this.rowid = const Value.absent(),
  }) : siteId = Value(siteId),
       postId = Value(postId),
       threadId = Value(threadId),
       threadTitle = Value(threadTitle),
       boardId = Value(boardId),
       syncedAtMs = Value(syncedAtMs);
  static Insertable<MyPostMirrorRow> custom({
    Expression<String>? siteId,
    Expression<String>? postId,
    Expression<String>? threadId,
    Expression<String>? threadTitle,
    Expression<String>? boardId,
    Expression<String>? boardName,
    Expression<String>? excerpt,
    Expression<String>? status,
    Expression<String>? statusLabel,
    Expression<int>? postedAtMs,
    Expression<bool>? isLocked,
    Expression<int>? pageOrder,
    Expression<int>? syncedAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (siteId != null) 'site_id': siteId,
      if (postId != null) 'post_id': postId,
      if (threadId != null) 'thread_id': threadId,
      if (threadTitle != null) 'thread_title': threadTitle,
      if (boardId != null) 'board_id': boardId,
      if (boardName != null) 'board_name': boardName,
      if (excerpt != null) 'excerpt': excerpt,
      if (status != null) 'status': status,
      if (statusLabel != null) 'status_label': statusLabel,
      if (postedAtMs != null) 'posted_at_ms': postedAtMs,
      if (isLocked != null) 'is_locked': isLocked,
      if (pageOrder != null) 'page_order': pageOrder,
      if (syncedAtMs != null) 'synced_at_ms': syncedAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  MyPostMirrorTableCompanion copyWith({
    Value<String>? siteId,
    Value<String>? postId,
    Value<String>? threadId,
    Value<String>? threadTitle,
    Value<String>? boardId,
    Value<String>? boardName,
    Value<String>? excerpt,
    Value<String>? status,
    Value<String>? statusLabel,
    Value<int?>? postedAtMs,
    Value<bool>? isLocked,
    Value<int>? pageOrder,
    Value<int>? syncedAtMs,
    Value<int>? rowid,
  }) {
    return MyPostMirrorTableCompanion(
      siteId: siteId ?? this.siteId,
      postId: postId ?? this.postId,
      threadId: threadId ?? this.threadId,
      threadTitle: threadTitle ?? this.threadTitle,
      boardId: boardId ?? this.boardId,
      boardName: boardName ?? this.boardName,
      excerpt: excerpt ?? this.excerpt,
      status: status ?? this.status,
      statusLabel: statusLabel ?? this.statusLabel,
      postedAtMs: postedAtMs ?? this.postedAtMs,
      isLocked: isLocked ?? this.isLocked,
      pageOrder: pageOrder ?? this.pageOrder,
      syncedAtMs: syncedAtMs ?? this.syncedAtMs,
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
    if (threadTitle.present) {
      map['thread_title'] = Variable<String>(threadTitle.value);
    }
    if (boardId.present) {
      map['board_id'] = Variable<String>(boardId.value);
    }
    if (boardName.present) {
      map['board_name'] = Variable<String>(boardName.value);
    }
    if (excerpt.present) {
      map['excerpt'] = Variable<String>(excerpt.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (statusLabel.present) {
      map['status_label'] = Variable<String>(statusLabel.value);
    }
    if (postedAtMs.present) {
      map['posted_at_ms'] = Variable<int>(postedAtMs.value);
    }
    if (isLocked.present) {
      map['is_locked'] = Variable<bool>(isLocked.value);
    }
    if (pageOrder.present) {
      map['page_order'] = Variable<int>(pageOrder.value);
    }
    if (syncedAtMs.present) {
      map['synced_at_ms'] = Variable<int>(syncedAtMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MyPostMirrorTableCompanion(')
          ..write('siteId: $siteId, ')
          ..write('postId: $postId, ')
          ..write('threadId: $threadId, ')
          ..write('threadTitle: $threadTitle, ')
          ..write('boardId: $boardId, ')
          ..write('boardName: $boardName, ')
          ..write('excerpt: $excerpt, ')
          ..write('status: $status, ')
          ..write('statusLabel: $statusLabel, ')
          ..write('postedAtMs: $postedAtMs, ')
          ..write('isLocked: $isLocked, ')
          ..write('pageOrder: $pageOrder, ')
          ..write('syncedAtMs: $syncedAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AuthoredPostSourceTableTable extends AuthoredPostSourceTable
    with TableInfo<$AuthoredPostSourceTableTable, AuthoredPostSourceRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AuthoredPostSourceTableTable(this.attachedDatabase, [this._alias]);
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
  static const VerificationMeta _subjectMeta = const VerificationMeta(
    'subject',
  );
  @override
  late final GeneratedColumn<String> subject = GeneratedColumn<String>(
    'subject',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _markdownBodyMeta = const VerificationMeta(
    'markdownBody',
  );
  @override
  late final GeneratedColumn<String> markdownBody = GeneratedColumn<String>(
    'markdown_body',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bbcodeHashMeta = const VerificationMeta(
    'bbcodeHash',
  );
  @override
  late final GeneratedColumn<String> bbcodeHash = GeneratedColumn<String>(
    'bbcode_hash',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _updatedAtMsMeta = const VerificationMeta(
    'updatedAtMs',
  );
  @override
  late final GeneratedColumn<int> updatedAtMs = GeneratedColumn<int>(
    'updated_at_ms',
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
    subject,
    markdownBody,
    bbcodeHash,
    updatedAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'authored_post_source';
  @override
  VerificationContext validateIntegrity(
    Insertable<AuthoredPostSourceRow> instance, {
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
    if (data.containsKey('subject')) {
      context.handle(
        _subjectMeta,
        subject.isAcceptableOrUnknown(data['subject']!, _subjectMeta),
      );
    }
    if (data.containsKey('markdown_body')) {
      context.handle(
        _markdownBodyMeta,
        markdownBody.isAcceptableOrUnknown(
          data['markdown_body']!,
          _markdownBodyMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_markdownBodyMeta);
    }
    if (data.containsKey('bbcode_hash')) {
      context.handle(
        _bbcodeHashMeta,
        bbcodeHash.isAcceptableOrUnknown(data['bbcode_hash']!, _bbcodeHashMeta),
      );
    }
    if (data.containsKey('updated_at_ms')) {
      context.handle(
        _updatedAtMsMeta,
        updatedAtMs.isAcceptableOrUnknown(
          data['updated_at_ms']!,
          _updatedAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {siteId, postId};
  @override
  AuthoredPostSourceRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AuthoredPostSourceRow(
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
      subject: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}subject'],
      )!,
      markdownBody: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}markdown_body'],
      )!,
      bbcodeHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}bbcode_hash'],
      )!,
      updatedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at_ms'],
      )!,
    );
  }

  @override
  $AuthoredPostSourceTableTable createAlias(String alias) {
    return $AuthoredPostSourceTableTable(attachedDatabase, alias);
  }
}

class AuthoredPostSourceRow extends DataClass
    implements Insertable<AuthoredPostSourceRow> {
  final String siteId;
  final String postId;
  final String threadId;
  final String subject;
  final String markdownBody;
  final String bbcodeHash;
  final int updatedAtMs;
  const AuthoredPostSourceRow({
    required this.siteId,
    required this.postId,
    required this.threadId,
    required this.subject,
    required this.markdownBody,
    required this.bbcodeHash,
    required this.updatedAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['site_id'] = Variable<String>(siteId);
    map['post_id'] = Variable<String>(postId);
    map['thread_id'] = Variable<String>(threadId);
    map['subject'] = Variable<String>(subject);
    map['markdown_body'] = Variable<String>(markdownBody);
    map['bbcode_hash'] = Variable<String>(bbcodeHash);
    map['updated_at_ms'] = Variable<int>(updatedAtMs);
    return map;
  }

  AuthoredPostSourceTableCompanion toCompanion(bool nullToAbsent) {
    return AuthoredPostSourceTableCompanion(
      siteId: Value(siteId),
      postId: Value(postId),
      threadId: Value(threadId),
      subject: Value(subject),
      markdownBody: Value(markdownBody),
      bbcodeHash: Value(bbcodeHash),
      updatedAtMs: Value(updatedAtMs),
    );
  }

  factory AuthoredPostSourceRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AuthoredPostSourceRow(
      siteId: serializer.fromJson<String>(json['siteId']),
      postId: serializer.fromJson<String>(json['postId']),
      threadId: serializer.fromJson<String>(json['threadId']),
      subject: serializer.fromJson<String>(json['subject']),
      markdownBody: serializer.fromJson<String>(json['markdownBody']),
      bbcodeHash: serializer.fromJson<String>(json['bbcodeHash']),
      updatedAtMs: serializer.fromJson<int>(json['updatedAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'siteId': serializer.toJson<String>(siteId),
      'postId': serializer.toJson<String>(postId),
      'threadId': serializer.toJson<String>(threadId),
      'subject': serializer.toJson<String>(subject),
      'markdownBody': serializer.toJson<String>(markdownBody),
      'bbcodeHash': serializer.toJson<String>(bbcodeHash),
      'updatedAtMs': serializer.toJson<int>(updatedAtMs),
    };
  }

  AuthoredPostSourceRow copyWith({
    String? siteId,
    String? postId,
    String? threadId,
    String? subject,
    String? markdownBody,
    String? bbcodeHash,
    int? updatedAtMs,
  }) => AuthoredPostSourceRow(
    siteId: siteId ?? this.siteId,
    postId: postId ?? this.postId,
    threadId: threadId ?? this.threadId,
    subject: subject ?? this.subject,
    markdownBody: markdownBody ?? this.markdownBody,
    bbcodeHash: bbcodeHash ?? this.bbcodeHash,
    updatedAtMs: updatedAtMs ?? this.updatedAtMs,
  );
  AuthoredPostSourceRow copyWithCompanion(
    AuthoredPostSourceTableCompanion data,
  ) {
    return AuthoredPostSourceRow(
      siteId: data.siteId.present ? data.siteId.value : this.siteId,
      postId: data.postId.present ? data.postId.value : this.postId,
      threadId: data.threadId.present ? data.threadId.value : this.threadId,
      subject: data.subject.present ? data.subject.value : this.subject,
      markdownBody: data.markdownBody.present
          ? data.markdownBody.value
          : this.markdownBody,
      bbcodeHash: data.bbcodeHash.present
          ? data.bbcodeHash.value
          : this.bbcodeHash,
      updatedAtMs: data.updatedAtMs.present
          ? data.updatedAtMs.value
          : this.updatedAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AuthoredPostSourceRow(')
          ..write('siteId: $siteId, ')
          ..write('postId: $postId, ')
          ..write('threadId: $threadId, ')
          ..write('subject: $subject, ')
          ..write('markdownBody: $markdownBody, ')
          ..write('bbcodeHash: $bbcodeHash, ')
          ..write('updatedAtMs: $updatedAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    siteId,
    postId,
    threadId,
    subject,
    markdownBody,
    bbcodeHash,
    updatedAtMs,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AuthoredPostSourceRow &&
          other.siteId == this.siteId &&
          other.postId == this.postId &&
          other.threadId == this.threadId &&
          other.subject == this.subject &&
          other.markdownBody == this.markdownBody &&
          other.bbcodeHash == this.bbcodeHash &&
          other.updatedAtMs == this.updatedAtMs);
}

class AuthoredPostSourceTableCompanion
    extends UpdateCompanion<AuthoredPostSourceRow> {
  final Value<String> siteId;
  final Value<String> postId;
  final Value<String> threadId;
  final Value<String> subject;
  final Value<String> markdownBody;
  final Value<String> bbcodeHash;
  final Value<int> updatedAtMs;
  final Value<int> rowid;
  const AuthoredPostSourceTableCompanion({
    this.siteId = const Value.absent(),
    this.postId = const Value.absent(),
    this.threadId = const Value.absent(),
    this.subject = const Value.absent(),
    this.markdownBody = const Value.absent(),
    this.bbcodeHash = const Value.absent(),
    this.updatedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AuthoredPostSourceTableCompanion.insert({
    required String siteId,
    required String postId,
    required String threadId,
    this.subject = const Value.absent(),
    required String markdownBody,
    this.bbcodeHash = const Value.absent(),
    required int updatedAtMs,
    this.rowid = const Value.absent(),
  }) : siteId = Value(siteId),
       postId = Value(postId),
       threadId = Value(threadId),
       markdownBody = Value(markdownBody),
       updatedAtMs = Value(updatedAtMs);
  static Insertable<AuthoredPostSourceRow> custom({
    Expression<String>? siteId,
    Expression<String>? postId,
    Expression<String>? threadId,
    Expression<String>? subject,
    Expression<String>? markdownBody,
    Expression<String>? bbcodeHash,
    Expression<int>? updatedAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (siteId != null) 'site_id': siteId,
      if (postId != null) 'post_id': postId,
      if (threadId != null) 'thread_id': threadId,
      if (subject != null) 'subject': subject,
      if (markdownBody != null) 'markdown_body': markdownBody,
      if (bbcodeHash != null) 'bbcode_hash': bbcodeHash,
      if (updatedAtMs != null) 'updated_at_ms': updatedAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AuthoredPostSourceTableCompanion copyWith({
    Value<String>? siteId,
    Value<String>? postId,
    Value<String>? threadId,
    Value<String>? subject,
    Value<String>? markdownBody,
    Value<String>? bbcodeHash,
    Value<int>? updatedAtMs,
    Value<int>? rowid,
  }) {
    return AuthoredPostSourceTableCompanion(
      siteId: siteId ?? this.siteId,
      postId: postId ?? this.postId,
      threadId: threadId ?? this.threadId,
      subject: subject ?? this.subject,
      markdownBody: markdownBody ?? this.markdownBody,
      bbcodeHash: bbcodeHash ?? this.bbcodeHash,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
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
    if (subject.present) {
      map['subject'] = Variable<String>(subject.value);
    }
    if (markdownBody.present) {
      map['markdown_body'] = Variable<String>(markdownBody.value);
    }
    if (bbcodeHash.present) {
      map['bbcode_hash'] = Variable<String>(bbcodeHash.value);
    }
    if (updatedAtMs.present) {
      map['updated_at_ms'] = Variable<int>(updatedAtMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AuthoredPostSourceTableCompanion(')
          ..write('siteId: $siteId, ')
          ..write('postId: $postId, ')
          ..write('threadId: $threadId, ')
          ..write('subject: $subject, ')
          ..write('markdownBody: $markdownBody, ')
          ..write('bbcodeHash: $bbcodeHash, ')
          ..write('updatedAtMs: $updatedAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $BoardListPageTableTable extends BoardListPageTable
    with TableInfo<$BoardListPageTableTable, BoardListPageRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $BoardListPageTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _siteIdMeta = const VerificationMeta('siteId');
  @override
  late final GeneratedColumn<String> siteId = GeneratedColumn<String>(
    'site_id',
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
    boardId,
    page,
    resultJson,
    fetchedAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'board_list_page_cache';
  @override
  VerificationContext validateIntegrity(
    Insertable<BoardListPageRow> instance, {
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
    if (data.containsKey('board_id')) {
      context.handle(
        _boardIdMeta,
        boardId.isAcceptableOrUnknown(data['board_id']!, _boardIdMeta),
      );
    } else if (isInserting) {
      context.missing(_boardIdMeta);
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
  Set<GeneratedColumn> get $primaryKey => {siteId, boardId, page};
  @override
  BoardListPageRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return BoardListPageRow(
      siteId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}site_id'],
      )!,
      boardId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}board_id'],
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
  $BoardListPageTableTable createAlias(String alias) {
    return $BoardListPageTableTable(attachedDatabase, alias);
  }
}

class BoardListPageRow extends DataClass
    implements Insertable<BoardListPageRow> {
  final String siteId;
  final String boardId;
  final int page;
  final String resultJson;
  final int fetchedAtMs;
  const BoardListPageRow({
    required this.siteId,
    required this.boardId,
    required this.page,
    required this.resultJson,
    required this.fetchedAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['site_id'] = Variable<String>(siteId);
    map['board_id'] = Variable<String>(boardId);
    map['page'] = Variable<int>(page);
    map['result_json'] = Variable<String>(resultJson);
    map['fetched_at_ms'] = Variable<int>(fetchedAtMs);
    return map;
  }

  BoardListPageTableCompanion toCompanion(bool nullToAbsent) {
    return BoardListPageTableCompanion(
      siteId: Value(siteId),
      boardId: Value(boardId),
      page: Value(page),
      resultJson: Value(resultJson),
      fetchedAtMs: Value(fetchedAtMs),
    );
  }

  factory BoardListPageRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return BoardListPageRow(
      siteId: serializer.fromJson<String>(json['siteId']),
      boardId: serializer.fromJson<String>(json['boardId']),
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
      'boardId': serializer.toJson<String>(boardId),
      'page': serializer.toJson<int>(page),
      'resultJson': serializer.toJson<String>(resultJson),
      'fetchedAtMs': serializer.toJson<int>(fetchedAtMs),
    };
  }

  BoardListPageRow copyWith({
    String? siteId,
    String? boardId,
    int? page,
    String? resultJson,
    int? fetchedAtMs,
  }) => BoardListPageRow(
    siteId: siteId ?? this.siteId,
    boardId: boardId ?? this.boardId,
    page: page ?? this.page,
    resultJson: resultJson ?? this.resultJson,
    fetchedAtMs: fetchedAtMs ?? this.fetchedAtMs,
  );
  BoardListPageRow copyWithCompanion(BoardListPageTableCompanion data) {
    return BoardListPageRow(
      siteId: data.siteId.present ? data.siteId.value : this.siteId,
      boardId: data.boardId.present ? data.boardId.value : this.boardId,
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
    return (StringBuffer('BoardListPageRow(')
          ..write('siteId: $siteId, ')
          ..write('boardId: $boardId, ')
          ..write('page: $page, ')
          ..write('resultJson: $resultJson, ')
          ..write('fetchedAtMs: $fetchedAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(siteId, boardId, page, resultJson, fetchedAtMs);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is BoardListPageRow &&
          other.siteId == this.siteId &&
          other.boardId == this.boardId &&
          other.page == this.page &&
          other.resultJson == this.resultJson &&
          other.fetchedAtMs == this.fetchedAtMs);
}

class BoardListPageTableCompanion extends UpdateCompanion<BoardListPageRow> {
  final Value<String> siteId;
  final Value<String> boardId;
  final Value<int> page;
  final Value<String> resultJson;
  final Value<int> fetchedAtMs;
  final Value<int> rowid;
  const BoardListPageTableCompanion({
    this.siteId = const Value.absent(),
    this.boardId = const Value.absent(),
    this.page = const Value.absent(),
    this.resultJson = const Value.absent(),
    this.fetchedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  BoardListPageTableCompanion.insert({
    required String siteId,
    required String boardId,
    required int page,
    required String resultJson,
    required int fetchedAtMs,
    this.rowid = const Value.absent(),
  }) : siteId = Value(siteId),
       boardId = Value(boardId),
       page = Value(page),
       resultJson = Value(resultJson),
       fetchedAtMs = Value(fetchedAtMs);
  static Insertable<BoardListPageRow> custom({
    Expression<String>? siteId,
    Expression<String>? boardId,
    Expression<int>? page,
    Expression<String>? resultJson,
    Expression<int>? fetchedAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (siteId != null) 'site_id': siteId,
      if (boardId != null) 'board_id': boardId,
      if (page != null) 'page': page,
      if (resultJson != null) 'result_json': resultJson,
      if (fetchedAtMs != null) 'fetched_at_ms': fetchedAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  BoardListPageTableCompanion copyWith({
    Value<String>? siteId,
    Value<String>? boardId,
    Value<int>? page,
    Value<String>? resultJson,
    Value<int>? fetchedAtMs,
    Value<int>? rowid,
  }) {
    return BoardListPageTableCompanion(
      siteId: siteId ?? this.siteId,
      boardId: boardId ?? this.boardId,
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
    if (boardId.present) {
      map['board_id'] = Variable<String>(boardId.value);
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
    return (StringBuffer('BoardListPageTableCompanion(')
          ..write('siteId: $siteId, ')
          ..write('boardId: $boardId, ')
          ..write('page: $page, ')
          ..write('resultJson: $resultJson, ')
          ..write('fetchedAtMs: $fetchedAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AiImageReadingTableTable extends AiImageReadingTable
    with TableInfo<$AiImageReadingTableTable, ImageReadingRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AiImageReadingTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _siteIdMeta = const VerificationMeta('siteId');
  @override
  late final GeneratedColumn<String> siteId = GeneratedColumn<String>(
    'site_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _imageKeyMeta = const VerificationMeta(
    'imageKey',
  );
  @override
  late final GeneratedColumn<String> imageKey = GeneratedColumn<String>(
    'image_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _imageUrlMeta = const VerificationMeta(
    'imageUrl',
  );
  @override
  late final GeneratedColumn<String> imageUrl = GeneratedColumn<String>(
    'image_url',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _attachmentIdMeta = const VerificationMeta(
    'attachmentId',
  );
  @override
  late final GeneratedColumn<String> attachmentId = GeneratedColumn<String>(
    'attachment_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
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
  static const VerificationMeta _postIdMeta = const VerificationMeta('postId');
  @override
  late final GeneratedColumn<String> postId = GeneratedColumn<String>(
    'post_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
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
  static const VerificationMeta _imageIndexMeta = const VerificationMeta(
    'imageIndex',
  );
  @override
  late final GeneratedColumn<int> imageIndex = GeneratedColumn<int>(
    'image_index',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _shortLabelMeta = const VerificationMeta(
    'shortLabel',
  );
  @override
  late final GeneratedColumn<String> shortLabel = GeneratedColumn<String>(
    'short_label',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _summaryTextMeta = const VerificationMeta(
    'summaryText',
  );
  @override
  late final GeneratedColumn<String> summaryText = GeneratedColumn<String>(
    'summary_text',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _ocrTextMeta = const VerificationMeta(
    'ocrText',
  );
  @override
  late final GeneratedColumn<String> ocrText = GeneratedColumn<String>(
    'ocr_text',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _detailLevelMeta = const VerificationMeta(
    'detailLevel',
  );
  @override
  late final GeneratedColumn<String> detailLevel = GeneratedColumn<String>(
    'detail_level',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sourceMeta = const VerificationMeta('source');
  @override
  late final GeneratedColumn<String> source = GeneratedColumn<String>(
    'source',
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
  static const VerificationMeta _promptVersionMeta = const VerificationMeta(
    'promptVersion',
  );
  @override
  late final GeneratedColumn<int> promptVersion = GeneratedColumn<int>(
    'prompt_version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(1),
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
  static const VerificationMeta _updatedAtMsMeta = const VerificationMeta(
    'updatedAtMs',
  );
  @override
  late final GeneratedColumn<int> updatedAtMs = GeneratedColumn<int>(
    'updated_at_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    siteId,
    imageKey,
    imageUrl,
    attachmentId,
    threadId,
    postId,
    floor,
    imageIndex,
    shortLabel,
    summaryText,
    ocrText,
    detailLevel,
    source,
    model,
    promptVersion,
    createdAtMs,
    updatedAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'ai_image_reading';
  @override
  VerificationContext validateIntegrity(
    Insertable<ImageReadingRow> instance, {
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
    if (data.containsKey('image_key')) {
      context.handle(
        _imageKeyMeta,
        imageKey.isAcceptableOrUnknown(data['image_key']!, _imageKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_imageKeyMeta);
    }
    if (data.containsKey('image_url')) {
      context.handle(
        _imageUrlMeta,
        imageUrl.isAcceptableOrUnknown(data['image_url']!, _imageUrlMeta),
      );
    } else if (isInserting) {
      context.missing(_imageUrlMeta);
    }
    if (data.containsKey('attachment_id')) {
      context.handle(
        _attachmentIdMeta,
        attachmentId.isAcceptableOrUnknown(
          data['attachment_id']!,
          _attachmentIdMeta,
        ),
      );
    }
    if (data.containsKey('thread_id')) {
      context.handle(
        _threadIdMeta,
        threadId.isAcceptableOrUnknown(data['thread_id']!, _threadIdMeta),
      );
    } else if (isInserting) {
      context.missing(_threadIdMeta);
    }
    if (data.containsKey('post_id')) {
      context.handle(
        _postIdMeta,
        postId.isAcceptableOrUnknown(data['post_id']!, _postIdMeta),
      );
    } else if (isInserting) {
      context.missing(_postIdMeta);
    }
    if (data.containsKey('floor')) {
      context.handle(
        _floorMeta,
        floor.isAcceptableOrUnknown(data['floor']!, _floorMeta),
      );
    }
    if (data.containsKey('image_index')) {
      context.handle(
        _imageIndexMeta,
        imageIndex.isAcceptableOrUnknown(data['image_index']!, _imageIndexMeta),
      );
    } else if (isInserting) {
      context.missing(_imageIndexMeta);
    }
    if (data.containsKey('short_label')) {
      context.handle(
        _shortLabelMeta,
        shortLabel.isAcceptableOrUnknown(data['short_label']!, _shortLabelMeta),
      );
    } else if (isInserting) {
      context.missing(_shortLabelMeta);
    }
    if (data.containsKey('summary_text')) {
      context.handle(
        _summaryTextMeta,
        summaryText.isAcceptableOrUnknown(
          data['summary_text']!,
          _summaryTextMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_summaryTextMeta);
    }
    if (data.containsKey('ocr_text')) {
      context.handle(
        _ocrTextMeta,
        ocrText.isAcceptableOrUnknown(data['ocr_text']!, _ocrTextMeta),
      );
    } else if (isInserting) {
      context.missing(_ocrTextMeta);
    }
    if (data.containsKey('detail_level')) {
      context.handle(
        _detailLevelMeta,
        detailLevel.isAcceptableOrUnknown(
          data['detail_level']!,
          _detailLevelMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_detailLevelMeta);
    }
    if (data.containsKey('source')) {
      context.handle(
        _sourceMeta,
        source.isAcceptableOrUnknown(data['source']!, _sourceMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceMeta);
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
    if (data.containsKey('updated_at_ms')) {
      context.handle(
        _updatedAtMsMeta,
        updatedAtMs.isAcceptableOrUnknown(
          data['updated_at_ms']!,
          _updatedAtMsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {siteId, imageKey};
  @override
  ImageReadingRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ImageReadingRow(
      siteId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}site_id'],
      )!,
      imageKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}image_key'],
      )!,
      imageUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}image_url'],
      )!,
      attachmentId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}attachment_id'],
      ),
      threadId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}thread_id'],
      )!,
      postId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}post_id'],
      )!,
      floor: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}floor'],
      ),
      imageIndex: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}image_index'],
      )!,
      shortLabel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}short_label'],
      )!,
      summaryText: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}summary_text'],
      )!,
      ocrText: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}ocr_text'],
      )!,
      detailLevel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}detail_level'],
      )!,
      source: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source'],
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
      updatedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at_ms'],
      )!,
    );
  }

  @override
  $AiImageReadingTableTable createAlias(String alias) {
    return $AiImageReadingTableTable(attachedDatabase, alias);
  }
}

class ImageReadingRow extends DataClass implements Insertable<ImageReadingRow> {
  final String siteId;
  final String imageKey;
  final String imageUrl;
  final String? attachmentId;
  final String threadId;
  final String postId;
  final int? floor;
  final int imageIndex;
  final String shortLabel;
  final String summaryText;
  final String ocrText;
  final String detailLevel;
  final String source;
  final String model;
  final int promptVersion;
  final int createdAtMs;
  final int updatedAtMs;
  const ImageReadingRow({
    required this.siteId,
    required this.imageKey,
    required this.imageUrl,
    this.attachmentId,
    required this.threadId,
    required this.postId,
    this.floor,
    required this.imageIndex,
    required this.shortLabel,
    required this.summaryText,
    required this.ocrText,
    required this.detailLevel,
    required this.source,
    required this.model,
    required this.promptVersion,
    required this.createdAtMs,
    required this.updatedAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['site_id'] = Variable<String>(siteId);
    map['image_key'] = Variable<String>(imageKey);
    map['image_url'] = Variable<String>(imageUrl);
    if (!nullToAbsent || attachmentId != null) {
      map['attachment_id'] = Variable<String>(attachmentId);
    }
    map['thread_id'] = Variable<String>(threadId);
    map['post_id'] = Variable<String>(postId);
    if (!nullToAbsent || floor != null) {
      map['floor'] = Variable<int>(floor);
    }
    map['image_index'] = Variable<int>(imageIndex);
    map['short_label'] = Variable<String>(shortLabel);
    map['summary_text'] = Variable<String>(summaryText);
    map['ocr_text'] = Variable<String>(ocrText);
    map['detail_level'] = Variable<String>(detailLevel);
    map['source'] = Variable<String>(source);
    map['model'] = Variable<String>(model);
    map['prompt_version'] = Variable<int>(promptVersion);
    map['created_at_ms'] = Variable<int>(createdAtMs);
    map['updated_at_ms'] = Variable<int>(updatedAtMs);
    return map;
  }

  AiImageReadingTableCompanion toCompanion(bool nullToAbsent) {
    return AiImageReadingTableCompanion(
      siteId: Value(siteId),
      imageKey: Value(imageKey),
      imageUrl: Value(imageUrl),
      attachmentId: attachmentId == null && nullToAbsent
          ? const Value.absent()
          : Value(attachmentId),
      threadId: Value(threadId),
      postId: Value(postId),
      floor: floor == null && nullToAbsent
          ? const Value.absent()
          : Value(floor),
      imageIndex: Value(imageIndex),
      shortLabel: Value(shortLabel),
      summaryText: Value(summaryText),
      ocrText: Value(ocrText),
      detailLevel: Value(detailLevel),
      source: Value(source),
      model: Value(model),
      promptVersion: Value(promptVersion),
      createdAtMs: Value(createdAtMs),
      updatedAtMs: Value(updatedAtMs),
    );
  }

  factory ImageReadingRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ImageReadingRow(
      siteId: serializer.fromJson<String>(json['siteId']),
      imageKey: serializer.fromJson<String>(json['imageKey']),
      imageUrl: serializer.fromJson<String>(json['imageUrl']),
      attachmentId: serializer.fromJson<String?>(json['attachmentId']),
      threadId: serializer.fromJson<String>(json['threadId']),
      postId: serializer.fromJson<String>(json['postId']),
      floor: serializer.fromJson<int?>(json['floor']),
      imageIndex: serializer.fromJson<int>(json['imageIndex']),
      shortLabel: serializer.fromJson<String>(json['shortLabel']),
      summaryText: serializer.fromJson<String>(json['summaryText']),
      ocrText: serializer.fromJson<String>(json['ocrText']),
      detailLevel: serializer.fromJson<String>(json['detailLevel']),
      source: serializer.fromJson<String>(json['source']),
      model: serializer.fromJson<String>(json['model']),
      promptVersion: serializer.fromJson<int>(json['promptVersion']),
      createdAtMs: serializer.fromJson<int>(json['createdAtMs']),
      updatedAtMs: serializer.fromJson<int>(json['updatedAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'siteId': serializer.toJson<String>(siteId),
      'imageKey': serializer.toJson<String>(imageKey),
      'imageUrl': serializer.toJson<String>(imageUrl),
      'attachmentId': serializer.toJson<String?>(attachmentId),
      'threadId': serializer.toJson<String>(threadId),
      'postId': serializer.toJson<String>(postId),
      'floor': serializer.toJson<int?>(floor),
      'imageIndex': serializer.toJson<int>(imageIndex),
      'shortLabel': serializer.toJson<String>(shortLabel),
      'summaryText': serializer.toJson<String>(summaryText),
      'ocrText': serializer.toJson<String>(ocrText),
      'detailLevel': serializer.toJson<String>(detailLevel),
      'source': serializer.toJson<String>(source),
      'model': serializer.toJson<String>(model),
      'promptVersion': serializer.toJson<int>(promptVersion),
      'createdAtMs': serializer.toJson<int>(createdAtMs),
      'updatedAtMs': serializer.toJson<int>(updatedAtMs),
    };
  }

  ImageReadingRow copyWith({
    String? siteId,
    String? imageKey,
    String? imageUrl,
    Value<String?> attachmentId = const Value.absent(),
    String? threadId,
    String? postId,
    Value<int?> floor = const Value.absent(),
    int? imageIndex,
    String? shortLabel,
    String? summaryText,
    String? ocrText,
    String? detailLevel,
    String? source,
    String? model,
    int? promptVersion,
    int? createdAtMs,
    int? updatedAtMs,
  }) => ImageReadingRow(
    siteId: siteId ?? this.siteId,
    imageKey: imageKey ?? this.imageKey,
    imageUrl: imageUrl ?? this.imageUrl,
    attachmentId: attachmentId.present ? attachmentId.value : this.attachmentId,
    threadId: threadId ?? this.threadId,
    postId: postId ?? this.postId,
    floor: floor.present ? floor.value : this.floor,
    imageIndex: imageIndex ?? this.imageIndex,
    shortLabel: shortLabel ?? this.shortLabel,
    summaryText: summaryText ?? this.summaryText,
    ocrText: ocrText ?? this.ocrText,
    detailLevel: detailLevel ?? this.detailLevel,
    source: source ?? this.source,
    model: model ?? this.model,
    promptVersion: promptVersion ?? this.promptVersion,
    createdAtMs: createdAtMs ?? this.createdAtMs,
    updatedAtMs: updatedAtMs ?? this.updatedAtMs,
  );
  ImageReadingRow copyWithCompanion(AiImageReadingTableCompanion data) {
    return ImageReadingRow(
      siteId: data.siteId.present ? data.siteId.value : this.siteId,
      imageKey: data.imageKey.present ? data.imageKey.value : this.imageKey,
      imageUrl: data.imageUrl.present ? data.imageUrl.value : this.imageUrl,
      attachmentId: data.attachmentId.present
          ? data.attachmentId.value
          : this.attachmentId,
      threadId: data.threadId.present ? data.threadId.value : this.threadId,
      postId: data.postId.present ? data.postId.value : this.postId,
      floor: data.floor.present ? data.floor.value : this.floor,
      imageIndex: data.imageIndex.present
          ? data.imageIndex.value
          : this.imageIndex,
      shortLabel: data.shortLabel.present
          ? data.shortLabel.value
          : this.shortLabel,
      summaryText: data.summaryText.present
          ? data.summaryText.value
          : this.summaryText,
      ocrText: data.ocrText.present ? data.ocrText.value : this.ocrText,
      detailLevel: data.detailLevel.present
          ? data.detailLevel.value
          : this.detailLevel,
      source: data.source.present ? data.source.value : this.source,
      model: data.model.present ? data.model.value : this.model,
      promptVersion: data.promptVersion.present
          ? data.promptVersion.value
          : this.promptVersion,
      createdAtMs: data.createdAtMs.present
          ? data.createdAtMs.value
          : this.createdAtMs,
      updatedAtMs: data.updatedAtMs.present
          ? data.updatedAtMs.value
          : this.updatedAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ImageReadingRow(')
          ..write('siteId: $siteId, ')
          ..write('imageKey: $imageKey, ')
          ..write('imageUrl: $imageUrl, ')
          ..write('attachmentId: $attachmentId, ')
          ..write('threadId: $threadId, ')
          ..write('postId: $postId, ')
          ..write('floor: $floor, ')
          ..write('imageIndex: $imageIndex, ')
          ..write('shortLabel: $shortLabel, ')
          ..write('summaryText: $summaryText, ')
          ..write('ocrText: $ocrText, ')
          ..write('detailLevel: $detailLevel, ')
          ..write('source: $source, ')
          ..write('model: $model, ')
          ..write('promptVersion: $promptVersion, ')
          ..write('createdAtMs: $createdAtMs, ')
          ..write('updatedAtMs: $updatedAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    siteId,
    imageKey,
    imageUrl,
    attachmentId,
    threadId,
    postId,
    floor,
    imageIndex,
    shortLabel,
    summaryText,
    ocrText,
    detailLevel,
    source,
    model,
    promptVersion,
    createdAtMs,
    updatedAtMs,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ImageReadingRow &&
          other.siteId == this.siteId &&
          other.imageKey == this.imageKey &&
          other.imageUrl == this.imageUrl &&
          other.attachmentId == this.attachmentId &&
          other.threadId == this.threadId &&
          other.postId == this.postId &&
          other.floor == this.floor &&
          other.imageIndex == this.imageIndex &&
          other.shortLabel == this.shortLabel &&
          other.summaryText == this.summaryText &&
          other.ocrText == this.ocrText &&
          other.detailLevel == this.detailLevel &&
          other.source == this.source &&
          other.model == this.model &&
          other.promptVersion == this.promptVersion &&
          other.createdAtMs == this.createdAtMs &&
          other.updatedAtMs == this.updatedAtMs);
}

class AiImageReadingTableCompanion extends UpdateCompanion<ImageReadingRow> {
  final Value<String> siteId;
  final Value<String> imageKey;
  final Value<String> imageUrl;
  final Value<String?> attachmentId;
  final Value<String> threadId;
  final Value<String> postId;
  final Value<int?> floor;
  final Value<int> imageIndex;
  final Value<String> shortLabel;
  final Value<String> summaryText;
  final Value<String> ocrText;
  final Value<String> detailLevel;
  final Value<String> source;
  final Value<String> model;
  final Value<int> promptVersion;
  final Value<int> createdAtMs;
  final Value<int> updatedAtMs;
  final Value<int> rowid;
  const AiImageReadingTableCompanion({
    this.siteId = const Value.absent(),
    this.imageKey = const Value.absent(),
    this.imageUrl = const Value.absent(),
    this.attachmentId = const Value.absent(),
    this.threadId = const Value.absent(),
    this.postId = const Value.absent(),
    this.floor = const Value.absent(),
    this.imageIndex = const Value.absent(),
    this.shortLabel = const Value.absent(),
    this.summaryText = const Value.absent(),
    this.ocrText = const Value.absent(),
    this.detailLevel = const Value.absent(),
    this.source = const Value.absent(),
    this.model = const Value.absent(),
    this.promptVersion = const Value.absent(),
    this.createdAtMs = const Value.absent(),
    this.updatedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AiImageReadingTableCompanion.insert({
    required String siteId,
    required String imageKey,
    required String imageUrl,
    this.attachmentId = const Value.absent(),
    required String threadId,
    required String postId,
    this.floor = const Value.absent(),
    required int imageIndex,
    required String shortLabel,
    required String summaryText,
    required String ocrText,
    required String detailLevel,
    required String source,
    required String model,
    this.promptVersion = const Value.absent(),
    required int createdAtMs,
    required int updatedAtMs,
    this.rowid = const Value.absent(),
  }) : siteId = Value(siteId),
       imageKey = Value(imageKey),
       imageUrl = Value(imageUrl),
       threadId = Value(threadId),
       postId = Value(postId),
       imageIndex = Value(imageIndex),
       shortLabel = Value(shortLabel),
       summaryText = Value(summaryText),
       ocrText = Value(ocrText),
       detailLevel = Value(detailLevel),
       source = Value(source),
       model = Value(model),
       createdAtMs = Value(createdAtMs),
       updatedAtMs = Value(updatedAtMs);
  static Insertable<ImageReadingRow> custom({
    Expression<String>? siteId,
    Expression<String>? imageKey,
    Expression<String>? imageUrl,
    Expression<String>? attachmentId,
    Expression<String>? threadId,
    Expression<String>? postId,
    Expression<int>? floor,
    Expression<int>? imageIndex,
    Expression<String>? shortLabel,
    Expression<String>? summaryText,
    Expression<String>? ocrText,
    Expression<String>? detailLevel,
    Expression<String>? source,
    Expression<String>? model,
    Expression<int>? promptVersion,
    Expression<int>? createdAtMs,
    Expression<int>? updatedAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (siteId != null) 'site_id': siteId,
      if (imageKey != null) 'image_key': imageKey,
      if (imageUrl != null) 'image_url': imageUrl,
      if (attachmentId != null) 'attachment_id': attachmentId,
      if (threadId != null) 'thread_id': threadId,
      if (postId != null) 'post_id': postId,
      if (floor != null) 'floor': floor,
      if (imageIndex != null) 'image_index': imageIndex,
      if (shortLabel != null) 'short_label': shortLabel,
      if (summaryText != null) 'summary_text': summaryText,
      if (ocrText != null) 'ocr_text': ocrText,
      if (detailLevel != null) 'detail_level': detailLevel,
      if (source != null) 'source': source,
      if (model != null) 'model': model,
      if (promptVersion != null) 'prompt_version': promptVersion,
      if (createdAtMs != null) 'created_at_ms': createdAtMs,
      if (updatedAtMs != null) 'updated_at_ms': updatedAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AiImageReadingTableCompanion copyWith({
    Value<String>? siteId,
    Value<String>? imageKey,
    Value<String>? imageUrl,
    Value<String?>? attachmentId,
    Value<String>? threadId,
    Value<String>? postId,
    Value<int?>? floor,
    Value<int>? imageIndex,
    Value<String>? shortLabel,
    Value<String>? summaryText,
    Value<String>? ocrText,
    Value<String>? detailLevel,
    Value<String>? source,
    Value<String>? model,
    Value<int>? promptVersion,
    Value<int>? createdAtMs,
    Value<int>? updatedAtMs,
    Value<int>? rowid,
  }) {
    return AiImageReadingTableCompanion(
      siteId: siteId ?? this.siteId,
      imageKey: imageKey ?? this.imageKey,
      imageUrl: imageUrl ?? this.imageUrl,
      attachmentId: attachmentId ?? this.attachmentId,
      threadId: threadId ?? this.threadId,
      postId: postId ?? this.postId,
      floor: floor ?? this.floor,
      imageIndex: imageIndex ?? this.imageIndex,
      shortLabel: shortLabel ?? this.shortLabel,
      summaryText: summaryText ?? this.summaryText,
      ocrText: ocrText ?? this.ocrText,
      detailLevel: detailLevel ?? this.detailLevel,
      source: source ?? this.source,
      model: model ?? this.model,
      promptVersion: promptVersion ?? this.promptVersion,
      createdAtMs: createdAtMs ?? this.createdAtMs,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (siteId.present) {
      map['site_id'] = Variable<String>(siteId.value);
    }
    if (imageKey.present) {
      map['image_key'] = Variable<String>(imageKey.value);
    }
    if (imageUrl.present) {
      map['image_url'] = Variable<String>(imageUrl.value);
    }
    if (attachmentId.present) {
      map['attachment_id'] = Variable<String>(attachmentId.value);
    }
    if (threadId.present) {
      map['thread_id'] = Variable<String>(threadId.value);
    }
    if (postId.present) {
      map['post_id'] = Variable<String>(postId.value);
    }
    if (floor.present) {
      map['floor'] = Variable<int>(floor.value);
    }
    if (imageIndex.present) {
      map['image_index'] = Variable<int>(imageIndex.value);
    }
    if (shortLabel.present) {
      map['short_label'] = Variable<String>(shortLabel.value);
    }
    if (summaryText.present) {
      map['summary_text'] = Variable<String>(summaryText.value);
    }
    if (ocrText.present) {
      map['ocr_text'] = Variable<String>(ocrText.value);
    }
    if (detailLevel.present) {
      map['detail_level'] = Variable<String>(detailLevel.value);
    }
    if (source.present) {
      map['source'] = Variable<String>(source.value);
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
    if (updatedAtMs.present) {
      map['updated_at_ms'] = Variable<int>(updatedAtMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AiImageReadingTableCompanion(')
          ..write('siteId: $siteId, ')
          ..write('imageKey: $imageKey, ')
          ..write('imageUrl: $imageUrl, ')
          ..write('attachmentId: $attachmentId, ')
          ..write('threadId: $threadId, ')
          ..write('postId: $postId, ')
          ..write('floor: $floor, ')
          ..write('imageIndex: $imageIndex, ')
          ..write('shortLabel: $shortLabel, ')
          ..write('summaryText: $summaryText, ')
          ..write('ocrText: $ocrText, ')
          ..write('detailLevel: $detailLevel, ')
          ..write('source: $source, ')
          ..write('model: $model, ')
          ..write('promptVersion: $promptVersion, ')
          ..write('createdAtMs: $createdAtMs, ')
          ..write('updatedAtMs: $updatedAtMs, ')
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
  late final $DailyReadLogTableTable dailyReadLogTable =
      $DailyReadLogTableTable(this);
  late final $AiThreadQaSessionTableTable aiThreadQaSessionTable =
      $AiThreadQaSessionTableTable(this);
  late final $AiPromptOverrideTableTable aiPromptOverrideTable =
      $AiPromptOverrideTableTable(this);
  late final $AiWatchlistTopicTableTable aiWatchlistTopicTable =
      $AiWatchlistTopicTableTable(this);
  late final $AiDailyRecapTableTable aiDailyRecapTable =
      $AiDailyRecapTableTable(this);
  late final $AiTopicBroadsheetTableTable aiTopicBroadsheetTable =
      $AiTopicBroadsheetTableTable(this);
  late final $AiWatchlistBriefingTableTable aiWatchlistBriefingTable =
      $AiWatchlistBriefingTableTable(this);
  late final $AiLivingArtifactTableTable aiLivingArtifactTable =
      $AiLivingArtifactTableTable(this);
  late final $ForumFavoriteThreadTableTable forumFavoriteThreadTable =
      $ForumFavoriteThreadTableTable(this);
  late final $LocalPostNoteTableTable localPostNoteTable =
      $LocalPostNoteTableTable(this);
  late final $LocalPostHighlightTableTable localPostHighlightTable =
      $LocalPostHighlightTableTable(this);
  late final $ComposeDraftTableTable composeDraftTable =
      $ComposeDraftTableTable(this);
  late final $MyThreadMirrorTableTable myThreadMirrorTable =
      $MyThreadMirrorTableTable(this);
  late final $MyPostMirrorTableTable myPostMirrorTable =
      $MyPostMirrorTableTable(this);
  late final $AuthoredPostSourceTableTable authoredPostSourceTable =
      $AuthoredPostSourceTableTable(this);
  late final $BoardListPageTableTable boardListPageTable =
      $BoardListPageTableTable(this);
  late final $AiImageReadingTableTable aiImageReadingTable =
      $AiImageReadingTableTable(this);
  late final Index postCacheThreadIdx = Index(
    'post_cache_thread_idx',
    'CREATE INDEX post_cache_thread_idx ON post_cache (site_id, thread_id, sort_key)',
  );
  late final Index postCacheAuthorIdx = Index(
    'post_cache_author_idx',
    'CREATE INDEX post_cache_author_idx ON post_cache (site_id, author_id, posted_at_ms)',
  );
  late final Index aiHotRadarLookupIdx = Index(
    'ai_hot_radar_lookup_idx',
    'CREATE INDEX ai_hot_radar_lookup_idx ON ai_hot_radar (site_id, board_scope, generated_at_ms)',
  );
  late final Index llmUsageLogTsIdx = Index(
    'llm_usage_log_ts_idx',
    'CREATE INDEX llm_usage_log_ts_idx ON llm_usage_log (ts_ms)',
  );
  late final Index dailyReadLogDateIdx = Index(
    'daily_read_log_date_idx',
    'CREATE INDEX daily_read_log_date_idx ON daily_read_log (site_id, date_key)',
  );
  late final Index aiLivingArtifactKindIdx = Index(
    'ai_living_artifact_kind_idx',
    'CREATE INDEX ai_living_artifact_kind_idx ON ai_living_artifact (site_id, kind, updated_at_ms)',
  );
  late final Index forumFavoriteThreadOrderIdx = Index(
    'forum_favorite_thread_order_idx',
    'CREATE INDEX forum_favorite_thread_order_idx ON forum_favorite_thread (site_id, page_order)',
  );
  late final Index localPostNoteThreadIdx = Index(
    'local_post_note_thread_idx',
    'CREATE INDEX local_post_note_thread_idx ON local_post_note (site_id, thread_id, floor)',
  );
  late final Index localPostNoteSavedIdx = Index(
    'local_post_note_saved_idx',
    'CREATE INDEX local_post_note_saved_idx ON local_post_note (site_id, saved_at_ms)',
  );
  late final Index localPostHighlightPostIdx = Index(
    'local_post_highlight_post_idx',
    'CREATE INDEX local_post_highlight_post_idx ON local_post_highlight (site_id, post_id)',
  );
  late final Index localPostHighlightThreadIdx = Index(
    'local_post_highlight_thread_idx',
    'CREATE INDEX local_post_highlight_thread_idx ON local_post_highlight (site_id, thread_id)',
  );
  late final Index composeDraftSiteUpdatedIdx = Index(
    'compose_draft_site_updated_idx',
    'CREATE INDEX compose_draft_site_updated_idx ON compose_draft (site_id, updated_at_ms)',
  );
  late final Index composeDraftLookupIdx = Index(
    'compose_draft_lookup_idx',
    'CREATE INDEX compose_draft_lookup_idx ON compose_draft (site_id, kind, thread_id)',
  );
  late final Index myThreadMirrorOrderIdx = Index(
    'my_thread_mirror_order_idx',
    'CREATE INDEX my_thread_mirror_order_idx ON my_thread_mirror (site_id, page_order)',
  );
  late final Index myPostMirrorOrderIdx = Index(
    'my_post_mirror_order_idx',
    'CREATE INDEX my_post_mirror_order_idx ON my_post_mirror (site_id, page_order)',
  );
  late final Index authoredPostSourceThreadIdx = Index(
    'authored_post_source_thread_idx',
    'CREATE INDEX authored_post_source_thread_idx ON authored_post_source (site_id, thread_id)',
  );
  late final Index aiImageReadingThreadIdx = Index(
    'ai_image_reading_thread_idx',
    'CREATE INDEX ai_image_reading_thread_idx ON ai_image_reading (site_id, thread_id)',
  );
  late final Index aiImageReadingPostIdx = Index(
    'ai_image_reading_post_idx',
    'CREATE INDEX ai_image_reading_post_idx ON ai_image_reading (site_id, post_id)',
  );
  late final Index aiImageReadingUpdatedIdx = Index(
    'ai_image_reading_updated_idx',
    'CREATE INDEX ai_image_reading_updated_idx ON ai_image_reading (site_id, updated_at_ms)',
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
    dailyReadLogTable,
    aiThreadQaSessionTable,
    aiPromptOverrideTable,
    aiWatchlistTopicTable,
    aiDailyRecapTable,
    aiTopicBroadsheetTable,
    aiWatchlistBriefingTable,
    aiLivingArtifactTable,
    forumFavoriteThreadTable,
    localPostNoteTable,
    localPostHighlightTable,
    composeDraftTable,
    myThreadMirrorTable,
    myPostMirrorTable,
    authoredPostSourceTable,
    boardListPageTable,
    aiImageReadingTable,
    postCacheThreadIdx,
    postCacheAuthorIdx,
    aiHotRadarLookupIdx,
    llmUsageLogTsIdx,
    dailyReadLogDateIdx,
    aiLivingArtifactKindIdx,
    forumFavoriteThreadOrderIdx,
    localPostNoteThreadIdx,
    localPostNoteSavedIdx,
    localPostHighlightPostIdx,
    localPostHighlightThreadIdx,
    composeDraftSiteUpdatedIdx,
    composeDraftLookupIdx,
    myThreadMirrorOrderIdx,
    myPostMirrorOrderIdx,
    authoredPostSourceThreadIdx,
    aiImageReadingThreadIdx,
    aiImageReadingPostIdx,
    aiImageReadingUpdatedIdx,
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
      Value<String?> clientTagUrl,
      Value<String?> authorPreviewJson,
      required String rawHtml,
      required String contentJson,
      Value<String> plainText,
      required int parserVersion,
      required String contentHash,
      Value<int?> changedAtMs,
      Value<bool> isDeleted,
      Value<bool> canEdit,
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
      Value<String?> clientTagUrl,
      Value<String?> authorPreviewJson,
      Value<String> rawHtml,
      Value<String> contentJson,
      Value<String> plainText,
      Value<int> parserVersion,
      Value<String> contentHash,
      Value<int?> changedAtMs,
      Value<bool> isDeleted,
      Value<bool> canEdit,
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

  ColumnFilters<String> get clientTagUrl => $composableBuilder(
    column: $table.clientTagUrl,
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

  ColumnFilters<String> get plainText => $composableBuilder(
    column: $table.plainText,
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

  ColumnFilters<bool> get canEdit => $composableBuilder(
    column: $table.canEdit,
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

  ColumnOrderings<String> get clientTagUrl => $composableBuilder(
    column: $table.clientTagUrl,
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

  ColumnOrderings<String> get plainText => $composableBuilder(
    column: $table.plainText,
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

  ColumnOrderings<bool> get canEdit => $composableBuilder(
    column: $table.canEdit,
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

  GeneratedColumn<String> get clientTagUrl => $composableBuilder(
    column: $table.clientTagUrl,
    builder: (column) => column,
  );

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

  GeneratedColumn<String> get plainText =>
      $composableBuilder(column: $table.plainText, builder: (column) => column);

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

  GeneratedColumn<bool> get canEdit =>
      $composableBuilder(column: $table.canEdit, builder: (column) => column);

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
                Value<String?> clientTagUrl = const Value.absent(),
                Value<String?> authorPreviewJson = const Value.absent(),
                Value<String> rawHtml = const Value.absent(),
                Value<String> contentJson = const Value.absent(),
                Value<String> plainText = const Value.absent(),
                Value<int> parserVersion = const Value.absent(),
                Value<String> contentHash = const Value.absent(),
                Value<int?> changedAtMs = const Value.absent(),
                Value<bool> isDeleted = const Value.absent(),
                Value<bool> canEdit = const Value.absent(),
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
                clientTagUrl: clientTagUrl,
                authorPreviewJson: authorPreviewJson,
                rawHtml: rawHtml,
                contentJson: contentJson,
                plainText: plainText,
                parserVersion: parserVersion,
                contentHash: contentHash,
                changedAtMs: changedAtMs,
                isDeleted: isDeleted,
                canEdit: canEdit,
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
                Value<String?> clientTagUrl = const Value.absent(),
                Value<String?> authorPreviewJson = const Value.absent(),
                required String rawHtml,
                required String contentJson,
                Value<String> plainText = const Value.absent(),
                required int parserVersion,
                required String contentHash,
                Value<int?> changedAtMs = const Value.absent(),
                Value<bool> isDeleted = const Value.absent(),
                Value<bool> canEdit = const Value.absent(),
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
                clientTagUrl: clientTagUrl,
                authorPreviewJson: authorPreviewJson,
                rawHtml: rawHtml,
                contentJson: contentJson,
                plainText: plainText,
                parserVersion: parserVersion,
                contentHash: contentHash,
                changedAtMs: changedAtMs,
                isDeleted: isDeleted,
                canEdit: canEdit,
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
      Value<bool> hasAttachment,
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
      Value<bool> hasAttachment,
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

  ColumnFilters<bool> get hasAttachment => $composableBuilder(
    column: $table.hasAttachment,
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

  ColumnOrderings<bool> get hasAttachment => $composableBuilder(
    column: $table.hasAttachment,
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

  GeneratedColumn<bool> get hasAttachment => $composableBuilder(
    column: $table.hasAttachment,
    builder: (column) => column,
  );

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
                Value<bool> hasAttachment = const Value.absent(),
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
                hasAttachment: hasAttachment,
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
                Value<bool> hasAttachment = const Value.absent(),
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
                hasAttachment: hasAttachment,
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
      Value<int> activeSeconds,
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
      Value<int> activeSeconds,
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

  ColumnFilters<int> get activeSeconds => $composableBuilder(
    column: $table.activeSeconds,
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

  ColumnOrderings<int> get activeSeconds => $composableBuilder(
    column: $table.activeSeconds,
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

  GeneratedColumn<int> get activeSeconds => $composableBuilder(
    column: $table.activeSeconds,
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
                Value<int> activeSeconds = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ReadStateTableCompanion(
                siteId: siteId,
                threadId: threadId,
                lastReadPostId: lastReadPostId,
                lastReadSortKey: lastReadSortKey,
                lastOpenedAtMs: lastOpenedAtMs,
                lastReadReplyCount: lastReadReplyCount,
                activeSeconds: activeSeconds,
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
                Value<int> activeSeconds = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ReadStateTableCompanion.insert(
                siteId: siteId,
                threadId: threadId,
                lastReadPostId: lastReadPostId,
                lastReadSortKey: lastReadSortKey,
                lastOpenedAtMs: lastOpenedAtMs,
                lastReadReplyCount: lastReadReplyCount,
                activeSeconds: activeSeconds,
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
      Value<String> citationsJson,
      Value<String> suggestedFollowupsJson,
      Value<String> auditSummary,
      Value<String> stepsJson,
      Value<int> elapsedMs,
      Value<String> mode,
      required String model,
      Value<String> promptHash,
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
      Value<String> citationsJson,
      Value<String> suggestedFollowupsJson,
      Value<String> auditSummary,
      Value<String> stepsJson,
      Value<int> elapsedMs,
      Value<String> mode,
      Value<String> model,
      Value<String> promptHash,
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

  ColumnFilters<String> get citationsJson => $composableBuilder(
    column: $table.citationsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get suggestedFollowupsJson => $composableBuilder(
    column: $table.suggestedFollowupsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get auditSummary => $composableBuilder(
    column: $table.auditSummary,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get stepsJson => $composableBuilder(
    column: $table.stepsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get elapsedMs => $composableBuilder(
    column: $table.elapsedMs,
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

  ColumnFilters<String> get promptHash => $composableBuilder(
    column: $table.promptHash,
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

  ColumnOrderings<String> get citationsJson => $composableBuilder(
    column: $table.citationsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get suggestedFollowupsJson => $composableBuilder(
    column: $table.suggestedFollowupsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get auditSummary => $composableBuilder(
    column: $table.auditSummary,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get stepsJson => $composableBuilder(
    column: $table.stepsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get elapsedMs => $composableBuilder(
    column: $table.elapsedMs,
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

  ColumnOrderings<String> get promptHash => $composableBuilder(
    column: $table.promptHash,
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

  GeneratedColumn<String> get citationsJson => $composableBuilder(
    column: $table.citationsJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get suggestedFollowupsJson => $composableBuilder(
    column: $table.suggestedFollowupsJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get auditSummary => $composableBuilder(
    column: $table.auditSummary,
    builder: (column) => column,
  );

  GeneratedColumn<String> get stepsJson =>
      $composableBuilder(column: $table.stepsJson, builder: (column) => column);

  GeneratedColumn<int> get elapsedMs =>
      $composableBuilder(column: $table.elapsedMs, builder: (column) => column);

  GeneratedColumn<String> get mode =>
      $composableBuilder(column: $table.mode, builder: (column) => column);

  GeneratedColumn<String> get model =>
      $composableBuilder(column: $table.model, builder: (column) => column);

  GeneratedColumn<String> get promptHash => $composableBuilder(
    column: $table.promptHash,
    builder: (column) => column,
  );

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
                Value<String> citationsJson = const Value.absent(),
                Value<String> suggestedFollowupsJson = const Value.absent(),
                Value<String> auditSummary = const Value.absent(),
                Value<String> stepsJson = const Value.absent(),
                Value<int> elapsedMs = const Value.absent(),
                Value<String> mode = const Value.absent(),
                Value<String> model = const Value.absent(),
                Value<String> promptHash = const Value.absent(),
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
                citationsJson: citationsJson,
                suggestedFollowupsJson: suggestedFollowupsJson,
                auditSummary: auditSummary,
                stepsJson: stepsJson,
                elapsedMs: elapsedMs,
                mode: mode,
                model: model,
                promptHash: promptHash,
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
                Value<String> citationsJson = const Value.absent(),
                Value<String> suggestedFollowupsJson = const Value.absent(),
                Value<String> auditSummary = const Value.absent(),
                Value<String> stepsJson = const Value.absent(),
                Value<int> elapsedMs = const Value.absent(),
                Value<String> mode = const Value.absent(),
                required String model,
                Value<String> promptHash = const Value.absent(),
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
                citationsJson: citationsJson,
                suggestedFollowupsJson: suggestedFollowupsJson,
                auditSummary: auditSummary,
                stepsJson: stepsJson,
                elapsedMs: elapsedMs,
                mode: mode,
                model: model,
                promptHash: promptHash,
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
typedef $$DailyReadLogTableTableCreateCompanionBuilder =
    DailyReadLogTableCompanion Function({
      required String siteId,
      required String dateKey,
      required String threadId,
      required int firstOpenedAtMs,
      required int lastOpenedAtMs,
      Value<int?> lastReplyCountSeen,
      Value<String?> lastReadPostId,
      Value<int> activeSeconds,
      Value<int> rowid,
    });
typedef $$DailyReadLogTableTableUpdateCompanionBuilder =
    DailyReadLogTableCompanion Function({
      Value<String> siteId,
      Value<String> dateKey,
      Value<String> threadId,
      Value<int> firstOpenedAtMs,
      Value<int> lastOpenedAtMs,
      Value<int?> lastReplyCountSeen,
      Value<String?> lastReadPostId,
      Value<int> activeSeconds,
      Value<int> rowid,
    });

class $$DailyReadLogTableTableFilterComposer
    extends Composer<_$DejavuDatabase, $DailyReadLogTableTable> {
  $$DailyReadLogTableTableFilterComposer({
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

  ColumnFilters<String> get threadId => $composableBuilder(
    column: $table.threadId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get firstOpenedAtMs => $composableBuilder(
    column: $table.firstOpenedAtMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastOpenedAtMs => $composableBuilder(
    column: $table.lastOpenedAtMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastReplyCountSeen => $composableBuilder(
    column: $table.lastReplyCountSeen,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastReadPostId => $composableBuilder(
    column: $table.lastReadPostId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get activeSeconds => $composableBuilder(
    column: $table.activeSeconds,
    builder: (column) => ColumnFilters(column),
  );
}

class $$DailyReadLogTableTableOrderingComposer
    extends Composer<_$DejavuDatabase, $DailyReadLogTableTable> {
  $$DailyReadLogTableTableOrderingComposer({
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

  ColumnOrderings<String> get threadId => $composableBuilder(
    column: $table.threadId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get firstOpenedAtMs => $composableBuilder(
    column: $table.firstOpenedAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastOpenedAtMs => $composableBuilder(
    column: $table.lastOpenedAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastReplyCountSeen => $composableBuilder(
    column: $table.lastReplyCountSeen,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastReadPostId => $composableBuilder(
    column: $table.lastReadPostId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get activeSeconds => $composableBuilder(
    column: $table.activeSeconds,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$DailyReadLogTableTableAnnotationComposer
    extends Composer<_$DejavuDatabase, $DailyReadLogTableTable> {
  $$DailyReadLogTableTableAnnotationComposer({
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

  GeneratedColumn<String> get threadId =>
      $composableBuilder(column: $table.threadId, builder: (column) => column);

  GeneratedColumn<int> get firstOpenedAtMs => $composableBuilder(
    column: $table.firstOpenedAtMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get lastOpenedAtMs => $composableBuilder(
    column: $table.lastOpenedAtMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get lastReplyCountSeen => $composableBuilder(
    column: $table.lastReplyCountSeen,
    builder: (column) => column,
  );

  GeneratedColumn<String> get lastReadPostId => $composableBuilder(
    column: $table.lastReadPostId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get activeSeconds => $composableBuilder(
    column: $table.activeSeconds,
    builder: (column) => column,
  );
}

class $$DailyReadLogTableTableTableManager
    extends
        RootTableManager<
          _$DejavuDatabase,
          $DailyReadLogTableTable,
          DailyReadLogRow,
          $$DailyReadLogTableTableFilterComposer,
          $$DailyReadLogTableTableOrderingComposer,
          $$DailyReadLogTableTableAnnotationComposer,
          $$DailyReadLogTableTableCreateCompanionBuilder,
          $$DailyReadLogTableTableUpdateCompanionBuilder,
          (
            DailyReadLogRow,
            BaseReferences<
              _$DejavuDatabase,
              $DailyReadLogTableTable,
              DailyReadLogRow
            >,
          ),
          DailyReadLogRow,
          PrefetchHooks Function()
        > {
  $$DailyReadLogTableTableTableManager(
    _$DejavuDatabase db,
    $DailyReadLogTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DailyReadLogTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DailyReadLogTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DailyReadLogTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> siteId = const Value.absent(),
                Value<String> dateKey = const Value.absent(),
                Value<String> threadId = const Value.absent(),
                Value<int> firstOpenedAtMs = const Value.absent(),
                Value<int> lastOpenedAtMs = const Value.absent(),
                Value<int?> lastReplyCountSeen = const Value.absent(),
                Value<String?> lastReadPostId = const Value.absent(),
                Value<int> activeSeconds = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DailyReadLogTableCompanion(
                siteId: siteId,
                dateKey: dateKey,
                threadId: threadId,
                firstOpenedAtMs: firstOpenedAtMs,
                lastOpenedAtMs: lastOpenedAtMs,
                lastReplyCountSeen: lastReplyCountSeen,
                lastReadPostId: lastReadPostId,
                activeSeconds: activeSeconds,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String siteId,
                required String dateKey,
                required String threadId,
                required int firstOpenedAtMs,
                required int lastOpenedAtMs,
                Value<int?> lastReplyCountSeen = const Value.absent(),
                Value<String?> lastReadPostId = const Value.absent(),
                Value<int> activeSeconds = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DailyReadLogTableCompanion.insert(
                siteId: siteId,
                dateKey: dateKey,
                threadId: threadId,
                firstOpenedAtMs: firstOpenedAtMs,
                lastOpenedAtMs: lastOpenedAtMs,
                lastReplyCountSeen: lastReplyCountSeen,
                lastReadPostId: lastReadPostId,
                activeSeconds: activeSeconds,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$DailyReadLogTableTable, DailyReadLogRow>(table),
                  BaseReferences<
                    _$DejavuDatabase,
                    $DailyReadLogTableTable,
                    DailyReadLogRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$DailyReadLogTableTableProcessedTableManager =
    ProcessedTableManager<
      _$DejavuDatabase,
      $DailyReadLogTableTable,
      DailyReadLogRow,
      $$DailyReadLogTableTableFilterComposer,
      $$DailyReadLogTableTableOrderingComposer,
      $$DailyReadLogTableTableAnnotationComposer,
      $$DailyReadLogTableTableCreateCompanionBuilder,
      $$DailyReadLogTableTableUpdateCompanionBuilder,
      (
        DailyReadLogRow,
        BaseReferences<
          _$DejavuDatabase,
          $DailyReadLogTableTable,
          DailyReadLogRow
        >,
      ),
      DailyReadLogRow,
      PrefetchHooks Function()
    >;
typedef $$AiThreadQaSessionTableTableCreateCompanionBuilder =
    AiThreadQaSessionTableCompanion Function({
      required String siteId,
      required String threadId,
      required String turnsJson,
      required String postIdsBySequenceJson,
      required String suggestedFollowupsJson,
      required int coveredUntilSortKey,
      required String model,
      required String promptHash,
      required int updatedAtMs,
      Value<int> rowid,
    });
typedef $$AiThreadQaSessionTableTableUpdateCompanionBuilder =
    AiThreadQaSessionTableCompanion Function({
      Value<String> siteId,
      Value<String> threadId,
      Value<String> turnsJson,
      Value<String> postIdsBySequenceJson,
      Value<String> suggestedFollowupsJson,
      Value<int> coveredUntilSortKey,
      Value<String> model,
      Value<String> promptHash,
      Value<int> updatedAtMs,
      Value<int> rowid,
    });

class $$AiThreadQaSessionTableTableFilterComposer
    extends Composer<_$DejavuDatabase, $AiThreadQaSessionTableTable> {
  $$AiThreadQaSessionTableTableFilterComposer({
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

  ColumnFilters<String> get turnsJson => $composableBuilder(
    column: $table.turnsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get postIdsBySequenceJson => $composableBuilder(
    column: $table.postIdsBySequenceJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get suggestedFollowupsJson => $composableBuilder(
    column: $table.suggestedFollowupsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get coveredUntilSortKey => $composableBuilder(
    column: $table.coveredUntilSortKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get model => $composableBuilder(
    column: $table.model,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get promptHash => $composableBuilder(
    column: $table.promptHash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AiThreadQaSessionTableTableOrderingComposer
    extends Composer<_$DejavuDatabase, $AiThreadQaSessionTableTable> {
  $$AiThreadQaSessionTableTableOrderingComposer({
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

  ColumnOrderings<String> get turnsJson => $composableBuilder(
    column: $table.turnsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get postIdsBySequenceJson => $composableBuilder(
    column: $table.postIdsBySequenceJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get suggestedFollowupsJson => $composableBuilder(
    column: $table.suggestedFollowupsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get coveredUntilSortKey => $composableBuilder(
    column: $table.coveredUntilSortKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get model => $composableBuilder(
    column: $table.model,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get promptHash => $composableBuilder(
    column: $table.promptHash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AiThreadQaSessionTableTableAnnotationComposer
    extends Composer<_$DejavuDatabase, $AiThreadQaSessionTableTable> {
  $$AiThreadQaSessionTableTableAnnotationComposer({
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

  GeneratedColumn<String> get turnsJson =>
      $composableBuilder(column: $table.turnsJson, builder: (column) => column);

  GeneratedColumn<String> get postIdsBySequenceJson => $composableBuilder(
    column: $table.postIdsBySequenceJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get suggestedFollowupsJson => $composableBuilder(
    column: $table.suggestedFollowupsJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get coveredUntilSortKey => $composableBuilder(
    column: $table.coveredUntilSortKey,
    builder: (column) => column,
  );

  GeneratedColumn<String> get model =>
      $composableBuilder(column: $table.model, builder: (column) => column);

  GeneratedColumn<String> get promptHash => $composableBuilder(
    column: $table.promptHash,
    builder: (column) => column,
  );

  GeneratedColumn<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => column,
  );
}

class $$AiThreadQaSessionTableTableTableManager
    extends
        RootTableManager<
          _$DejavuDatabase,
          $AiThreadQaSessionTableTable,
          AiThreadQaSessionRow,
          $$AiThreadQaSessionTableTableFilterComposer,
          $$AiThreadQaSessionTableTableOrderingComposer,
          $$AiThreadQaSessionTableTableAnnotationComposer,
          $$AiThreadQaSessionTableTableCreateCompanionBuilder,
          $$AiThreadQaSessionTableTableUpdateCompanionBuilder,
          (
            AiThreadQaSessionRow,
            BaseReferences<
              _$DejavuDatabase,
              $AiThreadQaSessionTableTable,
              AiThreadQaSessionRow
            >,
          ),
          AiThreadQaSessionRow,
          PrefetchHooks Function()
        > {
  $$AiThreadQaSessionTableTableTableManager(
    _$DejavuDatabase db,
    $AiThreadQaSessionTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AiThreadQaSessionTableTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$AiThreadQaSessionTableTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$AiThreadQaSessionTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> siteId = const Value.absent(),
                Value<String> threadId = const Value.absent(),
                Value<String> turnsJson = const Value.absent(),
                Value<String> postIdsBySequenceJson = const Value.absent(),
                Value<String> suggestedFollowupsJson = const Value.absent(),
                Value<int> coveredUntilSortKey = const Value.absent(),
                Value<String> model = const Value.absent(),
                Value<String> promptHash = const Value.absent(),
                Value<int> updatedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AiThreadQaSessionTableCompanion(
                siteId: siteId,
                threadId: threadId,
                turnsJson: turnsJson,
                postIdsBySequenceJson: postIdsBySequenceJson,
                suggestedFollowupsJson: suggestedFollowupsJson,
                coveredUntilSortKey: coveredUntilSortKey,
                model: model,
                promptHash: promptHash,
                updatedAtMs: updatedAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String siteId,
                required String threadId,
                required String turnsJson,
                required String postIdsBySequenceJson,
                required String suggestedFollowupsJson,
                required int coveredUntilSortKey,
                required String model,
                required String promptHash,
                required int updatedAtMs,
                Value<int> rowid = const Value.absent(),
              }) => AiThreadQaSessionTableCompanion.insert(
                siteId: siteId,
                threadId: threadId,
                turnsJson: turnsJson,
                postIdsBySequenceJson: postIdsBySequenceJson,
                suggestedFollowupsJson: suggestedFollowupsJson,
                coveredUntilSortKey: coveredUntilSortKey,
                model: model,
                promptHash: promptHash,
                updatedAtMs: updatedAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $AiThreadQaSessionTableTable,
                    AiThreadQaSessionRow
                  >(table),
                  BaseReferences<
                    _$DejavuDatabase,
                    $AiThreadQaSessionTableTable,
                    AiThreadQaSessionRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AiThreadQaSessionTableTableProcessedTableManager =
    ProcessedTableManager<
      _$DejavuDatabase,
      $AiThreadQaSessionTableTable,
      AiThreadQaSessionRow,
      $$AiThreadQaSessionTableTableFilterComposer,
      $$AiThreadQaSessionTableTableOrderingComposer,
      $$AiThreadQaSessionTableTableAnnotationComposer,
      $$AiThreadQaSessionTableTableCreateCompanionBuilder,
      $$AiThreadQaSessionTableTableUpdateCompanionBuilder,
      (
        AiThreadQaSessionRow,
        BaseReferences<
          _$DejavuDatabase,
          $AiThreadQaSessionTableTable,
          AiThreadQaSessionRow
        >,
      ),
      AiThreadQaSessionRow,
      PrefetchHooks Function()
    >;
typedef $$AiPromptOverrideTableTableCreateCompanionBuilder =
    AiPromptOverrideTableCompanion Function({
      required String promptKey,
      required String customInstruction,
      Value<bool> fullOverride,
      Value<String?> fullSystemPrompt,
      required int updatedAtMs,
      Value<int> rowid,
    });
typedef $$AiPromptOverrideTableTableUpdateCompanionBuilder =
    AiPromptOverrideTableCompanion Function({
      Value<String> promptKey,
      Value<String> customInstruction,
      Value<bool> fullOverride,
      Value<String?> fullSystemPrompt,
      Value<int> updatedAtMs,
      Value<int> rowid,
    });

class $$AiPromptOverrideTableTableFilterComposer
    extends Composer<_$DejavuDatabase, $AiPromptOverrideTableTable> {
  $$AiPromptOverrideTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get promptKey => $composableBuilder(
    column: $table.promptKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get customInstruction => $composableBuilder(
    column: $table.customInstruction,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get fullOverride => $composableBuilder(
    column: $table.fullOverride,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fullSystemPrompt => $composableBuilder(
    column: $table.fullSystemPrompt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AiPromptOverrideTableTableOrderingComposer
    extends Composer<_$DejavuDatabase, $AiPromptOverrideTableTable> {
  $$AiPromptOverrideTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get promptKey => $composableBuilder(
    column: $table.promptKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get customInstruction => $composableBuilder(
    column: $table.customInstruction,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get fullOverride => $composableBuilder(
    column: $table.fullOverride,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fullSystemPrompt => $composableBuilder(
    column: $table.fullSystemPrompt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AiPromptOverrideTableTableAnnotationComposer
    extends Composer<_$DejavuDatabase, $AiPromptOverrideTableTable> {
  $$AiPromptOverrideTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get promptKey =>
      $composableBuilder(column: $table.promptKey, builder: (column) => column);

  GeneratedColumn<String> get customInstruction => $composableBuilder(
    column: $table.customInstruction,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get fullOverride => $composableBuilder(
    column: $table.fullOverride,
    builder: (column) => column,
  );

  GeneratedColumn<String> get fullSystemPrompt => $composableBuilder(
    column: $table.fullSystemPrompt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => column,
  );
}

class $$AiPromptOverrideTableTableTableManager
    extends
        RootTableManager<
          _$DejavuDatabase,
          $AiPromptOverrideTableTable,
          AiPromptOverrideRow,
          $$AiPromptOverrideTableTableFilterComposer,
          $$AiPromptOverrideTableTableOrderingComposer,
          $$AiPromptOverrideTableTableAnnotationComposer,
          $$AiPromptOverrideTableTableCreateCompanionBuilder,
          $$AiPromptOverrideTableTableUpdateCompanionBuilder,
          (
            AiPromptOverrideRow,
            BaseReferences<
              _$DejavuDatabase,
              $AiPromptOverrideTableTable,
              AiPromptOverrideRow
            >,
          ),
          AiPromptOverrideRow,
          PrefetchHooks Function()
        > {
  $$AiPromptOverrideTableTableTableManager(
    _$DejavuDatabase db,
    $AiPromptOverrideTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AiPromptOverrideTableTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$AiPromptOverrideTableTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$AiPromptOverrideTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> promptKey = const Value.absent(),
                Value<String> customInstruction = const Value.absent(),
                Value<bool> fullOverride = const Value.absent(),
                Value<String?> fullSystemPrompt = const Value.absent(),
                Value<int> updatedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AiPromptOverrideTableCompanion(
                promptKey: promptKey,
                customInstruction: customInstruction,
                fullOverride: fullOverride,
                fullSystemPrompt: fullSystemPrompt,
                updatedAtMs: updatedAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String promptKey,
                required String customInstruction,
                Value<bool> fullOverride = const Value.absent(),
                Value<String?> fullSystemPrompt = const Value.absent(),
                required int updatedAtMs,
                Value<int> rowid = const Value.absent(),
              }) => AiPromptOverrideTableCompanion.insert(
                promptKey: promptKey,
                customInstruction: customInstruction,
                fullOverride: fullOverride,
                fullSystemPrompt: fullSystemPrompt,
                updatedAtMs: updatedAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AiPromptOverrideTableTable, AiPromptOverrideRow>(
                    table,
                  ),
                  BaseReferences<
                    _$DejavuDatabase,
                    $AiPromptOverrideTableTable,
                    AiPromptOverrideRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AiPromptOverrideTableTableProcessedTableManager =
    ProcessedTableManager<
      _$DejavuDatabase,
      $AiPromptOverrideTableTable,
      AiPromptOverrideRow,
      $$AiPromptOverrideTableTableFilterComposer,
      $$AiPromptOverrideTableTableOrderingComposer,
      $$AiPromptOverrideTableTableAnnotationComposer,
      $$AiPromptOverrideTableTableCreateCompanionBuilder,
      $$AiPromptOverrideTableTableUpdateCompanionBuilder,
      (
        AiPromptOverrideRow,
        BaseReferences<
          _$DejavuDatabase,
          $AiPromptOverrideTableTable,
          AiPromptOverrideRow
        >,
      ),
      AiPromptOverrideRow,
      PrefetchHooks Function()
    >;
typedef $$AiWatchlistTopicTableTableCreateCompanionBuilder =
    AiWatchlistTopicTableCompanion Function({
      required String siteId,
      required String id,
      required String title,
      required String keywordsJson,
      required String boardScope,
      Value<bool> enabled,
      required int sortOrder,
      required int createdAtMs,
      Value<int> rowid,
    });
typedef $$AiWatchlistTopicTableTableUpdateCompanionBuilder =
    AiWatchlistTopicTableCompanion Function({
      Value<String> siteId,
      Value<String> id,
      Value<String> title,
      Value<String> keywordsJson,
      Value<String> boardScope,
      Value<bool> enabled,
      Value<int> sortOrder,
      Value<int> createdAtMs,
      Value<int> rowid,
    });

class $$AiWatchlistTopicTableTableFilterComposer
    extends Composer<_$DejavuDatabase, $AiWatchlistTopicTableTable> {
  $$AiWatchlistTopicTableTableFilterComposer({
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

  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get keywordsJson => $composableBuilder(
    column: $table.keywordsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get boardScope => $composableBuilder(
    column: $table.boardScope,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get enabled => $composableBuilder(
    column: $table.enabled,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AiWatchlistTopicTableTableOrderingComposer
    extends Composer<_$DejavuDatabase, $AiWatchlistTopicTableTable> {
  $$AiWatchlistTopicTableTableOrderingComposer({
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

  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get keywordsJson => $composableBuilder(
    column: $table.keywordsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get boardScope => $composableBuilder(
    column: $table.boardScope,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get enabled => $composableBuilder(
    column: $table.enabled,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AiWatchlistTopicTableTableAnnotationComposer
    extends Composer<_$DejavuDatabase, $AiWatchlistTopicTableTable> {
  $$AiWatchlistTopicTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get siteId =>
      $composableBuilder(column: $table.siteId, builder: (column) => column);

  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get keywordsJson => $composableBuilder(
    column: $table.keywordsJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get boardScope => $composableBuilder(
    column: $table.boardScope,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get enabled =>
      $composableBuilder(column: $table.enabled, builder: (column) => column);

  GeneratedColumn<int> get sortOrder =>
      $composableBuilder(column: $table.sortOrder, builder: (column) => column);

  GeneratedColumn<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => column,
  );
}

class $$AiWatchlistTopicTableTableTableManager
    extends
        RootTableManager<
          _$DejavuDatabase,
          $AiWatchlistTopicTableTable,
          AiWatchlistTopicRow,
          $$AiWatchlistTopicTableTableFilterComposer,
          $$AiWatchlistTopicTableTableOrderingComposer,
          $$AiWatchlistTopicTableTableAnnotationComposer,
          $$AiWatchlistTopicTableTableCreateCompanionBuilder,
          $$AiWatchlistTopicTableTableUpdateCompanionBuilder,
          (
            AiWatchlistTopicRow,
            BaseReferences<
              _$DejavuDatabase,
              $AiWatchlistTopicTableTable,
              AiWatchlistTopicRow
            >,
          ),
          AiWatchlistTopicRow,
          PrefetchHooks Function()
        > {
  $$AiWatchlistTopicTableTableTableManager(
    _$DejavuDatabase db,
    $AiWatchlistTopicTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AiWatchlistTopicTableTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$AiWatchlistTopicTableTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$AiWatchlistTopicTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> siteId = const Value.absent(),
                Value<String> id = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> keywordsJson = const Value.absent(),
                Value<String> boardScope = const Value.absent(),
                Value<bool> enabled = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<int> createdAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AiWatchlistTopicTableCompanion(
                siteId: siteId,
                id: id,
                title: title,
                keywordsJson: keywordsJson,
                boardScope: boardScope,
                enabled: enabled,
                sortOrder: sortOrder,
                createdAtMs: createdAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String siteId,
                required String id,
                required String title,
                required String keywordsJson,
                required String boardScope,
                Value<bool> enabled = const Value.absent(),
                required int sortOrder,
                required int createdAtMs,
                Value<int> rowid = const Value.absent(),
              }) => AiWatchlistTopicTableCompanion.insert(
                siteId: siteId,
                id: id,
                title: title,
                keywordsJson: keywordsJson,
                boardScope: boardScope,
                enabled: enabled,
                sortOrder: sortOrder,
                createdAtMs: createdAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AiWatchlistTopicTableTable, AiWatchlistTopicRow>(
                    table,
                  ),
                  BaseReferences<
                    _$DejavuDatabase,
                    $AiWatchlistTopicTableTable,
                    AiWatchlistTopicRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AiWatchlistTopicTableTableProcessedTableManager =
    ProcessedTableManager<
      _$DejavuDatabase,
      $AiWatchlistTopicTableTable,
      AiWatchlistTopicRow,
      $$AiWatchlistTopicTableTableFilterComposer,
      $$AiWatchlistTopicTableTableOrderingComposer,
      $$AiWatchlistTopicTableTableAnnotationComposer,
      $$AiWatchlistTopicTableTableCreateCompanionBuilder,
      $$AiWatchlistTopicTableTableUpdateCompanionBuilder,
      (
        AiWatchlistTopicRow,
        BaseReferences<
          _$DejavuDatabase,
          $AiWatchlistTopicTableTable,
          AiWatchlistTopicRow
        >,
      ),
      AiWatchlistTopicRow,
      PrefetchHooks Function()
    >;
typedef $$AiDailyRecapTableTableCreateCompanionBuilder =
    AiDailyRecapTableCompanion Function({
      required String siteId,
      required String dateKey,
      required String recapMd,
      required String readHighlightsJson,
      required String missedHighlightsJson,
      required String followupAlertsJson,
      required String statsJson,
      Value<String> webCitationsJson,
      Value<String> auditSummary,
      Value<String> stepsJson,
      Value<int> elapsedMs,
      required String model,
      required String promptHash,
      required int createdAtMs,
      Value<int> rowid,
    });
typedef $$AiDailyRecapTableTableUpdateCompanionBuilder =
    AiDailyRecapTableCompanion Function({
      Value<String> siteId,
      Value<String> dateKey,
      Value<String> recapMd,
      Value<String> readHighlightsJson,
      Value<String> missedHighlightsJson,
      Value<String> followupAlertsJson,
      Value<String> statsJson,
      Value<String> webCitationsJson,
      Value<String> auditSummary,
      Value<String> stepsJson,
      Value<int> elapsedMs,
      Value<String> model,
      Value<String> promptHash,
      Value<int> createdAtMs,
      Value<int> rowid,
    });

class $$AiDailyRecapTableTableFilterComposer
    extends Composer<_$DejavuDatabase, $AiDailyRecapTableTable> {
  $$AiDailyRecapTableTableFilterComposer({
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

  ColumnFilters<String> get recapMd => $composableBuilder(
    column: $table.recapMd,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get readHighlightsJson => $composableBuilder(
    column: $table.readHighlightsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get missedHighlightsJson => $composableBuilder(
    column: $table.missedHighlightsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get followupAlertsJson => $composableBuilder(
    column: $table.followupAlertsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get statsJson => $composableBuilder(
    column: $table.statsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get webCitationsJson => $composableBuilder(
    column: $table.webCitationsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get auditSummary => $composableBuilder(
    column: $table.auditSummary,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get stepsJson => $composableBuilder(
    column: $table.stepsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get elapsedMs => $composableBuilder(
    column: $table.elapsedMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get model => $composableBuilder(
    column: $table.model,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get promptHash => $composableBuilder(
    column: $table.promptHash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AiDailyRecapTableTableOrderingComposer
    extends Composer<_$DejavuDatabase, $AiDailyRecapTableTable> {
  $$AiDailyRecapTableTableOrderingComposer({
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

  ColumnOrderings<String> get recapMd => $composableBuilder(
    column: $table.recapMd,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get readHighlightsJson => $composableBuilder(
    column: $table.readHighlightsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get missedHighlightsJson => $composableBuilder(
    column: $table.missedHighlightsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get followupAlertsJson => $composableBuilder(
    column: $table.followupAlertsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get statsJson => $composableBuilder(
    column: $table.statsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get webCitationsJson => $composableBuilder(
    column: $table.webCitationsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get auditSummary => $composableBuilder(
    column: $table.auditSummary,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get stepsJson => $composableBuilder(
    column: $table.stepsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get elapsedMs => $composableBuilder(
    column: $table.elapsedMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get model => $composableBuilder(
    column: $table.model,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get promptHash => $composableBuilder(
    column: $table.promptHash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AiDailyRecapTableTableAnnotationComposer
    extends Composer<_$DejavuDatabase, $AiDailyRecapTableTable> {
  $$AiDailyRecapTableTableAnnotationComposer({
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

  GeneratedColumn<String> get recapMd =>
      $composableBuilder(column: $table.recapMd, builder: (column) => column);

  GeneratedColumn<String> get readHighlightsJson => $composableBuilder(
    column: $table.readHighlightsJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get missedHighlightsJson => $composableBuilder(
    column: $table.missedHighlightsJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get followupAlertsJson => $composableBuilder(
    column: $table.followupAlertsJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get statsJson =>
      $composableBuilder(column: $table.statsJson, builder: (column) => column);

  GeneratedColumn<String> get webCitationsJson => $composableBuilder(
    column: $table.webCitationsJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get auditSummary => $composableBuilder(
    column: $table.auditSummary,
    builder: (column) => column,
  );

  GeneratedColumn<String> get stepsJson =>
      $composableBuilder(column: $table.stepsJson, builder: (column) => column);

  GeneratedColumn<int> get elapsedMs =>
      $composableBuilder(column: $table.elapsedMs, builder: (column) => column);

  GeneratedColumn<String> get model =>
      $composableBuilder(column: $table.model, builder: (column) => column);

  GeneratedColumn<String> get promptHash => $composableBuilder(
    column: $table.promptHash,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => column,
  );
}

class $$AiDailyRecapTableTableTableManager
    extends
        RootTableManager<
          _$DejavuDatabase,
          $AiDailyRecapTableTable,
          AiDailyRecapRow,
          $$AiDailyRecapTableTableFilterComposer,
          $$AiDailyRecapTableTableOrderingComposer,
          $$AiDailyRecapTableTableAnnotationComposer,
          $$AiDailyRecapTableTableCreateCompanionBuilder,
          $$AiDailyRecapTableTableUpdateCompanionBuilder,
          (
            AiDailyRecapRow,
            BaseReferences<
              _$DejavuDatabase,
              $AiDailyRecapTableTable,
              AiDailyRecapRow
            >,
          ),
          AiDailyRecapRow,
          PrefetchHooks Function()
        > {
  $$AiDailyRecapTableTableTableManager(
    _$DejavuDatabase db,
    $AiDailyRecapTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AiDailyRecapTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AiDailyRecapTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AiDailyRecapTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> siteId = const Value.absent(),
                Value<String> dateKey = const Value.absent(),
                Value<String> recapMd = const Value.absent(),
                Value<String> readHighlightsJson = const Value.absent(),
                Value<String> missedHighlightsJson = const Value.absent(),
                Value<String> followupAlertsJson = const Value.absent(),
                Value<String> statsJson = const Value.absent(),
                Value<String> webCitationsJson = const Value.absent(),
                Value<String> auditSummary = const Value.absent(),
                Value<String> stepsJson = const Value.absent(),
                Value<int> elapsedMs = const Value.absent(),
                Value<String> model = const Value.absent(),
                Value<String> promptHash = const Value.absent(),
                Value<int> createdAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AiDailyRecapTableCompanion(
                siteId: siteId,
                dateKey: dateKey,
                recapMd: recapMd,
                readHighlightsJson: readHighlightsJson,
                missedHighlightsJson: missedHighlightsJson,
                followupAlertsJson: followupAlertsJson,
                statsJson: statsJson,
                webCitationsJson: webCitationsJson,
                auditSummary: auditSummary,
                stepsJson: stepsJson,
                elapsedMs: elapsedMs,
                model: model,
                promptHash: promptHash,
                createdAtMs: createdAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String siteId,
                required String dateKey,
                required String recapMd,
                required String readHighlightsJson,
                required String missedHighlightsJson,
                required String followupAlertsJson,
                required String statsJson,
                Value<String> webCitationsJson = const Value.absent(),
                Value<String> auditSummary = const Value.absent(),
                Value<String> stepsJson = const Value.absent(),
                Value<int> elapsedMs = const Value.absent(),
                required String model,
                required String promptHash,
                required int createdAtMs,
                Value<int> rowid = const Value.absent(),
              }) => AiDailyRecapTableCompanion.insert(
                siteId: siteId,
                dateKey: dateKey,
                recapMd: recapMd,
                readHighlightsJson: readHighlightsJson,
                missedHighlightsJson: missedHighlightsJson,
                followupAlertsJson: followupAlertsJson,
                statsJson: statsJson,
                webCitationsJson: webCitationsJson,
                auditSummary: auditSummary,
                stepsJson: stepsJson,
                elapsedMs: elapsedMs,
                model: model,
                promptHash: promptHash,
                createdAtMs: createdAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AiDailyRecapTableTable, AiDailyRecapRow>(table),
                  BaseReferences<
                    _$DejavuDatabase,
                    $AiDailyRecapTableTable,
                    AiDailyRecapRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AiDailyRecapTableTableProcessedTableManager =
    ProcessedTableManager<
      _$DejavuDatabase,
      $AiDailyRecapTableTable,
      AiDailyRecapRow,
      $$AiDailyRecapTableTableFilterComposer,
      $$AiDailyRecapTableTableOrderingComposer,
      $$AiDailyRecapTableTableAnnotationComposer,
      $$AiDailyRecapTableTableCreateCompanionBuilder,
      $$AiDailyRecapTableTableUpdateCompanionBuilder,
      (
        AiDailyRecapRow,
        BaseReferences<
          _$DejavuDatabase,
          $AiDailyRecapTableTable,
          AiDailyRecapRow
        >,
      ),
      AiDailyRecapRow,
      PrefetchHooks Function()
    >;
typedef $$AiTopicBroadsheetTableTableCreateCompanionBuilder =
    AiTopicBroadsheetTableCompanion Function({
      required String siteId,
      required String dateKey,
      required String broadsheetMd,
      required String topicsJson,
      required int coveredThreadCount,
      required String model,
      required String promptHash,
      required int createdAtMs,
      Value<int> rowid,
    });
typedef $$AiTopicBroadsheetTableTableUpdateCompanionBuilder =
    AiTopicBroadsheetTableCompanion Function({
      Value<String> siteId,
      Value<String> dateKey,
      Value<String> broadsheetMd,
      Value<String> topicsJson,
      Value<int> coveredThreadCount,
      Value<String> model,
      Value<String> promptHash,
      Value<int> createdAtMs,
      Value<int> rowid,
    });

class $$AiTopicBroadsheetTableTableFilterComposer
    extends Composer<_$DejavuDatabase, $AiTopicBroadsheetTableTable> {
  $$AiTopicBroadsheetTableTableFilterComposer({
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

  ColumnFilters<String> get broadsheetMd => $composableBuilder(
    column: $table.broadsheetMd,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get topicsJson => $composableBuilder(
    column: $table.topicsJson,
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

  ColumnFilters<String> get promptHash => $composableBuilder(
    column: $table.promptHash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AiTopicBroadsheetTableTableOrderingComposer
    extends Composer<_$DejavuDatabase, $AiTopicBroadsheetTableTable> {
  $$AiTopicBroadsheetTableTableOrderingComposer({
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

  ColumnOrderings<String> get broadsheetMd => $composableBuilder(
    column: $table.broadsheetMd,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get topicsJson => $composableBuilder(
    column: $table.topicsJson,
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

  ColumnOrderings<String> get promptHash => $composableBuilder(
    column: $table.promptHash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AiTopicBroadsheetTableTableAnnotationComposer
    extends Composer<_$DejavuDatabase, $AiTopicBroadsheetTableTable> {
  $$AiTopicBroadsheetTableTableAnnotationComposer({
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

  GeneratedColumn<String> get broadsheetMd => $composableBuilder(
    column: $table.broadsheetMd,
    builder: (column) => column,
  );

  GeneratedColumn<String> get topicsJson => $composableBuilder(
    column: $table.topicsJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get coveredThreadCount => $composableBuilder(
    column: $table.coveredThreadCount,
    builder: (column) => column,
  );

  GeneratedColumn<String> get model =>
      $composableBuilder(column: $table.model, builder: (column) => column);

  GeneratedColumn<String> get promptHash => $composableBuilder(
    column: $table.promptHash,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => column,
  );
}

class $$AiTopicBroadsheetTableTableTableManager
    extends
        RootTableManager<
          _$DejavuDatabase,
          $AiTopicBroadsheetTableTable,
          AiTopicBroadsheetRow,
          $$AiTopicBroadsheetTableTableFilterComposer,
          $$AiTopicBroadsheetTableTableOrderingComposer,
          $$AiTopicBroadsheetTableTableAnnotationComposer,
          $$AiTopicBroadsheetTableTableCreateCompanionBuilder,
          $$AiTopicBroadsheetTableTableUpdateCompanionBuilder,
          (
            AiTopicBroadsheetRow,
            BaseReferences<
              _$DejavuDatabase,
              $AiTopicBroadsheetTableTable,
              AiTopicBroadsheetRow
            >,
          ),
          AiTopicBroadsheetRow,
          PrefetchHooks Function()
        > {
  $$AiTopicBroadsheetTableTableTableManager(
    _$DejavuDatabase db,
    $AiTopicBroadsheetTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AiTopicBroadsheetTableTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$AiTopicBroadsheetTableTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$AiTopicBroadsheetTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> siteId = const Value.absent(),
                Value<String> dateKey = const Value.absent(),
                Value<String> broadsheetMd = const Value.absent(),
                Value<String> topicsJson = const Value.absent(),
                Value<int> coveredThreadCount = const Value.absent(),
                Value<String> model = const Value.absent(),
                Value<String> promptHash = const Value.absent(),
                Value<int> createdAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AiTopicBroadsheetTableCompanion(
                siteId: siteId,
                dateKey: dateKey,
                broadsheetMd: broadsheetMd,
                topicsJson: topicsJson,
                coveredThreadCount: coveredThreadCount,
                model: model,
                promptHash: promptHash,
                createdAtMs: createdAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String siteId,
                required String dateKey,
                required String broadsheetMd,
                required String topicsJson,
                required int coveredThreadCount,
                required String model,
                required String promptHash,
                required int createdAtMs,
                Value<int> rowid = const Value.absent(),
              }) => AiTopicBroadsheetTableCompanion.insert(
                siteId: siteId,
                dateKey: dateKey,
                broadsheetMd: broadsheetMd,
                topicsJson: topicsJson,
                coveredThreadCount: coveredThreadCount,
                model: model,
                promptHash: promptHash,
                createdAtMs: createdAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $AiTopicBroadsheetTableTable,
                    AiTopicBroadsheetRow
                  >(table),
                  BaseReferences<
                    _$DejavuDatabase,
                    $AiTopicBroadsheetTableTable,
                    AiTopicBroadsheetRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AiTopicBroadsheetTableTableProcessedTableManager =
    ProcessedTableManager<
      _$DejavuDatabase,
      $AiTopicBroadsheetTableTable,
      AiTopicBroadsheetRow,
      $$AiTopicBroadsheetTableTableFilterComposer,
      $$AiTopicBroadsheetTableTableOrderingComposer,
      $$AiTopicBroadsheetTableTableAnnotationComposer,
      $$AiTopicBroadsheetTableTableCreateCompanionBuilder,
      $$AiTopicBroadsheetTableTableUpdateCompanionBuilder,
      (
        AiTopicBroadsheetRow,
        BaseReferences<
          _$DejavuDatabase,
          $AiTopicBroadsheetTableTable,
          AiTopicBroadsheetRow
        >,
      ),
      AiTopicBroadsheetRow,
      PrefetchHooks Function()
    >;
typedef $$AiWatchlistBriefingTableTableCreateCompanionBuilder =
    AiWatchlistBriefingTableCompanion Function({
      required String siteId,
      required String briefingMd,
      required String hitsJson,
      required String model,
      required String promptHash,
      required int createdAtMs,
      Value<int> rowid,
    });
typedef $$AiWatchlistBriefingTableTableUpdateCompanionBuilder =
    AiWatchlistBriefingTableCompanion Function({
      Value<String> siteId,
      Value<String> briefingMd,
      Value<String> hitsJson,
      Value<String> model,
      Value<String> promptHash,
      Value<int> createdAtMs,
      Value<int> rowid,
    });

class $$AiWatchlistBriefingTableTableFilterComposer
    extends Composer<_$DejavuDatabase, $AiWatchlistBriefingTableTable> {
  $$AiWatchlistBriefingTableTableFilterComposer({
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

  ColumnFilters<String> get briefingMd => $composableBuilder(
    column: $table.briefingMd,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get hitsJson => $composableBuilder(
    column: $table.hitsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get model => $composableBuilder(
    column: $table.model,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get promptHash => $composableBuilder(
    column: $table.promptHash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AiWatchlistBriefingTableTableOrderingComposer
    extends Composer<_$DejavuDatabase, $AiWatchlistBriefingTableTable> {
  $$AiWatchlistBriefingTableTableOrderingComposer({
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

  ColumnOrderings<String> get briefingMd => $composableBuilder(
    column: $table.briefingMd,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get hitsJson => $composableBuilder(
    column: $table.hitsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get model => $composableBuilder(
    column: $table.model,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get promptHash => $composableBuilder(
    column: $table.promptHash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AiWatchlistBriefingTableTableAnnotationComposer
    extends Composer<_$DejavuDatabase, $AiWatchlistBriefingTableTable> {
  $$AiWatchlistBriefingTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get siteId =>
      $composableBuilder(column: $table.siteId, builder: (column) => column);

  GeneratedColumn<String> get briefingMd => $composableBuilder(
    column: $table.briefingMd,
    builder: (column) => column,
  );

  GeneratedColumn<String> get hitsJson =>
      $composableBuilder(column: $table.hitsJson, builder: (column) => column);

  GeneratedColumn<String> get model =>
      $composableBuilder(column: $table.model, builder: (column) => column);

  GeneratedColumn<String> get promptHash => $composableBuilder(
    column: $table.promptHash,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => column,
  );
}

class $$AiWatchlistBriefingTableTableTableManager
    extends
        RootTableManager<
          _$DejavuDatabase,
          $AiWatchlistBriefingTableTable,
          AiWatchlistBriefingRow,
          $$AiWatchlistBriefingTableTableFilterComposer,
          $$AiWatchlistBriefingTableTableOrderingComposer,
          $$AiWatchlistBriefingTableTableAnnotationComposer,
          $$AiWatchlistBriefingTableTableCreateCompanionBuilder,
          $$AiWatchlistBriefingTableTableUpdateCompanionBuilder,
          (
            AiWatchlistBriefingRow,
            BaseReferences<
              _$DejavuDatabase,
              $AiWatchlistBriefingTableTable,
              AiWatchlistBriefingRow
            >,
          ),
          AiWatchlistBriefingRow,
          PrefetchHooks Function()
        > {
  $$AiWatchlistBriefingTableTableTableManager(
    _$DejavuDatabase db,
    $AiWatchlistBriefingTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AiWatchlistBriefingTableTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$AiWatchlistBriefingTableTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$AiWatchlistBriefingTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> siteId = const Value.absent(),
                Value<String> briefingMd = const Value.absent(),
                Value<String> hitsJson = const Value.absent(),
                Value<String> model = const Value.absent(),
                Value<String> promptHash = const Value.absent(),
                Value<int> createdAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AiWatchlistBriefingTableCompanion(
                siteId: siteId,
                briefingMd: briefingMd,
                hitsJson: hitsJson,
                model: model,
                promptHash: promptHash,
                createdAtMs: createdAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String siteId,
                required String briefingMd,
                required String hitsJson,
                required String model,
                required String promptHash,
                required int createdAtMs,
                Value<int> rowid = const Value.absent(),
              }) => AiWatchlistBriefingTableCompanion.insert(
                siteId: siteId,
                briefingMd: briefingMd,
                hitsJson: hitsJson,
                model: model,
                promptHash: promptHash,
                createdAtMs: createdAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $AiWatchlistBriefingTableTable,
                    AiWatchlistBriefingRow
                  >(table),
                  BaseReferences<
                    _$DejavuDatabase,
                    $AiWatchlistBriefingTableTable,
                    AiWatchlistBriefingRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AiWatchlistBriefingTableTableProcessedTableManager =
    ProcessedTableManager<
      _$DejavuDatabase,
      $AiWatchlistBriefingTableTable,
      AiWatchlistBriefingRow,
      $$AiWatchlistBriefingTableTableFilterComposer,
      $$AiWatchlistBriefingTableTableOrderingComposer,
      $$AiWatchlistBriefingTableTableAnnotationComposer,
      $$AiWatchlistBriefingTableTableCreateCompanionBuilder,
      $$AiWatchlistBriefingTableTableUpdateCompanionBuilder,
      (
        AiWatchlistBriefingRow,
        BaseReferences<
          _$DejavuDatabase,
          $AiWatchlistBriefingTableTable,
          AiWatchlistBriefingRow
        >,
      ),
      AiWatchlistBriefingRow,
      PrefetchHooks Function()
    >;
typedef $$AiLivingArtifactTableTableCreateCompanionBuilder =
    AiLivingArtifactTableCompanion Function({
      required String siteId,
      required String id,
      required String kind,
      Value<String?> dateKey,
      required String title,
      Value<String> brief,
      Value<String> boardScope,
      Value<bool> pinned,
      Value<int> watermarkMs,
      Value<int> unreadDeltaCount,
      Value<String> payloadJson,
      Value<String> qaTurnsJson,
      Value<String> promptHash,
      required int createdAtMs,
      required int updatedAtMs,
      Value<int> rowid,
    });
typedef $$AiLivingArtifactTableTableUpdateCompanionBuilder =
    AiLivingArtifactTableCompanion Function({
      Value<String> siteId,
      Value<String> id,
      Value<String> kind,
      Value<String?> dateKey,
      Value<String> title,
      Value<String> brief,
      Value<String> boardScope,
      Value<bool> pinned,
      Value<int> watermarkMs,
      Value<int> unreadDeltaCount,
      Value<String> payloadJson,
      Value<String> qaTurnsJson,
      Value<String> promptHash,
      Value<int> createdAtMs,
      Value<int> updatedAtMs,
      Value<int> rowid,
    });

class $$AiLivingArtifactTableTableFilterComposer
    extends Composer<_$DejavuDatabase, $AiLivingArtifactTableTable> {
  $$AiLivingArtifactTableTableFilterComposer({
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

  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get dateKey => $composableBuilder(
    column: $table.dateKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get brief => $composableBuilder(
    column: $table.brief,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get boardScope => $composableBuilder(
    column: $table.boardScope,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get pinned => $composableBuilder(
    column: $table.pinned,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get watermarkMs => $composableBuilder(
    column: $table.watermarkMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get unreadDeltaCount => $composableBuilder(
    column: $table.unreadDeltaCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get qaTurnsJson => $composableBuilder(
    column: $table.qaTurnsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get promptHash => $composableBuilder(
    column: $table.promptHash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AiLivingArtifactTableTableOrderingComposer
    extends Composer<_$DejavuDatabase, $AiLivingArtifactTableTable> {
  $$AiLivingArtifactTableTableOrderingComposer({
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

  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get dateKey => $composableBuilder(
    column: $table.dateKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get brief => $composableBuilder(
    column: $table.brief,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get boardScope => $composableBuilder(
    column: $table.boardScope,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get pinned => $composableBuilder(
    column: $table.pinned,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get watermarkMs => $composableBuilder(
    column: $table.watermarkMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get unreadDeltaCount => $composableBuilder(
    column: $table.unreadDeltaCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get qaTurnsJson => $composableBuilder(
    column: $table.qaTurnsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get promptHash => $composableBuilder(
    column: $table.promptHash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AiLivingArtifactTableTableAnnotationComposer
    extends Composer<_$DejavuDatabase, $AiLivingArtifactTableTable> {
  $$AiLivingArtifactTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get siteId =>
      $composableBuilder(column: $table.siteId, builder: (column) => column);

  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get dateKey =>
      $composableBuilder(column: $table.dateKey, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get brief =>
      $composableBuilder(column: $table.brief, builder: (column) => column);

  GeneratedColumn<String> get boardScope => $composableBuilder(
    column: $table.boardScope,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get pinned =>
      $composableBuilder(column: $table.pinned, builder: (column) => column);

  GeneratedColumn<int> get watermarkMs => $composableBuilder(
    column: $table.watermarkMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get unreadDeltaCount => $composableBuilder(
    column: $table.unreadDeltaCount,
    builder: (column) => column,
  );

  GeneratedColumn<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get qaTurnsJson => $composableBuilder(
    column: $table.qaTurnsJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get promptHash => $composableBuilder(
    column: $table.promptHash,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => column,
  );
}

class $$AiLivingArtifactTableTableTableManager
    extends
        RootTableManager<
          _$DejavuDatabase,
          $AiLivingArtifactTableTable,
          AiLivingArtifactRow,
          $$AiLivingArtifactTableTableFilterComposer,
          $$AiLivingArtifactTableTableOrderingComposer,
          $$AiLivingArtifactTableTableAnnotationComposer,
          $$AiLivingArtifactTableTableCreateCompanionBuilder,
          $$AiLivingArtifactTableTableUpdateCompanionBuilder,
          (
            AiLivingArtifactRow,
            BaseReferences<
              _$DejavuDatabase,
              $AiLivingArtifactTableTable,
              AiLivingArtifactRow
            >,
          ),
          AiLivingArtifactRow,
          PrefetchHooks Function()
        > {
  $$AiLivingArtifactTableTableTableManager(
    _$DejavuDatabase db,
    $AiLivingArtifactTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AiLivingArtifactTableTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$AiLivingArtifactTableTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$AiLivingArtifactTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> siteId = const Value.absent(),
                Value<String> id = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<String?> dateKey = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> brief = const Value.absent(),
                Value<String> boardScope = const Value.absent(),
                Value<bool> pinned = const Value.absent(),
                Value<int> watermarkMs = const Value.absent(),
                Value<int> unreadDeltaCount = const Value.absent(),
                Value<String> payloadJson = const Value.absent(),
                Value<String> qaTurnsJson = const Value.absent(),
                Value<String> promptHash = const Value.absent(),
                Value<int> createdAtMs = const Value.absent(),
                Value<int> updatedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AiLivingArtifactTableCompanion(
                siteId: siteId,
                id: id,
                kind: kind,
                dateKey: dateKey,
                title: title,
                brief: brief,
                boardScope: boardScope,
                pinned: pinned,
                watermarkMs: watermarkMs,
                unreadDeltaCount: unreadDeltaCount,
                payloadJson: payloadJson,
                qaTurnsJson: qaTurnsJson,
                promptHash: promptHash,
                createdAtMs: createdAtMs,
                updatedAtMs: updatedAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String siteId,
                required String id,
                required String kind,
                Value<String?> dateKey = const Value.absent(),
                required String title,
                Value<String> brief = const Value.absent(),
                Value<String> boardScope = const Value.absent(),
                Value<bool> pinned = const Value.absent(),
                Value<int> watermarkMs = const Value.absent(),
                Value<int> unreadDeltaCount = const Value.absent(),
                Value<String> payloadJson = const Value.absent(),
                Value<String> qaTurnsJson = const Value.absent(),
                Value<String> promptHash = const Value.absent(),
                required int createdAtMs,
                required int updatedAtMs,
                Value<int> rowid = const Value.absent(),
              }) => AiLivingArtifactTableCompanion.insert(
                siteId: siteId,
                id: id,
                kind: kind,
                dateKey: dateKey,
                title: title,
                brief: brief,
                boardScope: boardScope,
                pinned: pinned,
                watermarkMs: watermarkMs,
                unreadDeltaCount: unreadDeltaCount,
                payloadJson: payloadJson,
                qaTurnsJson: qaTurnsJson,
                promptHash: promptHash,
                createdAtMs: createdAtMs,
                updatedAtMs: updatedAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AiLivingArtifactTableTable, AiLivingArtifactRow>(
                    table,
                  ),
                  BaseReferences<
                    _$DejavuDatabase,
                    $AiLivingArtifactTableTable,
                    AiLivingArtifactRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AiLivingArtifactTableTableProcessedTableManager =
    ProcessedTableManager<
      _$DejavuDatabase,
      $AiLivingArtifactTableTable,
      AiLivingArtifactRow,
      $$AiLivingArtifactTableTableFilterComposer,
      $$AiLivingArtifactTableTableOrderingComposer,
      $$AiLivingArtifactTableTableAnnotationComposer,
      $$AiLivingArtifactTableTableCreateCompanionBuilder,
      $$AiLivingArtifactTableTableUpdateCompanionBuilder,
      (
        AiLivingArtifactRow,
        BaseReferences<
          _$DejavuDatabase,
          $AiLivingArtifactTableTable,
          AiLivingArtifactRow
        >,
      ),
      AiLivingArtifactRow,
      PrefetchHooks Function()
    >;
typedef $$ForumFavoriteThreadTableTableCreateCompanionBuilder =
    ForumFavoriteThreadTableCompanion Function({
      required String siteId,
      required String threadId,
      Value<String?> favId,
      required String title,
      required String boardId,
      required String boardName,
      Value<int> replyCount,
      Value<int?> lastPostAtMs,
      Value<String?> lastPoster,
      Value<int> pageOrder,
      required int syncedAtMs,
      Value<int> rowid,
    });
typedef $$ForumFavoriteThreadTableTableUpdateCompanionBuilder =
    ForumFavoriteThreadTableCompanion Function({
      Value<String> siteId,
      Value<String> threadId,
      Value<String?> favId,
      Value<String> title,
      Value<String> boardId,
      Value<String> boardName,
      Value<int> replyCount,
      Value<int?> lastPostAtMs,
      Value<String?> lastPoster,
      Value<int> pageOrder,
      Value<int> syncedAtMs,
      Value<int> rowid,
    });

class $$ForumFavoriteThreadTableTableFilterComposer
    extends Composer<_$DejavuDatabase, $ForumFavoriteThreadTableTable> {
  $$ForumFavoriteThreadTableTableFilterComposer({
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

  ColumnFilters<String> get favId => $composableBuilder(
    column: $table.favId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get boardId => $composableBuilder(
    column: $table.boardId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get boardName => $composableBuilder(
    column: $table.boardName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get replyCount => $composableBuilder(
    column: $table.replyCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastPostAtMs => $composableBuilder(
    column: $table.lastPostAtMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastPoster => $composableBuilder(
    column: $table.lastPoster,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get pageOrder => $composableBuilder(
    column: $table.pageOrder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get syncedAtMs => $composableBuilder(
    column: $table.syncedAtMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ForumFavoriteThreadTableTableOrderingComposer
    extends Composer<_$DejavuDatabase, $ForumFavoriteThreadTableTable> {
  $$ForumFavoriteThreadTableTableOrderingComposer({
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

  ColumnOrderings<String> get favId => $composableBuilder(
    column: $table.favId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get boardId => $composableBuilder(
    column: $table.boardId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get boardName => $composableBuilder(
    column: $table.boardName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get replyCount => $composableBuilder(
    column: $table.replyCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastPostAtMs => $composableBuilder(
    column: $table.lastPostAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastPoster => $composableBuilder(
    column: $table.lastPoster,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get pageOrder => $composableBuilder(
    column: $table.pageOrder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get syncedAtMs => $composableBuilder(
    column: $table.syncedAtMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ForumFavoriteThreadTableTableAnnotationComposer
    extends Composer<_$DejavuDatabase, $ForumFavoriteThreadTableTable> {
  $$ForumFavoriteThreadTableTableAnnotationComposer({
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

  GeneratedColumn<String> get favId =>
      $composableBuilder(column: $table.favId, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get boardId =>
      $composableBuilder(column: $table.boardId, builder: (column) => column);

  GeneratedColumn<String> get boardName =>
      $composableBuilder(column: $table.boardName, builder: (column) => column);

  GeneratedColumn<int> get replyCount => $composableBuilder(
    column: $table.replyCount,
    builder: (column) => column,
  );

  GeneratedColumn<int> get lastPostAtMs => $composableBuilder(
    column: $table.lastPostAtMs,
    builder: (column) => column,
  );

  GeneratedColumn<String> get lastPoster => $composableBuilder(
    column: $table.lastPoster,
    builder: (column) => column,
  );

  GeneratedColumn<int> get pageOrder =>
      $composableBuilder(column: $table.pageOrder, builder: (column) => column);

  GeneratedColumn<int> get syncedAtMs => $composableBuilder(
    column: $table.syncedAtMs,
    builder: (column) => column,
  );
}

class $$ForumFavoriteThreadTableTableTableManager
    extends
        RootTableManager<
          _$DejavuDatabase,
          $ForumFavoriteThreadTableTable,
          ForumFavoriteThreadRow,
          $$ForumFavoriteThreadTableTableFilterComposer,
          $$ForumFavoriteThreadTableTableOrderingComposer,
          $$ForumFavoriteThreadTableTableAnnotationComposer,
          $$ForumFavoriteThreadTableTableCreateCompanionBuilder,
          $$ForumFavoriteThreadTableTableUpdateCompanionBuilder,
          (
            ForumFavoriteThreadRow,
            BaseReferences<
              _$DejavuDatabase,
              $ForumFavoriteThreadTableTable,
              ForumFavoriteThreadRow
            >,
          ),
          ForumFavoriteThreadRow,
          PrefetchHooks Function()
        > {
  $$ForumFavoriteThreadTableTableTableManager(
    _$DejavuDatabase db,
    $ForumFavoriteThreadTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ForumFavoriteThreadTableTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$ForumFavoriteThreadTableTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$ForumFavoriteThreadTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> siteId = const Value.absent(),
                Value<String> threadId = const Value.absent(),
                Value<String?> favId = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> boardId = const Value.absent(),
                Value<String> boardName = const Value.absent(),
                Value<int> replyCount = const Value.absent(),
                Value<int?> lastPostAtMs = const Value.absent(),
                Value<String?> lastPoster = const Value.absent(),
                Value<int> pageOrder = const Value.absent(),
                Value<int> syncedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ForumFavoriteThreadTableCompanion(
                siteId: siteId,
                threadId: threadId,
                favId: favId,
                title: title,
                boardId: boardId,
                boardName: boardName,
                replyCount: replyCount,
                lastPostAtMs: lastPostAtMs,
                lastPoster: lastPoster,
                pageOrder: pageOrder,
                syncedAtMs: syncedAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String siteId,
                required String threadId,
                Value<String?> favId = const Value.absent(),
                required String title,
                required String boardId,
                required String boardName,
                Value<int> replyCount = const Value.absent(),
                Value<int?> lastPostAtMs = const Value.absent(),
                Value<String?> lastPoster = const Value.absent(),
                Value<int> pageOrder = const Value.absent(),
                required int syncedAtMs,
                Value<int> rowid = const Value.absent(),
              }) => ForumFavoriteThreadTableCompanion.insert(
                siteId: siteId,
                threadId: threadId,
                favId: favId,
                title: title,
                boardId: boardId,
                boardName: boardName,
                replyCount: replyCount,
                lastPostAtMs: lastPostAtMs,
                lastPoster: lastPoster,
                pageOrder: pageOrder,
                syncedAtMs: syncedAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $ForumFavoriteThreadTableTable,
                    ForumFavoriteThreadRow
                  >(table),
                  BaseReferences<
                    _$DejavuDatabase,
                    $ForumFavoriteThreadTableTable,
                    ForumFavoriteThreadRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ForumFavoriteThreadTableTableProcessedTableManager =
    ProcessedTableManager<
      _$DejavuDatabase,
      $ForumFavoriteThreadTableTable,
      ForumFavoriteThreadRow,
      $$ForumFavoriteThreadTableTableFilterComposer,
      $$ForumFavoriteThreadTableTableOrderingComposer,
      $$ForumFavoriteThreadTableTableAnnotationComposer,
      $$ForumFavoriteThreadTableTableCreateCompanionBuilder,
      $$ForumFavoriteThreadTableTableUpdateCompanionBuilder,
      (
        ForumFavoriteThreadRow,
        BaseReferences<
          _$DejavuDatabase,
          $ForumFavoriteThreadTableTable,
          ForumFavoriteThreadRow
        >,
      ),
      ForumFavoriteThreadRow,
      PrefetchHooks Function()
    >;
typedef $$LocalPostNoteTableTableCreateCompanionBuilder =
    LocalPostNoteTableCompanion Function({
      required String siteId,
      required String threadId,
      required String postId,
      Value<int?> floor,
      Value<int?> page,
      required String boardId,
      required String boardName,
      required String threadTitle,
      required String authorId,
      required String authorName,
      Value<bool> isOp,
      required int postedAtMs,
      required int savedAtMs,
      required int updatedAtMs,
      required String contentJson,
      Value<String> rawHtml,
      Value<int> parserVersion,
      required String contentHash,
      required String plainText,
      Value<String> noteText,
      Value<bool> explicitBookmark,
      Value<int> imageCount,
      Value<String?> coverImageUrl,
      Value<String?> clientTag,
      Value<String> liveStatus,
      Value<int?> liveCheckedAtMs,
      Value<int> rowid,
    });
typedef $$LocalPostNoteTableTableUpdateCompanionBuilder =
    LocalPostNoteTableCompanion Function({
      Value<String> siteId,
      Value<String> threadId,
      Value<String> postId,
      Value<int?> floor,
      Value<int?> page,
      Value<String> boardId,
      Value<String> boardName,
      Value<String> threadTitle,
      Value<String> authorId,
      Value<String> authorName,
      Value<bool> isOp,
      Value<int> postedAtMs,
      Value<int> savedAtMs,
      Value<int> updatedAtMs,
      Value<String> contentJson,
      Value<String> rawHtml,
      Value<int> parserVersion,
      Value<String> contentHash,
      Value<String> plainText,
      Value<String> noteText,
      Value<bool> explicitBookmark,
      Value<int> imageCount,
      Value<String?> coverImageUrl,
      Value<String?> clientTag,
      Value<String> liveStatus,
      Value<int?> liveCheckedAtMs,
      Value<int> rowid,
    });

class $$LocalPostNoteTableTableFilterComposer
    extends Composer<_$DejavuDatabase, $LocalPostNoteTableTable> {
  $$LocalPostNoteTableTableFilterComposer({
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

  ColumnFilters<String> get postId => $composableBuilder(
    column: $table.postId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get floor => $composableBuilder(
    column: $table.floor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get page => $composableBuilder(
    column: $table.page,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get boardId => $composableBuilder(
    column: $table.boardId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get boardName => $composableBuilder(
    column: $table.boardName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get threadTitle => $composableBuilder(
    column: $table.threadTitle,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get authorId => $composableBuilder(
    column: $table.authorId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get authorName => $composableBuilder(
    column: $table.authorName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isOp => $composableBuilder(
    column: $table.isOp,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get postedAtMs => $composableBuilder(
    column: $table.postedAtMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get savedAtMs => $composableBuilder(
    column: $table.savedAtMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get contentJson => $composableBuilder(
    column: $table.contentJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get rawHtml => $composableBuilder(
    column: $table.rawHtml,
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

  ColumnFilters<String> get plainText => $composableBuilder(
    column: $table.plainText,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get noteText => $composableBuilder(
    column: $table.noteText,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get explicitBookmark => $composableBuilder(
    column: $table.explicitBookmark,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get imageCount => $composableBuilder(
    column: $table.imageCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get coverImageUrl => $composableBuilder(
    column: $table.coverImageUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get clientTag => $composableBuilder(
    column: $table.clientTag,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get liveStatus => $composableBuilder(
    column: $table.liveStatus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get liveCheckedAtMs => $composableBuilder(
    column: $table.liveCheckedAtMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LocalPostNoteTableTableOrderingComposer
    extends Composer<_$DejavuDatabase, $LocalPostNoteTableTable> {
  $$LocalPostNoteTableTableOrderingComposer({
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

  ColumnOrderings<String> get postId => $composableBuilder(
    column: $table.postId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get floor => $composableBuilder(
    column: $table.floor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get page => $composableBuilder(
    column: $table.page,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get boardId => $composableBuilder(
    column: $table.boardId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get boardName => $composableBuilder(
    column: $table.boardName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get threadTitle => $composableBuilder(
    column: $table.threadTitle,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get authorId => $composableBuilder(
    column: $table.authorId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get authorName => $composableBuilder(
    column: $table.authorName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isOp => $composableBuilder(
    column: $table.isOp,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get postedAtMs => $composableBuilder(
    column: $table.postedAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get savedAtMs => $composableBuilder(
    column: $table.savedAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get contentJson => $composableBuilder(
    column: $table.contentJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get rawHtml => $composableBuilder(
    column: $table.rawHtml,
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

  ColumnOrderings<String> get plainText => $composableBuilder(
    column: $table.plainText,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get noteText => $composableBuilder(
    column: $table.noteText,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get explicitBookmark => $composableBuilder(
    column: $table.explicitBookmark,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get imageCount => $composableBuilder(
    column: $table.imageCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get coverImageUrl => $composableBuilder(
    column: $table.coverImageUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get clientTag => $composableBuilder(
    column: $table.clientTag,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get liveStatus => $composableBuilder(
    column: $table.liveStatus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get liveCheckedAtMs => $composableBuilder(
    column: $table.liveCheckedAtMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LocalPostNoteTableTableAnnotationComposer
    extends Composer<_$DejavuDatabase, $LocalPostNoteTableTable> {
  $$LocalPostNoteTableTableAnnotationComposer({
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

  GeneratedColumn<String> get postId =>
      $composableBuilder(column: $table.postId, builder: (column) => column);

  GeneratedColumn<int> get floor =>
      $composableBuilder(column: $table.floor, builder: (column) => column);

  GeneratedColumn<int> get page =>
      $composableBuilder(column: $table.page, builder: (column) => column);

  GeneratedColumn<String> get boardId =>
      $composableBuilder(column: $table.boardId, builder: (column) => column);

  GeneratedColumn<String> get boardName =>
      $composableBuilder(column: $table.boardName, builder: (column) => column);

  GeneratedColumn<String> get threadTitle => $composableBuilder(
    column: $table.threadTitle,
    builder: (column) => column,
  );

  GeneratedColumn<String> get authorId =>
      $composableBuilder(column: $table.authorId, builder: (column) => column);

  GeneratedColumn<String> get authorName => $composableBuilder(
    column: $table.authorName,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isOp =>
      $composableBuilder(column: $table.isOp, builder: (column) => column);

  GeneratedColumn<int> get postedAtMs => $composableBuilder(
    column: $table.postedAtMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get savedAtMs =>
      $composableBuilder(column: $table.savedAtMs, builder: (column) => column);

  GeneratedColumn<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => column,
  );

  GeneratedColumn<String> get contentJson => $composableBuilder(
    column: $table.contentJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get rawHtml =>
      $composableBuilder(column: $table.rawHtml, builder: (column) => column);

  GeneratedColumn<int> get parserVersion => $composableBuilder(
    column: $table.parserVersion,
    builder: (column) => column,
  );

  GeneratedColumn<String> get contentHash => $composableBuilder(
    column: $table.contentHash,
    builder: (column) => column,
  );

  GeneratedColumn<String> get plainText =>
      $composableBuilder(column: $table.plainText, builder: (column) => column);

  GeneratedColumn<String> get noteText =>
      $composableBuilder(column: $table.noteText, builder: (column) => column);

  GeneratedColumn<bool> get explicitBookmark => $composableBuilder(
    column: $table.explicitBookmark,
    builder: (column) => column,
  );

  GeneratedColumn<int> get imageCount => $composableBuilder(
    column: $table.imageCount,
    builder: (column) => column,
  );

  GeneratedColumn<String> get coverImageUrl => $composableBuilder(
    column: $table.coverImageUrl,
    builder: (column) => column,
  );

  GeneratedColumn<String> get clientTag =>
      $composableBuilder(column: $table.clientTag, builder: (column) => column);

  GeneratedColumn<String> get liveStatus => $composableBuilder(
    column: $table.liveStatus,
    builder: (column) => column,
  );

  GeneratedColumn<int> get liveCheckedAtMs => $composableBuilder(
    column: $table.liveCheckedAtMs,
    builder: (column) => column,
  );
}

class $$LocalPostNoteTableTableTableManager
    extends
        RootTableManager<
          _$DejavuDatabase,
          $LocalPostNoteTableTable,
          LocalPostNoteRow,
          $$LocalPostNoteTableTableFilterComposer,
          $$LocalPostNoteTableTableOrderingComposer,
          $$LocalPostNoteTableTableAnnotationComposer,
          $$LocalPostNoteTableTableCreateCompanionBuilder,
          $$LocalPostNoteTableTableUpdateCompanionBuilder,
          (
            LocalPostNoteRow,
            BaseReferences<
              _$DejavuDatabase,
              $LocalPostNoteTableTable,
              LocalPostNoteRow
            >,
          ),
          LocalPostNoteRow,
          PrefetchHooks Function()
        > {
  $$LocalPostNoteTableTableTableManager(
    _$DejavuDatabase db,
    $LocalPostNoteTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalPostNoteTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalPostNoteTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LocalPostNoteTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> siteId = const Value.absent(),
                Value<String> threadId = const Value.absent(),
                Value<String> postId = const Value.absent(),
                Value<int?> floor = const Value.absent(),
                Value<int?> page = const Value.absent(),
                Value<String> boardId = const Value.absent(),
                Value<String> boardName = const Value.absent(),
                Value<String> threadTitle = const Value.absent(),
                Value<String> authorId = const Value.absent(),
                Value<String> authorName = const Value.absent(),
                Value<bool> isOp = const Value.absent(),
                Value<int> postedAtMs = const Value.absent(),
                Value<int> savedAtMs = const Value.absent(),
                Value<int> updatedAtMs = const Value.absent(),
                Value<String> contentJson = const Value.absent(),
                Value<String> rawHtml = const Value.absent(),
                Value<int> parserVersion = const Value.absent(),
                Value<String> contentHash = const Value.absent(),
                Value<String> plainText = const Value.absent(),
                Value<String> noteText = const Value.absent(),
                Value<bool> explicitBookmark = const Value.absent(),
                Value<int> imageCount = const Value.absent(),
                Value<String?> coverImageUrl = const Value.absent(),
                Value<String?> clientTag = const Value.absent(),
                Value<String> liveStatus = const Value.absent(),
                Value<int?> liveCheckedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalPostNoteTableCompanion(
                siteId: siteId,
                threadId: threadId,
                postId: postId,
                floor: floor,
                page: page,
                boardId: boardId,
                boardName: boardName,
                threadTitle: threadTitle,
                authorId: authorId,
                authorName: authorName,
                isOp: isOp,
                postedAtMs: postedAtMs,
                savedAtMs: savedAtMs,
                updatedAtMs: updatedAtMs,
                contentJson: contentJson,
                rawHtml: rawHtml,
                parserVersion: parserVersion,
                contentHash: contentHash,
                plainText: plainText,
                noteText: noteText,
                explicitBookmark: explicitBookmark,
                imageCount: imageCount,
                coverImageUrl: coverImageUrl,
                clientTag: clientTag,
                liveStatus: liveStatus,
                liveCheckedAtMs: liveCheckedAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String siteId,
                required String threadId,
                required String postId,
                Value<int?> floor = const Value.absent(),
                Value<int?> page = const Value.absent(),
                required String boardId,
                required String boardName,
                required String threadTitle,
                required String authorId,
                required String authorName,
                Value<bool> isOp = const Value.absent(),
                required int postedAtMs,
                required int savedAtMs,
                required int updatedAtMs,
                required String contentJson,
                Value<String> rawHtml = const Value.absent(),
                Value<int> parserVersion = const Value.absent(),
                required String contentHash,
                required String plainText,
                Value<String> noteText = const Value.absent(),
                Value<bool> explicitBookmark = const Value.absent(),
                Value<int> imageCount = const Value.absent(),
                Value<String?> coverImageUrl = const Value.absent(),
                Value<String?> clientTag = const Value.absent(),
                Value<String> liveStatus = const Value.absent(),
                Value<int?> liveCheckedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalPostNoteTableCompanion.insert(
                siteId: siteId,
                threadId: threadId,
                postId: postId,
                floor: floor,
                page: page,
                boardId: boardId,
                boardName: boardName,
                threadTitle: threadTitle,
                authorId: authorId,
                authorName: authorName,
                isOp: isOp,
                postedAtMs: postedAtMs,
                savedAtMs: savedAtMs,
                updatedAtMs: updatedAtMs,
                contentJson: contentJson,
                rawHtml: rawHtml,
                parserVersion: parserVersion,
                contentHash: contentHash,
                plainText: plainText,
                noteText: noteText,
                explicitBookmark: explicitBookmark,
                imageCount: imageCount,
                coverImageUrl: coverImageUrl,
                clientTag: clientTag,
                liveStatus: liveStatus,
                liveCheckedAtMs: liveCheckedAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LocalPostNoteTableTable, LocalPostNoteRow>(
                    table,
                  ),
                  BaseReferences<
                    _$DejavuDatabase,
                    $LocalPostNoteTableTable,
                    LocalPostNoteRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LocalPostNoteTableTableProcessedTableManager =
    ProcessedTableManager<
      _$DejavuDatabase,
      $LocalPostNoteTableTable,
      LocalPostNoteRow,
      $$LocalPostNoteTableTableFilterComposer,
      $$LocalPostNoteTableTableOrderingComposer,
      $$LocalPostNoteTableTableAnnotationComposer,
      $$LocalPostNoteTableTableCreateCompanionBuilder,
      $$LocalPostNoteTableTableUpdateCompanionBuilder,
      (
        LocalPostNoteRow,
        BaseReferences<
          _$DejavuDatabase,
          $LocalPostNoteTableTable,
          LocalPostNoteRow
        >,
      ),
      LocalPostNoteRow,
      PrefetchHooks Function()
    >;
typedef $$LocalPostHighlightTableTableCreateCompanionBuilder =
    LocalPostHighlightTableCompanion Function({
      required String id,
      required String siteId,
      required String threadId,
      required String postId,
      required String color,
      required int blockIndex,
      required int startOffset,
      required int endOffset,
      required String exactText,
      Value<String> prefix,
      Value<String> suffix,
      Value<String> noteText,
      required int createdAtMs,
      required int updatedAtMs,
      Value<int> rowid,
    });
typedef $$LocalPostHighlightTableTableUpdateCompanionBuilder =
    LocalPostHighlightTableCompanion Function({
      Value<String> id,
      Value<String> siteId,
      Value<String> threadId,
      Value<String> postId,
      Value<String> color,
      Value<int> blockIndex,
      Value<int> startOffset,
      Value<int> endOffset,
      Value<String> exactText,
      Value<String> prefix,
      Value<String> suffix,
      Value<String> noteText,
      Value<int> createdAtMs,
      Value<int> updatedAtMs,
      Value<int> rowid,
    });

class $$LocalPostHighlightTableTableFilterComposer
    extends Composer<_$DejavuDatabase, $LocalPostHighlightTableTable> {
  $$LocalPostHighlightTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get siteId => $composableBuilder(
    column: $table.siteId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get threadId => $composableBuilder(
    column: $table.threadId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get postId => $composableBuilder(
    column: $table.postId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get color => $composableBuilder(
    column: $table.color,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get blockIndex => $composableBuilder(
    column: $table.blockIndex,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get startOffset => $composableBuilder(
    column: $table.startOffset,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get endOffset => $composableBuilder(
    column: $table.endOffset,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get exactText => $composableBuilder(
    column: $table.exactText,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get prefix => $composableBuilder(
    column: $table.prefix,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get suffix => $composableBuilder(
    column: $table.suffix,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get noteText => $composableBuilder(
    column: $table.noteText,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LocalPostHighlightTableTableOrderingComposer
    extends Composer<_$DejavuDatabase, $LocalPostHighlightTableTable> {
  $$LocalPostHighlightTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get siteId => $composableBuilder(
    column: $table.siteId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get threadId => $composableBuilder(
    column: $table.threadId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get postId => $composableBuilder(
    column: $table.postId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get color => $composableBuilder(
    column: $table.color,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get blockIndex => $composableBuilder(
    column: $table.blockIndex,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get startOffset => $composableBuilder(
    column: $table.startOffset,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get endOffset => $composableBuilder(
    column: $table.endOffset,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get exactText => $composableBuilder(
    column: $table.exactText,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get prefix => $composableBuilder(
    column: $table.prefix,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get suffix => $composableBuilder(
    column: $table.suffix,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get noteText => $composableBuilder(
    column: $table.noteText,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LocalPostHighlightTableTableAnnotationComposer
    extends Composer<_$DejavuDatabase, $LocalPostHighlightTableTable> {
  $$LocalPostHighlightTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get siteId =>
      $composableBuilder(column: $table.siteId, builder: (column) => column);

  GeneratedColumn<String> get threadId =>
      $composableBuilder(column: $table.threadId, builder: (column) => column);

  GeneratedColumn<String> get postId =>
      $composableBuilder(column: $table.postId, builder: (column) => column);

  GeneratedColumn<String> get color =>
      $composableBuilder(column: $table.color, builder: (column) => column);

  GeneratedColumn<int> get blockIndex => $composableBuilder(
    column: $table.blockIndex,
    builder: (column) => column,
  );

  GeneratedColumn<int> get startOffset => $composableBuilder(
    column: $table.startOffset,
    builder: (column) => column,
  );

  GeneratedColumn<int> get endOffset =>
      $composableBuilder(column: $table.endOffset, builder: (column) => column);

  GeneratedColumn<String> get exactText =>
      $composableBuilder(column: $table.exactText, builder: (column) => column);

  GeneratedColumn<String> get prefix =>
      $composableBuilder(column: $table.prefix, builder: (column) => column);

  GeneratedColumn<String> get suffix =>
      $composableBuilder(column: $table.suffix, builder: (column) => column);

  GeneratedColumn<String> get noteText =>
      $composableBuilder(column: $table.noteText, builder: (column) => column);

  GeneratedColumn<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => column,
  );
}

class $$LocalPostHighlightTableTableTableManager
    extends
        RootTableManager<
          _$DejavuDatabase,
          $LocalPostHighlightTableTable,
          LocalPostHighlightRow,
          $$LocalPostHighlightTableTableFilterComposer,
          $$LocalPostHighlightTableTableOrderingComposer,
          $$LocalPostHighlightTableTableAnnotationComposer,
          $$LocalPostHighlightTableTableCreateCompanionBuilder,
          $$LocalPostHighlightTableTableUpdateCompanionBuilder,
          (
            LocalPostHighlightRow,
            BaseReferences<
              _$DejavuDatabase,
              $LocalPostHighlightTableTable,
              LocalPostHighlightRow
            >,
          ),
          LocalPostHighlightRow,
          PrefetchHooks Function()
        > {
  $$LocalPostHighlightTableTableTableManager(
    _$DejavuDatabase db,
    $LocalPostHighlightTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalPostHighlightTableTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$LocalPostHighlightTableTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$LocalPostHighlightTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> siteId = const Value.absent(),
                Value<String> threadId = const Value.absent(),
                Value<String> postId = const Value.absent(),
                Value<String> color = const Value.absent(),
                Value<int> blockIndex = const Value.absent(),
                Value<int> startOffset = const Value.absent(),
                Value<int> endOffset = const Value.absent(),
                Value<String> exactText = const Value.absent(),
                Value<String> prefix = const Value.absent(),
                Value<String> suffix = const Value.absent(),
                Value<String> noteText = const Value.absent(),
                Value<int> createdAtMs = const Value.absent(),
                Value<int> updatedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalPostHighlightTableCompanion(
                id: id,
                siteId: siteId,
                threadId: threadId,
                postId: postId,
                color: color,
                blockIndex: blockIndex,
                startOffset: startOffset,
                endOffset: endOffset,
                exactText: exactText,
                prefix: prefix,
                suffix: suffix,
                noteText: noteText,
                createdAtMs: createdAtMs,
                updatedAtMs: updatedAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String siteId,
                required String threadId,
                required String postId,
                required String color,
                required int blockIndex,
                required int startOffset,
                required int endOffset,
                required String exactText,
                Value<String> prefix = const Value.absent(),
                Value<String> suffix = const Value.absent(),
                Value<String> noteText = const Value.absent(),
                required int createdAtMs,
                required int updatedAtMs,
                Value<int> rowid = const Value.absent(),
              }) => LocalPostHighlightTableCompanion.insert(
                id: id,
                siteId: siteId,
                threadId: threadId,
                postId: postId,
                color: color,
                blockIndex: blockIndex,
                startOffset: startOffset,
                endOffset: endOffset,
                exactText: exactText,
                prefix: prefix,
                suffix: suffix,
                noteText: noteText,
                createdAtMs: createdAtMs,
                updatedAtMs: updatedAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $LocalPostHighlightTableTable,
                    LocalPostHighlightRow
                  >(table),
                  BaseReferences<
                    _$DejavuDatabase,
                    $LocalPostHighlightTableTable,
                    LocalPostHighlightRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LocalPostHighlightTableTableProcessedTableManager =
    ProcessedTableManager<
      _$DejavuDatabase,
      $LocalPostHighlightTableTable,
      LocalPostHighlightRow,
      $$LocalPostHighlightTableTableFilterComposer,
      $$LocalPostHighlightTableTableOrderingComposer,
      $$LocalPostHighlightTableTableAnnotationComposer,
      $$LocalPostHighlightTableTableCreateCompanionBuilder,
      $$LocalPostHighlightTableTableUpdateCompanionBuilder,
      (
        LocalPostHighlightRow,
        BaseReferences<
          _$DejavuDatabase,
          $LocalPostHighlightTableTable,
          LocalPostHighlightRow
        >,
      ),
      LocalPostHighlightRow,
      PrefetchHooks Function()
    >;
typedef $$ComposeDraftTableTableCreateCompanionBuilder =
    ComposeDraftTableCompanion Function({
      required String id,
      required String siteId,
      required String kind,
      required String boardId,
      Value<String> boardName,
      Value<String?> threadId,
      Value<String> threadTitle,
      Value<String?> typeId,
      Value<String> subject,
      Value<String> markdownBody,
      Value<String?> targetPostId,
      Value<int?> targetFloor,
      Value<String?> targetAuthor,
      Value<String?> targetTimeText,
      Value<String> targetExcerpt,
      Value<String> targetMode,
      Value<String> attachmentsJson,
      Value<String> optionsJson,
      required int updatedAtMs,
      required int createdAtMs,
      Value<int> rowid,
    });
typedef $$ComposeDraftTableTableUpdateCompanionBuilder =
    ComposeDraftTableCompanion Function({
      Value<String> id,
      Value<String> siteId,
      Value<String> kind,
      Value<String> boardId,
      Value<String> boardName,
      Value<String?> threadId,
      Value<String> threadTitle,
      Value<String?> typeId,
      Value<String> subject,
      Value<String> markdownBody,
      Value<String?> targetPostId,
      Value<int?> targetFloor,
      Value<String?> targetAuthor,
      Value<String?> targetTimeText,
      Value<String> targetExcerpt,
      Value<String> targetMode,
      Value<String> attachmentsJson,
      Value<String> optionsJson,
      Value<int> updatedAtMs,
      Value<int> createdAtMs,
      Value<int> rowid,
    });

class $$ComposeDraftTableTableFilterComposer
    extends Composer<_$DejavuDatabase, $ComposeDraftTableTable> {
  $$ComposeDraftTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get siteId => $composableBuilder(
    column: $table.siteId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get boardId => $composableBuilder(
    column: $table.boardId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get boardName => $composableBuilder(
    column: $table.boardName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get threadId => $composableBuilder(
    column: $table.threadId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get threadTitle => $composableBuilder(
    column: $table.threadTitle,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get typeId => $composableBuilder(
    column: $table.typeId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get subject => $composableBuilder(
    column: $table.subject,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get markdownBody => $composableBuilder(
    column: $table.markdownBody,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get targetPostId => $composableBuilder(
    column: $table.targetPostId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get targetFloor => $composableBuilder(
    column: $table.targetFloor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get targetAuthor => $composableBuilder(
    column: $table.targetAuthor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get targetTimeText => $composableBuilder(
    column: $table.targetTimeText,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get targetExcerpt => $composableBuilder(
    column: $table.targetExcerpt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get targetMode => $composableBuilder(
    column: $table.targetMode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get attachmentsJson => $composableBuilder(
    column: $table.attachmentsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get optionsJson => $composableBuilder(
    column: $table.optionsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ComposeDraftTableTableOrderingComposer
    extends Composer<_$DejavuDatabase, $ComposeDraftTableTable> {
  $$ComposeDraftTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get siteId => $composableBuilder(
    column: $table.siteId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get boardId => $composableBuilder(
    column: $table.boardId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get boardName => $composableBuilder(
    column: $table.boardName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get threadId => $composableBuilder(
    column: $table.threadId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get threadTitle => $composableBuilder(
    column: $table.threadTitle,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get typeId => $composableBuilder(
    column: $table.typeId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get subject => $composableBuilder(
    column: $table.subject,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get markdownBody => $composableBuilder(
    column: $table.markdownBody,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get targetPostId => $composableBuilder(
    column: $table.targetPostId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get targetFloor => $composableBuilder(
    column: $table.targetFloor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get targetAuthor => $composableBuilder(
    column: $table.targetAuthor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get targetTimeText => $composableBuilder(
    column: $table.targetTimeText,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get targetExcerpt => $composableBuilder(
    column: $table.targetExcerpt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get targetMode => $composableBuilder(
    column: $table.targetMode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get attachmentsJson => $composableBuilder(
    column: $table.attachmentsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get optionsJson => $composableBuilder(
    column: $table.optionsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ComposeDraftTableTableAnnotationComposer
    extends Composer<_$DejavuDatabase, $ComposeDraftTableTable> {
  $$ComposeDraftTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get siteId =>
      $composableBuilder(column: $table.siteId, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get boardId =>
      $composableBuilder(column: $table.boardId, builder: (column) => column);

  GeneratedColumn<String> get boardName =>
      $composableBuilder(column: $table.boardName, builder: (column) => column);

  GeneratedColumn<String> get threadId =>
      $composableBuilder(column: $table.threadId, builder: (column) => column);

  GeneratedColumn<String> get threadTitle => $composableBuilder(
    column: $table.threadTitle,
    builder: (column) => column,
  );

  GeneratedColumn<String> get typeId =>
      $composableBuilder(column: $table.typeId, builder: (column) => column);

  GeneratedColumn<String> get subject =>
      $composableBuilder(column: $table.subject, builder: (column) => column);

  GeneratedColumn<String> get markdownBody => $composableBuilder(
    column: $table.markdownBody,
    builder: (column) => column,
  );

  GeneratedColumn<String> get targetPostId => $composableBuilder(
    column: $table.targetPostId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get targetFloor => $composableBuilder(
    column: $table.targetFloor,
    builder: (column) => column,
  );

  GeneratedColumn<String> get targetAuthor => $composableBuilder(
    column: $table.targetAuthor,
    builder: (column) => column,
  );

  GeneratedColumn<String> get targetTimeText => $composableBuilder(
    column: $table.targetTimeText,
    builder: (column) => column,
  );

  GeneratedColumn<String> get targetExcerpt => $composableBuilder(
    column: $table.targetExcerpt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get targetMode => $composableBuilder(
    column: $table.targetMode,
    builder: (column) => column,
  );

  GeneratedColumn<String> get attachmentsJson => $composableBuilder(
    column: $table.attachmentsJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get optionsJson => $composableBuilder(
    column: $table.optionsJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAtMs => $composableBuilder(
    column: $table.createdAtMs,
    builder: (column) => column,
  );
}

class $$ComposeDraftTableTableTableManager
    extends
        RootTableManager<
          _$DejavuDatabase,
          $ComposeDraftTableTable,
          ComposeDraftRow,
          $$ComposeDraftTableTableFilterComposer,
          $$ComposeDraftTableTableOrderingComposer,
          $$ComposeDraftTableTableAnnotationComposer,
          $$ComposeDraftTableTableCreateCompanionBuilder,
          $$ComposeDraftTableTableUpdateCompanionBuilder,
          (
            ComposeDraftRow,
            BaseReferences<
              _$DejavuDatabase,
              $ComposeDraftTableTable,
              ComposeDraftRow
            >,
          ),
          ComposeDraftRow,
          PrefetchHooks Function()
        > {
  $$ComposeDraftTableTableTableManager(
    _$DejavuDatabase db,
    $ComposeDraftTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ComposeDraftTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ComposeDraftTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ComposeDraftTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> siteId = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<String> boardId = const Value.absent(),
                Value<String> boardName = const Value.absent(),
                Value<String?> threadId = const Value.absent(),
                Value<String> threadTitle = const Value.absent(),
                Value<String?> typeId = const Value.absent(),
                Value<String> subject = const Value.absent(),
                Value<String> markdownBody = const Value.absent(),
                Value<String?> targetPostId = const Value.absent(),
                Value<int?> targetFloor = const Value.absent(),
                Value<String?> targetAuthor = const Value.absent(),
                Value<String?> targetTimeText = const Value.absent(),
                Value<String> targetExcerpt = const Value.absent(),
                Value<String> targetMode = const Value.absent(),
                Value<String> attachmentsJson = const Value.absent(),
                Value<String> optionsJson = const Value.absent(),
                Value<int> updatedAtMs = const Value.absent(),
                Value<int> createdAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ComposeDraftTableCompanion(
                id: id,
                siteId: siteId,
                kind: kind,
                boardId: boardId,
                boardName: boardName,
                threadId: threadId,
                threadTitle: threadTitle,
                typeId: typeId,
                subject: subject,
                markdownBody: markdownBody,
                targetPostId: targetPostId,
                targetFloor: targetFloor,
                targetAuthor: targetAuthor,
                targetTimeText: targetTimeText,
                targetExcerpt: targetExcerpt,
                targetMode: targetMode,
                attachmentsJson: attachmentsJson,
                optionsJson: optionsJson,
                updatedAtMs: updatedAtMs,
                createdAtMs: createdAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String siteId,
                required String kind,
                required String boardId,
                Value<String> boardName = const Value.absent(),
                Value<String?> threadId = const Value.absent(),
                Value<String> threadTitle = const Value.absent(),
                Value<String?> typeId = const Value.absent(),
                Value<String> subject = const Value.absent(),
                Value<String> markdownBody = const Value.absent(),
                Value<String?> targetPostId = const Value.absent(),
                Value<int?> targetFloor = const Value.absent(),
                Value<String?> targetAuthor = const Value.absent(),
                Value<String?> targetTimeText = const Value.absent(),
                Value<String> targetExcerpt = const Value.absent(),
                Value<String> targetMode = const Value.absent(),
                Value<String> attachmentsJson = const Value.absent(),
                Value<String> optionsJson = const Value.absent(),
                required int updatedAtMs,
                required int createdAtMs,
                Value<int> rowid = const Value.absent(),
              }) => ComposeDraftTableCompanion.insert(
                id: id,
                siteId: siteId,
                kind: kind,
                boardId: boardId,
                boardName: boardName,
                threadId: threadId,
                threadTitle: threadTitle,
                typeId: typeId,
                subject: subject,
                markdownBody: markdownBody,
                targetPostId: targetPostId,
                targetFloor: targetFloor,
                targetAuthor: targetAuthor,
                targetTimeText: targetTimeText,
                targetExcerpt: targetExcerpt,
                targetMode: targetMode,
                attachmentsJson: attachmentsJson,
                optionsJson: optionsJson,
                updatedAtMs: updatedAtMs,
                createdAtMs: createdAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ComposeDraftTableTable, ComposeDraftRow>(table),
                  BaseReferences<
                    _$DejavuDatabase,
                    $ComposeDraftTableTable,
                    ComposeDraftRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ComposeDraftTableTableProcessedTableManager =
    ProcessedTableManager<
      _$DejavuDatabase,
      $ComposeDraftTableTable,
      ComposeDraftRow,
      $$ComposeDraftTableTableFilterComposer,
      $$ComposeDraftTableTableOrderingComposer,
      $$ComposeDraftTableTableAnnotationComposer,
      $$ComposeDraftTableTableCreateCompanionBuilder,
      $$ComposeDraftTableTableUpdateCompanionBuilder,
      (
        ComposeDraftRow,
        BaseReferences<
          _$DejavuDatabase,
          $ComposeDraftTableTable,
          ComposeDraftRow
        >,
      ),
      ComposeDraftRow,
      PrefetchHooks Function()
    >;
typedef $$MyThreadMirrorTableTableCreateCompanionBuilder =
    MyThreadMirrorTableCompanion Function({
      required String siteId,
      required String threadId,
      required String title,
      required String boardId,
      Value<String> boardName,
      Value<String> status,
      Value<String> statusLabel,
      Value<String> lastPosterName,
      Value<int?> lastPostAtMs,
      Value<bool> isLocked,
      Value<int> pageOrder,
      required int syncedAtMs,
      Value<int> rowid,
    });
typedef $$MyThreadMirrorTableTableUpdateCompanionBuilder =
    MyThreadMirrorTableCompanion Function({
      Value<String> siteId,
      Value<String> threadId,
      Value<String> title,
      Value<String> boardId,
      Value<String> boardName,
      Value<String> status,
      Value<String> statusLabel,
      Value<String> lastPosterName,
      Value<int?> lastPostAtMs,
      Value<bool> isLocked,
      Value<int> pageOrder,
      Value<int> syncedAtMs,
      Value<int> rowid,
    });

class $$MyThreadMirrorTableTableFilterComposer
    extends Composer<_$DejavuDatabase, $MyThreadMirrorTableTable> {
  $$MyThreadMirrorTableTableFilterComposer({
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

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get boardId => $composableBuilder(
    column: $table.boardId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get boardName => $composableBuilder(
    column: $table.boardName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get statusLabel => $composableBuilder(
    column: $table.statusLabel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastPosterName => $composableBuilder(
    column: $table.lastPosterName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastPostAtMs => $composableBuilder(
    column: $table.lastPostAtMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isLocked => $composableBuilder(
    column: $table.isLocked,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get pageOrder => $composableBuilder(
    column: $table.pageOrder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get syncedAtMs => $composableBuilder(
    column: $table.syncedAtMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$MyThreadMirrorTableTableOrderingComposer
    extends Composer<_$DejavuDatabase, $MyThreadMirrorTableTable> {
  $$MyThreadMirrorTableTableOrderingComposer({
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

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get boardId => $composableBuilder(
    column: $table.boardId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get boardName => $composableBuilder(
    column: $table.boardName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get statusLabel => $composableBuilder(
    column: $table.statusLabel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastPosterName => $composableBuilder(
    column: $table.lastPosterName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastPostAtMs => $composableBuilder(
    column: $table.lastPostAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isLocked => $composableBuilder(
    column: $table.isLocked,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get pageOrder => $composableBuilder(
    column: $table.pageOrder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get syncedAtMs => $composableBuilder(
    column: $table.syncedAtMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$MyThreadMirrorTableTableAnnotationComposer
    extends Composer<_$DejavuDatabase, $MyThreadMirrorTableTable> {
  $$MyThreadMirrorTableTableAnnotationComposer({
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

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get boardId =>
      $composableBuilder(column: $table.boardId, builder: (column) => column);

  GeneratedColumn<String> get boardName =>
      $composableBuilder(column: $table.boardName, builder: (column) => column);

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<String> get statusLabel => $composableBuilder(
    column: $table.statusLabel,
    builder: (column) => column,
  );

  GeneratedColumn<String> get lastPosterName => $composableBuilder(
    column: $table.lastPosterName,
    builder: (column) => column,
  );

  GeneratedColumn<int> get lastPostAtMs => $composableBuilder(
    column: $table.lastPostAtMs,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isLocked =>
      $composableBuilder(column: $table.isLocked, builder: (column) => column);

  GeneratedColumn<int> get pageOrder =>
      $composableBuilder(column: $table.pageOrder, builder: (column) => column);

  GeneratedColumn<int> get syncedAtMs => $composableBuilder(
    column: $table.syncedAtMs,
    builder: (column) => column,
  );
}

class $$MyThreadMirrorTableTableTableManager
    extends
        RootTableManager<
          _$DejavuDatabase,
          $MyThreadMirrorTableTable,
          MyThreadMirrorRow,
          $$MyThreadMirrorTableTableFilterComposer,
          $$MyThreadMirrorTableTableOrderingComposer,
          $$MyThreadMirrorTableTableAnnotationComposer,
          $$MyThreadMirrorTableTableCreateCompanionBuilder,
          $$MyThreadMirrorTableTableUpdateCompanionBuilder,
          (
            MyThreadMirrorRow,
            BaseReferences<
              _$DejavuDatabase,
              $MyThreadMirrorTableTable,
              MyThreadMirrorRow
            >,
          ),
          MyThreadMirrorRow,
          PrefetchHooks Function()
        > {
  $$MyThreadMirrorTableTableTableManager(
    _$DejavuDatabase db,
    $MyThreadMirrorTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$MyThreadMirrorTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$MyThreadMirrorTableTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$MyThreadMirrorTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> siteId = const Value.absent(),
                Value<String> threadId = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> boardId = const Value.absent(),
                Value<String> boardName = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<String> statusLabel = const Value.absent(),
                Value<String> lastPosterName = const Value.absent(),
                Value<int?> lastPostAtMs = const Value.absent(),
                Value<bool> isLocked = const Value.absent(),
                Value<int> pageOrder = const Value.absent(),
                Value<int> syncedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => MyThreadMirrorTableCompanion(
                siteId: siteId,
                threadId: threadId,
                title: title,
                boardId: boardId,
                boardName: boardName,
                status: status,
                statusLabel: statusLabel,
                lastPosterName: lastPosterName,
                lastPostAtMs: lastPostAtMs,
                isLocked: isLocked,
                pageOrder: pageOrder,
                syncedAtMs: syncedAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String siteId,
                required String threadId,
                required String title,
                required String boardId,
                Value<String> boardName = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<String> statusLabel = const Value.absent(),
                Value<String> lastPosterName = const Value.absent(),
                Value<int?> lastPostAtMs = const Value.absent(),
                Value<bool> isLocked = const Value.absent(),
                Value<int> pageOrder = const Value.absent(),
                required int syncedAtMs,
                Value<int> rowid = const Value.absent(),
              }) => MyThreadMirrorTableCompanion.insert(
                siteId: siteId,
                threadId: threadId,
                title: title,
                boardId: boardId,
                boardName: boardName,
                status: status,
                statusLabel: statusLabel,
                lastPosterName: lastPosterName,
                lastPostAtMs: lastPostAtMs,
                isLocked: isLocked,
                pageOrder: pageOrder,
                syncedAtMs: syncedAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$MyThreadMirrorTableTable, MyThreadMirrorRow>(
                    table,
                  ),
                  BaseReferences<
                    _$DejavuDatabase,
                    $MyThreadMirrorTableTable,
                    MyThreadMirrorRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$MyThreadMirrorTableTableProcessedTableManager =
    ProcessedTableManager<
      _$DejavuDatabase,
      $MyThreadMirrorTableTable,
      MyThreadMirrorRow,
      $$MyThreadMirrorTableTableFilterComposer,
      $$MyThreadMirrorTableTableOrderingComposer,
      $$MyThreadMirrorTableTableAnnotationComposer,
      $$MyThreadMirrorTableTableCreateCompanionBuilder,
      $$MyThreadMirrorTableTableUpdateCompanionBuilder,
      (
        MyThreadMirrorRow,
        BaseReferences<
          _$DejavuDatabase,
          $MyThreadMirrorTableTable,
          MyThreadMirrorRow
        >,
      ),
      MyThreadMirrorRow,
      PrefetchHooks Function()
    >;
typedef $$MyPostMirrorTableTableCreateCompanionBuilder =
    MyPostMirrorTableCompanion Function({
      required String siteId,
      required String postId,
      required String threadId,
      required String threadTitle,
      required String boardId,
      Value<String> boardName,
      Value<String> excerpt,
      Value<String> status,
      Value<String> statusLabel,
      Value<int?> postedAtMs,
      Value<bool> isLocked,
      Value<int> pageOrder,
      required int syncedAtMs,
      Value<int> rowid,
    });
typedef $$MyPostMirrorTableTableUpdateCompanionBuilder =
    MyPostMirrorTableCompanion Function({
      Value<String> siteId,
      Value<String> postId,
      Value<String> threadId,
      Value<String> threadTitle,
      Value<String> boardId,
      Value<String> boardName,
      Value<String> excerpt,
      Value<String> status,
      Value<String> statusLabel,
      Value<int?> postedAtMs,
      Value<bool> isLocked,
      Value<int> pageOrder,
      Value<int> syncedAtMs,
      Value<int> rowid,
    });

class $$MyPostMirrorTableTableFilterComposer
    extends Composer<_$DejavuDatabase, $MyPostMirrorTableTable> {
  $$MyPostMirrorTableTableFilterComposer({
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

  ColumnFilters<String> get threadTitle => $composableBuilder(
    column: $table.threadTitle,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get boardId => $composableBuilder(
    column: $table.boardId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get boardName => $composableBuilder(
    column: $table.boardName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get excerpt => $composableBuilder(
    column: $table.excerpt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get statusLabel => $composableBuilder(
    column: $table.statusLabel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get postedAtMs => $composableBuilder(
    column: $table.postedAtMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isLocked => $composableBuilder(
    column: $table.isLocked,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get pageOrder => $composableBuilder(
    column: $table.pageOrder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get syncedAtMs => $composableBuilder(
    column: $table.syncedAtMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$MyPostMirrorTableTableOrderingComposer
    extends Composer<_$DejavuDatabase, $MyPostMirrorTableTable> {
  $$MyPostMirrorTableTableOrderingComposer({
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

  ColumnOrderings<String> get threadTitle => $composableBuilder(
    column: $table.threadTitle,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get boardId => $composableBuilder(
    column: $table.boardId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get boardName => $composableBuilder(
    column: $table.boardName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get excerpt => $composableBuilder(
    column: $table.excerpt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get statusLabel => $composableBuilder(
    column: $table.statusLabel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get postedAtMs => $composableBuilder(
    column: $table.postedAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isLocked => $composableBuilder(
    column: $table.isLocked,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get pageOrder => $composableBuilder(
    column: $table.pageOrder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get syncedAtMs => $composableBuilder(
    column: $table.syncedAtMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$MyPostMirrorTableTableAnnotationComposer
    extends Composer<_$DejavuDatabase, $MyPostMirrorTableTable> {
  $$MyPostMirrorTableTableAnnotationComposer({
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

  GeneratedColumn<String> get threadTitle => $composableBuilder(
    column: $table.threadTitle,
    builder: (column) => column,
  );

  GeneratedColumn<String> get boardId =>
      $composableBuilder(column: $table.boardId, builder: (column) => column);

  GeneratedColumn<String> get boardName =>
      $composableBuilder(column: $table.boardName, builder: (column) => column);

  GeneratedColumn<String> get excerpt =>
      $composableBuilder(column: $table.excerpt, builder: (column) => column);

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<String> get statusLabel => $composableBuilder(
    column: $table.statusLabel,
    builder: (column) => column,
  );

  GeneratedColumn<int> get postedAtMs => $composableBuilder(
    column: $table.postedAtMs,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isLocked =>
      $composableBuilder(column: $table.isLocked, builder: (column) => column);

  GeneratedColumn<int> get pageOrder =>
      $composableBuilder(column: $table.pageOrder, builder: (column) => column);

  GeneratedColumn<int> get syncedAtMs => $composableBuilder(
    column: $table.syncedAtMs,
    builder: (column) => column,
  );
}

class $$MyPostMirrorTableTableTableManager
    extends
        RootTableManager<
          _$DejavuDatabase,
          $MyPostMirrorTableTable,
          MyPostMirrorRow,
          $$MyPostMirrorTableTableFilterComposer,
          $$MyPostMirrorTableTableOrderingComposer,
          $$MyPostMirrorTableTableAnnotationComposer,
          $$MyPostMirrorTableTableCreateCompanionBuilder,
          $$MyPostMirrorTableTableUpdateCompanionBuilder,
          (
            MyPostMirrorRow,
            BaseReferences<
              _$DejavuDatabase,
              $MyPostMirrorTableTable,
              MyPostMirrorRow
            >,
          ),
          MyPostMirrorRow,
          PrefetchHooks Function()
        > {
  $$MyPostMirrorTableTableTableManager(
    _$DejavuDatabase db,
    $MyPostMirrorTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$MyPostMirrorTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$MyPostMirrorTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$MyPostMirrorTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> siteId = const Value.absent(),
                Value<String> postId = const Value.absent(),
                Value<String> threadId = const Value.absent(),
                Value<String> threadTitle = const Value.absent(),
                Value<String> boardId = const Value.absent(),
                Value<String> boardName = const Value.absent(),
                Value<String> excerpt = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<String> statusLabel = const Value.absent(),
                Value<int?> postedAtMs = const Value.absent(),
                Value<bool> isLocked = const Value.absent(),
                Value<int> pageOrder = const Value.absent(),
                Value<int> syncedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => MyPostMirrorTableCompanion(
                siteId: siteId,
                postId: postId,
                threadId: threadId,
                threadTitle: threadTitle,
                boardId: boardId,
                boardName: boardName,
                excerpt: excerpt,
                status: status,
                statusLabel: statusLabel,
                postedAtMs: postedAtMs,
                isLocked: isLocked,
                pageOrder: pageOrder,
                syncedAtMs: syncedAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String siteId,
                required String postId,
                required String threadId,
                required String threadTitle,
                required String boardId,
                Value<String> boardName = const Value.absent(),
                Value<String> excerpt = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<String> statusLabel = const Value.absent(),
                Value<int?> postedAtMs = const Value.absent(),
                Value<bool> isLocked = const Value.absent(),
                Value<int> pageOrder = const Value.absent(),
                required int syncedAtMs,
                Value<int> rowid = const Value.absent(),
              }) => MyPostMirrorTableCompanion.insert(
                siteId: siteId,
                postId: postId,
                threadId: threadId,
                threadTitle: threadTitle,
                boardId: boardId,
                boardName: boardName,
                excerpt: excerpt,
                status: status,
                statusLabel: statusLabel,
                postedAtMs: postedAtMs,
                isLocked: isLocked,
                pageOrder: pageOrder,
                syncedAtMs: syncedAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$MyPostMirrorTableTable, MyPostMirrorRow>(table),
                  BaseReferences<
                    _$DejavuDatabase,
                    $MyPostMirrorTableTable,
                    MyPostMirrorRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$MyPostMirrorTableTableProcessedTableManager =
    ProcessedTableManager<
      _$DejavuDatabase,
      $MyPostMirrorTableTable,
      MyPostMirrorRow,
      $$MyPostMirrorTableTableFilterComposer,
      $$MyPostMirrorTableTableOrderingComposer,
      $$MyPostMirrorTableTableAnnotationComposer,
      $$MyPostMirrorTableTableCreateCompanionBuilder,
      $$MyPostMirrorTableTableUpdateCompanionBuilder,
      (
        MyPostMirrorRow,
        BaseReferences<
          _$DejavuDatabase,
          $MyPostMirrorTableTable,
          MyPostMirrorRow
        >,
      ),
      MyPostMirrorRow,
      PrefetchHooks Function()
    >;
typedef $$AuthoredPostSourceTableTableCreateCompanionBuilder =
    AuthoredPostSourceTableCompanion Function({
      required String siteId,
      required String postId,
      required String threadId,
      Value<String> subject,
      required String markdownBody,
      Value<String> bbcodeHash,
      required int updatedAtMs,
      Value<int> rowid,
    });
typedef $$AuthoredPostSourceTableTableUpdateCompanionBuilder =
    AuthoredPostSourceTableCompanion Function({
      Value<String> siteId,
      Value<String> postId,
      Value<String> threadId,
      Value<String> subject,
      Value<String> markdownBody,
      Value<String> bbcodeHash,
      Value<int> updatedAtMs,
      Value<int> rowid,
    });

class $$AuthoredPostSourceTableTableFilterComposer
    extends Composer<_$DejavuDatabase, $AuthoredPostSourceTableTable> {
  $$AuthoredPostSourceTableTableFilterComposer({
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

  ColumnFilters<String> get subject => $composableBuilder(
    column: $table.subject,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get markdownBody => $composableBuilder(
    column: $table.markdownBody,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get bbcodeHash => $composableBuilder(
    column: $table.bbcodeHash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AuthoredPostSourceTableTableOrderingComposer
    extends Composer<_$DejavuDatabase, $AuthoredPostSourceTableTable> {
  $$AuthoredPostSourceTableTableOrderingComposer({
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

  ColumnOrderings<String> get subject => $composableBuilder(
    column: $table.subject,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get markdownBody => $composableBuilder(
    column: $table.markdownBody,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get bbcodeHash => $composableBuilder(
    column: $table.bbcodeHash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AuthoredPostSourceTableTableAnnotationComposer
    extends Composer<_$DejavuDatabase, $AuthoredPostSourceTableTable> {
  $$AuthoredPostSourceTableTableAnnotationComposer({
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

  GeneratedColumn<String> get subject =>
      $composableBuilder(column: $table.subject, builder: (column) => column);

  GeneratedColumn<String> get markdownBody => $composableBuilder(
    column: $table.markdownBody,
    builder: (column) => column,
  );

  GeneratedColumn<String> get bbcodeHash => $composableBuilder(
    column: $table.bbcodeHash,
    builder: (column) => column,
  );

  GeneratedColumn<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => column,
  );
}

class $$AuthoredPostSourceTableTableTableManager
    extends
        RootTableManager<
          _$DejavuDatabase,
          $AuthoredPostSourceTableTable,
          AuthoredPostSourceRow,
          $$AuthoredPostSourceTableTableFilterComposer,
          $$AuthoredPostSourceTableTableOrderingComposer,
          $$AuthoredPostSourceTableTableAnnotationComposer,
          $$AuthoredPostSourceTableTableCreateCompanionBuilder,
          $$AuthoredPostSourceTableTableUpdateCompanionBuilder,
          (
            AuthoredPostSourceRow,
            BaseReferences<
              _$DejavuDatabase,
              $AuthoredPostSourceTableTable,
              AuthoredPostSourceRow
            >,
          ),
          AuthoredPostSourceRow,
          PrefetchHooks Function()
        > {
  $$AuthoredPostSourceTableTableTableManager(
    _$DejavuDatabase db,
    $AuthoredPostSourceTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AuthoredPostSourceTableTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$AuthoredPostSourceTableTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$AuthoredPostSourceTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> siteId = const Value.absent(),
                Value<String> postId = const Value.absent(),
                Value<String> threadId = const Value.absent(),
                Value<String> subject = const Value.absent(),
                Value<String> markdownBody = const Value.absent(),
                Value<String> bbcodeHash = const Value.absent(),
                Value<int> updatedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AuthoredPostSourceTableCompanion(
                siteId: siteId,
                postId: postId,
                threadId: threadId,
                subject: subject,
                markdownBody: markdownBody,
                bbcodeHash: bbcodeHash,
                updatedAtMs: updatedAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String siteId,
                required String postId,
                required String threadId,
                Value<String> subject = const Value.absent(),
                required String markdownBody,
                Value<String> bbcodeHash = const Value.absent(),
                required int updatedAtMs,
                Value<int> rowid = const Value.absent(),
              }) => AuthoredPostSourceTableCompanion.insert(
                siteId: siteId,
                postId: postId,
                threadId: threadId,
                subject: subject,
                markdownBody: markdownBody,
                bbcodeHash: bbcodeHash,
                updatedAtMs: updatedAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $AuthoredPostSourceTableTable,
                    AuthoredPostSourceRow
                  >(table),
                  BaseReferences<
                    _$DejavuDatabase,
                    $AuthoredPostSourceTableTable,
                    AuthoredPostSourceRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AuthoredPostSourceTableTableProcessedTableManager =
    ProcessedTableManager<
      _$DejavuDatabase,
      $AuthoredPostSourceTableTable,
      AuthoredPostSourceRow,
      $$AuthoredPostSourceTableTableFilterComposer,
      $$AuthoredPostSourceTableTableOrderingComposer,
      $$AuthoredPostSourceTableTableAnnotationComposer,
      $$AuthoredPostSourceTableTableCreateCompanionBuilder,
      $$AuthoredPostSourceTableTableUpdateCompanionBuilder,
      (
        AuthoredPostSourceRow,
        BaseReferences<
          _$DejavuDatabase,
          $AuthoredPostSourceTableTable,
          AuthoredPostSourceRow
        >,
      ),
      AuthoredPostSourceRow,
      PrefetchHooks Function()
    >;
typedef $$BoardListPageTableTableCreateCompanionBuilder =
    BoardListPageTableCompanion Function({
      required String siteId,
      required String boardId,
      required int page,
      required String resultJson,
      required int fetchedAtMs,
      Value<int> rowid,
    });
typedef $$BoardListPageTableTableUpdateCompanionBuilder =
    BoardListPageTableCompanion Function({
      Value<String> siteId,
      Value<String> boardId,
      Value<int> page,
      Value<String> resultJson,
      Value<int> fetchedAtMs,
      Value<int> rowid,
    });

class $$BoardListPageTableTableFilterComposer
    extends Composer<_$DejavuDatabase, $BoardListPageTableTable> {
  $$BoardListPageTableTableFilterComposer({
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

  ColumnFilters<String> get boardId => $composableBuilder(
    column: $table.boardId,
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

class $$BoardListPageTableTableOrderingComposer
    extends Composer<_$DejavuDatabase, $BoardListPageTableTable> {
  $$BoardListPageTableTableOrderingComposer({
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

  ColumnOrderings<String> get boardId => $composableBuilder(
    column: $table.boardId,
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

class $$BoardListPageTableTableAnnotationComposer
    extends Composer<_$DejavuDatabase, $BoardListPageTableTable> {
  $$BoardListPageTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get siteId =>
      $composableBuilder(column: $table.siteId, builder: (column) => column);

  GeneratedColumn<String> get boardId =>
      $composableBuilder(column: $table.boardId, builder: (column) => column);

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

class $$BoardListPageTableTableTableManager
    extends
        RootTableManager<
          _$DejavuDatabase,
          $BoardListPageTableTable,
          BoardListPageRow,
          $$BoardListPageTableTableFilterComposer,
          $$BoardListPageTableTableOrderingComposer,
          $$BoardListPageTableTableAnnotationComposer,
          $$BoardListPageTableTableCreateCompanionBuilder,
          $$BoardListPageTableTableUpdateCompanionBuilder,
          (
            BoardListPageRow,
            BaseReferences<
              _$DejavuDatabase,
              $BoardListPageTableTable,
              BoardListPageRow
            >,
          ),
          BoardListPageRow,
          PrefetchHooks Function()
        > {
  $$BoardListPageTableTableTableManager(
    _$DejavuDatabase db,
    $BoardListPageTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$BoardListPageTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$BoardListPageTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$BoardListPageTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> siteId = const Value.absent(),
                Value<String> boardId = const Value.absent(),
                Value<int> page = const Value.absent(),
                Value<String> resultJson = const Value.absent(),
                Value<int> fetchedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => BoardListPageTableCompanion(
                siteId: siteId,
                boardId: boardId,
                page: page,
                resultJson: resultJson,
                fetchedAtMs: fetchedAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String siteId,
                required String boardId,
                required int page,
                required String resultJson,
                required int fetchedAtMs,
                Value<int> rowid = const Value.absent(),
              }) => BoardListPageTableCompanion.insert(
                siteId: siteId,
                boardId: boardId,
                page: page,
                resultJson: resultJson,
                fetchedAtMs: fetchedAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$BoardListPageTableTable, BoardListPageRow>(
                    table,
                  ),
                  BaseReferences<
                    _$DejavuDatabase,
                    $BoardListPageTableTable,
                    BoardListPageRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$BoardListPageTableTableProcessedTableManager =
    ProcessedTableManager<
      _$DejavuDatabase,
      $BoardListPageTableTable,
      BoardListPageRow,
      $$BoardListPageTableTableFilterComposer,
      $$BoardListPageTableTableOrderingComposer,
      $$BoardListPageTableTableAnnotationComposer,
      $$BoardListPageTableTableCreateCompanionBuilder,
      $$BoardListPageTableTableUpdateCompanionBuilder,
      (
        BoardListPageRow,
        BaseReferences<
          _$DejavuDatabase,
          $BoardListPageTableTable,
          BoardListPageRow
        >,
      ),
      BoardListPageRow,
      PrefetchHooks Function()
    >;
typedef $$AiImageReadingTableTableCreateCompanionBuilder =
    AiImageReadingTableCompanion Function({
      required String siteId,
      required String imageKey,
      required String imageUrl,
      Value<String?> attachmentId,
      required String threadId,
      required String postId,
      Value<int?> floor,
      required int imageIndex,
      required String shortLabel,
      required String summaryText,
      required String ocrText,
      required String detailLevel,
      required String source,
      required String model,
      Value<int> promptVersion,
      required int createdAtMs,
      required int updatedAtMs,
      Value<int> rowid,
    });
typedef $$AiImageReadingTableTableUpdateCompanionBuilder =
    AiImageReadingTableCompanion Function({
      Value<String> siteId,
      Value<String> imageKey,
      Value<String> imageUrl,
      Value<String?> attachmentId,
      Value<String> threadId,
      Value<String> postId,
      Value<int?> floor,
      Value<int> imageIndex,
      Value<String> shortLabel,
      Value<String> summaryText,
      Value<String> ocrText,
      Value<String> detailLevel,
      Value<String> source,
      Value<String> model,
      Value<int> promptVersion,
      Value<int> createdAtMs,
      Value<int> updatedAtMs,
      Value<int> rowid,
    });

class $$AiImageReadingTableTableFilterComposer
    extends Composer<_$DejavuDatabase, $AiImageReadingTableTable> {
  $$AiImageReadingTableTableFilterComposer({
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

  ColumnFilters<String> get imageKey => $composableBuilder(
    column: $table.imageKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get imageUrl => $composableBuilder(
    column: $table.imageUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get attachmentId => $composableBuilder(
    column: $table.attachmentId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get threadId => $composableBuilder(
    column: $table.threadId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get postId => $composableBuilder(
    column: $table.postId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get floor => $composableBuilder(
    column: $table.floor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get imageIndex => $composableBuilder(
    column: $table.imageIndex,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get shortLabel => $composableBuilder(
    column: $table.shortLabel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get summaryText => $composableBuilder(
    column: $table.summaryText,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get ocrText => $composableBuilder(
    column: $table.ocrText,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get detailLevel => $composableBuilder(
    column: $table.detailLevel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get source => $composableBuilder(
    column: $table.source,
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

  ColumnFilters<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AiImageReadingTableTableOrderingComposer
    extends Composer<_$DejavuDatabase, $AiImageReadingTableTable> {
  $$AiImageReadingTableTableOrderingComposer({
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

  ColumnOrderings<String> get imageKey => $composableBuilder(
    column: $table.imageKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get imageUrl => $composableBuilder(
    column: $table.imageUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get attachmentId => $composableBuilder(
    column: $table.attachmentId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get threadId => $composableBuilder(
    column: $table.threadId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get postId => $composableBuilder(
    column: $table.postId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get floor => $composableBuilder(
    column: $table.floor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get imageIndex => $composableBuilder(
    column: $table.imageIndex,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get shortLabel => $composableBuilder(
    column: $table.shortLabel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get summaryText => $composableBuilder(
    column: $table.summaryText,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ocrText => $composableBuilder(
    column: $table.ocrText,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get detailLevel => $composableBuilder(
    column: $table.detailLevel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get source => $composableBuilder(
    column: $table.source,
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

  ColumnOrderings<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AiImageReadingTableTableAnnotationComposer
    extends Composer<_$DejavuDatabase, $AiImageReadingTableTable> {
  $$AiImageReadingTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get siteId =>
      $composableBuilder(column: $table.siteId, builder: (column) => column);

  GeneratedColumn<String> get imageKey =>
      $composableBuilder(column: $table.imageKey, builder: (column) => column);

  GeneratedColumn<String> get imageUrl =>
      $composableBuilder(column: $table.imageUrl, builder: (column) => column);

  GeneratedColumn<String> get attachmentId => $composableBuilder(
    column: $table.attachmentId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get threadId =>
      $composableBuilder(column: $table.threadId, builder: (column) => column);

  GeneratedColumn<String> get postId =>
      $composableBuilder(column: $table.postId, builder: (column) => column);

  GeneratedColumn<int> get floor =>
      $composableBuilder(column: $table.floor, builder: (column) => column);

  GeneratedColumn<int> get imageIndex => $composableBuilder(
    column: $table.imageIndex,
    builder: (column) => column,
  );

  GeneratedColumn<String> get shortLabel => $composableBuilder(
    column: $table.shortLabel,
    builder: (column) => column,
  );

  GeneratedColumn<String> get summaryText => $composableBuilder(
    column: $table.summaryText,
    builder: (column) => column,
  );

  GeneratedColumn<String> get ocrText =>
      $composableBuilder(column: $table.ocrText, builder: (column) => column);

  GeneratedColumn<String> get detailLevel => $composableBuilder(
    column: $table.detailLevel,
    builder: (column) => column,
  );

  GeneratedColumn<String> get source =>
      $composableBuilder(column: $table.source, builder: (column) => column);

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

  GeneratedColumn<int> get updatedAtMs => $composableBuilder(
    column: $table.updatedAtMs,
    builder: (column) => column,
  );
}

class $$AiImageReadingTableTableTableManager
    extends
        RootTableManager<
          _$DejavuDatabase,
          $AiImageReadingTableTable,
          ImageReadingRow,
          $$AiImageReadingTableTableFilterComposer,
          $$AiImageReadingTableTableOrderingComposer,
          $$AiImageReadingTableTableAnnotationComposer,
          $$AiImageReadingTableTableCreateCompanionBuilder,
          $$AiImageReadingTableTableUpdateCompanionBuilder,
          (
            ImageReadingRow,
            BaseReferences<
              _$DejavuDatabase,
              $AiImageReadingTableTable,
              ImageReadingRow
            >,
          ),
          ImageReadingRow,
          PrefetchHooks Function()
        > {
  $$AiImageReadingTableTableTableManager(
    _$DejavuDatabase db,
    $AiImageReadingTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AiImageReadingTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AiImageReadingTableTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$AiImageReadingTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> siteId = const Value.absent(),
                Value<String> imageKey = const Value.absent(),
                Value<String> imageUrl = const Value.absent(),
                Value<String?> attachmentId = const Value.absent(),
                Value<String> threadId = const Value.absent(),
                Value<String> postId = const Value.absent(),
                Value<int?> floor = const Value.absent(),
                Value<int> imageIndex = const Value.absent(),
                Value<String> shortLabel = const Value.absent(),
                Value<String> summaryText = const Value.absent(),
                Value<String> ocrText = const Value.absent(),
                Value<String> detailLevel = const Value.absent(),
                Value<String> source = const Value.absent(),
                Value<String> model = const Value.absent(),
                Value<int> promptVersion = const Value.absent(),
                Value<int> createdAtMs = const Value.absent(),
                Value<int> updatedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AiImageReadingTableCompanion(
                siteId: siteId,
                imageKey: imageKey,
                imageUrl: imageUrl,
                attachmentId: attachmentId,
                threadId: threadId,
                postId: postId,
                floor: floor,
                imageIndex: imageIndex,
                shortLabel: shortLabel,
                summaryText: summaryText,
                ocrText: ocrText,
                detailLevel: detailLevel,
                source: source,
                model: model,
                promptVersion: promptVersion,
                createdAtMs: createdAtMs,
                updatedAtMs: updatedAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String siteId,
                required String imageKey,
                required String imageUrl,
                Value<String?> attachmentId = const Value.absent(),
                required String threadId,
                required String postId,
                Value<int?> floor = const Value.absent(),
                required int imageIndex,
                required String shortLabel,
                required String summaryText,
                required String ocrText,
                required String detailLevel,
                required String source,
                required String model,
                Value<int> promptVersion = const Value.absent(),
                required int createdAtMs,
                required int updatedAtMs,
                Value<int> rowid = const Value.absent(),
              }) => AiImageReadingTableCompanion.insert(
                siteId: siteId,
                imageKey: imageKey,
                imageUrl: imageUrl,
                attachmentId: attachmentId,
                threadId: threadId,
                postId: postId,
                floor: floor,
                imageIndex: imageIndex,
                shortLabel: shortLabel,
                summaryText: summaryText,
                ocrText: ocrText,
                detailLevel: detailLevel,
                source: source,
                model: model,
                promptVersion: promptVersion,
                createdAtMs: createdAtMs,
                updatedAtMs: updatedAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AiImageReadingTableTable, ImageReadingRow>(
                    table,
                  ),
                  BaseReferences<
                    _$DejavuDatabase,
                    $AiImageReadingTableTable,
                    ImageReadingRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AiImageReadingTableTableProcessedTableManager =
    ProcessedTableManager<
      _$DejavuDatabase,
      $AiImageReadingTableTable,
      ImageReadingRow,
      $$AiImageReadingTableTableFilterComposer,
      $$AiImageReadingTableTableOrderingComposer,
      $$AiImageReadingTableTableAnnotationComposer,
      $$AiImageReadingTableTableCreateCompanionBuilder,
      $$AiImageReadingTableTableUpdateCompanionBuilder,
      (
        ImageReadingRow,
        BaseReferences<
          _$DejavuDatabase,
          $AiImageReadingTableTable,
          ImageReadingRow
        >,
      ),
      ImageReadingRow,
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
  $$DailyReadLogTableTableTableManager get dailyReadLogTable =>
      $$DailyReadLogTableTableTableManager(_db, _db.dailyReadLogTable);
  $$AiThreadQaSessionTableTableTableManager get aiThreadQaSessionTable =>
      $$AiThreadQaSessionTableTableTableManager(
        _db,
        _db.aiThreadQaSessionTable,
      );
  $$AiPromptOverrideTableTableTableManager get aiPromptOverrideTable =>
      $$AiPromptOverrideTableTableTableManager(_db, _db.aiPromptOverrideTable);
  $$AiWatchlistTopicTableTableTableManager get aiWatchlistTopicTable =>
      $$AiWatchlistTopicTableTableTableManager(_db, _db.aiWatchlistTopicTable);
  $$AiDailyRecapTableTableTableManager get aiDailyRecapTable =>
      $$AiDailyRecapTableTableTableManager(_db, _db.aiDailyRecapTable);
  $$AiTopicBroadsheetTableTableTableManager get aiTopicBroadsheetTable =>
      $$AiTopicBroadsheetTableTableTableManager(
        _db,
        _db.aiTopicBroadsheetTable,
      );
  $$AiWatchlistBriefingTableTableTableManager get aiWatchlistBriefingTable =>
      $$AiWatchlistBriefingTableTableTableManager(
        _db,
        _db.aiWatchlistBriefingTable,
      );
  $$AiLivingArtifactTableTableTableManager get aiLivingArtifactTable =>
      $$AiLivingArtifactTableTableTableManager(_db, _db.aiLivingArtifactTable);
  $$ForumFavoriteThreadTableTableTableManager get forumFavoriteThreadTable =>
      $$ForumFavoriteThreadTableTableTableManager(
        _db,
        _db.forumFavoriteThreadTable,
      );
  $$LocalPostNoteTableTableTableManager get localPostNoteTable =>
      $$LocalPostNoteTableTableTableManager(_db, _db.localPostNoteTable);
  $$LocalPostHighlightTableTableTableManager get localPostHighlightTable =>
      $$LocalPostHighlightTableTableTableManager(
        _db,
        _db.localPostHighlightTable,
      );
  $$ComposeDraftTableTableTableManager get composeDraftTable =>
      $$ComposeDraftTableTableTableManager(_db, _db.composeDraftTable);
  $$MyThreadMirrorTableTableTableManager get myThreadMirrorTable =>
      $$MyThreadMirrorTableTableTableManager(_db, _db.myThreadMirrorTable);
  $$MyPostMirrorTableTableTableManager get myPostMirrorTable =>
      $$MyPostMirrorTableTableTableManager(_db, _db.myPostMirrorTable);
  $$AuthoredPostSourceTableTableTableManager get authoredPostSourceTable =>
      $$AuthoredPostSourceTableTableTableManager(
        _db,
        _db.authoredPostSourceTable,
      );
  $$BoardListPageTableTableTableManager get boardListPageTable =>
      $$BoardListPageTableTableTableManager(_db, _db.boardListPageTable);
  $$AiImageReadingTableTableTableManager get aiImageReadingTable =>
      $$AiImageReadingTableTableTableManager(_db, _db.aiImageReadingTable);
}
