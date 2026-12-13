import 'dart:convert';

import 'package:chaenggyeotshot/features/analysis/analysis_models.dart';
import 'package:chaenggyeotshot/features/bundles/bundle_models.dart';
import 'package:chaenggyeotshot/features/open_items/open_models.dart';
import 'package:chaenggyeotshot/features/trips/trip_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const subjects = [
    OpenSubject(key: 'T1', itemId: 73, comparisonName: '노트북'),
    OpenSubject(key: 'T2', itemId: 91, comparisonName: '옷'),
  ];
  Map<String, Object?> discovery() => {
    'schemaVersion': 3,
    'purpose': 'discovery',
    'overflow': false,
    'candidates': [
      {
        'key': 'C1',
        'name': '노트북',
        'observations': [
          <String, Object?>{
            'slot': 'P2',
            'verdict': 'seen',
            'reason': '접힌 화면과 키보드',
          },
        ],
      },
    ],
  };
  Map<String, Object?> comparison() => {
    'schemaVersion': 3,
    'purpose': 'comparison',
    'photos': [
      for (final slot in ['P2', 'P1'])
        {
          'slot': slot,
          'results': [
            {'key': 'T2', 'verdict': 'uncertain', 'reason': '옷 형태'},
            {
              'key': 'T1',
              'verdict': slot == 'P1' ? 'seen' : 'not_seen',
              'reason': '노트북 형태',
            },
          ],
        },
    ],
  };
  OpenAnalysisResponse parse(
    Map<String, Object?> body,
    BundlePurpose purpose,
  ) => parseOpenAnalysisResponse(
    jsonEncode(body),
    ['P1', 'P2'],
    purpose,
    purpose == BundlePurpose.discovery ? [] : subjects,
  );
  test('optional spatial and category metadata retain slot-bound findings', () {
    final body = discovery();
    final candidate = (body['candidates'] as List).single as Map;
    candidate['category'] = 'electronics';
    final observation = (candidate['observations'] as List).single as Map;
    observation['box'] = [0, 220, 765, 1000];
    final result = parse(body, BundlePurpose.discovery);
    expect(result.candidates.single.observations.keys, ['P2']);
    expect(
      result.candidates.single.suggestedCategory,
      PackingCategory.electronics,
    );
    expect(result.candidates.single.observations['P2']!.box?.toJson(), [
      0,
      220,
      765,
      1000,
    ]);
    expect(result.candidates.single.observations['P2']!.reason, '접힌 화면과 키보드');
    observation['box'] = [99, 900, 80, 1001];
    final invalid = parse(body, BundlePurpose.discovery);
    expect(invalid.candidates.single.observations['P2']!.box, isNull);
    expect(invalid.aggregate('C1'), AnalysisVerdict.seen);
  });
  test('free discovery preserves sparse observations and supports empty candidate list', () {
    final result = parse(discovery(), BundlePurpose.discovery);
    expect(result.candidates.single.name, '노트북');
    expect(result.candidates.single.observations.keys, ['P2']);
    expect(result.aggregate('C1'), AnalysisVerdict.seen);
    final body = discovery()..['candidates'] = [];
    expect(parse(body, BundlePurpose.discovery).candidates, isEmpty);
  });
  test(
    'comparison connects returned temporary keys independent of response order',
    () {
      final response = parse(comparison(), BundlePurpose.comparison);
      expect(response.aggregate('T1'), AnalysisVerdict.seen);
      expect(
        response.aggregate('T1', indistinguishable: true),
        AnalysisVerdict.uncertain,
      );
      expect(response.aggregate('T2'), AnalysisVerdict.uncertain);
    },
  );
  test('comparison requires exact matrix and rejects unknown, duplicate and missing keys', () {
    for (final key in ['T99', 'T1', null]) {
      final body = jsonDecode(jsonEncode(comparison())) as Map<String, dynamic>;
      final rows = ((body['photos'] as List).first as Map)['results'] as List;
      if (key == null) {
        rows.removeLast();
      } else {
        (rows.first as Map)['key'] = key;
      }
      expect(
        () => parse(body, BundlePurpose.comparison),
        throwsA(isA<AnalysisFailure>()),
      );
    }
  });
  test('strict schema rejects extra fields, overflow, not_seen observations and bad names', () {
    final variants = <Map<String, Object?>>[
      discovery()..['extra'] = true,
      discovery()..['overflow'] = true,
      discovery()..['schemaVersion'] = 3.0,
      discovery()
        ..['candidates'] = [
          {'key': 'C1', 'name': ' ', 'observations': []},
        ],
      discovery()
        ..['candidates'] = [
          {
            'key': 'C1',
            'name': '노트북',
            'observations': [
              {'slot': 'P1', 'verdict': 'not_seen', 'reason': '없음'},
            ],
          },
        ],
      discovery()
        ..['candidates'] = [
          for (var i = 0; i < 21; i++)
            {
              'key': 'C${i + 1}',
              'name': '옷',
              'observations': [
                {'slot': 'P1', 'verdict': 'seen', 'reason': '옷'},
              ],
            },
        ],
    ];
    for (final body in variants) {
      expect(
        () => parse(body, BundlePurpose.discovery),
        throwsA(isA<AnalysisFailure>()),
      );
    }
  });
  test('Unicode codepoints and response byte limits are enforced', () {
    final body = jsonDecode(jsonEncode(discovery())) as Map<String, dynamic>;
    ((body['candidates'] as List).first as Map)['name'] = '😀' * 80;
    expect(
      parse(body, BundlePurpose.discovery).candidates.single.name.runes.length,
      80,
    );
    ((body['candidates'] as List).first as Map)['name'] = '😀' * 81;
    expect(
      () => parse(body, BundlePurpose.discovery),
      throwsA(isA<AnalysisFailure>()),
    );
    expect(
      () => parseOpenAnalysisResponse(
        ' ' * 32769,
        ['P1'],
        BundlePurpose.discovery,
        [],
      ),
      throwsA(isA<AnalysisFailure>()),
    );
  });
  test('same-name ambiguity includes entire group, unique hints resolve group only', () {
    final profiles = [
      const OpenProfile(itemId: 1, comparisonName: ' 물병 ', hint: ''),
      const OpenProfile(itemId: 2, comparisonName: '물병', hint: '검정'),
      const OpenProfile(itemId: 3, comparisonName: '물병', hint: '흰색'),
    ];
    expect(indistinguishableOpenItemIds(profiles), {1, 2, 3});
    expect(
      indistinguishableOpenItemIds([
        const OpenProfile(itemId: 1, comparisonName: '물병', hint: '빨강'),
        ...profiles.skip(1),
      ]),
      isEmpty,
    );
    expect(
      indistinguishableOpenItemIds([
        const OpenProfile(itemId: 1, comparisonName: '물병', hint: ' 검정 '),
        ...profiles.skip(1),
      ]),
      {1, 2, 3},
    );
  });
  test('discovery rejects duplicate/unknown slots, duplicate candidate keys, nested extra fields and invalid reasons', () {
    final mutations = <void Function(Map)>[
      (c) => (c['observations'] as List).add((c['observations'] as List).first),
      (c) => ((c['observations'] as List).first as Map)['slot'] = 'P3',
      (c) => c['unexpected'] = true,
      (c) => ((c['observations'] as List).first as Map)['unexpected'] = true,
      (c) => ((c['observations'] as List).first as Map)['reason'] = ' ',
      (c) => ((c['observations'] as List).first as Map)['reason'] = '😀' * 121,
      (c) => ((c['observations'] as List).first as Map)['verdict'] = 'complete',
      (c) => c['name'] = 42,
      (c) => c['key'] = 'C21',
      (c) => c['observations'] = [],
    ];
    for (final mutate in mutations) {
      final body = jsonDecode(jsonEncode(discovery())) as Map<String, dynamic>;
      mutate((body['candidates'] as List).single as Map);
      expect(
        () => parse(body, BundlePurpose.discovery),
        throwsA(isA<AnalysisFailure>()),
      );
    }
    final duplicate = discovery();
    (duplicate['candidates'] as List).add(
      (duplicate['candidates'] as List).single,
    );
    expect(
      () => parse(duplicate, BundlePurpose.discovery),
      throwsA(isA<AnalysisFailure>()),
    );
  });
  test('comparison rejects duplicate, unknown, missing photo slots and nested extra fields', () {
    final mutations = <void Function(List)>[
      (photos) => (photos.first as Map)['slot'] = 'P1',
      (photos) => (photos.first as Map)['slot'] = 'P3',
      (photos) => photos.removeLast(),
      (photos) => (photos.first as Map)['unexpected'] = 1,
      (photos) =>
          ((((photos.first as Map)['results'] as List).first)
                  as Map)['unexpected'] =
              1,
    ];
    for (final mutate in mutations) {
      final body = jsonDecode(jsonEncode(comparison())) as Map<String, dynamic>;
      mutate(body['photos'] as List);
      expect(
        () => parse(body, BundlePurpose.comparison),
        throwsA(isA<AnalysisFailure>()),
      );
    }
  });
  test('twenty free candidates and 120 Unicode reason characters are valid boundaries', () {
    final body = discovery()
      ..['candidates'] = [
        for (var i = 1; i <= 20; i++)
          {
            'key': 'C$i',
            'name': '자유 물품 $i',
            'observations': [
              {'slot': 'P1', 'verdict': 'uncertain', 'reason': '😀' * 120},
            ],
          },
      ];
    final result = parse(body, BundlePurpose.discovery);
    expect(result.candidates.length, 20);
    expect(result.aggregate('C20'), AnalysisVerdict.uncertain);
    expect(() => result.candidates.clear(), throwsUnsupportedError);
    expect(
      () => result.candidates.first.observations.clear(),
      throwsUnsupportedError,
    );
  });
}
