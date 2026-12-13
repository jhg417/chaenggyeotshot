import 'dart:convert';

import 'package:chaenggyeotshot/features/travel_tools/checklist_copy_link.dart';
import 'package:flutter_test/flutter_test.dart';

const _id = 'cafebabecafebabecafebabecafebabe';

String _encode(Object? value) =>
    '${ChecklistCopyLink.prefix}#${base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '')}';

void main() {
  const items = [
    (name: '🔌 여행용 / 변환 어댑터 #1', quantity: 2),
    (name: '여권', quantity: 1),
    (name: '여권', quantity: 3),
  ];
  test('공유 이름과 수량만 원래 순서로 왕복하고 동일 링크의 복사 키가 유지된다', () {
    final link = ChecklistCopyLink.create('동행 & 제주', items);
    final copy = ChecklistCopyLink.parse(link)!;
    expect(copy.name, '동행 & 제주');
    expect(copy.items, items);
    expect(copy.requestKey, matches(r'^copy-[a-f0-9]{32}$'));
    expect(ChecklistCopyLink.parse(link)!.requestKey, copy.requestKey);
    final second = ChecklistCopyLink.create(copy.name, copy.items);
    expect(ChecklistCopyLink.parse(second)!.requestKey, isNot(copy.requestKey));
    expect(copy.items.clear, throwsUnsupportedError);
    final encoded = Uri.parse(link).fragment;
    expect(
      jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(encoded)))),
      [
        1,
        copy.requestKey.substring('copy-'.length),
        copy.name,
        [
          for (final item in items) [item.name, item.quantity],
        ],
      ],
    );
  });

  test('다른 주소, 쿼리와 읽을 수 없는 데이터는 거절한다', () {
    final link = ChecklistCopyLink.create('여행', items);
    final encoded = Uri.parse(link).fragment;
    for (final other in [
      'https://copy/#$encoded',
      'chaenggyeotshot://other/#$encoded',
      'chaenggyeotshot://copy/?a=1#$encoded',
      'chaenggyeotshot://someone@copy/#$encoded',
      'chaenggyeotshot://copy:22/#$encoded',
      'chaenggyeotshot://copy/invite/#$encoded',
      'chaenggyeotshot://copy/#',
      'chaenggyeotshot://copy/#%20',
      'chaenggyeotshot://copy/#A',
      'chaenggyeotshot://copy/#_w',
      _encode(null),
      _encode({'name': '목록'}),
      '$link${'x' * ChecklistCopyLink.maxLinkLength}',
    ]) {
      expect(ChecklistCopyLink.parse(other), isNull);
    }
  });

  test('버전, 필드, 이름, 행 개수, 양의 정수를 엄격히 확인한다', () {
    final rows = [
      ['여권', 1],
    ];
    for (final payload in [
      [1.0, _id, '목록', rows],
      [2, _id, '목록', rows],
      [1, 'user-id', '목록', rows],
      [1, _id, '  ', rows],
      [1, _id, '목록', rows, '추가 메모'],
      [1, _id, '목록', []],
      [1, _id, '목록', List.filled(101, rows.first)],
      for (final row in [
        ['', 1],
        [' 여권', 1],
        ['a\u0000b', 1],
        ['여권', 0],
        ['여권', 1.5],
        ['여권', '2'],
        ['여권', 1, '메모'],
        {'name': '여권', 'quantity': 1},
      ])
        [
          1,
          _id,
          '목록',
          [row],
        ],
    ]) {
      expect(ChecklistCopyLink.parse(_encode(payload)), isNull);
    }
  });

  test('잘못된 링크, 지원하지 않는 링크, 빈 목록을 저장 없이 구분한다', () {
    expect(
      ChecklistCopyLink.inspect('not-a-link').issue,
      ChecklistCopyLinkIssue.malformed,
    );
    expect(
      ChecklistCopyLink.inspect('https://example.invalid/list').issue,
      ChecklistCopyLinkIssue.unsupported,
    );
    expect(
      ChecklistCopyLink.inspect(
        _encode([
          2,
          _id,
          '목록',
          [
            ['여권', 1],
          ],
        ]),
      ).issue,
      ChecklistCopyLinkIssue.unsupported,
    );
    expect(
      ChecklistCopyLink.inspect(_encode([1, _id, '목록', []])).issue,
      ChecklistCopyLinkIssue.empty,
    );
  });

  test('보내는 쪽에서도 행 수와 UTF-8 변환 후의 전체 링크 길이를 검사한다', () {
    final hundred = List.filled(100, items.first);
    expect(
      ChecklistCopyLink.parse(ChecklistCopyLink.create('목록', hundred))!.items,
      hundred,
    );
    expect(
      () => ChecklistCopyLink.create('목록', [...hundred, items.first]),
      throwsFormatException,
    );
    expect(() => ChecklistCopyLink.create('목록', []), throwsFormatException);
    expect(
      () => ChecklistCopyLink.create('목록', [(name: '여권', quantity: 0)]),
      throwsFormatException,
    );
    expect(
      () => ChecklistCopyLink.create('목록', [(name: '한' * 8500, quantity: 1)]),
      throwsFormatException,
    );
  });
}
