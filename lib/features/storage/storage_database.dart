part of '../trips/trip_repository.dart';

const tripDatabaseVersion = 16;
const _travelChatSql =
    'CREATE TABLE travel_chat_turns ('
    'sequence INTEGER PRIMARY KEY, '
    'trip_id INTEGER NOT NULL REFERENCES trips(id) ON DELETE CASCADE, '
    'request_id TEXT NOT NULL CHECK(length(trim(request_id)) > 0), '
    'question TEXT NOT NULL CHECK(length(question) BETWEEN 1 AND 320), '
    'advice_json TEXT NOT NULL, UNIQUE(trip_id, request_id))';
const _weatherSelectionSql =
    'ALTER TABLE trips ADD COLUMN weather_selection TEXT';
const _coverTableSql =
    'CREATE TABLE trip_covers (trip_id INTEGER PRIMARY KEY REFERENCES trips(id) ON DELETE CASCADE, image BLOB NOT NULL CHECK(length(image) BETWEEN 1 AND 850000), credit TEXT NOT NULL)';

Future<void> _addTripPlanningColumns(DatabaseExecutor db) async {
  const datePattern = '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]';
  const categories =
      "'unclassified','documents','clothing','toiletries','electronics','other'";
  await db.execute(
    "ALTER TABLE trips ADD COLUMN destination TEXT NOT NULL DEFAULT '' CHECK(destination=trim(destination))",
  );
  await db.execute(
    "ALTER TABLE trips ADD COLUMN start_date TEXT CHECK(start_date IS NULL OR start_date GLOB '$datePattern')",
  );
  await db.execute(
    "ALTER TABLE trips ADD COLUMN end_date TEXT CHECK((start_date IS NULL AND end_date IS NULL) OR (start_date IS NOT NULL AND end_date IS NOT NULL AND end_date GLOB '$datePattern' AND end_date>=start_date))",
  );
  await db.execute(
    "ALTER TABLE packing_items ADD COLUMN category TEXT NOT NULL DEFAULT 'unclassified' CHECK(category IN ($categories))",
  );
  await db.execute(
    'ALTER TABLE open_analysis_subjects ADD COLUMN suggested_category TEXT CHECK(suggested_category IS NULL OR suggested_category IN ($categories))',
  );
  await db.execute(
    'ALTER TABLE open_photo_findings ADD COLUMN bounding_box TEXT CHECK(bounding_box IS NULL OR length(bounding_box)<=256)',
  );
}

const _storageColumns = <String, List<String>>{
  'trip_import_receipts': [
    'owner_id',
    'request_id',
    'request_payload',
    'created_trip_id',
    'state',
  ],
  'ai_analyses': [
    'id',
    'owner_id',
    'trip_id',
    'stage',
    'photo_id',
    'request_id',
    'input_key',
    'catalog_version',
    'state',
    'requested_at_utc_ms',
    'completed_at_utc_ms',
    'provider',
    'configured_model',
    'prompt_version',
    'schema_version',
    'failure_code',
    'model_version',
    'response_id',
  ],
  'ai_analysis_items': [
    'analysis_id',
    'source_item_id',
    'type_key',
    'mapping_revision',
    'original_verdict',
    'original_reason',
    'user_verdict',
    'user_updated_at_utc_ms',
  ],
  'bundle_analyses': [
    'id',
    'owner_id',
    'trip_id',
    'stage',
    'set_id',
    'purpose',
    'request_id',
    'input_key',
    'snapshot_json',
    'kinds_json',
    'mappings_json',
    'catalog_version',
    'configured_model',
    'prompt_version',
    'schema_version',
    'aggregation_version',
    'state',
    'requested_at_utc_ms',
    'completed_at_utc_ms',
    'failure_code',
    'model_version',
    'response_id',
    'apply_payload_key',
    'applied_at_utc_ms',
  ],
  'bundle_analysis_items': [
    'analysis_id',
    'source_item_id',
    'type_key',
    'mapping_revision',
    'role',
    'original_verdict',
    'user_verdict',
    'user_updated_at_utc_ms',
  ],
  'bundle_photo_findings': [
    'analysis_id',
    'slot',
    'photo_id',
    'type_key',
    'original_verdict',
    'original_reason',
  ],
  'departure_discovery_batches': [
    'id',
    'owner_id',
    'trip_id',
    'photo_id',
    'request_id',
    'catalog_version',
    'configured_model',
    'prompt_version',
    'schema_version',
    'state',
    'requested_at_utc_ms',
    'completed_at_utc_ms',
    'applied_at_utc_ms',
    'failure_code',
    'apply_payload_key',
  ],
  'departure_discovery_kinds': [
    'batch_id',
    'type_key',
    'original_verdict',
    'original_reason',
    'applied_item_id',
    'applied_mapping_revision',
    'user_verdict',
    'user_updated_at_utc_ms',
  ],
  'inspection_record_ai_results': [
    'record_id',
    'source_item_id',
    'result_state',
    'kind_key',
    'kind_label',
    'mapping_revision',
    'result_source',
    'source_local_id',
    'original_verdict',
    'original_reason',
    'user_verdict',
    'user_updated_at_utc_ms',
    'completed_at_utc_ms',
    'configured_model',
    'catalog_version',
    'prompt_version',
    'schema_version',
  ],
  'inspection_record_bundle_evidence': [
    'record_id',
    'attachment_format',
    'source_set_id',
    'photo_count',
    'saved_photo_count',
    'set_confirmed_at_utc_ms',
    'set_utc_offset_minutes',
    'comparison_state',
    'comparison_failure_code',
    'discovery_state',
    'discovery_failure_code',
  ],
  'inspection_record_bundle_items': [
    'record_id',
    'source_item_id',
    'result_state',
    'kind_key',
    'kind_label',
    'mapping_revision',
    'source_analysis_id',
    'source_purpose',
    'original_verdict',
    'user_verdict',
    'user_updated_at_utc_ms',
    'completed_at_utc_ms',
    'configured_model',
    'catalog_version',
    'prompt_version',
    'schema_version',
    'aggregation_version',
    'photo_findings_json',
  ],
  'inspection_record_bundle_photos': [
    'record_id',
    'position',
    'slot',
    'source_photo_id',
    'photo_source',
    'photo_added_at_utc_ms',
    'photo_utc_offset_minutes',
    'mime_type',
    'byte_length',
    'width',
    'height',
    'photo_status',
    'photo_token',
  ],
  'inspection_record_evidence': [
    'record_id',
    'evidence_format',
    'photo_status',
    'photo_token',
    'source_photo_id',
    'photo_source',
    'photo_added_at_utc_ms',
    'photo_utc_offset_minutes',
    'mime_type',
    'byte_length',
    'width',
    'height',
    'comparison_state',
    'comparison_failure_code',
    'discovery_state',
    'discovery_failure_code',
    'catalog_changed',
  ],
  'inspection_record_items': [
    'record_id',
    'position',
    'source_item_id',
    'name',
    'quantity',
    'memo',
    'departure_checked',
    'return_checked',
    'return_target',
    'is_return_only',
  ],
  'inspection_record_open_evidence': [
    'record_id',
    'attachment_format',
    'source_set_id',
    'photo_context_key',
    'photo_count',
    'saved_photo_count',
    'set_confirmed_at_utc_ms',
    'set_utc_offset_minutes',
    'comparison_state',
    'comparison_failure_code',
    'discovery_state',
    'discovery_failure_code',
  ],
  'inspection_record_open_items': [
    'record_id',
    'source_item_id',
    'result_state',
    'result_origin',
    'snapshot_json',
  ],
  'inspection_record_open_photos': [
    'record_id',
    'position',
    'slot',
    'source_photo_id',
    'photo_source',
    'photo_added_at_utc_ms',
    'photo_utc_offset_minutes',
    'mime_type',
    'byte_length',
    'width',
    'height',
    'photo_status',
    'photo_token',
  ],
  'inspection_records': [
    'id',
    'owner_id',
    'source_trip_id',
    'trip_name',
    'stage',
    'saved_at_utc_ms',
    'saved_offset_minutes',
    'snapshot_format',
    'total_item_count',
    'target_count',
    'completed_count',
    'request_key',
  ],
  'open_analysis_item_results': [
    'analysis_id',
    'source_item_id',
    'subject_key',
    'comparison_name',
    'hint',
    'profile_revision',
    'context_revision',
    'original_verdict',
    'user_verdict',
    'user_updated_at_utc_ms',
  ],
  'open_analysis_runs': [
    'id',
    'owner_id',
    'trip_id',
    'stage',
    'purpose',
    'request_id',
    'input_key',
    'photo_context_key',
    'full_context_key',
    'snapshot_json',
    'configured_model',
    'prompt_version',
    'schema_version',
    'aggregation_version',
    'state',
    'requested_at_utc_ms',
    'completed_at_utc_ms',
    'failure_code',
    'model_version',
    'response_id',
    'apply_payload_key',
    'applied_at_utc_ms',
  ],
  'open_analysis_subjects': [
    'analysis_id',
    'subject_key',
    'source_item_id',
    'comparison_name',
    'hint',
    'profile_revision',
    'context_revision',
    'indistinguishable',
    'suggested_category',
  ],
  'open_item_profiles': [
    'item_id',
    'owner_id',
    'trip_id',
    'comparison_name',
    'hint',
    'profile_revision',
    'departure_context_revision',
    'return_context_revision',
    'source',
  ],
  'open_photo_findings': [
    'analysis_id',
    'subject_key',
    'slot',
    'photo_id',
    'original_verdict',
    'original_reason',
    'bounding_box',
  ],
  'packing_item_ai_types': [
    'item_id',
    'owner_id',
    'trip_id',
    'type_key',
    'mapping_revision',
  ],
  'packing_items': [
    'id',
    'trip_id',
    'name',
    'quantity',
    'memo',
    'departure_checked',
    'return_checked',
    'return_target',
    'is_return_only',
    'is_important',
    'category',
  ],
  'pending_photo_request': [
    'singleton_id',
    'request_token',
    'owner_id',
    'trip_id',
    'stage',
    'source',
    'expected_photo_id',
    'started_at_utc_ms',
  ],
  'pending_photo_set_request': [
    'singleton_id',
    'edit_key',
    'owner_id',
    'trip_id',
    'stage',
    'expected_snapshot_json',
    'manifest_json',
    'state',
    'launch_token',
    'started_at_utc_ms',
  ],
  'photo_set_members': [
    'set_id',
    'position',
    'slot',
    'photo_id',
    'source',
    'added_at_utc_ms',
    'utc_offset_minutes',
    'mime_type',
    'byte_length',
    'width',
    'height',
  ],
  'photo_sets': [
    'set_id',
    'owner_id',
    'trip_id',
    'stage',
    'is_current',
    'is_noop',
    'confirmed_at_utc_ms',
    'utc_offset_minutes',
    'member_count',
    'edit_key',
    'edit_payload_key',
    'result_snapshot_json',
  ],
  'stage_photos': [
    'photo_id',
    'owner_id',
    'trip_id',
    'stage',
    'source',
    'added_at_utc_ms',
    'utc_offset_minutes',
    'mime_type',
    'byte_length',
    'width',
    'height',
  ],
  'trips': [
    'id',
    'owner_id',
    'name',
    'destination',
    'start_date',
    'end_date',
    'weather_selection',
  ],
};

const _storageIndexTables = <String, String>{
  'ai_types_by_trip': 'packing_item_ai_types',
  'analyses_by_owner_trip_stage': 'ai_analyses',
  'analyses_by_trip': 'ai_analyses',
  'bundle_analyses_by_context': 'bundle_analyses',
  'bundle_discovered_kind': 'bundle_analysis_items',
  'bundle_discovery_origin': 'bundle_analysis_items',
  'current_photo_set_by_stage': 'photo_sets',
  'discoveries_by_owner_trip': 'departure_discovery_batches',
  'discoveries_by_trip': 'departure_discovery_batches',
  'discovery_origin_by_item': 'departure_discovery_kinds',
  'items_by_trip': 'packing_items',
  'open_profiles_by_trip': 'open_item_profiles',
  'open_runs_by_context': 'open_analysis_runs',
  'photos_by_trip': 'stage_photos',
  'records_by_owner': 'inspection_records',
  'records_by_trip': 'inspection_records',
  'trips_by_owner': 'trips',
};

extension _StorageChecks on SqliteTripRepository {
  Future<void> _checkStructure() async {
    if (await _database.getVersion() != tripDatabaseVersion) {
      throw const StorageFailure(StorageFailureCause.incompatibleData);
    }
    await _checkStorageSemanticStructure(_database);
  }

  Future<void> _checkAllStorage() async {
    try {
      await _checkStructure();
      final integrity = await _database.rawQuery('PRAGMA integrity_check');
      if (integrity.length != 1 || integrity.single.values.single != 'ok') {
        throw const StorageFailure(StorageFailureCause.databaseCorrupt);
      }
      if ((await _database.rawQuery('PRAGMA foreign_key_check')).isNotEmpty) {
        throw const StorageFailure(StorageFailureCause.databaseCorrupt);
      }
      // Validate stored payloads even when no longer selected by the current UI.
      for (final entry in _storageColumns.entries) {
        final jsonColumns = entry.value
            .where((c) => c.endsWith('_json'))
            .toList();
        if (jsonColumns.isNotEmpty) {
          for (final row in await _database.query(
            entry.key,
            columns: jsonColumns,
          )) {
            for (final value in row.values) {
              if (value != null) {
                jsonDecode(value as String);
              }
            }
          }
        }
        if (entry.value.contains('owner_id') &&
            entry.value.contains('trip_id')) {
          final invalid = await _database.rawQuery(
            'SELECT 1 FROM ${entry.key} r LEFT JOIN trips t ON t.id=r.trip_id WHERE t.id IS NULL OR t.owner_id<>r.owner_id LIMIT 1',
          );
          if (invalid.isNotEmpty) {
            throw const StorageFailure(StorageFailureCause.incompatibleData);
          }
        }
      }
      await _tripImports.checkAll();
      for (final row in await _database.query('travel_chat_turns')) {
        SqliteTripRepository._chatTurn(row);
      }
      await _checkHistoricalLegacyPayloads(_database);
      for (final row in await _database.query('packing_items')) {
        SqliteTripRepository._itemFromRow(row);
      }
      for (final row in await _database.query('trips')) {
        final uid = row['owner_id'] as String, trip = row['id'] as int;
        SqliteTripRepository._validateOwner(uid);
        SqliteTripRepository._planFromRow(row);
        for (final stage in ChecklistStage.values) {
          await _photos.get(uid, trip, stage);
          await _bundles.get(uid, trip, stage);
          await _analyses.get(uid, trip, stage);
          await _bundles.overview(uid, trip, stage);
          await _open.profiles(uid, trip, stage);
          await _open.overview(uid, trip, stage);
        }
        try {
          await _discoveries.get(uid, trip);
        } on AnalysisFailure catch (error) {
          if (error.code != 'BUSY') {
            rethrow;
          }
        }
        await _bundles.review(uid, trip);
        await _open.review(uid, trip);
      }
      await _photos.pending();
      await _bundles.pending();
      for (final row in await _database.query('bundle_analyses')) {
        final request = _bundles._request(row);
        if (row['state'] == 'succeeded') {
          await _bundles._response(_database, request);
        }
      }
      for (final row in await _database.query('open_analysis_runs')) {
        final request = await _open._request(_database, row);
        if (row['state'] == 'succeeded') {
          await _open._response(_database, request);
        }
      }
      for (final row in await _database.query('photo_sets')) {
        _BundleStore._parseSet(row['result_snapshot_json'] as String);
      }
      for (final row in await _database.query('inspection_records')) {
        final detail = await _records.get(
          row['owner_id'] as String,
          row['id'] as int,
        );
        if (detail.evidenceError || detail.summary.evidenceError) {
          throw const StorageFailure(StorageFailureCause.incompatibleData);
        }
      }
      // All UID/current/pending/legacy/new family protection references.
      await _photos.protectedIds();
      await _bundles.protectedIds();
      await _evidence.tokens();
    } catch (e) {
      if (e is StorageFailure || e is DatabaseException) {
        rethrow;
      }
      throw const StorageFailure(StorageFailureCause.incompatibleData);
    }
  }
}

bool _storedBusinessError(Object error, bool allowBusiness) =>
    allowBusiness &&
    (error is TripAccessException ||
        error is AnalysisFailure &&
            {'BUSY', 'STALE_CONTEXT'}.contains(error.code));
T _decodeStored<T>(T Function() decode, {bool allowBusiness = false}) {
  try {
    return decode();
  } catch (error) {
    if (error is StorageFailure ||
        error is DatabaseException ||
        _storedBusinessError(error, allowBusiness)) {
      rethrow;
    }
    throw const StorageFailure(StorageFailureCause.incompatibleData);
  }
}

Future<T> _decodeStoredAsync<T>(
  Future<T> Function() decode, {
  bool allowBusiness = false,
}) async {
  try {
    return await decode();
  } catch (error) {
    if (error is StorageFailure ||
        error is DatabaseException ||
        _storedBusinessError(error, allowBusiness)) {
      rethrow;
    }
    throw const StorageFailure(StorageFailureCause.incompatibleData);
  }
}

Future<void> _upgradeStorageDatabase(
  Database db,
  int oldVersion,
  int newVersion,
) async {
  try {
    await upgradeTripDatabase(db, oldVersion, newVersion);
  } catch (error) {
    if (error is DatabaseException) {
      int? code;
      try {
        code = error.getResultCode();
      } catch (_) {}
      if (code != null && {5, 6, 8, 10, 11, 13, 14, 26}.contains(code & 255)) {
        throw StorageFailure.classify(error);
      }
    }
    throw const StorageFailure(StorageFailureCause.incompatibleData);
  }
}

// SQL token comparison preserves literal case and whitespace, while treating
// identifier quoting, layout, comments and outer constraint parentheses alike.
List<String> _storageSqlTokens(String sql) {
  final result = <String>[];
  var i = 0;
  while (i < sql.length) {
    final c = sql[i];
    if (RegExp(r'\s').hasMatch(c)) {
      i++;
      continue;
    }
    if (sql.startsWith('--', i)) {
      final end = sql.indexOf('\n', i + 2);
      i = end < 0 ? sql.length : end + 1;
      continue;
    }
    if (sql.startsWith('/*', i)) {
      final end = sql.indexOf('*/', i + 2);
      if (end < 0) {
        throw const StorageFailure(StorageFailureCause.incompatibleData);
      }
      i = end + 2;
      continue;
    }
    if (c == "'" || c == '"' || c == '`' || c == '[') {
      final endQuote = c == '[' ? ']' : c;
      final value = StringBuffer();
      var closed = false;
      i++;
      while (i < sql.length) {
        if (sql[i] == endQuote) {
          if (i + 1 < sql.length && sql[i + 1] == endQuote) {
            value.write(endQuote);
            i += 2;
            continue;
          }
          i++;
          closed = true;
          break;
        }
        value.write(sql[i++]);
      }
      if (!closed) {
        throw const StorageFailure(StorageFailureCause.incompatibleData);
      }
      result.add(
        c == "'"
            ? "'${value.toString().replaceAll("'", "''")}'"
            : value.toString().toLowerCase(),
      );
      continue;
    }
    if (RegExp(r'[A-Za-z0-9_]').hasMatch(c)) {
      final start = i++;
      while (i < sql.length && RegExp(r'[A-Za-z0-9_]').hasMatch(sql[i])) {
        i++;
      }
      result.add(sql.substring(start, i).toLowerCase());
      continue;
    }
    if (i + 1 < sql.length &&
        {
          '==',
          '!=',
          '<>',
          '<=',
          '>=',
          '||',
        }.contains(sql.substring(i, i + 2))) {
      final op = sql.substring(i, i + 2);
      result.add(
        op == '=='
            ? '='
            : op == '!='
            ? '<>'
            : op,
      );
      i += 2;
      continue;
    }
    result.add(c);
    i++;
  }
  return result;
}

List<String> _storageChecks(String sql) {
  final tokens = _storageSqlTokens(sql), expressions = <String>[];
  for (var i = 0; i < tokens.length; i++) {
    if (tokens[i] != 'check' ||
        i + 1 >= tokens.length ||
        tokens[i + 1] != '(') {
      continue;
    }
    var depth = 1, end = i + 2;
    while (end < tokens.length && depth > 0) {
      if (tokens[end] == '(') depth++;
      if (tokens[end] == ')') depth--;
      end++;
    }
    if (depth != 0) {
      throw const StorageFailure(StorageFailureCause.incompatibleData);
    }
    var expression = tokens.sublist(i + 2, end - 1);
    while (expression.length >= 2 &&
        expression.first == '(' &&
        expression.last == ')') {
      var innerDepth = 0, enclosesAll = true;
      for (var j = 0; j < expression.length - 1; j++) {
        if (expression[j] == '(') innerDepth++;
        if (expression[j] == ')') innerDepth--;
        if (innerDepth == 0) {
          enclosesAll = false;
          break;
        }
      }
      if (!enclosesAll) break;
      expression = expression.sublist(1, expression.length - 1);
    }
    expressions.add(jsonEncode(expression));
    i = end - 1;
  }
  return expressions..sort();
}

List<String>? _storageDefault(Object? value) {
  if (value == null) return null;
  final tokens = _storageSqlTokens(value as String);
  return tokens.length == 1 && tokens.single == 'null' ? null : tokens;
}

List<String> _storageSortedSignatures(Iterable<Object?> values) =>
    values.map(jsonEncode).toList()..sort();
Object _storageColumnSignature(List<dynamic> row) => [
  row[0],
  (row[1] as String).toUpperCase(),
  row[2],
  _storageDefault(row[3]),
  row[4],
];
Object _storageIndexSignature(Map<String, dynamic> index) {
  final sql = _storageSqlTokens(index['sql'] as String? ?? '');
  final where = sql.indexOf('where');
  return [
    index['unique'],
    index['origin'],
    index['partial'],
    index['terms'],
    where < 0 ? [] : sql.sublist(where + 1),
  ];
}

Future<void> _checkStorageSemanticStructure(Database db) async {
  final objects = await db.rawQuery(
    "SELECT type,name,tbl_name,sql FROM sqlite_master WHERE type IN ('table','index')",
  );
  final byName = {for (final row in objects) row['name'] as String: row};
  for (final entry in _storageIndexTables.entries) {
    if (byName[entry.key]?['tbl_name'] != entry.value) {
      throw const StorageFailure(StorageFailureCause.incompatibleData);
    }
  }
  for (final entry in _storageSchemaContract.entries) {
    final table = entry.key, expected = entry.value as Map<String, dynamic>;
    final sql = byName[table]?['sql'];
    if (sql is! String ||
        jsonEncode(_storageChecks(sql)) !=
            jsonEncode(_storageChecks(expected['sql'] as String)) ||
        _storageSqlTokens(sql).contains('autoincrement') !=
            _storageSqlTokens(expected['sql'] as String)
                .contains('autoincrement')) {
      throw const StorageFailure(StorageFailureCause.incompatibleData);
    }
    final columns = await db.rawQuery('PRAGMA table_info($table)');
    final actualColumns = _storageSortedSignatures(
      columns.map(
        (r) => _storageColumnSignature([
          r['name'],
          r['type'],
          r['notnull'],
          r['dflt_value'],
          r['pk'],
        ]),
      ),
    );
    final expectedColumns = _storageSortedSignatures(
      (expected['columns'] as List).map(
        (r) => _storageColumnSignature(r as List),
      ),
    );
    if (jsonEncode(actualColumns) != jsonEncode(expectedColumns)) {
      throw const StorageFailure(StorageFailureCause.incompatibleData);
    }
    final foreignKeys = await db.rawQuery('PRAGMA foreign_key_list($table)');
    final groups = <Object?, List<Map<String, Object?>>>{};
    for (final row in foreignKeys) {
      (groups[row['id']] ??= []).add(row);
    }
    final actualForeignKeys = _storageSortedSignatures(
      groups.values.map((group) {
        group.sort((a, b) => (a['seq'] as int).compareTo(b['seq'] as int));
        return [
          for (final r in group)
            [
              r['table'],
              r['from'],
              r['to'],
              r['on_update'],
              r['on_delete'],
              r['match'],
            ],
        ];
      }),
    );
    if (jsonEncode(actualForeignKeys) !=
        jsonEncode(_storageSortedSignatures(expected['foreignKeys'] as List))) {
      throw const StorageFailure(StorageFailureCause.incompatibleData);
    }
    final actualIndexes = <Object>[];
    for (final index in await db.rawQuery('PRAGMA index_list($table)')) {
      final name = index['name'] as String;
      final terms = await db.rawQuery(
        'PRAGMA index_xinfo("${name.replaceAll('"', '""')}")',
      );
      actualIndexes.add(
        _storageIndexSignature({
          'unique': index['unique'],
          'origin': index['origin'],
          'partial': index['partial'],
          'terms': [
            for (final term in terms)
              if (term['key'] == 1) [term['name'], term['desc'], term['coll']],
          ],
          'sql': byName[name]?['sql'],
        }),
      );
    }
    final expectedIndexes = (expected['indexes'] as List).map(
      (index) => _storageIndexSignature(index as Map<String, dynamic>),
    );
    if (jsonEncode(_storageSortedSignatures(actualIndexes)) !=
        jsonEncode(_storageSortedSignatures(expectedIndexes))) {
      throw const StorageFailure(StorageFailureCause.incompatibleData);
    }
  }
}

String _legacyStoredText(Object? value) {
  if (value is! String || value.trim().isEmpty) {
    throw const StorageFailure(StorageFailureCause.incompatibleData);
  }
  return value;
}

int _legacyStoredId(Object? value) {
  if (value is! int || value <= 0) {
    throw const StorageFailure(StorageFailureCause.incompatibleData);
  }
  return value;
}

void _legacyStoredOptionalTime(Object? value) {
  if (value != null && value is! int) {
    throw const StorageFailure(StorageFailureCause.incompatibleData);
  }
}

void _legacyStoredHeader(Map<String, Object?> row, {required bool discovery}) {
  for (final key in ['id', 'trip_id']) {
    _legacyStoredId(row[key]);
  }
  for (final key in [
    'owner_id',
    'photo_id',
    'request_id',
    'catalog_version',
    'configured_model',
    'prompt_version',
  ]) {
    _legacyStoredText(row[key]);
  }
  if (row['requested_at_utc_ms'] is! int || row['schema_version'] != 1) {
    throw const StorageFailure(StorageFailureCause.incompatibleData);
  }
  _legacyStoredOptionalTime(row['completed_at_utc_ms']);
  if (discovery) {
    DiscoveryState.values.byName(row['state'] as String);
    _legacyStoredOptionalTime(row['applied_at_utc_ms']);
    if (row['state'] == 'applied') {
      _legacyStoredText(row['apply_payload_key']);
    }
  } else {
    ChecklistStage.values.byName(row['stage'] as String);
    AnalysisRunState.values.byName(row['state'] as String);
    _legacyStoredText(row['input_key']);
    _legacyStoredText(row['provider']);
    for (final key in ['model_version', 'response_id']) {
      if (row[key] != null && row[key] is! String) {
        throw const StorageFailure(StorageFailureCause.incompatibleData);
      }
    }
  }
}

AnalysisFinding? _legacyStoredFinding(
  Map<String, Object?> row, {
  required bool requiredResult,
}) {
  final original = row['original_verdict'];
  final override = row['user_verdict'];
  final updated = row['user_updated_at_utc_ms'];
  _legacyStoredOptionalTime(updated);
  if ((override == null) != (updated == null)) {
    throw const StorageFailure(StorageFailureCause.incompatibleData);
  }
  if (override != null) AnalysisVerdict.fromKey(override as String);
  if (original == null) {
    if (requiredResult || row['original_reason'] != null || override != null) {
      throw const StorageFailure(StorageFailureCause.incompatibleData);
    }
    return null;
  }
  final reason = _legacyStoredText(row['original_reason']);
  if (reason.runes.length > 120) {
    throw const StorageFailure(StorageFailureCause.incompatibleData);
  }
  return AnalysisFinding(AnalysisVerdict.fromKey(original as String), reason);
}

Future<void> _checkHistoricalLegacyPayloads(Database db) async {
  for (final header in await db.query('ai_analyses')) {
    _legacyStoredHeader(header, discovery: false);
    final succeeded = header['state'] == 'succeeded';
    if (succeeded && header['completed_at_utc_ms'] is! int) {
      throw const StorageFailure(StorageFailureCause.incompatibleData);
    }
    final rows = await db.query(
      'ai_analysis_items',
      where: 'analysis_id=?',
      whereArgs: [header['id']],
    );
    if (succeeded && rows.isEmpty) {
      throw const StorageFailure(StorageFailureCause.incompatibleData);
    }
    for (final row in rows) {
      _legacyStoredId(row['source_item_id']);
      _legacyStoredId(row['mapping_revision']);
      if (AnalysisKind.fromKey(row['type_key'] as String) == null) {
        throw const StorageFailure(StorageFailureCause.incompatibleData);
      }
      _legacyStoredFinding(row, requiredResult: succeeded);
    }
  }
  for (final header in await db.query('departure_discovery_batches')) {
    _legacyStoredHeader(header, discovery: true);
    final hasResult = {'ready', 'applied'}.contains(header['state']);
    if (hasResult && header['completed_at_utc_ms'] is! int) {
      throw const StorageFailure(StorageFailureCause.incompatibleData);
    }
    final rows = await db.query(
      'departure_discovery_kinds',
      where: 'batch_id=?',
      whereArgs: [header['id']],
    );
    if (hasResult && rows.isEmpty) {
      throw const StorageFailure(StorageFailureCause.incompatibleData);
    }
    for (final row in rows) {
      if (AnalysisKind.fromKey(row['type_key'] as String) == null) {
        throw const StorageFailure(StorageFailureCause.incompatibleData);
      }
      _legacyStoredFinding(row, requiredResult: true);
      if (row['applied_item_id'] != null) {
        _legacyStoredId(row['applied_item_id']);
        _legacyStoredId(row['applied_mapping_revision']);
      }
    }
  }
}
