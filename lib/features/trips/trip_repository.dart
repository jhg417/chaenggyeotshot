import 'dart:convert';
import 'dart:io';

import '../travel_tools/travel_weather_service.dart';
import '../travel_assistant/travel_assistant_gateway.dart';
import '../travel_assistant/travel_chat_store.dart';
import '../storage/storage_failure.dart';
import '../storage/storage_health.dart';
import '../storage/storage_marker.dart';

import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import 'dart:typed_data';

import 'trip_cover_data.dart';
import 'trip_models.dart';
import 'trip_import_models.dart';
import 'trip_import_repository.dart';
import 'return_review_models.dart';
import '../records/inspection_record.dart';
import '../records/record_evidence_models.dart';
import '../records/record_evidence_repository.dart';
import '../photos/photo_models.dart';
import '../photos/photo_repository.dart';
import '../analysis/analysis_models.dart';
import '../analysis/analysis_repository.dart';
import '../analysis/discovery_models.dart';
import '../analysis/discovery_repository.dart';
import '../bundles/bundle_models.dart';
import '../bundles/bundle_repository.dart';
import '../open_items/open_models.dart';
import '../open_items/open_repository.dart';

part '../storage/storage_database.dart';
part '../storage/storage_schema_contract.dart';
part '../records/inspection_record_store.dart';
part '../records/record_evidence_store.dart';
part '../photos/photo_store.dart';
part '../analysis/analysis_store.dart';
part '../analysis/discovery_store.dart';
part 'return_review_store.dart';
part 'trip_import_store.dart';
part '../bundles/bundle_store.dart';
part '../bundles/bundle_record_store.dart';
part '../open_items/open_store.dart';
part '../open_items/open_record_store.dart';

class RegistrationException implements Exception {
  const RegistrationException(this.message);
  final String message;
}

class TripAccessException implements Exception {
  const TripAccessException();
}

abstract interface class TripRepository {
  Future<PackingItem> setImportant(
    String ownerId,
    int tripId,
    int itemId,
    bool important, {
    required bool Function() isCurrent,
  });
  Future<List<Trip>> listTrips(String ownerId);
  Future<Trip> createTrip(String ownerId, String name);
  Future<List<PackingItem>> listItems(String ownerId, int tripId);
  Future<PackingItem> addItem(
    String ownerId,
    int tripId,
    String name,
    int quantity,
    String memo,
  );
  Future<Trip> updateTrip(String ownerId, int tripId, String name);
  Future<void> deleteTrip(String ownerId, int tripId);
  Future<PackingItem> updateItem(
    String ownerId,
    int tripId,
    int itemId,
    String name,
    int quantity,
    String memo,
  );
  Future<void> deleteItem(String ownerId, int tripId, int itemId);
  Future<PackingItem> setDepartureChecked(
    String ownerId,
    int tripId,
    int itemId,
    bool checked,
  );
  Future<PackingItem> addReturnItem(
    String ownerId,
    int tripId,
    String name,
    int quantity,
    String memo,
  );
  Future<PackingItem> setReturnChecked(
    String ownerId,
    int tripId,
    int itemId,
    bool checked,
  );
  Future<PackingItem> setReturnTarget(
    String ownerId,
    int tripId,
    int itemId,
    bool target,
  );
  Future<InspectionRecordDetail> saveInspectionRecord(
    String ownerId,
    int tripId,
    ChecklistStage stage,
    String requestKey,
  );
  Future<RecordPage> listInspectionRecords(
    String ownerId, {
    int? tripId,
    ChecklistStage? stage,
    RecordCursor? cursor,
    int limit = 30,
  });
  Future<InspectionRecordDetail> getInspectionRecord(
    String ownerId,
    int recordId,
  );
  Future<void> deleteInspectionRecord(String ownerId, int recordId);
}

abstract interface class ChecklistCopyRepository {
  Future<Trip> createChecklistCopy(
    String ownerId, {
    required String name,
    required List<({String name, int quantity})> items,
    required String requestKey,
    required bool Function() isCurrent,
  });
}

abstract interface class TripPlanningRepository {
  Future<Trip> createPlannedTrip(
    String ownerId,
    String name,
    TripPlan plan, {
    bool Function()? isCurrent,
  });
  Future<Trip> updatePlannedTrip(
    String ownerId,
    int tripId,
    String name,
    TripPlan plan, {
    bool Function()? isCurrent,
  });
}

abstract interface class PackingCategoryRepository {
  Future<PackingItem> addCategorizedItem(
    String ownerId,
    int tripId,
    String name,
    int quantity,
    String memo,
    PackingCategory category, {
    required bool returnOnly,
    bool Function()? isCurrent,
  });
  Future<PackingItem> updateCategorizedItem(
    String ownerId,
    int tripId,
    int itemId,
    String name,
    int quantity,
    String memo,
    PackingCategory category, {
    bool Function()? isCurrent,
  });
}

class SqliteTripRepository
    implements
        TripRepository,
        TripPlanningRepository,
        TravelChatStore,
        PackingCategoryRepository,
        TripImportRepository,
        ChecklistCopyRepository,
        PhotoRepository,
        AnalysisRepository,
        DepartureDiscoveryRepository,
        ReturnCheckReviewRepository,
        RecordEvidenceRepository,
        BundleRecordEvidenceRepository,
        BundleRepository,
        OpenRepository {
  SqliteTripRepository._(this._database, this.storageHealth);
  final StorageHealth storageHealth;
  static bool _isBenign(Object e) =>
      e is DiscoveryConflict ||
      e is ReturnReviewStaleException ||
      e is RegistrationException ||
      e is TripAccessException ||
      e is PhotoFailure ||
      e is RecordEvidenceChanged ||
      e is RecordEvidenceSessionChanged ||
      e is AnalysisFailure;
  bool _closing = false;
  final Set<Future<void>> _tasks = {};
  Future<T> _run<T>(
    Future<T> Function() work, {
    bool write = false,
    bool Function(Object)? isBenign,
  }) {
    if (_closing) {
      return Future<T>.error(const TripAccessException());
    }
    Future<T> checked() async {
      try {
        final value = await work();
        if (value is InspectionRecordDetail &&
                (value.evidenceError || value.summary.evidenceError) ||
            value is RecordPage &&
                value.records.any((record) => record.evidenceError)) {
          await storageHealth.reportFailure(
            const StorageFailure(StorageFailureCause.incompatibleData),
          );
        }
        return value;
      } catch (e) {
        if (!write &&
            (e is PhotoFailure ||
                e is AnalysisFailure &&
                    (e.code == 'INVALID_AI_RESPONSE' ||
                        e.code == 'INVALID_INPUT'))) {
          throw const StorageFailure(StorageFailureCause.incompatibleData);
        }
        rethrow;
      }
    }

    final result = storageHealth.run(checked, write: write, isBenign: isBenign);
    late Future<void> completed;
    completed = result
        .then<void>((_) {}, onError: (Object _, StackTrace _) {})
        .whenComplete(() {
          _tasks.remove(completed);
        });
    _tasks.add(completed);
    return result;
  }

  final Database _database;

  @override
  Future<List<TravelChatTurn>> loadChat(String ownerId, int tripId) => _run(
    () => _database.transaction((txn) async {
      await _checkTrip(txn, ownerId, tripId);
      final rows = await txn.query(
        'travel_chat_turns',
        where: 'trip_id=?',
        whereArgs: [tripId],
        orderBy: 'sequence',
      );
      return rows.map(_chatTurn).toList(growable: false);
    }),
    isBenign: _isBenign,
  );

  static TravelChatTurn _chatTurn(Map<String, Object?> row) =>
      _decodeStored(() {
        final id = row['request_id'] as String;
        final question = row['question'] as String;
        _validateChat(id, question);
        return TravelChatTurn(
          id: id,
          question: question,
          advice: TravelAssistantAdvice.parse(row['advice_json'] as String),
        );
      });

  static void _validateChat(String id, String question) {
    if (id.trim().isEmpty ||
        question.trim().isEmpty ||
        question.runes.length > 320) {
      throw const RegistrationException('대화 내용을 확인해 주세요.');
    }
  }

  @override
  Future<void> saveChat(
    String ownerId,
    int tripId,
    TravelChatTurn turn,
    bool Function() isCurrent,
  ) => _run(
    () => _database.transaction((txn) async {
      storageHealth.ensureAvailable();
      _requireCurrent(isCurrent);
      await _checkTrip(txn, ownerId, tripId);
      _validateChat(turn.id, turn.question);
      final advice = jsonEncode(turn.advice.toJson());
      TravelAssistantAdvice.parse(advice);
      final prior = await txn.query(
        'travel_chat_turns',
        where: 'trip_id=? AND request_id=?',
        whereArgs: [tripId, turn.id],
      );
      if (prior.isEmpty) {
        await txn.insert('travel_chat_turns', {
          'trip_id': tripId,
          'request_id': turn.id,
          'question': turn.question,
          'advice_json': advice,
        });
      } else if (prior.single['question'] != turn.question ||
          prior.single['advice_json'] != advice) {
        throw const RegistrationException('이 요청에는 이미 다른 대화가 저장되어 있어요.');
      }
      storageHealth.ensureAvailable();
      _requireCurrent(isCurrent);
    }),
    write: true,
    isBenign: _isBenign,
  );

  late final _tripImports = _TripImportStore(_database);
  @override
  Future<Trip> createChecklistCopy(
    String ownerId, {
    required String name,
    required List<({String name, int quantity})> items,
    required String requestKey,
    required bool Function() isCurrent,
  }) {
    final snapshot = List<({String name, int quantity})>.unmodifiable(items);
    return _run(
      () => _tripImports.saveChecklistCopy(
        ownerId,
        name,
        snapshot,
        requestKey,
        () {
          storageHealth.ensureAvailable();
          _requireCurrent(isCurrent);
        },
      ),
      write: true,
      isBenign: _isBenign,
    );
  }

  @override
  Future<TripImportSource> prepareTripImport(String ownerId, int tripId) =>
      _run(() => _tripImports.prepare(ownerId, tripId), isBenign: _isBenign);
  @override
  Future<TripImportReceipt?> findTripImport(
    TripImportRequest request, {
    required bool Function() isCurrent,
  }) => _run(() => _tripImports.find(request, isCurrent), isBenign: _isBenign);
  @override
  Future<TripImportReceipt> createTripFromImport(
    TripImportRequest request, {
    required bool Function() isCurrent,
  }) => _run(
    () => _tripImports.save(request, isCurrent),
    write: true,
    isBenign: _isBenign,
  );

  late final _open = _OpenStore(_database);
  @override
  Future<List<OpenProfile>> getOpenProfiles(
    String ownerId,
    int tripId,
    ChecklistStage stage,
  ) => _run(
    () async => _open.profiles(ownerId, tripId, stage),
    write: false,
    isBenign: _isBenign,
  );
  @override
  Future<OpenProfile> saveOpenProfile(
    String ownerId,
    int tripId,
    int itemId,
    String comparisonName, {
    String hint = '',
    bool Function()? isCurrent,
  }) => _run(
    () async => _open.saveProfile(
      ownerId,
      tripId,
      itemId,
      comparisonName,
      hint,
      isCurrent ?? () => true,
    ),
    write: true,
    isBenign: _isBenign,
  );
  @override
  Future<OpenRequest> beginOpenAnalysis(
    String ownerId,
    int tripId,
    ChecklistStage stage,
    String requestId,
    BundlePurpose purpose, {
    List<int>? itemIds,
    List<OpenProfile>? expectedProfiles,
    String? expectedPhotoContextKey,
  }) {
    final frozenItemIds = itemIds == null
        ? null
        : List<int>.unmodifiable(itemIds);
    final frozenProfiles = expectedProfiles == null
        ? null
        : List<OpenProfile>.unmodifiable(expectedProfiles);
    return _run(
      () async => _open.begin(
        ownerId,
        tripId,
        stage,
        requestId,
        purpose,
        frozenItemIds,
        frozenProfiles,
        expectedPhotoContextKey,
      ),
      write: true,
      isBenign: _isBenign,
    );
  }

  @override
  Future<void> publishOpenAnalysis(
    OpenRequest request,
    OpenAnalysisResponse response, {
    required bool Function() isCurrent,
  }) => _run(
    () async => _open.publish(request, response, isCurrent),
    write: true,
    isBenign: _isBenign,
  );
  @override
  Future<void> finishOpenAnalysis(
    String ownerId,
    String requestId,
    AnalysisRunState state, {
    String? failureCode,
  }) => _run(
    () async => _open.finish(ownerId, requestId, state, failureCode),
    write: true,
    isBenign: _isBenign,
  );
  @override
  Future<void> interruptOpenAnalyses(String ownerId) => _run(
    () async => _open.interrupt(ownerId),
    write: true,
    isBenign: _isBenign,
  );
  @override
  Future<OpenOverview> getOpenAnalysis(
    String ownerId,
    int tripId,
    ChecklistStage stage,
  ) => _run(
    () async => _open.overview(ownerId, tripId, stage),
    write: false,
    isBenign: _isBenign,
  );
  @override
  Future<void> setOpenVerdict(
    String ownerId,
    int tripId,
    ChecklistStage stage,
    OpenResult expected,
    AnalysisVerdict? verdict, {
    required bool Function() isCurrent,
  }) => _run(
    () async =>
        _open.setVerdict(ownerId, tripId, stage, expected, verdict, isCurrent),
    write: true,
    isBenign: _isBenign,
  );
  @override
  Future<OpenReview?> getOpenDiscoveryReview(String ownerId, int tripId) =>
      _run(
        () async => _open.review(ownerId, tripId),
        write: false,
        isBenign: _isBenign,
      );
  @override
  Future<OpenReceipt> applyOpenDiscovery(
    OpenReview review,
    List<OpenChoice> choices, {
    required bool Function() isCurrent,
  }) {
    final frozenChoices = List<OpenChoice>.unmodifiable(choices);
    return _run(
      () async => _open.apply(review, frozenChoices, isCurrent),
      write: true,
      isBenign: _isBenign,
    );
  }

  late final _bundles = _BundleStore(_database);
  @override
  Future<InspectionRecordDetail> saveBundleRecordEvidence(
    RecordEvidenceDraft draft,
    String requestKey, {
    required Map<int, String> photoTokens,
    required Set<int> omittedPositions,
    required bool Function() isCurrent,
  }) {
    final frozenTokens = Map<int, String>.unmodifiable(photoTokens);
    final frozenOmissions = Set<int>.unmodifiable(omittedPositions);
    return _run(
      () async => _BundleRecordStore(_database)
          .save(draft, requestKey, frozenTokens, frozenOmissions, isCurrent),
      write: true,
      isBenign: _isBenign,
    );
  }

  @override
  Future<BundlePhotoSet> getPhotoSet(
    String ownerId,
    int tripId,
    ChecklistStage stage,
  ) => _run(
    () async => _bundles.get(ownerId, tripId, stage),
    write: false,
    isBenign: _isBenign,
  );
  @override
  Future<BundlePhotoSet> publishPhotoSet(
    BundlePhotoSet expected,
    String editKey,
    List<StagePhoto> photos, {
    required bool Function() isCurrent,
  }) {
    final frozenPhotos = List<StagePhoto>.unmodifiable(photos);
    return _run(
      () async => _bundles.publish(expected, editKey, frozenPhotos, isCurrent),
      write: true,
      isBenign: _isBenign,
    );
  }

  @override
  Future<PendingPhotoSetRequest?> getPendingPhotoSetRequest() =>
      _run(() async => _bundles.pending(), write: false, isBenign: _isBenign);
  @override
  Future<void> savePendingPhotoSetRequest(
    PendingPhotoSetRequest request, {
    required bool Function() isCurrent,
  }) => _run(
    () async => _bundles.savePending(request, isCurrent),
    write: true,
    isBenign: _isBenign,
  );
  @override
  Future<void> cancelPendingPhotoSetRequest(String ownerId, String editKey) =>
      _run(
        () async => _bundles.cancelPending(ownerId, editKey),
        write: true,
        isBenign: _isBenign,
      );
  @override
  Future<Set<String>> protectedBundlePhotoIds() => _run(
    () async => _bundles.protectedIds(),
    write: false,
    isBenign: _isBenign,
  );
  @override
  Future<BundleAnalysisRequest> beginBundleAnalysis(
    String ownerId,
    int tripId,
    ChecklistStage stage,
    String requestId,
    BundlePurpose purpose,
  ) => _run(
    () async => _bundles.begin(ownerId, tripId, stage, requestId, purpose),
    write: true,
    isBenign: _isBenign,
  );
  @override
  Future<void> publishBundleAnalysis(
    BundleAnalysisRequest request,
    BundleAnalysisResponse response, {
    required bool Function() isCurrent,
  }) => _run(
    () async => _bundles.publishAnalysis(request, response, isCurrent),
    write: true,
    isBenign: _isBenign,
  );
  @override
  Future<void> finishBundleAnalysis(
    String ownerId,
    String requestId,
    AnalysisRunState state, {
    String? failureCode,
  }) => _run(
    () async => _bundles.finish(ownerId, requestId, state, failureCode),
    write: true,
    isBenign: _isBenign,
  );
  @override
  Future<void> interruptBundleAnalyses(String ownerId) => _run(
    () async => _bundles.interrupt(ownerId),
    write: true,
    isBenign: _isBenign,
  );
  @override
  Future<BundleAnalysisOverview> getBundleAnalysis(
    String ownerId,
    int tripId,
    ChecklistStage stage,
  ) => _run(
    () async => _bundles.overview(ownerId, tripId, stage),
    write: false,
    isBenign: _isBenign,
  );
  @override
  Future<void> setBundleVerdict(
    String ownerId,
    int tripId,
    ChecklistStage stage,
    BundleItemResult expected,
    AnalysisVerdict? verdict, {
    required bool Function() isCurrent,
  }) => _run(
    () async => _bundles.setVerdict(
      ownerId,
      tripId,
      stage,
      expected,
      verdict,
      isCurrent,
    ),
    write: true,
    isBenign: _isBenign,
  );
  @override
  Future<BundleDiscoveryReview?> getBundleDiscoveryReview(
    String ownerId,
    int tripId,
  ) => _run(
    () async => _bundles.review(ownerId, tripId),
    write: false,
    isBenign: _isBenign,
  );
  @override
  Future<DiscoveryReceipt> applyBundleDiscovery(
    BundleDiscoveryReview review,
    List<BundleDiscoveryChoice> choices, {
    required bool Function() isCurrent,
  }) {
    final frozenChoices = List<BundleDiscoveryChoice>.unmodifiable(choices);
    return _run(
      () async => _bundles.apply(review, frozenChoices, isCurrent),
      write: true,
      isBenign: _isBenign,
    );
  }

  late final _records = _InspectionRecordStore(_database);
  late final _evidence = _RecordEvidenceStore(_database);
  @override
  Future<InspectionRecordDetail?> findInspectionRecordByRequest(
    String ownerId,
    int tripId,
    ChecklistStage stage,
    String requestKey,
  ) => _run(
    () async => _evidence.find(ownerId, tripId, stage, requestKey),
    write: false,
    isBenign: _isBenign,
  );
  @override
  Future<RecordEvidenceDraft> prepareRecordEvidence(
    String ownerId,
    int tripId,
    ChecklistStage stage,
  ) => _run(
    () async => _evidence.prepare(ownerId, tripId, stage),
    write: false,
    isBenign: _isBenign,
  );
  @override
  Future<InspectionRecordDetail> saveInspectionRecordEvidence(
    RecordEvidenceDraft draft,
    String requestKey, {
    String? photoToken,
    RecordPhotoStatus? photoStatus,
    required bool Function() isCurrent,
  }) => _run(
    () async =>
        _evidence.save(draft, requestKey, photoToken, photoStatus, isCurrent),
    write: true,
    isBenign: _isBenign,
  );
  @override
  Future<Set<String>> allRecordPhotoTokens() =>
      _run(() async => _evidence.tokens(), write: false, isBenign: _isBenign);
  @override
  Future<String?> deleteInspectionRecordWithEvidence(
    String ownerId,
    int recordId, {
    bool Function()? isCurrent,
  }) => _run(
    () async => _evidence.delete(ownerId, recordId, isCurrent),
    write: true,
    isBenign: _isBenign,
  );
  late final _photos = _PhotoStore(_database);
  late final _analyses = _AnalysisStore(_database);
  late final _discoveries = _DiscoveryStore(_database);
  late final _returnReviews = _ReturnReviewStore(_database);
  @override
  Future<ReturnCheckReview> prepareReturnReview(String ownerId, int tripId) =>
      _run(
        () async => _returnReviews.prepare(ownerId, tripId),
        write: false,
        isBenign: _isBenign,
      );
  @override
  Future<List<PackingItem>> applyReturnReview(
    ReturnCheckReview review,
    Map<int, bool> choices, {
    required bool Function() isCurrent,
  }) {
    final frozenChoices = Map<int, bool>.unmodifiable(choices);
    return _run(
      () async => _returnReviews.apply(review, frozenChoices, isCurrent),
      write: true,
      isBenign: _isBenign,
    );
  }

  @override
  Future<DiscoveryRequest> beginDiscovery(
    String ownerId,
    int tripId,
    String requestId,
  ) => _run(
    () async => _discoveries.begin(ownerId, tripId, requestId),
    write: true,
    isBenign: _isBenign,
  );
  @override
  Future<void> publishDiscovery(
    DiscoveryRequest request,
    AnalysisResponse response, {
    required bool Function() isCurrent,
  }) => _run(
    () async => _discoveries.publish(request, response, isCurrent),
    write: true,
    isBenign: _isBenign,
  );
  @override
  Future<void> finishDiscovery(
    String ownerId,
    String requestId,
    DiscoveryState state, {
    String? failureCode,
  }) => _run(
    () async => _discoveries.finish(ownerId, requestId, state, failureCode),
    write: true,
    isBenign: _isBenign,
  );
  @override
  Future<void> interruptDiscoveries(String ownerId) => _run(
    () async => _discoveries.interrupt(ownerId),
    write: true,
    isBenign: _isBenign,
  );
  @override
  Future<DiscoveryReview?> getDiscoveryReview(String ownerId, int tripId) =>
      _run(
        () async => _discoveries.get(ownerId, tripId),
        write: false,
        isBenign: _isBenign,
      );
  @override
  Future<DiscoveryReceipt> applyDiscovery(
    DiscoveryReview review,
    List<DiscoveryChoice> choices, {
    required bool Function() isCurrent,
  }) {
    final frozenChoices = List<DiscoveryChoice>.unmodifiable(choices);
    return _run(
      () async => _discoveries.apply(review, frozenChoices, isCurrent),
      write: true,
      isBenign: _isBenign,
    );
  }

  @override
  Future<AnalysisOverview> getAnalysis(
    String ownerId,
    int tripId,
    ChecklistStage stage,
  ) => _run(
    () async => _analyses.get(ownerId, tripId, stage),
    write: false,
    isBenign: _isBenign,
  );
  @override
  Future<void> setAnalysisKind(
    String ownerId,
    int tripId,
    int itemId,
    AnalysisKind? kind,
  ) => _run(
    () async => _analyses.setKind(ownerId, tripId, itemId, kind),
    write: true,
    isBenign: _isBenign,
  );
  @override
  Future<AnalysisRequest> beginAnalysis(
    String ownerId,
    int tripId,
    ChecklistStage stage,
    String requestId,
  ) => _run(
    () async => _analyses.begin(ownerId, tripId, stage, requestId),
    write: true,
    isBenign: _isBenign,
  );
  @override
  Future<void> publishAnalysis(
    AnalysisRequest request,
    AnalysisResponse response, {
    required bool Function() isCurrent,
  }) => _run(
    () async => _analyses.publish(request, response, isCurrent),
    write: true,
    isBenign: _isBenign,
  );
  @override
  Future<void> finishAnalysis(
    String ownerId,
    String requestId,
    AnalysisRunState state, {
    String? failureCode,
  }) => _run(
    () async => _analyses.finish(ownerId, requestId, state, failureCode),
    write: true,
    isBenign: _isBenign,
  );
  @override
  Future<void> interruptAnalyses(String ownerId) => _run(
    () async => _analyses.interrupt(ownerId),
    write: true,
    isBenign: _isBenign,
  );
  @override
  Future<void> setAnalysisVerdict(
    String ownerId,
    int tripId,
    ChecklistStage stage,
    AnalysisItemResult expected,
    AnalysisVerdict? verdict,
  ) => _run(
    () async => _analyses.setVerdict(ownerId, tripId, stage, expected, verdict),
    write: true,
    isBenign: _isBenign,
  );

  @override
  Future<StagePhoto?> getPhoto(
    String ownerId,
    int tripId,
    ChecklistStage stage,
  ) => _run(
    () async => _photos.get(ownerId, tripId, stage),
    write: false,
    isBenign: _isBenign,
  );
  @override
  Future<PendingPhotoRequest?> getPendingPhotoRequest() =>
      _run(() async => _photos.pending(), write: false, isBenign: _isBenign);
  @override
  Future<void> beginPhotoRequest(PendingPhotoRequest request) => _run(
    () async => _photos.begin(request),
    write: true,
    isBenign: _isBenign,
  );
  @override
  Future<void> cancelPhotoRequest(String ownerId, String token) => _run(
    () async => _photos.cancel(ownerId, token),
    write: true,
    isBenign: _isBenign,
  );
  @override
  Future<StagePhoto> commitPhoto(
    PendingPhotoRequest request,
    StagePhoto photo,
  ) => _run(
    () async => _photos.commit(request, photo),
    write: true,
    isBenign: _isBenign,
  );
  @override
  Future<Set<String>> protectedPhotoIds() => _run(
    () async => {
      ...await _photos.protectedIds(),
      ...await _bundles.protectedIds(),
    },
    write: false,
    isBenign: _isBenign,
  );

  @override
  Future<InspectionRecordDetail> saveInspectionRecord(
    String ownerId,
    int tripId,
    ChecklistStage stage,
    String requestKey,
  ) => _run(
    () async => _records.save(ownerId, tripId, stage, requestKey),
    write: true,
    isBenign: _isBenign,
  );
  @override
  Future<RecordPage> listInspectionRecords(
    String ownerId, {
    int? tripId,
    ChecklistStage? stage,
    RecordCursor? cursor,
    int limit = 30,
  }) => _run(
    () async => _records.list(
      ownerId,
      tripId: tripId,
      stage: stage,
      cursor: cursor,
      limit: limit,
    ),
    write: false,
    isBenign: _isBenign,
  );
  @override
  Future<InspectionRecordDetail> getInspectionRecord(
    String ownerId,
    int recordId,
  ) => _run(
    () async => _records.get(ownerId, recordId),
    write: false,
    isBenign: _isBenign,
  );
  @override
  Future<void> deleteInspectionRecord(String ownerId, int recordId) => _run(
    () async => _records.delete(ownerId, recordId),
    write: true,
    isBenign: _isBenign,
  );

  static Future<SqliteTripRepository> open({
    DatabaseFactory? factory,
    String? databasePath,
    StorageHealth? storageHealth,
    bool recoveryCheck = false,
  }) async {
    final selectedFactory = factory ?? databaseFactory;
    final file =
        databasePath ??
        path.join(
          await selectedFactory.getDatabasesPath(),
          'chaenggyeotshot.db',
        );
    final health =
        storageHealth ??
        StorageHealth(
          markerStore: file == inMemoryDatabasePath || factory != null
              ? null
              : FileStorageMarkerStore('$file.recovery.json'),
        );
    await health.load();
    // Existing-file expectation must be durable in the prearm BEFORE opening.
    await health.configureDatabase(
      exists:
          file != inMemoryDatabasePath &&
          await selectedFactory.databaseExists(file),
    );
    Database? opened;
    Future<SqliteTripRepository> openChecked() async {
      final exists =
          file != inMemoryDatabasePath &&
          await selectedFactory.databaseExists(file);
      if (health.marker.expectExisting && !exists ||
          exists &&
              (await FileSystemEntity.type(file, followLinks: false) !=
                      FileSystemEntityType.file ||
                  await File(file).length() < 100)) {
        throw const StorageFailure(StorageFailureCause.databaseCorrupt);
      }
      await health.configureDatabase(exists: exists);
      final db = await selectedFactory.openDatabase(
        file,
        options: OpenDatabaseOptions(
          version: tripDatabaseVersion,
          onUpgrade: _upgradeStorageDatabase,
          onConfigure: (db) async {
            if (exists) {
              final version = await db.getVersion();
              if (version < 1 || version > tripDatabaseVersion) {
                throw const StorageFailure(
                  StorageFailureCause.incompatibleData,
                );
              }
            }
            await db.execute('PRAGMA foreign_keys = ON');
          },
          onCreate: (db, version) async {
            await db.execute(
              'CREATE TABLE trips (id INTEGER PRIMARY KEY AUTOINCREMENT, owner_id TEXT NOT NULL CHECK(length(trim(owner_id)) > 0), name TEXT NOT NULL CHECK(length(trim(name)) > 0))',
            );
            await db.execute(
              'CREATE INDEX trips_by_owner ON trips(owner_id, id)',
            );
            await db.execute(
              "CREATE TABLE packing_items (id INTEGER PRIMARY KEY AUTOINCREMENT, trip_id INTEGER NOT NULL REFERENCES trips(id) ON DELETE RESTRICT, name TEXT NOT NULL CHECK(length(trim(name)) > 0), quantity INTEGER NOT NULL CHECK(typeof(quantity) = 'integer' AND quantity > 0), memo TEXT NOT NULL DEFAULT '', departure_checked INTEGER NOT NULL DEFAULT 0 CHECK(departure_checked IN (0, 1)), return_checked INTEGER NOT NULL DEFAULT 0 CHECK(return_checked IN (0, 1)), return_target INTEGER NOT NULL DEFAULT 1 CHECK(return_target IN (0, 1)), is_return_only INTEGER NOT NULL DEFAULT 0 CHECK(is_return_only IN (0, 1)), is_important INTEGER NOT NULL DEFAULT 0 CHECK(is_important IN (0, 1)))",
            );
            await db.execute(
              'CREATE INDEX items_by_trip ON packing_items(trip_id, id)',
            );
            await _InspectionRecordStore.create(db);
            await _PhotoStore.create(db);
            await _AnalysisStore.create(db);
            await _DiscoveryStore.create(db);
            await _RecordEvidenceStore.create(db);
            await _BundleStore.create(db);
            await _OpenStore.create(db);
            await _OpenRecordStore.create(db);
            await _TripImportStore.create(db);
            await _addTripPlanningColumns(db);
            await db.execute(_coverTableSql);
            await db.execute(_weatherSelectionSql);
            await db.execute(_travelChatSql);
          },
        ),
      );
      opened = db;
      final repository = SqliteTripRepository._(db, health);
      await repository._checkStructure();
      if (recoveryCheck) {
        await repository._checkAllStorage();
      }
      await health.markInitialized();
      return repository;
    }

    try {
      if (recoveryCheck) {
        late SqliteTripRepository repository;
        await health.recheck(() async {
          repository = await openChecked();
        });
        return repository;
      }
      return await health.run(openChecked, write: true);
    } catch (e) {
      // This connection belongs to this failed open, never an active repository.
      if (opened != null) {
        await opened!.close();
      }
      final safe = StorageFailure.classify(e);
      await health.reportFailure(safe);
      throw safe;
    }
  }

  Future<void> recheckStorage() => storageHealth.recheck(_checkAllStorage);
  Future<void> resumeStorage() => storageHealth.resume();

  Future<void> close() async {
    _closing = true;
    if (storageHealth.markerStore is! MemoryStorageMarkerStore) {
      while (_tasks.isNotEmpty) {
        await Future.wait(_tasks.toList());
      }
    }
    await _database.close();
  }

  @override
  Future<List<Trip>> listTrips(String ownerId) => _run(
    () async {
      _validateOwner(ownerId);
      final rows = await _database.rawQuery(
        'SELECT t.*, $_counts FROM trips t LEFT JOIN packing_items p ON p.trip_id = t.id WHERE t.owner_id = ? GROUP BY t.id ORDER BY t.id',
        [ownerId],
      );
      return rows.map(_tripFromRow).toList(growable: false);
    },
    write: false,
    isBenign: _isBenign,
  );

  Future<TripCoverData?> readCover(String ownerId, int tripId) => _run(
    () async {
      final rows = await _database.rawQuery(
        'SELECT c.image, c.credit FROM trip_covers c JOIN trips t ON t.id=c.trip_id WHERE t.id=? AND t.owner_id=?',
        [tripId, ownerId],
      );
      if (rows.isEmpty) return null;
      return TripCoverData(
        rows.single['image'] as Uint8List,
        credit: rows.single['credit'] as String,
      );
    },
    write: false,
    isBenign: _isBenign,
  );

  static Future<void> _insertCover(
    DatabaseExecutor txn,
    int tripId,
    TripCoverData? cover,
  ) async {
    if (cover == null) return;
    if (cover.bytes.isEmpty || cover.bytes.length > TripCoverData.maxBytes) {
      throw const RegistrationException('표지 사진 크기를 확인해주세요.');
    }
    await txn.insert('trip_covers', {
      'trip_id': tripId,
      'image': cover.bytes,
      'credit': cover.credit,
    });
  }

  static const _counts =
      '(SELECT credit FROM trip_covers WHERE trip_id=t.id) AS cover_credit, '
      'COUNT(p.id) AS item_count, '
      'SUM(CASE WHEN p.is_return_only = 0 THEN 1 ELSE 0 END) AS departure_count, '
      'SUM(CASE WHEN p.is_return_only = 0 AND p.departure_checked = 1 THEN 1 ELSE 0 END) AS completed_count, '
      'SUM(CASE WHEN p.return_target = 1 THEN 1 ELSE 0 END) AS return_count, '
      'SUM(CASE WHEN p.return_target = 1 AND p.return_checked = 1 THEN 1 ELSE 0 END) AS return_completed_count';

  static Trip _tripFromRow(Map<String, Object?> row) => Trip(
    id: row['id'] as int,
    name: row['name'] as String,
    itemCount: row['item_count'] as int,
    completedCount: row['completed_count'] as int,
    departureItemCount: row['departure_count'] as int,
    returnItemCount: row['return_count'] as int,
    returnCompletedCount: row['return_completed_count'] as int,
    plan: _planFromRow(row),
    coverCredit: row['cover_credit'] as String?,
  );

  @override
  Future<Trip> createTrip(String ownerId, String name) =>
      createPlannedTrip(ownerId, name, const TripPlan());

  @override
  Future<Trip> createPlannedTrip(
    String ownerId,
    String name,
    TripPlan plan, {
    bool Function()? isCurrent,
  }) => _run(
    () => _database.transaction((txn) async {
      _requireCurrent(isCurrent);
      _validateOwner(ownerId);
      final normalized = _name(name, '여행');
      final planValues = _planValues(plan);
      final id = await txn.insert('trips', {
        'owner_id': ownerId,
        'name': normalized,
        ...planValues,
      });
      await _insertCover(txn, id, plan.newCover);
      _requireCurrent(isCurrent);
      return Trip(
        id: id,
        name: normalized,
        plan: _planFromRow(planValues),
        coverCredit: plan.newCover?.credit,
      );
    }),
    write: true,
    isBenign: _isBenign,
  );

  @override
  Future<List<PackingItem>> listItems(String ownerId, int tripId) => _run(
    () async => _database.transaction((txn) async {
      await _checkTrip(txn, ownerId, tripId);
      final rows = await txn.query(
        'packing_items',
        where: 'trip_id = ?',
        whereArgs: [tripId],
        orderBy: 'id',
      );
      return rows.map(_itemFromRow).toList(growable: false);
    }),
    write: false,
    isBenign: _isBenign,
  );
  @override
  Future<PackingItem> addItem(
    String ownerId,
    int tripId,
    String name,
    int quantity,
    String memo,
  ) => _run(
    () async => _addItem(ownerId, tripId, name, quantity, memo, false),
    write: true,
    isBenign: _isBenign,
  );
  @override
  Future<PackingItem> addReturnItem(
    String ownerId,
    int tripId,
    String name,
    int quantity,
    String memo,
  ) => _run(
    () async => _addItem(ownerId, tripId, name, quantity, memo, true),
    write: true,
    isBenign: _isBenign,
  );

  @override
  Future<PackingItem> addCategorizedItem(
    String ownerId,
    int tripId,
    String name,
    int quantity,
    String memo,
    PackingCategory category, {
    required bool returnOnly,
    bool Function()? isCurrent,
  }) => _run(
    () => _addItem(
      ownerId,
      tripId,
      name,
      quantity,
      memo,
      returnOnly,
      category: category,
      isCurrent: isCurrent,
    ),
    write: true,
    isBenign: _isBenign,
  );

  Future<PackingItem> _addItem(
    String ownerId,
    int tripId,
    String name,
    int quantity,
    String memo,
    bool returnOnly, {
    PackingCategory category = PackingCategory.unclassified,
    bool Function()? isCurrent,
  }) async {
    final normalized = _name(name, '물품');
    if (quantity < 1) {
      throw const RegistrationException('수량은 1 이상의 정수로 입력해주세요.');
    }
    return _database.transaction((txn) async {
      _requireCurrent(isCurrent);
      await _checkTrip(txn, ownerId, tripId);
      final id = await txn.insert('packing_items', {
        'trip_id': tripId,
        'name': normalized,
        'quantity': quantity,
        'memo': memo.trim(),
        'is_return_only': returnOnly ? 1 : 0,
        'category': category.name,
      });
      final saved = await _readItem(txn, tripId, id);
      _requireCurrent(isCurrent);
      return saved;
    });
  }

  static void _validateOwner(String ownerId) {
    if (ownerId.trim().isEmpty) {
      throw const TripAccessException();
    }
  }

  static void _requireCurrent(bool Function()? isCurrent) {
    if (isCurrent?.call() == false) throw const TripAccessException();
  }

  static Map<String, Object?> _planValues(TripPlan plan) {
    if (!plan.isValid) {
      throw const RegistrationException('출발일과 복귀일을 모두 선택하고 날짜 순서를 확인해주세요.');
    }
    return {
      'destination': plan.destination.trim(),
      'weather_selection': plan.weatherSelection,
      'start_date': plan.startDateKey,
      'end_date': plan.endDateKey,
    };
  }

  static TripPlan _planFromRow(Map<String, Object?> row) {
    DateTime? date(Object? key) =>
        key is String ? DateTime.tryParse('${key}T00:00:00Z') : null;
    final destination = row['destination'];
    if (destination is! String || destination != destination.trim()) {
      throw const StorageFailure(StorageFailureCause.incompatibleData);
    }
    final selection = row['weather_selection'];
    WeatherPlace? place;
    if (selection != null && selection != '') {
      try {
        if (selection is! String) throw const FormatException();
        place = WeatherPlace.fromJson(jsonDecode(selection));
        if (place == null || place.label != destination) {
          throw const FormatException();
        }
      } on FormatException {
        throw const StorageFailure(StorageFailureCause.incompatibleData);
      }
    }
    final plan = TripPlan(
      destination: destination,
      weatherPlace: place,
      weatherDisconnected: selection == '',
      startDate: date(row['start_date']),
      endDate: date(row['end_date']),
    );
    if (!plan.isValid ||
        row['start_date'] != plan.startDateKey ||
        row['end_date'] != plan.endDateKey) {
      throw const StorageFailure(StorageFailureCause.incompatibleData);
    }
    return plan;
  }

  @override
  Future<Trip> updateTrip(String ownerId, int tripId, String name) =>
      _updateTrip(ownerId, tripId, name);

  @override
  Future<Trip> updatePlannedTrip(
    String ownerId,
    int tripId,
    String name,
    TripPlan plan, {
    bool Function()? isCurrent,
  }) => _updateTrip(ownerId, tripId, name, plan: plan, isCurrent: isCurrent);

  Future<Trip> _updateTrip(
    String ownerId,
    int tripId,
    String name, {
    TripPlan? plan,
    bool Function()? isCurrent,
  }) => _run(
    () async {
      final normalized = _name(name, '여행');
      return _database.transaction((txn) async {
        _requireCurrent(isCurrent);
        await _checkTrip(txn, ownerId, tripId);
        _requireChanged(
          await txn.update(
            'trips',
            {'name': normalized, if (plan != null) ..._planValues(plan)},
            where: 'id = ? AND owner_id = ?',
            whereArgs: [tripId, ownerId],
          ),
        );
        if (plan != null && (plan.newCover != null || plan.removeCover)) {
          await txn.delete(
            'trip_covers',
            where: 'trip_id = ?',
            whereArgs: [tripId],
          );
          await _insertCover(txn, tripId, plan.newCover);
        }
        final rows = await txn.rawQuery(
          'SELECT t.*, $_counts FROM trips t LEFT JOIN packing_items p ON p.trip_id = t.id WHERE t.id = ? AND t.owner_id = ? GROUP BY t.id',
          [tripId, ownerId],
        );
        _requireCurrent(isCurrent);
        return _tripFromRow(rows.single);
      });
    },
    write: true,
    isBenign: _isBenign,
  );

  @override
  Future<void> deleteTrip(String ownerId, int tripId) => _run(
    () async => _database.transaction((txn) async {
      await _checkTrip(txn, ownerId, tripId);
      await txn.update(
        'trip_import_receipts',
        {'state': 'deleted', 'request_payload': null},
        where: 'owner_id=? AND created_trip_id=?',
        whereArgs: [ownerId, tripId],
      );
      await txn.delete(
        'open_analysis_runs',
        where: 'owner_id=? AND trip_id=?',
        whereArgs: [ownerId, tripId],
      );
      await txn.delete(
        'packing_items',
        where: 'trip_id = ?',
        whereArgs: [tripId],
      );
      _requireChanged(
        await txn.delete(
          'trips',
          where: 'id = ? AND owner_id = ?',
          whereArgs: [tripId, ownerId],
        ),
      );
    }),
    write: true,
    isBenign: _isBenign,
  );

  @override
  Future<PackingItem> updateItem(
    String ownerId,
    int tripId,
    int itemId,
    String name,
    int quantity,
    String memo,
  ) => _updateItem(ownerId, tripId, itemId, name, quantity, memo);

  @override
  Future<PackingItem> updateCategorizedItem(
    String ownerId,
    int tripId,
    int itemId,
    String name,
    int quantity,
    String memo,
    PackingCategory category, {
    bool Function()? isCurrent,
  }) => _updateItem(
    ownerId,
    tripId,
    itemId,
    name,
    quantity,
    memo,
    category: category,
    isCurrent: isCurrent,
  );

  Future<PackingItem> _updateItem(
    String ownerId,
    int tripId,
    int itemId,
    String name,
    int quantity,
    String memo, {
    PackingCategory? category,
    bool Function()? isCurrent,
  }) => _run(
    () async {
      final normalized = _name(name, '준비물');
      if (quantity < 1) {
        throw const RegistrationException('수량은 1 이상의 정수로 입력해주세요.');
      }
      return _database.transaction((txn) async {
        _requireCurrent(isCurrent);
        await _checkTrip(txn, ownerId, tripId);
        _requireChanged(
          await txn.update(
            'packing_items',
            {
              'name': normalized,
              'quantity': quantity,
              'memo': memo.trim(),
              if (category != null) 'category': category.name,
            },
            where: 'id = ? AND trip_id = ?',
            whereArgs: [itemId, tripId],
          ),
        );
        final saved = await _readItem(txn, tripId, itemId);
        _requireCurrent(isCurrent);
        return saved;
      });
    },
    write: true,
    isBenign: _isBenign,
  );

  @override
  Future<void> deleteItem(String ownerId, int tripId, int itemId) => _run(
    () async => _database.transaction((txn) async {
      await _checkTrip(txn, ownerId, tripId);
      final openBefore = await _open.capture(txn, ownerId, tripId);
      _requireChanged(
        await txn.delete(
          'packing_items',
          where: 'id = ? AND trip_id = ?',
          whereArgs: [itemId, tripId],
        ),
      );
      await _open.changed(txn, ownerId, tripId, openBefore);
    }),
    write: true,
    isBenign: _isBenign,
  );

  @override
  Future<PackingItem> setDepartureChecked(
    String ownerId,
    int tripId,
    int itemId,
    bool checked,
  ) => _run(
    () async => _setFlag(
      ownerId,
      tripId,
      itemId,
      'departure_checked',
      checked,
      ' AND is_return_only = 0',
    ),
    write: true,
    isBenign: _isBenign,
  );
  @override
  Future<PackingItem> setReturnChecked(
    String ownerId,
    int tripId,
    int itemId,
    bool checked,
  ) => _run(
    () async => _setFlag(
      ownerId,
      tripId,
      itemId,
      'return_checked',
      checked,
      ' AND return_target = 1',
    ),
    write: true,
    isBenign: _isBenign,
  );
  @override
  Future<PackingItem> setReturnTarget(
    String ownerId,
    int tripId,
    int itemId,
    bool target,
  ) => _run(
    () async => _setFlag(ownerId, tripId, itemId, 'return_target', target, ''),
    write: true,
    isBenign: _isBenign,
  );

  @override
  Future<PackingItem> setImportant(
    String ownerId,
    int tripId,
    int itemId,
    bool important, {
    required bool Function() isCurrent,
  }) => _run(
    () => _setFlag(
      ownerId,
      tripId,
      itemId,
      'is_important',
      important,
      '',
      isCurrent: isCurrent,
    ),
    write: true,
    isBenign: _isBenign,
  );

  Future<PackingItem> _setFlag(
    String ownerId,
    int tripId,
    int itemId,
    String column,
    bool value,
    String eligibility, {
    bool Function()? isCurrent,
  }) => _database.transaction((txn) async {
    if (isCurrent != null && !isCurrent()) throw const TripAccessException();
    await _checkTrip(txn, ownerId, tripId);
    final openBefore = column == 'return_target'
        ? await _open.capture(txn, ownerId, tripId)
        : null;
    _requireChanged(
      await txn.update(
        'packing_items',
        {column: value ? 1 : 0},
        where: 'id = ? AND trip_id = ?$eligibility',
        whereArgs: [itemId, tripId],
      ),
    );
    if (openBefore != null) {
      await _open.changed(txn, ownerId, tripId, openBefore);
    }
    final saved = await _readItem(txn, tripId, itemId);
    if (isCurrent != null && !isCurrent()) throw const TripAccessException();
    return saved;
  });

  static void _requireChanged(int count) {
    if (count != 1) {
      throw const TripAccessException();
    }
  }

  static Future<PackingItem> _readItem(
    DatabaseExecutor txn,
    int tripId,
    int itemId,
  ) async {
    final rows = await txn.query(
      'packing_items',
      where: 'id = ? AND trip_id = ?',
      whereArgs: [itemId, tripId],
    );
    if (rows.length != 1) {
      throw const TripAccessException();
    }
    return _itemFromRow(rows.single);
  }

  static PackingItem _itemFromRow(Map<String, Object?> row) {
    final important = row['is_important'];
    final category = PackingCategory.values
        .where((category) => category.name == row['category'])
        .firstOrNull;
    if (important is! int ||
        (important != 0 && important != 1) ||
        category == null) {
      throw const StorageFailure(StorageFailureCause.incompatibleData);
    }
    return PackingItem(
      id: row['id'] as int,
      tripId: row['trip_id'] as int,
      name: row['name'] as String,
      quantity: row['quantity'] as int,
      memo: row['memo'] as String,
      departureChecked: row['departure_checked'] == 1,
      returnChecked: row['return_checked'] == 1,
      returnTarget: row['return_target'] == 1,
      isReturnOnly: row['is_return_only'] == 1,
      isImportant: important == 1,
      category: category,
    );
  }

  static String _name(String value, String label) {
    final name = value.trim();
    if (name.isEmpty) {
      throw RegistrationException('$label 이름을 입력해주세요.');
    }
    return name;
  }

  static Future<void> _checkTrip(
    DatabaseExecutor db,
    String ownerId,
    int tripId,
  ) async {
    _validateOwner(ownerId);
    final rows = await db.query(
      'trips',
      columns: ['id'],
      where: 'id = ? AND owner_id = ?',
      whereArgs: [tripId, ownerId],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw const TripAccessException();
    }
  }
}

Future<void> upgradeTripDatabase(
  Database db,
  int oldVersion,
  int newVersion,
) async {
  // sqflite already wraps onUpgrade in a transaction.
  if (oldVersion < 2 && newVersion >= 2) {
    await db.execute(
      'ALTER TABLE packing_items ADD COLUMN departure_checked INTEGER NOT NULL DEFAULT 0 CHECK(departure_checked IN (0, 1))',
    );
  }
  if (oldVersion < 3 && newVersion >= 3) {
    await db.execute(
      'ALTER TABLE packing_items ADD COLUMN return_checked INTEGER NOT NULL DEFAULT 0 CHECK(return_checked IN (0, 1))',
    );
    await db.execute(
      'ALTER TABLE packing_items ADD COLUMN return_target INTEGER NOT NULL DEFAULT 1 CHECK(return_target IN (0, 1))',
    );
    await db.execute(
      'ALTER TABLE packing_items ADD COLUMN is_return_only INTEGER NOT NULL DEFAULT 0 CHECK(is_return_only IN (0, 1))',
    );
  }
  if (oldVersion < 4 && newVersion >= 4) {
    await _InspectionRecordStore.create(db);
  }
  if (oldVersion < 5 && newVersion >= 5) {
    await _PhotoStore.create(db);
  }
  if (oldVersion < 6 && newVersion >= 6) {
    await _AnalysisStore.create(db);
  }
  if (oldVersion < 7 && newVersion >= 7) {
    await _DiscoveryStore.create(db);
  }
  if (oldVersion < 8 && newVersion >= 8) {
    await _RecordEvidenceStore.create(db);
  }
  if (oldVersion < 9 && newVersion >= 9) {
    await _BundleStore.create(db);
  }
  if (oldVersion < 10 && newVersion >= 10) {
    await _OpenStore.create(db);
    await _OpenRecordStore.create(db);
  }
  if (oldVersion < 11 && newVersion >= 11) {
    await _TripImportStore.create(db);
  }
  if (oldVersion < 12 && newVersion >= 12) {
    await db.execute(
      'ALTER TABLE packing_items ADD COLUMN is_important INTEGER NOT NULL DEFAULT 0 CHECK(is_important IN (0, 1))',
    );
  }
  if (oldVersion < 13 && newVersion >= 13) {
    await _addTripPlanningColumns(db);
  }
  if (oldVersion < 14 && newVersion >= 14) await db.execute(_coverTableSql);
  if (oldVersion < 15 && newVersion >= 15) {
    await db.execute(_weatherSelectionSql);
  }
  if (oldVersion < 16 && newVersion >= 16) {
    await db.execute(_travelChatSql);
  }
}
