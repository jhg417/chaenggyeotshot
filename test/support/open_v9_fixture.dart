import 'dart:convert';

import 'package:sqflite/sqflite.dart';

Future<void> seedAllV9Tables(Database db) async {
  await db.insert('packing_item_ai_types', {
    'item_id': 81,
    'owner_id': 'alice',
    'trip_id': 41,
    'type_key': 'towel',
    'mapping_revision': 4,
  });
  await db.insert('ai_analyses', {
    'id': 71,
    'owner_id': 'alice',
    'trip_id': 41,
    'stage': 'departure',
    'photo_id': 'a' * 48,
    'request_id': 'old-single',
    'input_key': 'old',
    'catalog_version': 'trial-v1',
    'state': 'succeeded',
    'requested_at_utc_ms': 5,
    'completed_at_utc_ms': 6,
    'provider': 'firebase-google-ai',
    'configured_model': 'old-model',
    'prompt_version': 'v1',
    'schema_version': 1,
  });
  await db.insert('ai_analysis_items', {
    'analysis_id': 71,
    'source_item_id': 81,
    'type_key': 'towel',
    'mapping_revision': 4,
    'original_verdict': 'seen',
    'original_reason': '원래 근거',
    'user_verdict': 'uncertain',
    'user_updated_at_utc_ms': 7,
  });
  await db.insert('departure_discovery_batches', {
    'id': 91,
    'owner_id': 'alice',
    'trip_id': 41,
    'photo_id': 'a' * 48,
    'request_id': 'old-discovery',
    'catalog_version': 'trial-v1',
    'configured_model': 'old',
    'prompt_version': 'v1',
    'schema_version': 1,
    'state': 'applied',
    'requested_at_utc_ms': 5,
    'completed_at_utc_ms': 6,
    'applied_at_utc_ms': 7,
    'apply_payload_key': 'old-key',
  });
  await db.insert('departure_discovery_kinds', {
    'batch_id': 91,
    'type_key': 'towel',
    'original_verdict': 'seen',
    'original_reason': '발견 원래',
    'applied_item_id': 82,
    'applied_mapping_revision': 1,
  });
  await db.update('inspection_record_evidence', {
    'evidence_format': 1,
    'photo_status': 'none',
  }, where: 'record_id=7');
  for (final id in [81, 82]) {
    await db.insert('inspection_record_ai_results', {
      'record_id': 7,
      'source_item_id': id,
      'result_state': 'unmapped',
    });
  }
  final sourcePhoto = (await db.query(
    'stage_photos',
    where: "stage='departure' AND owner_id='alice'",
  )).single;
  final photo = {...sourcePhoto, 'photo_id': 'd' * 48};
  final snapshot = jsonEncode({
    'ownerId': 'alice',
    'tripId': 41,
    'stage': 'departure',
    'setId': 'e' * 48,
    'legacyPhoto': null,
    'photos': [photo],
    'confirmedAtUtcMs': 20,
    'utcOffsetMinutes': 540,
  });
  await db.insert('photo_sets', {
    'set_id': 'e' * 48,
    'owner_id': 'alice',
    'trip_id': 41,
    'stage': 'departure',
    'is_current': 1,
    'confirmed_at_utc_ms': 20,
    'utc_offset_minutes': 540,
    'member_count': 1,
    'edit_key': 'old-edit',
    'edit_payload_key': 'old-payload',
    'result_snapshot_json': snapshot,
  });
  final member = Map<String, Object?>.of(photo)
    ..remove('owner_id')
    ..remove('trip_id')
    ..remove('stage');
  await db.insert('photo_set_members', {
    'set_id': 'e' * 48,
    'position': 0,
    'slot': 'P1',
    ...member,
  });
  await db.insert('pending_photo_set_request', {
    'singleton_id': 1,
    'edit_key': 'f' * 48,
    'owner_id': 'bob',
    'trip_id': 42,
    'stage': 'returning',
    'expected_snapshot_json': '{}',
    'manifest_json': '[]',
    'state': 'editing',
    'started_at_utc_ms': 30,
  });
  await db.insert('bundle_analyses', {
    'id': 101,
    'owner_id': 'alice',
    'trip_id': 41,
    'stage': 'departure',
    'set_id': 'e' * 48,
    'purpose': 'comparison',
    'request_id': 'old-bundle',
    'input_key': 'old-input',
    'snapshot_json': snapshot,
    'kinds_json': '["towel"]',
    'mappings_json': '[[81,"towel",4],[82,null,0]]',
    'catalog_version': 'trial-v1',
    'configured_model': 'old-bundle-model',
    'prompt_version': 'old-v2',
    'schema_version': 2,
    'aggregation_version': 'any_seen_v1',
    'state': 'succeeded',
    'requested_at_utc_ms': 21,
    'completed_at_utc_ms': 22,
  });
  await db.insert('bundle_photo_findings', {
    'analysis_id': 101,
    'slot': 'P1',
    'photo_id': 'd' * 48,
    'type_key': 'towel',
    'original_verdict': 'seen',
    'original_reason': '묶음 원래',
  });
  await db.insert('bundle_analysis_items', {
    'analysis_id': 101,
    'source_item_id': 81,
    'type_key': 'towel',
    'mapping_revision': 4,
    'role': 'comparison',
    'original_verdict': 'seen',
    'user_verdict': 'uncertain',
    'user_updated_at_utc_ms': 23,
  });
  final oldRecord = (await db.query(
    'inspection_records',
    where: 'id=7',
  )).single;
  await db.insert('inspection_records', {
    ...oldRecord,
    'id': 8,
    'request_key': 'old-bundle-record',
  });
  final oldItems = await db.query(
    'inspection_record_items',
    where: 'record_id=7',
  );
  for (final r in oldItems) {
    await db.insert('inspection_record_items', {...r, 'record_id': 8});
  }
  await db.insert('inspection_record_bundle_evidence', {
    'record_id': 8,
    'attachment_format': 2,
    'source_set_id': 'e' * 48,
    'photo_count': 1,
    'saved_photo_count': 1,
    'set_confirmed_at_utc_ms': 20,
    'set_utc_offset_minutes': 540,
    'comparison_state': 'succeeded',
    'discovery_state': 'not_requested',
  });
  await db.insert('inspection_record_bundle_photos', {
    'record_id': 8,
    'position': 0,
    'slot': 'P1',
    'source_photo_id': 'd' * 48,
    'photo_source': 'gallery',
    'photo_added_at_utc_ms': 1000,
    'photo_utc_offset_minutes': 540,
    'mime_type': 'image/png',
    'byte_length': 10,
    'width': 1,
    'height': 1,
    'photo_status': 'saved',
    'photo_token': '9' * 48,
  });
  for (final id in [81, 82]) {
    await db.insert('inspection_record_bundle_items', {
      'record_id': 8,
      'source_item_id': id,
      'result_state': 'unmapped',
    });
  }
}
