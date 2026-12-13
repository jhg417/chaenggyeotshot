part of '../trips/trip_repository.dart';

// Semantic storage contract, from the app-created isolated fixture. Compare metadata
// and constraint tokens; ALTER column layout and platform tables are independent.
const _storageSchemaContractJson = r'''{
  "travel_chat_turns": {
    "columns": [
      ["sequence","INTEGER",0,null,1],
      ["trip_id","INTEGER",1,null,0],
      ["request_id","TEXT",1,null,0],
      ["question","TEXT",1,null,0],
      ["advice_json","TEXT",1,null,0]
    ],
    "foreignKeys": [[["trips","trip_id","id","NO ACTION","CASCADE","NONE"]]],
    "indexes": [{"unique":1,"origin":"u","partial":0,"terms":[["trip_id",0,"BINARY"],["request_id",0,"BINARY"]],"sql":null}],
    "sql": "CREATE TABLE travel_chat_turns (sequence INTEGER PRIMARY KEY, trip_id INTEGER NOT NULL REFERENCES trips(id) ON DELETE CASCADE, request_id TEXT NOT NULL CHECK(length(trim(request_id)) > 0), question TEXT NOT NULL CHECK(length(question) BETWEEN 1 AND 320), advice_json TEXT NOT NULL, UNIQUE(trip_id, request_id))"
  },
  "trip_covers": {"columns":[["trip_id","INTEGER",0,null,1],["image","BLOB",1,null,0],["credit","TEXT",1,null,0]],"foreignKeys":[[["trips","trip_id","id","NO ACTION","CASCADE","NONE"]]],"indexes":[],"sql":"CREATE TABLE trip_covers (trip_id INTEGER PRIMARY KEY REFERENCES trips(id) ON DELETE CASCADE, image BLOB NOT NULL CHECK(length(image) BETWEEN 1 AND 850000), credit TEXT NOT NULL)"},
  "trip_import_receipts": {
    "columns": [
      [
        "owner_id",
        "TEXT",
        1,
        null,
        1
      ],
      [
        "request_id",
        "TEXT",
        1,
        null,
        2
      ],
      [
        "request_payload",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "created_trip_id",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "state",
        "TEXT",
        1,
        null,
        0
      ]
    ],
    "foreignKeys": [],
    "indexes": [
      {
        "unique": 1,
        "origin": "pk",
        "partial": 0,
        "terms": [
          [
            "owner_id",
            0,
            "BINARY"
          ],
          [
            "request_id",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      }
    ],
    "sql": "CREATE TABLE trip_import_receipts (\n    owner_id TEXT NOT NULL CHECK(length(trim(owner_id))>0),\n    request_id TEXT NOT NULL CHECK(length(trim(request_id))>0),\n    request_payload TEXT,\n    created_trip_id INTEGER NOT NULL CHECK(created_trip_id>0),\n    state TEXT NOT NULL CHECK(state IN ('saved','deleted')),\n    CHECK((state='saved' AND request_payload IS NOT NULL) OR (state='deleted' AND request_payload IS NULL)),\n    PRIMARY KEY(owner_id,request_id))"
  },
  "ai_analyses": {
    "columns": [
      [
        "id",
        "INTEGER",
        0,
        null,
        1
      ],
      [
        "owner_id",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "trip_id",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "stage",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "photo_id",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "request_id",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "input_key",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "catalog_version",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "state",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "requested_at_utc_ms",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "completed_at_utc_ms",
        "INTEGER",
        0,
        null,
        0
      ],
      [
        "provider",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "configured_model",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "prompt_version",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "schema_version",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "failure_code",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "model_version",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "response_id",
        "TEXT",
        0,
        null,
        0
      ]
    ],
    "foreignKeys": [
      [
        [
          "trips",
          "trip_id",
          "id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ]
    ],
    "indexes": [
      {
        "unique": 0,
        "origin": "c",
        "partial": 0,
        "terms": [
          [
            "trip_id",
            0,
            "BINARY"
          ]
        ],
        "sql": "CREATE INDEX analyses_by_trip ON ai_analyses(trip_id)"
      },
      {
        "unique": 0,
        "origin": "c",
        "partial": 0,
        "terms": [
          [
            "owner_id",
            0,
            "BINARY"
          ],
          [
            "trip_id",
            0,
            "BINARY"
          ],
          [
            "stage",
            0,
            "BINARY"
          ],
          [
            "id",
            1,
            "BINARY"
          ]
        ],
        "sql": "CREATE INDEX analyses_by_owner_trip_stage ON ai_analyses(owner_id,trip_id,stage,id DESC)"
      },
      {
        "unique": 1,
        "origin": "u",
        "partial": 0,
        "terms": [
          [
            "owner_id",
            0,
            "BINARY"
          ],
          [
            "request_id",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      }
    ],
    "sql": "CREATE TABLE ai_analyses (\n      id INTEGER PRIMARY KEY AUTOINCREMENT,\n      owner_id TEXT NOT NULL CHECK(length(trim(owner_id))>0),\n      trip_id INTEGER NOT NULL REFERENCES trips(id) ON DELETE CASCADE,\n      stage TEXT NOT NULL CHECK(stage IN ('departure','returning')),\n      photo_id TEXT NOT NULL,\n      request_id TEXT NOT NULL CHECK(length(trim(request_id))>0),\n      input_key TEXT NOT NULL,\n      catalog_version TEXT NOT NULL,\n      state TEXT NOT NULL CHECK(state IN ('pending','succeeded','failed','cancelled','interrupted','discarded')),\n      requested_at_utc_ms INTEGER NOT NULL,\n      completed_at_utc_ms INTEGER,\n      provider TEXT NOT NULL,\n      configured_model TEXT NOT NULL,\n      prompt_version TEXT NOT NULL,\n      schema_version INTEGER NOT NULL CHECK(schema_version=1),\n      failure_code TEXT CHECK(failure_code IS NULL OR length(failure_code)<=64),\n      model_version TEXT, response_id TEXT,\n      UNIQUE(owner_id,request_id))"
  },
  "ai_analysis_items": {
    "columns": [
      [
        "analysis_id",
        "INTEGER",
        1,
        null,
        1
      ],
      [
        "source_item_id",
        "INTEGER",
        1,
        null,
        2
      ],
      [
        "type_key",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "mapping_revision",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "original_verdict",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "original_reason",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "user_verdict",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "user_updated_at_utc_ms",
        "INTEGER",
        0,
        null,
        0
      ]
    ],
    "foreignKeys": [
      [
        [
          "ai_analyses",
          "analysis_id",
          "id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ]
    ],
    "indexes": [
      {
        "unique": 1,
        "origin": "pk",
        "partial": 0,
        "terms": [
          [
            "analysis_id",
            0,
            "BINARY"
          ],
          [
            "source_item_id",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      }
    ],
    "sql": "CREATE TABLE ai_analysis_items (\n      analysis_id INTEGER NOT NULL REFERENCES ai_analyses(id) ON DELETE CASCADE,\n      source_item_id INTEGER NOT NULL,\n      type_key TEXT NOT NULL,\n      mapping_revision INTEGER NOT NULL CHECK(mapping_revision>0),\n      original_verdict TEXT CHECK(original_verdict IS NULL OR original_verdict IN ('seen','not_seen','uncertain')),\n      original_reason TEXT,\n      user_verdict TEXT CHECK(user_verdict IS NULL OR user_verdict IN ('seen','not_seen','uncertain')),\n      user_updated_at_utc_ms INTEGER,\n      CHECK(original_verdict IS NOT NULL OR (original_reason IS NULL AND user_verdict IS NULL AND user_updated_at_utc_ms IS NULL)),\n      PRIMARY KEY(analysis_id,source_item_id))"
  },
  "bundle_analyses": {
    "columns": [
      [
        "id",
        "INTEGER",
        0,
        null,
        1
      ],
      [
        "owner_id",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "trip_id",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "stage",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "set_id",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "purpose",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "request_id",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "input_key",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "snapshot_json",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "kinds_json",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "mappings_json",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "catalog_version",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "configured_model",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "prompt_version",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "schema_version",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "aggregation_version",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "state",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "requested_at_utc_ms",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "completed_at_utc_ms",
        "INTEGER",
        0,
        null,
        0
      ],
      [
        "failure_code",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "model_version",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "response_id",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "apply_payload_key",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "applied_at_utc_ms",
        "INTEGER",
        0,
        null,
        0
      ]
    ],
    "foreignKeys": [
      [
        [
          "photo_sets",
          "set_id",
          "set_id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ],
      [
        [
          "trips",
          "trip_id",
          "id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ]
    ],
    "indexes": [
      {
        "unique": 0,
        "origin": "c",
        "partial": 0,
        "terms": [
          [
            "owner_id",
            0,
            "BINARY"
          ],
          [
            "trip_id",
            0,
            "BINARY"
          ],
          [
            "stage",
            0,
            "BINARY"
          ],
          [
            "set_id",
            0,
            "BINARY"
          ],
          [
            "purpose",
            0,
            "BINARY"
          ],
          [
            "id",
            1,
            "BINARY"
          ]
        ],
        "sql": "CREATE INDEX bundle_analyses_by_context ON bundle_analyses(owner_id,trip_id,stage,set_id,purpose,id DESC)"
      },
      {
        "unique": 1,
        "origin": "u",
        "partial": 0,
        "terms": [
          [
            "owner_id",
            0,
            "BINARY"
          ],
          [
            "request_id",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      }
    ],
    "sql": "CREATE TABLE bundle_analyses (\n      id INTEGER PRIMARY KEY AUTOINCREMENT,owner_id TEXT NOT NULL CHECK(length(trim(owner_id))>0),\n      trip_id INTEGER NOT NULL REFERENCES trips(id) ON DELETE CASCADE,\n      stage TEXT NOT NULL CHECK(stage IN ('departure','returning')),\n      set_id TEXT NOT NULL REFERENCES photo_sets(set_id) ON DELETE CASCADE,\n      purpose TEXT NOT NULL CHECK(purpose IN ('comparison','discovery')),\n      request_id TEXT NOT NULL CHECK(length(trim(request_id))>0), input_key TEXT NOT NULL,\n      snapshot_json TEXT NOT NULL,kinds_json TEXT NOT NULL,mappings_json TEXT NOT NULL,\n      catalog_version TEXT NOT NULL, configured_model TEXT NOT NULL,prompt_version TEXT NOT NULL,\n      schema_version INTEGER NOT NULL CHECK(schema_version=2),aggregation_version TEXT NOT NULL CHECK(aggregation_version='any_seen_v1'),\n      state TEXT NOT NULL CHECK(state IN ('pending','succeeded','failed','cancelled','interrupted','discarded')),\n      requested_at_utc_ms INTEGER NOT NULL,completed_at_utc_ms INTEGER,\n      failure_code TEXT CHECK(failure_code IS NULL OR length(failure_code)<=64),model_version TEXT,response_id TEXT,\n      apply_payload_key TEXT,applied_at_utc_ms INTEGER,\n      CHECK((apply_payload_key IS NULL AND applied_at_utc_ms IS NULL) OR (purpose='discovery' AND state='succeeded' AND apply_payload_key IS NOT NULL AND applied_at_utc_ms IS NOT NULL)),\n      CHECK(state<>'succeeded' OR completed_at_utc_ms IS NOT NULL),UNIQUE(owner_id,request_id))"
  },
  "bundle_analysis_items": {
    "columns": [
      [
        "analysis_id",
        "INTEGER",
        1,
        null,
        1
      ],
      [
        "source_item_id",
        "INTEGER",
        1,
        null,
        2
      ],
      [
        "type_key",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "mapping_revision",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "role",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "original_verdict",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "user_verdict",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "user_updated_at_utc_ms",
        "INTEGER",
        0,
        null,
        0
      ]
    ],
    "foreignKeys": [
      [
        [
          "bundle_analyses",
          "analysis_id",
          "id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ]
    ],
    "indexes": [
      {
        "unique": 1,
        "origin": "c",
        "partial": 1,
        "terms": [
          [
            "source_item_id",
            0,
            "BINARY"
          ]
        ],
        "sql": "CREATE UNIQUE INDEX bundle_discovery_origin ON bundle_analysis_items(source_item_id) WHERE role='discovered'"
      },
      {
        "unique": 1,
        "origin": "c",
        "partial": 1,
        "terms": [
          [
            "analysis_id",
            0,
            "BINARY"
          ],
          [
            "type_key",
            0,
            "BINARY"
          ]
        ],
        "sql": "CREATE UNIQUE INDEX bundle_discovered_kind ON bundle_analysis_items(analysis_id,type_key) WHERE role='discovered'"
      },
      {
        "unique": 1,
        "origin": "pk",
        "partial": 0,
        "terms": [
          [
            "analysis_id",
            0,
            "BINARY"
          ],
          [
            "source_item_id",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      }
    ],
    "sql": "CREATE TABLE bundle_analysis_items (\n      analysis_id INTEGER NOT NULL REFERENCES bundle_analyses(id) ON DELETE CASCADE,\n      source_item_id INTEGER NOT NULL CHECK(source_item_id>0),type_key TEXT NOT NULL CHECK(type_key IN ('towel','toothbrush','water_bottle','folding_umbrella','charger','power_bank')),\n      mapping_revision INTEGER NOT NULL CHECK(mapping_revision>0),role TEXT NOT NULL CHECK(role IN ('comparison','discovered')),\n      original_verdict TEXT CHECK(original_verdict IS NULL OR original_verdict IN ('seen','not_seen','uncertain')),\n      user_verdict TEXT CHECK(user_verdict IS NULL OR user_verdict IN ('seen','not_seen','uncertain')),user_updated_at_utc_ms INTEGER,\n      CHECK((user_verdict IS NULL AND user_updated_at_utc_ms IS NULL) OR (original_verdict IS NOT NULL AND user_verdict IS NOT NULL AND user_updated_at_utc_ms IS NOT NULL)),\n      PRIMARY KEY(analysis_id,source_item_id))"
  },
  "bundle_photo_findings": {
    "columns": [
      [
        "analysis_id",
        "INTEGER",
        1,
        null,
        1
      ],
      [
        "slot",
        "TEXT",
        1,
        null,
        2
      ],
      [
        "photo_id",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "type_key",
        "TEXT",
        1,
        null,
        3
      ],
      [
        "original_verdict",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "original_reason",
        "TEXT",
        1,
        null,
        0
      ]
    ],
    "foreignKeys": [
      [
        [
          "bundle_analyses",
          "analysis_id",
          "id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ]
    ],
    "indexes": [
      {
        "unique": 1,
        "origin": "pk",
        "partial": 0,
        "terms": [
          [
            "analysis_id",
            0,
            "BINARY"
          ],
          [
            "slot",
            0,
            "BINARY"
          ],
          [
            "type_key",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      }
    ],
    "sql": "CREATE TABLE bundle_photo_findings (\n      analysis_id INTEGER NOT NULL REFERENCES bundle_analyses(id) ON DELETE CASCADE,\n      slot TEXT NOT NULL CHECK(slot IN ('P1','P2','P3')), photo_id TEXT NOT NULL,\n      type_key TEXT NOT NULL CHECK(type_key IN ('towel','toothbrush','water_bottle','folding_umbrella','charger','power_bank')),\n      original_verdict TEXT NOT NULL CHECK(original_verdict IN ('seen','not_seen','uncertain')),\n      original_reason TEXT NOT NULL CHECK(length(trim(original_reason))>0 AND length(original_reason)<=120),\n      PRIMARY KEY(analysis_id,slot,type_key))"
  },
  "departure_discovery_batches": {
    "columns": [
      [
        "id",
        "INTEGER",
        0,
        null,
        1
      ],
      [
        "owner_id",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "trip_id",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "photo_id",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "request_id",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "catalog_version",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "configured_model",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "prompt_version",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "schema_version",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "state",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "requested_at_utc_ms",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "completed_at_utc_ms",
        "INTEGER",
        0,
        null,
        0
      ],
      [
        "applied_at_utc_ms",
        "INTEGER",
        0,
        null,
        0
      ],
      [
        "failure_code",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "apply_payload_key",
        "TEXT",
        0,
        null,
        0
      ]
    ],
    "foreignKeys": [
      [
        [
          "trips",
          "trip_id",
          "id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ]
    ],
    "indexes": [
      {
        "unique": 0,
        "origin": "c",
        "partial": 0,
        "terms": [
          [
            "trip_id",
            0,
            "BINARY"
          ]
        ],
        "sql": "CREATE INDEX discoveries_by_trip ON departure_discovery_batches(trip_id)"
      },
      {
        "unique": 0,
        "origin": "c",
        "partial": 0,
        "terms": [
          [
            "owner_id",
            0,
            "BINARY"
          ],
          [
            "trip_id",
            0,
            "BINARY"
          ],
          [
            "id",
            1,
            "BINARY"
          ]
        ],
        "sql": "CREATE INDEX discoveries_by_owner_trip ON departure_discovery_batches(owner_id,trip_id,id DESC)"
      },
      {
        "unique": 1,
        "origin": "u",
        "partial": 0,
        "terms": [
          [
            "owner_id",
            0,
            "BINARY"
          ],
          [
            "request_id",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      }
    ],
    "sql": "CREATE TABLE departure_discovery_batches (\n      id INTEGER PRIMARY KEY AUTOINCREMENT,\n      owner_id TEXT NOT NULL CHECK(length(trim(owner_id))>0),\n      trip_id INTEGER NOT NULL REFERENCES trips(id) ON DELETE CASCADE,\n      photo_id TEXT NOT NULL, request_id TEXT NOT NULL CHECK(length(trim(request_id))>0),\n      catalog_version TEXT NOT NULL, configured_model TEXT NOT NULL,\n      prompt_version TEXT NOT NULL, schema_version INTEGER NOT NULL CHECK(schema_version=1),\n      state TEXT NOT NULL CHECK(state IN ('pending','ready','applied','failed','cancelled','interrupted','discarded')),\n      requested_at_utc_ms INTEGER NOT NULL, completed_at_utc_ms INTEGER,\n      applied_at_utc_ms INTEGER, failure_code TEXT CHECK(failure_code IS NULL OR length(failure_code)<=64),\n      apply_payload_key TEXT,\n      CHECK((state='applied' AND apply_payload_key IS NOT NULL AND applied_at_utc_ms IS NOT NULL) OR (state<>'applied' AND apply_payload_key IS NULL AND applied_at_utc_ms IS NULL)),\n      CHECK(state NOT IN ('ready','applied') OR completed_at_utc_ms IS NOT NULL),\n      UNIQUE(owner_id,request_id))"
  },
  "departure_discovery_kinds": {
    "columns": [
      [
        "batch_id",
        "INTEGER",
        1,
        null,
        1
      ],
      [
        "type_key",
        "TEXT",
        1,
        null,
        2
      ],
      [
        "original_verdict",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "original_reason",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "applied_item_id",
        "INTEGER",
        0,
        null,
        0
      ],
      [
        "applied_mapping_revision",
        "INTEGER",
        0,
        null,
        0
      ],
      [
        "user_verdict",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "user_updated_at_utc_ms",
        "INTEGER",
        0,
        null,
        0
      ]
    ],
    "foreignKeys": [
      [
        [
          "departure_discovery_batches",
          "batch_id",
          "id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ]
    ],
    "indexes": [
      {
        "unique": 1,
        "origin": "c",
        "partial": 0,
        "terms": [
          [
            "applied_item_id",
            0,
            "BINARY"
          ]
        ],
        "sql": "CREATE UNIQUE INDEX discovery_origin_by_item ON departure_discovery_kinds(applied_item_id)"
      },
      {
        "unique": 1,
        "origin": "pk",
        "partial": 0,
        "terms": [
          [
            "batch_id",
            0,
            "BINARY"
          ],
          [
            "type_key",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      }
    ],
    "sql": "CREATE TABLE departure_discovery_kinds (\n      batch_id INTEGER NOT NULL REFERENCES departure_discovery_batches(id) ON DELETE CASCADE,\n      type_key TEXT NOT NULL CHECK(type_key IN ('towel','toothbrush','water_bottle','folding_umbrella','charger','power_bank')),\n      original_verdict TEXT NOT NULL CHECK(original_verdict IN ('seen','not_seen','uncertain')),\n      original_reason TEXT NOT NULL CHECK(length(trim(original_reason))>0 AND length(original_reason)<=120),\n      applied_item_id INTEGER, applied_mapping_revision INTEGER,\n      user_verdict TEXT CHECK(user_verdict IS NULL OR user_verdict IN ('seen','not_seen','uncertain')),\n      user_updated_at_utc_ms INTEGER,\n      CHECK((applied_item_id IS NULL AND applied_mapping_revision IS NULL) OR (applied_item_id IS NOT NULL AND applied_mapping_revision IS NOT NULL AND applied_item_id>0 AND applied_mapping_revision>0)),\n      CHECK((user_verdict IS NULL AND user_updated_at_utc_ms IS NULL) OR (user_verdict IS NOT NULL AND user_updated_at_utc_ms IS NOT NULL AND applied_item_id IS NOT NULL)),\n      PRIMARY KEY(batch_id,type_key))"
  },
  "inspection_record_ai_results": {
    "columns": [
      [
        "record_id",
        "INTEGER",
        1,
        null,
        1
      ],
      [
        "source_item_id",
        "INTEGER",
        1,
        null,
        2
      ],
      [
        "result_state",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "kind_key",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "kind_label",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "mapping_revision",
        "INTEGER",
        0,
        null,
        0
      ],
      [
        "result_source",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "source_local_id",
        "INTEGER",
        0,
        null,
        0
      ],
      [
        "original_verdict",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "original_reason",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "user_verdict",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "user_updated_at_utc_ms",
        "INTEGER",
        0,
        null,
        0
      ],
      [
        "completed_at_utc_ms",
        "INTEGER",
        0,
        null,
        0
      ],
      [
        "configured_model",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "catalog_version",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "prompt_version",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "schema_version",
        "INTEGER",
        0,
        null,
        0
      ]
    ],
    "foreignKeys": [
      [
        [
          "inspection_record_items",
          "record_id",
          "record_id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ],
        [
          "inspection_record_items",
          "source_item_id",
          "source_item_id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ],
      [
        [
          "inspection_record_evidence",
          "record_id",
          "record_id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ]
    ],
    "indexes": [
      {
        "unique": 1,
        "origin": "pk",
        "partial": 0,
        "terms": [
          [
            "record_id",
            0,
            "BINARY"
          ],
          [
            "source_item_id",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      }
    ],
    "sql": "CREATE TABLE inspection_record_ai_results (\n      record_id INTEGER NOT NULL REFERENCES inspection_record_evidence(record_id) ON DELETE CASCADE,\n      source_item_id INTEGER NOT NULL CHECK(source_item_id>0),\n      result_state TEXT NOT NULL CHECK(result_state IN ('result','unmapped','unanalyzed')),\n      kind_key TEXT, kind_label TEXT, mapping_revision INTEGER,\n      result_source TEXT CHECK(result_source IS NULL OR result_source IN ('comparison','discovery')),\n      source_local_id INTEGER CHECK(source_local_id IS NULL OR source_local_id>0),\n      original_verdict TEXT CHECK(original_verdict IS NULL OR original_verdict IN ('seen','not_seen','uncertain')),\n      original_reason TEXT CHECK(original_reason IS NULL OR (length(trim(original_reason))>0 AND length(original_reason)<=120)),\n      user_verdict TEXT CHECK(user_verdict IS NULL OR user_verdict IN ('seen','not_seen','uncertain')),\n      user_updated_at_utc_ms INTEGER, completed_at_utc_ms INTEGER,\n      configured_model TEXT, catalog_version TEXT, prompt_version TEXT, schema_version INTEGER,\n      PRIMARY KEY(record_id,source_item_id),\n      FOREIGN KEY(record_id,source_item_id) REFERENCES inspection_record_items(record_id,source_item_id) ON DELETE CASCADE,\n      CHECK((result_state='unmapped' AND kind_key IS NULL AND kind_label IS NULL AND mapping_revision IS NULL) OR (result_state<>'unmapped' AND kind_key IS NOT NULL AND length(trim(kind_key))>0 AND kind_label IS NOT NULL AND length(trim(kind_label))>0 AND mapping_revision IS NOT NULL AND mapping_revision>0)),\n      CHECK((user_verdict IS NULL AND user_updated_at_utc_ms IS NULL) OR (user_verdict IS NOT NULL AND user_updated_at_utc_ms IS NOT NULL)),\n      CHECK((result_state='result' AND result_source IS NOT NULL AND source_local_id IS NOT NULL AND original_verdict IS NOT NULL AND original_reason IS NOT NULL AND completed_at_utc_ms IS NOT NULL AND configured_model IS NOT NULL AND length(trim(configured_model))>0 AND catalog_version IS NOT NULL AND length(trim(catalog_version))>0 AND prompt_version IS NOT NULL AND length(trim(prompt_version))>0 AND schema_version IS NOT NULL AND schema_version>0) OR\n        (result_state<>'result' AND result_source IS NULL AND source_local_id IS NULL AND original_verdict IS NULL AND original_reason IS NULL AND user_verdict IS NULL AND user_updated_at_utc_ms IS NULL AND completed_at_utc_ms IS NULL AND configured_model IS NULL AND catalog_version IS NULL AND prompt_version IS NULL AND schema_version IS NULL)))"
  },
  "inspection_record_bundle_evidence": {
    "columns": [
      [
        "record_id",
        "INTEGER",
        0,
        null,
        1
      ],
      [
        "attachment_format",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "source_set_id",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "photo_count",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "saved_photo_count",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "set_confirmed_at_utc_ms",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "set_utc_offset_minutes",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "comparison_state",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "comparison_failure_code",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "discovery_state",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "discovery_failure_code",
        "TEXT",
        0,
        null,
        0
      ]
    ],
    "foreignKeys": [
      [
        [
          "inspection_records",
          "record_id",
          "id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ]
    ],
    "indexes": [],
    "sql": "CREATE TABLE inspection_record_bundle_evidence (\n      record_id INTEGER PRIMARY KEY REFERENCES inspection_records(id) ON DELETE CASCADE,\n      attachment_format INTEGER NOT NULL CHECK(attachment_format=2),\n      source_set_id TEXT NOT NULL CHECK(length(source_set_id)=48 AND source_set_id NOT GLOB '*[^0-9a-f]*'),\n      photo_count INTEGER NOT NULL CHECK(photo_count BETWEEN 0 AND 3),\n      saved_photo_count INTEGER NOT NULL CHECK(saved_photo_count BETWEEN 0 AND photo_count),\n      set_confirmed_at_utc_ms INTEGER NOT NULL,set_utc_offset_minutes INTEGER NOT NULL CHECK(set_utc_offset_minutes BETWEEN -840 AND 840),\n      comparison_state TEXT NOT NULL CHECK(comparison_state IN ('not_requested','pending','succeeded','failed','cancelled','interrupted','discarded')),\n      comparison_failure_code TEXT CHECK(comparison_failure_code IS NULL OR length(comparison_failure_code)<=64),\n      discovery_state TEXT NOT NULL CHECK(discovery_state IN ('not_applicable','not_requested','pending','succeeded','applied','failed','cancelled','interrupted','discarded')),\n      discovery_failure_code TEXT CHECK(discovery_failure_code IS NULL OR length(discovery_failure_code)<=64))"
  },
  "inspection_record_bundle_items": {
    "columns": [
      [
        "record_id",
        "INTEGER",
        1,
        null,
        1
      ],
      [
        "source_item_id",
        "INTEGER",
        1,
        null,
        2
      ],
      [
        "result_state",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "kind_key",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "kind_label",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "mapping_revision",
        "INTEGER",
        0,
        null,
        0
      ],
      [
        "source_analysis_id",
        "INTEGER",
        0,
        null,
        0
      ],
      [
        "source_purpose",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "original_verdict",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "user_verdict",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "user_updated_at_utc_ms",
        "INTEGER",
        0,
        null,
        0
      ],
      [
        "completed_at_utc_ms",
        "INTEGER",
        0,
        null,
        0
      ],
      [
        "configured_model",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "catalog_version",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "prompt_version",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "schema_version",
        "INTEGER",
        0,
        null,
        0
      ],
      [
        "aggregation_version",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "photo_findings_json",
        "TEXT",
        0,
        null,
        0
      ]
    ],
    "foreignKeys": [
      [
        [
          "inspection_record_items",
          "record_id",
          "record_id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ],
        [
          "inspection_record_items",
          "source_item_id",
          "source_item_id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ],
      [
        [
          "inspection_record_bundle_evidence",
          "record_id",
          "record_id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ]
    ],
    "indexes": [
      {
        "unique": 1,
        "origin": "pk",
        "partial": 0,
        "terms": [
          [
            "record_id",
            0,
            "BINARY"
          ],
          [
            "source_item_id",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      }
    ],
    "sql": "CREATE TABLE inspection_record_bundle_items (\n      record_id INTEGER NOT NULL REFERENCES inspection_record_bundle_evidence(record_id) ON DELETE CASCADE,\n      source_item_id INTEGER NOT NULL CHECK(source_item_id>0),\n      result_state TEXT NOT NULL CHECK(result_state IN ('result','unmapped','unanalyzed')),\n      kind_key TEXT,kind_label TEXT,mapping_revision INTEGER,\n      source_analysis_id INTEGER CHECK(source_analysis_id IS NULL OR source_analysis_id>0),\n      source_purpose TEXT CHECK(source_purpose IS NULL OR source_purpose IN ('comparison','discovery')),\n      original_verdict TEXT CHECK(original_verdict IS NULL OR original_verdict IN ('seen','not_seen','uncertain')),\n      user_verdict TEXT CHECK(user_verdict IS NULL OR user_verdict IN ('seen','not_seen','uncertain')),user_updated_at_utc_ms INTEGER,\n      completed_at_utc_ms INTEGER,configured_model TEXT,catalog_version TEXT,prompt_version TEXT,\n      schema_version INTEGER CHECK(schema_version IS NULL OR schema_version=2),aggregation_version TEXT,\n      photo_findings_json TEXT CHECK(photo_findings_json IS NULL OR length(CAST(photo_findings_json AS BLOB))<=8192),\n      PRIMARY KEY(record_id,source_item_id),\n      FOREIGN KEY(record_id,source_item_id) REFERENCES inspection_record_items(record_id,source_item_id) ON DELETE CASCADE,\n      CHECK((result_state='unmapped' AND kind_key IS NULL AND kind_label IS NULL AND mapping_revision IS NULL) OR (result_state<>'unmapped' AND kind_key IS NOT NULL AND kind_label IS NOT NULL AND mapping_revision>0)),\n      CHECK((user_verdict IS NULL AND user_updated_at_utc_ms IS NULL) OR (user_verdict IS NOT NULL AND user_updated_at_utc_ms IS NOT NULL)),\n      CHECK((result_state='result' AND source_analysis_id IS NOT NULL AND source_purpose IS NOT NULL AND original_verdict IS NOT NULL AND completed_at_utc_ms IS NOT NULL AND configured_model IS NOT NULL AND catalog_version IS NOT NULL AND prompt_version IS NOT NULL AND schema_version=2 AND aggregation_version='any_seen_v1' AND photo_findings_json IS NOT NULL) OR\n        (result_state<>'result' AND source_analysis_id IS NULL AND source_purpose IS NULL AND original_verdict IS NULL AND user_verdict IS NULL AND user_updated_at_utc_ms IS NULL AND completed_at_utc_ms IS NULL AND configured_model IS NULL AND catalog_version IS NULL AND prompt_version IS NULL AND schema_version IS NULL AND aggregation_version IS NULL AND photo_findings_json IS NULL)))"
  },
  "inspection_record_bundle_photos": {
    "columns": [
      [
        "record_id",
        "INTEGER",
        1,
        null,
        1
      ],
      [
        "position",
        "INTEGER",
        1,
        null,
        2
      ],
      [
        "slot",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "source_photo_id",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "photo_source",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "photo_added_at_utc_ms",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "photo_utc_offset_minutes",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "mime_type",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "byte_length",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "width",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "height",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "photo_status",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "photo_token",
        "TEXT",
        0,
        null,
        0
      ]
    ],
    "foreignKeys": [
      [
        [
          "inspection_record_bundle_evidence",
          "record_id",
          "record_id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ]
    ],
    "indexes": [
      {
        "unique": 1,
        "origin": "u",
        "partial": 0,
        "terms": [
          [
            "record_id",
            0,
            "BINARY"
          ],
          [
            "source_photo_id",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      },
      {
        "unique": 1,
        "origin": "pk",
        "partial": 0,
        "terms": [
          [
            "record_id",
            0,
            "BINARY"
          ],
          [
            "position",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      },
      {
        "unique": 1,
        "origin": "u",
        "partial": 0,
        "terms": [
          [
            "photo_token",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      }
    ],
    "sql": "CREATE TABLE inspection_record_bundle_photos (\n      record_id INTEGER NOT NULL REFERENCES inspection_record_bundle_evidence(record_id) ON DELETE CASCADE,\n      position INTEGER NOT NULL CHECK(position BETWEEN 0 AND 2),slot TEXT NOT NULL CHECK(slot IN ('P1','P2','P3')),\n      source_photo_id TEXT NOT NULL CHECK(length(source_photo_id)=48 AND source_photo_id NOT GLOB '*[^0-9a-f]*'),\n      photo_source TEXT NOT NULL CHECK(photo_source IN ('camera','gallery')),\n      photo_added_at_utc_ms INTEGER NOT NULL,photo_utc_offset_minutes INTEGER NOT NULL CHECK(photo_utc_offset_minutes BETWEEN -840 AND 840),\n      mime_type TEXT NOT NULL CHECK(mime_type IN ('image/jpeg','image/png','image/webp')),\n      byte_length INTEGER NOT NULL CHECK(byte_length>0 AND byte_length<=20971520),width INTEGER NOT NULL CHECK(width>0),height INTEGER NOT NULL CHECK(height>0 AND width*height<=50000000),\n      photo_status TEXT NOT NULL CHECK(photo_status IN ('saved','omitted_by_user','omitted_unavailable')),\n      photo_token TEXT UNIQUE CHECK(photo_token IS NULL OR (length(photo_token)=48 AND photo_token NOT GLOB '*[^0-9a-f]*')),\n      CHECK((photo_status='saved' AND photo_token IS NOT NULL) OR (photo_status<>'saved' AND photo_token IS NULL)),\n      CHECK(slot='P'||(position+1)),PRIMARY KEY(record_id,position),UNIQUE(record_id,source_photo_id))"
  },
  "inspection_record_evidence": {
    "columns": [
      [
        "record_id",
        "INTEGER",
        0,
        null,
        1
      ],
      [
        "evidence_format",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "photo_status",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "photo_token",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "source_photo_id",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "photo_source",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "photo_added_at_utc_ms",
        "INTEGER",
        0,
        null,
        0
      ],
      [
        "photo_utc_offset_minutes",
        "INTEGER",
        0,
        null,
        0
      ],
      [
        "mime_type",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "byte_length",
        "INTEGER",
        0,
        null,
        0
      ],
      [
        "width",
        "INTEGER",
        0,
        null,
        0
      ],
      [
        "height",
        "INTEGER",
        0,
        null,
        0
      ],
      [
        "comparison_state",
        "TEXT",
        1,
        "'not_requested'",
        0
      ],
      [
        "comparison_failure_code",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "discovery_state",
        "TEXT",
        1,
        "'not_requested'",
        0
      ],
      [
        "discovery_failure_code",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "catalog_changed",
        "INTEGER",
        1,
        "0",
        0
      ]
    ],
    "foreignKeys": [
      [
        [
          "inspection_records",
          "record_id",
          "id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ]
    ],
    "indexes": [
      {
        "unique": 1,
        "origin": "u",
        "partial": 0,
        "terms": [
          [
            "photo_token",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      }
    ],
    "sql": "CREATE TABLE inspection_record_evidence (\n      record_id INTEGER PRIMARY KEY REFERENCES inspection_records(id) ON DELETE CASCADE,\n      evidence_format INTEGER NOT NULL CHECK(evidence_format IN (0,1)),\n      photo_status TEXT NOT NULL CHECK(photo_status IN ('legacy','saved','none','omitted_by_user','omitted_unavailable')),\n      photo_token TEXT UNIQUE CHECK(photo_token IS NULL OR (length(photo_token)=48 AND photo_token NOT GLOB '*[^0-9a-f]*')),\n      source_photo_id TEXT CHECK(source_photo_id IS NULL OR (length(source_photo_id)=48 AND source_photo_id NOT GLOB '*[^0-9a-f]*')),\n      photo_source TEXT CHECK(photo_source IS NULL OR photo_source IN ('camera','gallery')),\n      photo_added_at_utc_ms INTEGER, photo_utc_offset_minutes INTEGER CHECK(photo_utc_offset_minutes IS NULL OR photo_utc_offset_minutes BETWEEN -840 AND 840),\n      mime_type TEXT CHECK(mime_type IS NULL OR mime_type IN ('image/jpeg','image/png','image/webp')),\n      byte_length INTEGER CHECK(byte_length IS NULL OR (byte_length>0 AND byte_length<=20971520)),\n      width INTEGER CHECK(width IS NULL OR width>0), height INTEGER CHECK(height IS NULL OR height>0),\n      comparison_state TEXT NOT NULL DEFAULT 'not_requested' CHECK(comparison_state IN ('not_requested','pending','succeeded','failed','cancelled','interrupted','discarded')),\n      comparison_failure_code TEXT CHECK(comparison_failure_code IS NULL OR comparison_failure_code IN ('NO_PHOTO','NO_KINDS','BUSY','INVALID_INPUT','IMAGE_TOO_LARGE','AUTH_REQUIRED','SESSION_CHANGED','APP_CHECK_FAILED','AI_NOT_CONFIGURED','RATE_LIMITED','MODEL_UNAVAILABLE','USAGE_UNAVAILABLE','BLOCKED','INVALID_AI_RESPONSE','ANALYSIS_TIMEOUT','NETWORK_ERROR','RESULT_SAVE_FAILED','SAVE_FAILED','CANCELLED','INTERRUPTED','DISCARDED','STALE_CONTEXT')),\n      discovery_state TEXT NOT NULL DEFAULT 'not_requested' CHECK(discovery_state IN ('not_applicable','not_requested','pending','ready','applied','failed','cancelled','interrupted','discarded')),\n      discovery_failure_code TEXT CHECK(discovery_failure_code IS NULL OR discovery_failure_code IN ('NO_PHOTO','NO_KINDS','BUSY','INVALID_INPUT','IMAGE_TOO_LARGE','AUTH_REQUIRED','SESSION_CHANGED','APP_CHECK_FAILED','AI_NOT_CONFIGURED','RATE_LIMITED','MODEL_UNAVAILABLE','USAGE_UNAVAILABLE','BLOCKED','INVALID_AI_RESPONSE','ANALYSIS_TIMEOUT','NETWORK_ERROR','RESULT_SAVE_FAILED','SAVE_FAILED','CANCELLED','INTERRUPTED','DISCARDED','STALE_CONTEXT')),\n      catalog_changed INTEGER NOT NULL DEFAULT 0 CHECK(catalog_changed IN (0,1)),\n      CHECK((evidence_format=0 AND photo_status='legacy' AND source_photo_id IS NULL AND comparison_state='not_requested' AND discovery_state='not_requested' AND catalog_changed=0 AND comparison_failure_code IS NULL AND discovery_failure_code IS NULL) OR (evidence_format=1 AND photo_status<>'legacy')),\n      CHECK((photo_status='saved' AND photo_token IS NOT NULL) OR (photo_status<>'saved' AND photo_token IS NULL)),\n      CHECK((source_photo_id IS NULL AND photo_source IS NULL AND photo_added_at_utc_ms IS NULL AND photo_utc_offset_minutes IS NULL AND mime_type IS NULL AND byte_length IS NULL AND width IS NULL AND height IS NULL AND photo_status IN ('legacy','none')) OR\n        (source_photo_id IS NOT NULL AND photo_source IS NOT NULL AND photo_added_at_utc_ms IS NOT NULL AND photo_utc_offset_minutes IS NOT NULL AND mime_type IS NOT NULL AND byte_length IS NOT NULL AND width IS NOT NULL AND height IS NOT NULL AND width*height<=50000000 AND photo_status IN ('saved','omitted_by_user','omitted_unavailable'))))"
  },
  "inspection_record_items": {
    "columns": [
      [
        "record_id",
        "INTEGER",
        1,
        null,
        1
      ],
      [
        "position",
        "INTEGER",
        1,
        null,
        2
      ],
      [
        "source_item_id",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "name",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "quantity",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "memo",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "departure_checked",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "return_checked",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "return_target",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "is_return_only",
        "INTEGER",
        1,
        null,
        0
      ]
    ],
    "foreignKeys": [
      [
        [
          "inspection_records",
          "record_id",
          "id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ]
    ],
    "indexes": [
      {
        "unique": 1,
        "origin": "u",
        "partial": 0,
        "terms": [
          [
            "record_id",
            0,
            "BINARY"
          ],
          [
            "source_item_id",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      },
      {
        "unique": 1,
        "origin": "pk",
        "partial": 0,
        "terms": [
          [
            "record_id",
            0,
            "BINARY"
          ],
          [
            "position",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      }
    ],
    "sql": "CREATE TABLE inspection_record_items (\n      record_id INTEGER NOT NULL REFERENCES inspection_records(id) ON DELETE CASCADE,\n      position INTEGER NOT NULL CHECK(position >= 0),\n      source_item_id INTEGER NOT NULL CHECK(source_item_id > 0),\n      name TEXT NOT NULL CHECK(length(trim(name)) > 0),\n      quantity INTEGER NOT NULL CHECK(typeof(quantity)='integer' AND quantity > 0),\n      memo TEXT NOT NULL,\n      departure_checked INTEGER NOT NULL CHECK(departure_checked IN (0,1)),\n      return_checked INTEGER NOT NULL CHECK(return_checked IN (0,1)),\n      return_target INTEGER NOT NULL CHECK(return_target IN (0,1)),\n      is_return_only INTEGER NOT NULL CHECK(is_return_only IN (0,1)),\n      PRIMARY KEY(record_id,position), UNIQUE(record_id,source_item_id))"
  },
  "inspection_record_open_evidence": {
    "columns": [
      [
        "record_id",
        "INTEGER",
        0,
        null,
        1
      ],
      [
        "attachment_format",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "source_set_id",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "photo_context_key",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "photo_count",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "saved_photo_count",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "set_confirmed_at_utc_ms",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "set_utc_offset_minutes",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "comparison_state",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "comparison_failure_code",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "discovery_state",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "discovery_failure_code",
        "TEXT",
        0,
        null,
        0
      ]
    ],
    "foreignKeys": [
      [
        [
          "inspection_records",
          "record_id",
          "id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ]
    ],
    "indexes": [],
    "sql": "CREATE TABLE inspection_record_open_evidence (\n      record_id INTEGER PRIMARY KEY REFERENCES inspection_records(id) ON DELETE CASCADE,\n      attachment_format INTEGER NOT NULL CHECK(attachment_format=3),\n      source_set_id TEXT NOT NULL,\n      photo_context_key TEXT NOT NULL,\n      photo_count INTEGER NOT NULL CHECK(photo_count BETWEEN 0 AND 3),\n      saved_photo_count INTEGER NOT NULL CHECK(saved_photo_count BETWEEN 0 AND photo_count),\n      set_confirmed_at_utc_ms INTEGER NOT NULL,\n      set_utc_offset_minutes INTEGER NOT NULL CHECK(set_utc_offset_minutes BETWEEN -840 AND 840),\n      comparison_state TEXT NOT NULL, comparison_failure_code TEXT,\n      discovery_state TEXT NOT NULL, discovery_failure_code TEXT)"
  },
  "inspection_record_open_items": {
    "columns": [
      [
        "record_id",
        "INTEGER",
        1,
        null,
        1
      ],
      [
        "source_item_id",
        "INTEGER",
        1,
        null,
        2
      ],
      [
        "result_state",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "result_origin",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "snapshot_json",
        "TEXT",
        1,
        null,
        0
      ]
    ],
    "foreignKeys": [
      [
        [
          "inspection_record_items",
          "record_id",
          "record_id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ],
        [
          "inspection_record_items",
          "source_item_id",
          "source_item_id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ],
      [
        [
          "inspection_record_open_evidence",
          "record_id",
          "record_id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ]
    ],
    "indexes": [
      {
        "unique": 1,
        "origin": "pk",
        "partial": 0,
        "terms": [
          [
            "record_id",
            0,
            "BINARY"
          ],
          [
            "source_item_id",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      }
    ],
    "sql": "CREATE TABLE inspection_record_open_items (\n      record_id INTEGER NOT NULL REFERENCES inspection_record_open_evidence(record_id) ON DELETE CASCADE,\n      source_item_id INTEGER NOT NULL CHECK(source_item_id>0),\n      result_state TEXT NOT NULL CHECK(result_state IN ('result','unmapped','unanalyzed','stale')),\n      result_origin TEXT NOT NULL CHECK(result_origin IN ('legacySingle','legacyBundle','openDiscovery','openComparison','unanalyzed')),\n      snapshot_json TEXT NOT NULL CHECK(length(CAST(snapshot_json AS BLOB))<=32768),\n      PRIMARY KEY(record_id,source_item_id),\n      FOREIGN KEY(record_id,source_item_id) REFERENCES inspection_record_items(record_id,source_item_id) ON DELETE CASCADE)"
  },
  "inspection_record_open_photos": {
    "columns": [
      [
        "record_id",
        "INTEGER",
        1,
        null,
        1
      ],
      [
        "position",
        "INTEGER",
        1,
        null,
        2
      ],
      [
        "slot",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "source_photo_id",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "photo_source",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "photo_added_at_utc_ms",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "photo_utc_offset_minutes",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "mime_type",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "byte_length",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "width",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "height",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "photo_status",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "photo_token",
        "TEXT",
        0,
        null,
        0
      ]
    ],
    "foreignKeys": [
      [
        [
          "inspection_record_open_evidence",
          "record_id",
          "record_id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ]
    ],
    "indexes": [
      {
        "unique": 1,
        "origin": "u",
        "partial": 0,
        "terms": [
          [
            "record_id",
            0,
            "BINARY"
          ],
          [
            "source_photo_id",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      },
      {
        "unique": 1,
        "origin": "pk",
        "partial": 0,
        "terms": [
          [
            "record_id",
            0,
            "BINARY"
          ],
          [
            "position",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      },
      {
        "unique": 1,
        "origin": "u",
        "partial": 0,
        "terms": [
          [
            "photo_token",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      }
    ],
    "sql": "CREATE TABLE inspection_record_open_photos (\n      record_id INTEGER NOT NULL REFERENCES inspection_record_open_evidence(record_id) ON DELETE CASCADE,\n      position INTEGER NOT NULL CHECK(position BETWEEN 0 AND 2),\n      slot TEXT NOT NULL CHECK(slot='P'||(position+1)),\n      source_photo_id TEXT NOT NULL CHECK(length(source_photo_id)=48 AND source_photo_id NOT GLOB '*[^0-9a-f]*'),\n      photo_source TEXT NOT NULL CHECK(photo_source IN ('camera','gallery')),\n      photo_added_at_utc_ms INTEGER NOT NULL,\n      photo_utc_offset_minutes INTEGER NOT NULL CHECK(photo_utc_offset_minutes BETWEEN -840 AND 840),\n      mime_type TEXT NOT NULL CHECK(mime_type IN ('image/jpeg','image/png','image/webp')),\n      byte_length INTEGER NOT NULL CHECK(byte_length>0 AND byte_length<=20971520),\n      width INTEGER NOT NULL CHECK(width>0), height INTEGER NOT NULL CHECK(height>0 AND width*height<=50000000),\n      photo_status TEXT NOT NULL CHECK(photo_status IN ('saved','omitted_by_user','omitted_unavailable')),\n      photo_token TEXT UNIQUE CHECK(photo_token IS NULL OR (length(photo_token)=48 AND photo_token NOT GLOB '*[^0-9a-f]*')),\n      CHECK((photo_status='saved')=(photo_token IS NOT NULL)),\n      PRIMARY KEY(record_id,position),UNIQUE(record_id,source_photo_id))"
  },
  "inspection_records": {
    "columns": [
      [
        "id",
        "INTEGER",
        0,
        null,
        1
      ],
      [
        "owner_id",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "source_trip_id",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "trip_name",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "stage",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "saved_at_utc_ms",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "saved_offset_minutes",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "snapshot_format",
        "INTEGER",
        1,
        "1",
        0
      ],
      [
        "total_item_count",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "target_count",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "completed_count",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "request_key",
        "TEXT",
        1,
        null,
        0
      ]
    ],
    "foreignKeys": [],
    "indexes": [
      {
        "unique": 0,
        "origin": "c",
        "partial": 0,
        "terms": [
          [
            "owner_id",
            0,
            "BINARY"
          ],
          [
            "source_trip_id",
            0,
            "BINARY"
          ],
          [
            "saved_at_utc_ms",
            1,
            "BINARY"
          ],
          [
            "id",
            1,
            "BINARY"
          ]
        ],
        "sql": "CREATE INDEX records_by_trip ON inspection_records(owner_id,source_trip_id,saved_at_utc_ms DESC,id DESC)"
      },
      {
        "unique": 0,
        "origin": "c",
        "partial": 0,
        "terms": [
          [
            "owner_id",
            0,
            "BINARY"
          ],
          [
            "saved_at_utc_ms",
            1,
            "BINARY"
          ],
          [
            "id",
            1,
            "BINARY"
          ]
        ],
        "sql": "CREATE INDEX records_by_owner ON inspection_records(owner_id,saved_at_utc_ms DESC,id DESC)"
      },
      {
        "unique": 1,
        "origin": "u",
        "partial": 0,
        "terms": [
          [
            "owner_id",
            0,
            "BINARY"
          ],
          [
            "request_key",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      }
    ],
    "sql": "CREATE TABLE inspection_records (\n      id INTEGER PRIMARY KEY AUTOINCREMENT,\n      owner_id TEXT NOT NULL CHECK(length(trim(owner_id)) > 0),\n      source_trip_id INTEGER NOT NULL CHECK(source_trip_id > 0),\n      trip_name TEXT NOT NULL CHECK(length(trim(trip_name)) > 0),\n      stage TEXT NOT NULL CHECK(stage IN ('departure','returning')),\n      saved_at_utc_ms INTEGER NOT NULL,\n      saved_offset_minutes INTEGER NOT NULL CHECK(saved_offset_minutes BETWEEN -840 AND 840),\n      snapshot_format INTEGER NOT NULL DEFAULT 1 CHECK(snapshot_format=1),\n      total_item_count INTEGER NOT NULL CHECK(total_item_count >= 0),\n      target_count INTEGER NOT NULL CHECK(target_count > 0 AND target_count <= total_item_count),\n      completed_count INTEGER NOT NULL CHECK(completed_count >= 0 AND completed_count <= target_count),\n      request_key TEXT NOT NULL CHECK(length(trim(request_key)) > 0),\n      UNIQUE(owner_id,request_key))"
  },
  "open_analysis_item_results": {
    "columns": [
      [
        "analysis_id",
        "INTEGER",
        1,
        null,
        1
      ],
      [
        "source_item_id",
        "INTEGER",
        1,
        null,
        2
      ],
      [
        "subject_key",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "comparison_name",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "hint",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "profile_revision",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "context_revision",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "original_verdict",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "user_verdict",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "user_updated_at_utc_ms",
        "INTEGER",
        0,
        null,
        0
      ]
    ],
    "foreignKeys": [
      [
        [
          "open_analysis_subjects",
          "analysis_id",
          "analysis_id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ],
        [
          "open_analysis_subjects",
          "subject_key",
          "subject_key",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ]
    ],
    "indexes": [
      {
        "unique": 1,
        "origin": "pk",
        "partial": 0,
        "terms": [
          [
            "analysis_id",
            0,
            "BINARY"
          ],
          [
            "source_item_id",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      }
    ],
    "sql": "CREATE TABLE open_analysis_item_results (\n      analysis_id INTEGER NOT NULL,source_item_id INTEGER NOT NULL,subject_key TEXT NOT NULL,\n      comparison_name TEXT NOT NULL,hint TEXT NOT NULL,profile_revision INTEGER NOT NULL,context_revision INTEGER NOT NULL,\n      original_verdict TEXT NOT NULL CHECK(original_verdict IN ('seen','not_seen','uncertain')),user_verdict TEXT CHECK(user_verdict IS NULL OR user_verdict IN ('seen','not_seen','uncertain')),user_updated_at_utc_ms INTEGER,\n      PRIMARY KEY(analysis_id,source_item_id),FOREIGN KEY(analysis_id,subject_key) REFERENCES open_analysis_subjects(analysis_id,subject_key) ON DELETE CASCADE)"
  },
  "open_analysis_runs": {
    "columns": [
      [
        "id",
        "INTEGER",
        0,
        null,
        1
      ],
      [
        "owner_id",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "trip_id",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "stage",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "purpose",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "request_id",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "input_key",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "photo_context_key",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "full_context_key",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "snapshot_json",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "configured_model",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "prompt_version",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "schema_version",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "aggregation_version",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "state",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "requested_at_utc_ms",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "completed_at_utc_ms",
        "INTEGER",
        0,
        null,
        0
      ],
      [
        "failure_code",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "model_version",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "response_id",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "apply_payload_key",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "applied_at_utc_ms",
        "INTEGER",
        0,
        null,
        0
      ]
    ],
    "foreignKeys": [
      [
        [
          "trips",
          "trip_id",
          "id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ]
    ],
    "indexes": [
      {
        "unique": 0,
        "origin": "c",
        "partial": 0,
        "terms": [
          [
            "owner_id",
            0,
            "BINARY"
          ],
          [
            "trip_id",
            0,
            "BINARY"
          ],
          [
            "stage",
            0,
            "BINARY"
          ],
          [
            "id",
            1,
            "BINARY"
          ]
        ],
        "sql": "CREATE INDEX open_runs_by_context ON open_analysis_runs(owner_id,trip_id,stage,id DESC)"
      },
      {
        "unique": 1,
        "origin": "u",
        "partial": 0,
        "terms": [
          [
            "owner_id",
            0,
            "BINARY"
          ],
          [
            "request_id",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      }
    ],
    "sql": "CREATE TABLE open_analysis_runs (\n      id INTEGER PRIMARY KEY AUTOINCREMENT,owner_id TEXT NOT NULL,trip_id INTEGER NOT NULL REFERENCES trips(id) ON DELETE CASCADE,\n      stage TEXT NOT NULL CHECK(stage IN ('departure','returning')),purpose TEXT NOT NULL CHECK(purpose IN ('comparison','discovery')),\n      request_id TEXT NOT NULL,input_key TEXT NOT NULL,photo_context_key TEXT NOT NULL,full_context_key TEXT NOT NULL,snapshot_json TEXT NOT NULL,\n      configured_model TEXT NOT NULL,prompt_version TEXT NOT NULL,schema_version INTEGER NOT NULL CHECK(schema_version=3),aggregation_version TEXT NOT NULL,\n      state TEXT NOT NULL CHECK(state IN ('pending','succeeded','failed','cancelled','interrupted','discarded')),requested_at_utc_ms INTEGER NOT NULL,completed_at_utc_ms INTEGER,\n      failure_code TEXT,model_version TEXT,response_id TEXT,apply_payload_key TEXT,applied_at_utc_ms INTEGER,UNIQUE(owner_id,request_id))"
  },
  "open_analysis_subjects": {
    "columns": [
      [
        "analysis_id",
        "INTEGER",
        1,
        null,
        1
      ],
      [
        "subject_key",
        "TEXT",
        1,
        null,
        2
      ],
      [
        "source_item_id",
        "INTEGER",
        0,
        null,
        0
      ],
      [
        "comparison_name",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "hint",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "profile_revision",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "context_revision",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "indistinguishable",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "suggested_category",
        "TEXT",
        0,
        null,
        0
      ]
    ],
    "foreignKeys": [
      [
        [
          "open_analysis_runs",
          "analysis_id",
          "id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ]
    ],
    "indexes": [
      {
        "unique": 1,
        "origin": "pk",
        "partial": 0,
        "terms": [
          [
            "analysis_id",
            0,
            "BINARY"
          ],
          [
            "subject_key",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      }
    ],
    "sql": "CREATE TABLE open_analysis_subjects (\n      analysis_id INTEGER NOT NULL REFERENCES open_analysis_runs(id) ON DELETE CASCADE,subject_key TEXT NOT NULL,source_item_id INTEGER,\n      comparison_name TEXT NOT NULL,hint TEXT NOT NULL,profile_revision INTEGER NOT NULL,context_revision INTEGER NOT NULL,\n      indistinguishable INTEGER NOT NULL CHECK(indistinguishable IN (0,1)),PRIMARY KEY(analysis_id,subject_key), suggested_category TEXT CHECK(suggested_category IS NULL OR suggested_category IN ('unclassified','documents','clothing','toiletries','electronics','other')))"
  },
  "open_item_profiles": {
    "columns": [
      [
        "item_id",
        "INTEGER",
        0,
        null,
        1
      ],
      [
        "owner_id",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "trip_id",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "comparison_name",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "hint",
        "TEXT",
        1,
        "''",
        0
      ],
      [
        "profile_revision",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "departure_context_revision",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "return_context_revision",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "source",
        "TEXT",
        1,
        null,
        0
      ]
    ],
    "foreignKeys": [
      [
        [
          "trips",
          "trip_id",
          "id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ],
      [
        [
          "packing_items",
          "item_id",
          "id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ]
    ],
    "indexes": [
      {
        "unique": 0,
        "origin": "c",
        "partial": 0,
        "terms": [
          [
            "owner_id",
            0,
            "BINARY"
          ],
          [
            "trip_id",
            0,
            "BINARY"
          ],
          [
            "item_id",
            0,
            "BINARY"
          ]
        ],
        "sql": "CREATE INDEX open_profiles_by_trip ON open_item_profiles(owner_id,trip_id,item_id)"
      }
    ],
    "sql": "CREATE TABLE open_item_profiles (\n      item_id INTEGER PRIMARY KEY REFERENCES packing_items(id) ON DELETE CASCADE,\n      owner_id TEXT NOT NULL,trip_id INTEGER NOT NULL REFERENCES trips(id) ON DELETE CASCADE,\n      comparison_name TEXT NOT NULL CHECK(length(trim(comparison_name))>0 AND length(comparison_name)<=80),\n      hint TEXT NOT NULL DEFAULT '' CHECK(length(hint)<=160),profile_revision INTEGER NOT NULL CHECK(profile_revision>0),\n      departure_context_revision INTEGER NOT NULL CHECK(departure_context_revision>0),return_context_revision INTEGER NOT NULL CHECK(return_context_revision>0),source TEXT NOT NULL)"
  },
  "open_photo_findings": {
    "columns": [
      [
        "analysis_id",
        "INTEGER",
        1,
        null,
        1
      ],
      [
        "subject_key",
        "TEXT",
        1,
        null,
        2
      ],
      [
        "slot",
        "TEXT",
        1,
        null,
        3
      ],
      [
        "photo_id",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "original_verdict",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "original_reason",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "bounding_box",
        "TEXT",
        0,
        null,
        0
      ]
    ],
    "foreignKeys": [
      [
        [
          "open_analysis_subjects",
          "analysis_id",
          "analysis_id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ],
        [
          "open_analysis_subjects",
          "subject_key",
          "subject_key",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ]
    ],
    "indexes": [
      {
        "unique": 1,
        "origin": "pk",
        "partial": 0,
        "terms": [
          [
            "analysis_id",
            0,
            "BINARY"
          ],
          [
            "subject_key",
            0,
            "BINARY"
          ],
          [
            "slot",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      }
    ],
    "sql": "CREATE TABLE open_photo_findings (\n      analysis_id INTEGER NOT NULL,subject_key TEXT NOT NULL,slot TEXT NOT NULL CHECK(slot IN ('P1','P2','P3')),photo_id TEXT NOT NULL,\n      original_verdict TEXT NOT NULL CHECK(original_verdict IN ('seen','not_seen','uncertain')),original_reason TEXT NOT NULL CHECK(length(trim(original_reason))>0 AND length(original_reason)<=120),\n      PRIMARY KEY(analysis_id,subject_key,slot),FOREIGN KEY(analysis_id,subject_key) REFERENCES open_analysis_subjects(analysis_id,subject_key) ON DELETE CASCADE, bounding_box TEXT CHECK(bounding_box IS NULL OR length(bounding_box)<=256))"
  },
  "packing_item_ai_types": {
    "columns": [
      [
        "item_id",
        "INTEGER",
        0,
        null,
        1
      ],
      [
        "owner_id",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "trip_id",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "type_key",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "mapping_revision",
        "INTEGER",
        1,
        null,
        0
      ]
    ],
    "foreignKeys": [
      [
        [
          "trips",
          "trip_id",
          "id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ],
      [
        [
          "packing_items",
          "item_id",
          "id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ]
    ],
    "indexes": [
      {
        "unique": 0,
        "origin": "c",
        "partial": 0,
        "terms": [
          [
            "trip_id",
            0,
            "BINARY"
          ],
          [
            "owner_id",
            0,
            "BINARY"
          ]
        ],
        "sql": "CREATE INDEX ai_types_by_trip ON packing_item_ai_types(trip_id,owner_id)"
      }
    ],
    "sql": "CREATE TABLE packing_item_ai_types (\n      item_id INTEGER PRIMARY KEY REFERENCES packing_items(id) ON DELETE CASCADE,\n      owner_id TEXT NOT NULL CHECK(length(trim(owner_id))>0),\n      trip_id INTEGER NOT NULL REFERENCES trips(id) ON DELETE CASCADE,\n      type_key TEXT CHECK(type_key IS NULL OR type_key IN ('towel','toothbrush','water_bottle','folding_umbrella','charger','power_bank')),\n      mapping_revision INTEGER NOT NULL CHECK(mapping_revision>0))"
  },
  "packing_items": {
    "columns": [
      [
        "id",
        "INTEGER",
        0,
        null,
        1
      ],
      [
        "trip_id",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "name",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "quantity",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "memo",
        "TEXT",
        1,
        "''",
        0
      ],
      [
        "departure_checked",
        "INTEGER",
        1,
        "0",
        0
      ],
      [
        "return_checked",
        "INTEGER",
        1,
        "0",
        0
      ],
      [
        "return_target",
        "INTEGER",
        1,
        "1",
        0
      ],
      [
        "is_return_only",
        "INTEGER",
        1,
        "0",
        0
      ],
      [
        "is_important",
        "INTEGER",
        1,
        "0",
        0
      ],
      [
        "category",
        "TEXT",
        1,
        "'unclassified'",
        0
      ]
    ],
    "foreignKeys": [
      [
        [
          "trips",
          "trip_id",
          "id",
          "NO ACTION",
          "RESTRICT",
          "NONE"
        ]
      ]
    ],
    "indexes": [
      {
        "unique": 0,
        "origin": "c",
        "partial": 0,
        "terms": [
          [
            "trip_id",
            0,
            "BINARY"
          ],
          [
            "id",
            0,
            "BINARY"
          ]
        ],
        "sql": "CREATE INDEX items_by_trip ON packing_items(trip_id, id)"
      }
    ],
    "sql": "CREATE TABLE packing_items (id INTEGER PRIMARY KEY AUTOINCREMENT, trip_id INTEGER NOT NULL REFERENCES trips(id) ON DELETE RESTRICT, name TEXT NOT NULL CHECK(length(trim(name)) > 0), quantity INTEGER NOT NULL CHECK(typeof(quantity) = 'integer' AND quantity > 0), memo TEXT NOT NULL DEFAULT '', departure_checked INTEGER NOT NULL DEFAULT 0 CHECK(departure_checked IN (0, 1)), return_checked INTEGER NOT NULL DEFAULT 0 CHECK(return_checked IN (0, 1)), return_target INTEGER NOT NULL DEFAULT 1 CHECK(return_target IN (0, 1)), is_return_only INTEGER NOT NULL DEFAULT 0 CHECK(is_return_only IN (0, 1)), is_important INTEGER NOT NULL DEFAULT 0 CHECK(is_important IN (0, 1)), category TEXT NOT NULL DEFAULT 'unclassified' CHECK(category IN ('unclassified','documents','clothing','toiletries','electronics','other')))"
  },
  "pending_photo_request": {
    "columns": [
      [
        "singleton_id",
        "INTEGER",
        0,
        null,
        1
      ],
      [
        "request_token",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "owner_id",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "trip_id",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "stage",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "source",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "expected_photo_id",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "started_at_utc_ms",
        "INTEGER",
        1,
        null,
        0
      ]
    ],
    "foreignKeys": [
      [
        [
          "trips",
          "trip_id",
          "id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ]
    ],
    "indexes": [
      {
        "unique": 1,
        "origin": "u",
        "partial": 0,
        "terms": [
          [
            "request_token",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      }
    ],
    "sql": "CREATE TABLE pending_photo_request (\n      singleton_id INTEGER PRIMARY KEY CHECK(singleton_id=1),\n      request_token TEXT NOT NULL UNIQUE CHECK(length(request_token)=48 AND request_token NOT GLOB '*[^0-9a-f]*'),\n      owner_id TEXT NOT NULL CHECK(length(trim(owner_id)) > 0),\n      trip_id INTEGER NOT NULL REFERENCES trips(id) ON DELETE CASCADE,\n      stage TEXT NOT NULL CHECK(stage IN ('departure','returning')),\n      source TEXT NOT NULL CHECK(source IN ('camera','gallery')),\n      expected_photo_id TEXT CHECK(expected_photo_id IS NULL OR (length(expected_photo_id)=48 AND expected_photo_id NOT GLOB '*[^0-9a-f]*')),\n      started_at_utc_ms INTEGER NOT NULL)"
  },
  "pending_photo_set_request": {
    "columns": [
      [
        "singleton_id",
        "INTEGER",
        0,
        null,
        1
      ],
      [
        "edit_key",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "owner_id",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "trip_id",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "stage",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "expected_snapshot_json",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "manifest_json",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "state",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "launch_token",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "started_at_utc_ms",
        "INTEGER",
        1,
        null,
        0
      ]
    ],
    "foreignKeys": [
      [
        [
          "trips",
          "trip_id",
          "id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ]
    ],
    "indexes": [],
    "sql": "CREATE TABLE pending_photo_set_request (\n      singleton_id INTEGER PRIMARY KEY CHECK(singleton_id=1),\n      edit_key TEXT NOT NULL CHECK(length(edit_key)=48 AND edit_key NOT GLOB '*[^0-9a-f]*'),\n      owner_id TEXT NOT NULL CHECK(length(trim(owner_id))>0), trip_id INTEGER NOT NULL REFERENCES trips(id) ON DELETE CASCADE,\n      stage TEXT NOT NULL CHECK(stage IN ('departure','returning')),\n      expected_snapshot_json TEXT NOT NULL, manifest_json TEXT NOT NULL,\n      state TEXT NOT NULL CHECK(state IN ('editing','awaitingPicker','ready')),\n      launch_token TEXT CHECK(launch_token IS NULL OR (length(launch_token)=48 AND launch_token NOT GLOB '*[^0-9a-f]*')),\n      started_at_utc_ms INTEGER NOT NULL,\n      CHECK((state='awaitingPicker' AND launch_token IS NOT NULL) OR state<>'awaitingPicker'))"
  },
  "photo_set_members": {
    "columns": [
      [
        "set_id",
        "TEXT",
        1,
        null,
        1
      ],
      [
        "position",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "slot",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "photo_id",
        "TEXT",
        1,
        null,
        2
      ],
      [
        "source",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "added_at_utc_ms",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "utc_offset_minutes",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "mime_type",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "byte_length",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "width",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "height",
        "INTEGER",
        1,
        null,
        0
      ]
    ],
    "foreignKeys": [
      [
        [
          "photo_sets",
          "set_id",
          "set_id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ]
    ],
    "indexes": [
      {
        "unique": 1,
        "origin": "u",
        "partial": 0,
        "terms": [
          [
            "set_id",
            0,
            "BINARY"
          ],
          [
            "position",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      },
      {
        "unique": 1,
        "origin": "pk",
        "partial": 0,
        "terms": [
          [
            "set_id",
            0,
            "BINARY"
          ],
          [
            "photo_id",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      }
    ],
    "sql": "CREATE TABLE photo_set_members (\n      set_id TEXT NOT NULL REFERENCES photo_sets(set_id) ON DELETE CASCADE,\n      position INTEGER NOT NULL CHECK(position BETWEEN 0 AND 2),\n      slot TEXT NOT NULL CHECK(slot IN ('P1','P2','P3')),\n      photo_id TEXT NOT NULL CHECK(length(photo_id)=48 AND photo_id NOT GLOB '*[^0-9a-f]*'),\n      source TEXT NOT NULL CHECK(source IN ('camera','gallery')),\n      added_at_utc_ms INTEGER NOT NULL, utc_offset_minutes INTEGER NOT NULL CHECK(utc_offset_minutes BETWEEN -840 AND 840),\n      mime_type TEXT NOT NULL CHECK(mime_type IN ('image/jpeg','image/png','image/webp')),\n      byte_length INTEGER NOT NULL CHECK(byte_length>0 AND byte_length<=20971520),\n      width INTEGER NOT NULL CHECK(width>0), height INTEGER NOT NULL CHECK(height>0 AND width*height<=50000000),\n      CHECK(slot='P'||(position+1)),PRIMARY KEY(set_id,photo_id),UNIQUE(set_id,position))"
  },
  "photo_sets": {
    "columns": [
      [
        "set_id",
        "TEXT",
        1,
        null,
        1
      ],
      [
        "owner_id",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "trip_id",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "stage",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "is_current",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "is_noop",
        "INTEGER",
        1,
        "0",
        0
      ],
      [
        "confirmed_at_utc_ms",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "utc_offset_minutes",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "member_count",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "edit_key",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "edit_payload_key",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "result_snapshot_json",
        "TEXT",
        1,
        null,
        0
      ]
    ],
    "foreignKeys": [
      [
        [
          "trips",
          "trip_id",
          "id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ]
    ],
    "indexes": [
      {
        "unique": 1,
        "origin": "c",
        "partial": 1,
        "terms": [
          [
            "owner_id",
            0,
            "BINARY"
          ],
          [
            "trip_id",
            0,
            "BINARY"
          ],
          [
            "stage",
            0,
            "BINARY"
          ]
        ],
        "sql": "CREATE UNIQUE INDEX current_photo_set_by_stage ON photo_sets(owner_id,trip_id,stage) WHERE is_current=1"
      },
      {
        "unique": 1,
        "origin": "u",
        "partial": 0,
        "terms": [
          [
            "owner_id",
            0,
            "BINARY"
          ],
          [
            "edit_key",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      },
      {
        "unique": 1,
        "origin": "pk",
        "partial": 0,
        "terms": [
          [
            "set_id",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      }
    ],
    "sql": "CREATE TABLE photo_sets (\n      set_id TEXT PRIMARY KEY NOT NULL CHECK(length(set_id)=48 AND set_id NOT GLOB '*[^0-9a-f]*'),\n      owner_id TEXT NOT NULL CHECK(length(trim(owner_id))>0),\n      trip_id INTEGER NOT NULL REFERENCES trips(id) ON DELETE CASCADE,\n      stage TEXT NOT NULL CHECK(stage IN ('departure','returning')),\n      is_current INTEGER NOT NULL CHECK(is_current IN (0,1)),\n      is_noop INTEGER NOT NULL DEFAULT 0 CHECK(is_noop IN (0,1)),\n      confirmed_at_utc_ms INTEGER NOT NULL, utc_offset_minutes INTEGER NOT NULL CHECK(utc_offset_minutes BETWEEN -840 AND 840),\n      member_count INTEGER NOT NULL CHECK(member_count BETWEEN 0 AND 3),\n      edit_key TEXT NOT NULL, edit_payload_key TEXT NOT NULL, result_snapshot_json TEXT NOT NULL,\n      CHECK(is_noop=0 OR is_current=0), UNIQUE(owner_id,edit_key))"
  },
  "stage_photos": {
    "columns": [
      [
        "photo_id",
        "TEXT",
        1,
        null,
        1
      ],
      [
        "owner_id",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "trip_id",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "stage",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "source",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "added_at_utc_ms",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "utc_offset_minutes",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "mime_type",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "byte_length",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "width",
        "INTEGER",
        1,
        null,
        0
      ],
      [
        "height",
        "INTEGER",
        1,
        null,
        0
      ]
    ],
    "foreignKeys": [
      [
        [
          "trips",
          "trip_id",
          "id",
          "NO ACTION",
          "CASCADE",
          "NONE"
        ]
      ]
    ],
    "indexes": [
      {
        "unique": 0,
        "origin": "c",
        "partial": 0,
        "terms": [
          [
            "trip_id",
            0,
            "BINARY"
          ]
        ],
        "sql": "CREATE INDEX photos_by_trip ON stage_photos(trip_id)"
      },
      {
        "unique": 1,
        "origin": "u",
        "partial": 0,
        "terms": [
          [
            "owner_id",
            0,
            "BINARY"
          ],
          [
            "trip_id",
            0,
            "BINARY"
          ],
          [
            "stage",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      },
      {
        "unique": 1,
        "origin": "pk",
        "partial": 0,
        "terms": [
          [
            "photo_id",
            0,
            "BINARY"
          ]
        ],
        "sql": null
      }
    ],
    "sql": "CREATE TABLE stage_photos (\n      photo_id TEXT PRIMARY KEY NOT NULL CHECK(length(photo_id)=48 AND photo_id NOT GLOB '*[^0-9a-f]*'),\n      owner_id TEXT NOT NULL CHECK(length(trim(owner_id)) > 0),\n      trip_id INTEGER NOT NULL REFERENCES trips(id) ON DELETE CASCADE,\n      stage TEXT NOT NULL CHECK(stage IN ('departure','returning')),\n      source TEXT NOT NULL CHECK(source IN ('camera','gallery')),\n      added_at_utc_ms INTEGER NOT NULL,\n      utc_offset_minutes INTEGER NOT NULL CHECK(utc_offset_minutes BETWEEN -840 AND 840),\n      mime_type TEXT NOT NULL CHECK(mime_type IN ('image/jpeg','image/png','image/webp')),\n      byte_length INTEGER NOT NULL CHECK(byte_length > 0 AND byte_length <= 20971520),\n      width INTEGER NOT NULL CHECK(width > 0),\n      height INTEGER NOT NULL CHECK(height > 0 AND width * height <= 50000000),\n      UNIQUE(owner_id,trip_id,stage))"
  },
  "trips": {
    "columns": [
      [
        "id",
        "INTEGER",
        0,
        null,
        1
      ],
      [
        "owner_id",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "name",
        "TEXT",
        1,
        null,
        0
      ],
      [
        "destination",
        "TEXT",
        1,
        "''",
        0
      ],
      [
        "start_date",
        "TEXT",
        0,
        null,
        0
      ],
      [
        "end_date",
        "TEXT",
        0,
        null,
        0
      ],
      ["weather_selection","TEXT",0,null,0]
    ],
    "foreignKeys": [],
    "indexes": [
      {
        "unique": 0,
        "origin": "c",
        "partial": 0,
        "terms": [
          [
            "owner_id",
            0,
            "BINARY"
          ],
          [
            "id",
            0,
            "BINARY"
          ]
        ],
        "sql": "CREATE INDEX trips_by_owner ON trips(owner_id, id)"
      }
    ],
    "sql": "CREATE TABLE trips (id INTEGER PRIMARY KEY AUTOINCREMENT, owner_id TEXT NOT NULL CHECK(length(trim(owner_id)) > 0), name TEXT NOT NULL CHECK(length(trim(name)) > 0), destination TEXT NOT NULL DEFAULT '' CHECK(destination=trim(destination)), start_date TEXT CHECK(start_date IS NULL OR start_date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'), end_date TEXT CHECK((start_date IS NULL AND end_date IS NULL) OR (start_date IS NOT NULL AND end_date IS NOT NULL AND end_date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]' AND end_date>=start_date)), weather_selection TEXT)"
  }
}''';
final _storageSchemaContract =
    jsonDecode(_storageSchemaContractJson) as Map<String, dynamic>;
