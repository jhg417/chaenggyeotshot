import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image_picker/image_picker.dart';

import '../travel_tools/travel_weather_service.dart';
import 'city_landmarks.dart';
import 'trip_cover_data.dart';

class CityCoverChoice {
  const CityCoverChoice(this.title, this.credit, this.thumbnail);
  final String title;
  final String credit;
  final Uri thumbnail;
}

class CityCoverService {
  const CityCoverService({
    Future<Uint8List> Function(Uri, int) fetchBytes = _fetchBytes,
  }) : _get = fetchBytes;

  final Future<Uint8List> Function(Uri, int) _get;

  static Future<Uint8List> _fetchBytes(Uri uri, int limit) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 7)
      ..userAgent =
          'Chaenggyeotshot/1.0 (https://github.com/jhg417/chaenggyeotshot)';
    Future<Uint8List> read() async {
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      final response = await request.close();
      if (response.statusCode != 200 || response.contentLength > limit) {
        throw const FormatException('cover unavailable');
      }
      final result = BytesBuilder(copy: false);
      await for (final chunk in response) {
        if (result.length + chunk.length > limit) {
          throw const FormatException('cover size');
        }
        result.add(chunk);
      }
      return result.takeBytes();
    }

    try {
      return await read().timeout(const Duration(seconds: 14));
    } finally {
      client.close(force: true);
    }
  }

  // GeoNames city ID -> Commons P18 image of the named Wikidata attraction.
  // These popular destinations can skip the live landmark discovery request.
  static const _featured = <int, Map<String, String>>{
    1846266: {
      'Jeju Hamdeok Beach.jpg': '함덕해수욕장',
      'Three sacred holes in Jeju.JPG': '삼성혈',
      'Manjanggul Lava tube.jpg': '김녕굴·만장굴',
      'Gwandeokjeong Pavilion and Jeju Mok Office 2.JPG': '제주목 관아',
    },
    1841603: {
      'Korea-Gyeongju-Cheomseongdae-04.jpg': '첨성대',
      'Geungnakjeon, Bulguksa 01.jpg': '불국사',
      '동궁과 월지.jpg': '경주 동궁과 월지',
      'Korea-Gyeongju-Seokguram-13.jpg': '석굴암',
    },
    1838524: {
      'Gwangan Bridge1.jpg': '광안대교',
      'Haedong Yonggungsa Temple view on sea.JPG': '해동용궁사',
      'Haeundae Beach in Busan.jpg': '해운대해수욕장',
    },
    // Visit Seoul's first-visit itinerary. Prefer distinct silhouettes. The
    // remaining curated places are used only if a higher-ranked photo fails.
    // https://english.visitseoul.net/mvp/IfyouvisitSeoulforthefirsttime/ENN036597
    1835848: {
      'N Seoul Tower - 20260929.jpg': '남산서울타워',
      'Geunjeongjeon Seoul.jpg': '경복궁 근정전',
      'Dongdaemun Design Plaza at night, Seoul, Korea.jpg': '동대문디자인플라자(DDP)',
      'Bukchon Hanok Village 01.jpg': '북촌한옥마을',
      'Sungnyemun Gate, front, 2013.jpg': '숭례문',
    },
    1850147: {
      'Tokyo Tower 2023.jpg': '도쿄 타워',
      'Tokyo Skytree 2023.jpg': '도쿄 스카이트리',
      'Sensoji 2023.jpg': '센소지',
    },
    2988507: {
      'Tour Eiffel Wikimedia Commons.jpg': '에펠탑',
      'Arc de Triomphe - Août 2026.jpg': '에투알 개선문',
      'Cour Napoléon at night - Louvre.jpg': '루브르 박물관',
    },
  };

  Future<List<dynamic>> _query(String query) async {
    final uri = Uri.https('query.wikidata.org', '/sparql', {
      'query': query,
      'format': 'json',
    });
    final json = jsonDecode(utf8.decode(await _get(uri, 400000)));
    return json['results']['bindings'] as List;
  }

  // GeoNames country IDs are distinct from city IDs. These files are the
  // named Japanese landmarks' Commons images, verified against Wikidata P18.
  static const _japanHighlights = {
    'Kodaki fuji frm shojinko refurb.jpg': '후지산',
    'Himeji Castle, Hyōgo Prefecture; August 2018 (04).jpg': '히메지성',
    'Itsukushima Gate.jpg': '이쓰쿠시마 신사',
    'Water reflection of Kinkaku-ji Temple a sunny day, Kyoto, Japan.jpg':
        '금각사',
  };

  Future<String?> _countryId(WeatherPlace place) async {
    final code = place.countryCode.toUpperCase();
    if (!RegExp(r'^[A-Z]{2}$').hasMatch(code)) return null;
    if (code == 'JP' && place.id == 1861060) return 'Q17';
    final rows = await _query(
      'SELECT ?country WHERE { ?country wdt:P297 "$code"; wdt:P1566 "${place.id}". } LIMIT 2',
    );
    if (rows.length != 1) return null;
    final id = Uri.tryParse(rows.single['country']['value'] as String)
        ?.pathSegments
        .lastOrNull;
    return id != null && RegExp(r'^Q[1-9]\d*$').hasMatch(id) ? id : null;
  }

  Future<List<CityCoverChoice>> _countryChoices(String country) async {
    final choices = <CityCoverChoice>[];
    final names = <String>{};
    final images = <Uri>{};
    void add(List<CityCoverChoice> batch) {
      for (final choice in batch) {
        if (names.contains(choice.title) || images.contains(choice.thumbnail)) {
          continue;
        }
        names.add(choice.title);
        images.add(choice.thumbnail);
        choices.add(choice);
      }
    }

    Object? failure;
    if (country == 'Q17') {
      try {
        add(await _licensedPhotos(_japanHighlights));
      } catch (error) {
        failure = error;
      }
    }
    // First look for internationally documented heritage sites. Countries
    // with few such sites can also offer widely documented physical sights.
    for (final heritage in [true, false]) {
      if (choices.length >= 3) break;
      final pattern = heritage
          ? '?site wdt:P1435 wd:Q9259.'
          : '''
        VALUES ?type { wd:Q570116 wd:Q23413 wd:Q16560 wd:Q12518 wd:Q2977 wd:Q46169 wd:Q33506 wd:Q8502 wd:Q12280 }
        ?site wdt:P31 ?type.''';
      try {
        final rows = await _query('''
SELECT ?siteLabel ?photo WHERE {
  { SELECT DISTINCT ?site ?photo ?rank WHERE {
    hint:Query hint:optimizer "None".
    ${heritage ? pattern : '?site wdt:P17 wd:$country.'}
    ${heritage ? '?site wdt:P17 wd:$country.' : pattern}
    ?site wikibase:sitelinks ?rank; wdt:P18 ?photo.
  } ORDER BY DESC(?rank) ?site ?photo LIMIT 18 }
  SERVICE wikibase:label { bd:serviceParam wikibase:language "ko,en,mul". }
} ORDER BY DESC(?rank) ?site ?photo
''');
        final files = <String, String>{};
        for (final row in rows) {
          final file = _photoFile(row);
          final label = row['siteLabel']?['value'];
          if (file != null &&
              label is String &&
              label.isNotEmpty &&
              !RegExp(r'^Q\d+$').hasMatch(label)) {
            files.putIfAbsent(file, () => label);
          }
        }
        add(await _licensedPhotos(files));
      } catch (error) {
        failure = error;
      }
    }
    if (choices.isEmpty && failure != null) throw failure;
    return choices;
  }

  String? _photoFile(dynamic row) {
    final path = Uri.tryParse(row['photo']?['value']?.toString() ?? '');
    if (path?.host != 'commons.wikimedia.org' || path!.pathSegments.isEmpty) {
      return null;
    }
    final name = path.pathSegments.last.replaceAll('_', ' ');
    if (!RegExp(r'\.jpe?g$', caseSensitive: false).hasMatch(name) ||
        RegExp(
          r'\b(map|diagram|plan|logo|locator|flag|replica)\b|지도|도면',
          caseSensitive: false,
        ).hasMatch(name)) {
      return null;
    }
    return name;
  }

  Future<({String id, String? title})?> _resolveCity(WeatherPlace place) async {
    final code = place.countryCode.toUpperCase();
    if (!RegExp(r'^[A-Z]{2}$').hasMatch(code) ||
        !place.latitude.isFinite ||
        !place.longitude.isFinite) {
      return null;
    }
    final point =
        '"Point(${place.longitude} ${place.latitude})"^^geo:wktLiteral';
    Future<List<dynamic>> resolve(String lookup) => _query('''
SELECT DISTINCT ?city ?title WHERE {
  hint:Query hint:optimizer "None".
  $lookup
  ?city wdt:P17/wdt:P297 "$code"; wdt:P625 ?center.
  FILTER(geof:distance(?center,$point) <= 12)
  OPTIONAL { ?page schema:about ?city; schema:isPartOf <https://en.wikipedia.org/>; schema:name ?title. }
} LIMIT 2
''');
    var rows = await resolve('?city wdt:P1566 "${place.id}".');
    if (rows.isEmpty &&
        place.name.trim().isNotEmpty &&
        place.name.length <= 120) {
      final name = jsonEncode(place.name.trim());
      rows = await resolve(
        '''VALUES ?label { $name@ko $name@en }
        ?city rdfs:label ?label.
        FILTER EXISTS { ?city wdt:P31/wdt:P279* ?type. VALUES ?type { wd:Q486972 wd:Q15284 } }''',
      );
    }
    if (rows.length != 1) return null;
    final id = Uri.parse(rows.single['city']['value'] as String)
        .pathSegments
        .last;
    if (!RegExp(r'^Q[1-9]\d*$').hasMatch(id)) return null;
    return (id: id, title: rows.single['title']?['value'] as String?);
  }

  Future<List<LandmarkImage>> _cityHighlights(String city, String title) async {
    final uri = Uri.https('en.wikipedia.org', '/w/api.php', {
      'action': 'parse',
      'page': title,
      'section': '0',
      'prop': 'wikitext',
      'format': 'json',
      'formatversion': '2',
    });
    final data = jsonDecode(utf8.decode(await _get(uri, 450000)));
    final articles = cityLandmarkArticles(data['parse']['wikitext'] as String);
    if (articles.isEmpty) return [];
    final kinds = landmarkKinds.values
        .expand((list) => list)
        .map((id) => 'wd:$id')
        .join(',');
    final rows = await _query('''
SELECT DISTINCT ?article ?placeLabel ?photo ?kind WHERE {
  hint:Query hint:optimizer "None".
  BIND(wd:$city AS ?city)
  ?city wdt:P17 ?country; wdt:P625 ?center.
  VALUES (?article ?caption) { ${articles.entries.map((e) => '(<${e.key}> ${e.value})').join(' ')} }
  ?article schema:about ?place.
  ?place wdt:P17 ?country; wdt:P625 ?point; wdt:P18 ?photo; wdt:P31/wdt:P279? ?kind.
  FILTER(?kind IN ($kinds))
  FILTER((?caption && geof:distance(?point,?center)<25) || EXISTS { ?place wdt:P131/wdt:P131?/wdt:P131? ?city })
  SERVICE wikibase:label {bd:serviceParam wikibase:language "ko,en,mul".}
} ORDER BY ?article ?photo ?kind LIMIT 350
''');
    final byArticle = <Uri, LandmarkImage>{};
    final groups = landmarkKinds.keys.toList();
    for (final row in rows) {
      final article = Uri.tryParse(row['article']['value'] as String);
      final file = _photoFile(row);
      final name = row['placeLabel']?['value'];
      if (article == null ||
          file == null ||
          name is! String ||
          name.isEmpty ||
          RegExp(r'^Q\d+$').hasMatch(name)) {
        continue;
      }
      final kind = (row['kind']['value'] as String).split('/').last;
      final group = groups.firstWhere((g) => landmarkKinds[g]!.contains(kind));
      final previous = byArticle[article];
      if (previous == null ||
          groups.indexOf(group) < groups.indexOf(previous.group)) {
        byArticle[article] = (name: name, file: file, group: group);
      }
    }
    return [for (final article in articles.keys) ?byArticle[article]];
  }

  Future<Map<String, String>> _heritage(String city) async {
    final query =
        '''
SELECT ?photo ?placeLabel WHERE {
  { SELECT DISTINCT ?place ?photo ?rank WHERE {
    hint:Query hint:optimizer "None".
    BIND(wd:$city AS ?city)
    ?city ^wdt:P131/(^wdt:P131)? ?place. hint:Prior hint:gearing "forward".
    ?place wdt:P1435 wd:Q9259; wdt:P757 ?heritageId; wikibase:sitelinks ?rank.
    ?place wdt:P18 ?photo.
  } ORDER BY DESC(?rank) LIMIT 12 }
  SERVICE wikibase:label { bd:serviceParam wikibase:language "ko,en". }
} ORDER BY DESC(?rank)
''';
    final titles = <String, String>{};
    for (final row in await _query(query)) {
      final name = _photoFile(row);
      final label = row['placeLabel']?['value'];
      if (name != null &&
          label is String &&
          label.isNotEmpty &&
          !RegExp(r'^Q\d+$').hasMatch(label)) {
        titles.putIfAbsent(name, () => label);
      }
    }
    return titles;
  }

  Future<List<CityCoverChoice>> find(WeatherPlace place) async {
    if (place.id <= 0) return [];
    // Legacy selections lack a feature code. Their country name is only a
    // hint; both the original GeoNames ID and ISO code must identify a country.
    if (place.isCountry ||
        (place.featureCode.isEmpty &&
            place.region.isEmpty &&
            place.country.isNotEmpty &&
            place.name == place.country)) {
      final country = await _countryId(place);
      if (country != null) return _countryChoices(country);
      if (place.isCountry) return [];
    }
    final choices = <CityCoverChoice>[];
    final names = <String>{}, photos = <Uri>{};
    void add(Iterable<CityCoverChoice> incoming) {
      for (final choice in incoming) {
        if (names.contains(choice.title) || photos.contains(choice.thumbnail)) {
          continue;
        }
        names.add(choice.title);
        photos.add(choice.thumbnail);
        choices.add(choice);
      }
    }

    final curated = _featured[place.id];
    if (curated != null) add(await _licensedPhotos(curated));
    if (choices.length >= 3) return choices;

    final ({String id, String? title})? city;
    try {
      city = await _resolveCity(place);
    } catch (_) {
      if (choices.isNotEmpty) return choices;
      rethrow;
    }
    if (city == null) return choices;
    Object? failure;
    try {
      final highlights = city.title == null
          ? <LandmarkImage>[]
          : await _cityHighlights(city.id, city.title!);
      final files = {for (final h in highlights.take(30)) h.file: h.name};
      final licensed = await _licensedPhotos(files);
      final byName = {for (final choice in licensed) choice.title: choice};
      final ranked = distinctLandmarks(
        highlights.where((h) => byName.containsKey(h.name)).toList(),
      );
      add(ranked.map((h) => byName[h.name]!));
    } catch (error) {
      failure = error;
    }
    if (choices.length < 3) {
      try {
        add(await _licensedPhotos(await _heritage(city.id)));
      } catch (error) {
        failure = error;
      }
    }
    if (choices.isEmpty && failure != null) throw failure;
    return choices;
  }

  Future<List<CityCoverChoice>> _licensedPhotos(
    Map<String, String> titles,
  ) async {
    if (titles.isEmpty) return [];
    final data = jsonDecode(
      utf8.decode(
        await _get(
          Uri.https('commons.wikimedia.org', '/w/api.php', {
            'action': 'query',
            'format': 'json',
            'formatversion': '2',
            'prop': 'imageinfo',
            'titles': titles.keys.map((name) => 'File:$name').join('|'),
            'iiprop': 'url|extmetadata',
            'iiurlwidth': '800',
            'iiextmetadatafilter':
                'Artist|Attribution|LicenseShortName|LicenseUrl',
          }),
          400000,
        ),
      ),
    );
    return parsePages(data['query']['pages'] as List, titles);
  }

  static List<CityCoverChoice> parsePages(
    List<dynamic> pages,
    Map<String, String> landmarks,
  ) {
    final choices = <CityCoverChoice>[];
    final seen = <Uri>{};
    final pagesByTitle = {
      for (final page in pages)
        if (page['title'] is String)
          (page['title'] as String)
                  .replaceFirst('File:', '')
                  .replaceAll('_', ' '):
              page,
    };
    final named = <String>{};
    for (final entry in landmarks.entries) {
      final page = pagesByTitle[entry.key];
      if (page == null || named.contains(entry.value)) continue;
      final infos = page['imageinfo'];
      if (infos is! List || infos.isEmpty) continue;
      final info = infos.first;
      String meta(String key) =>
          (info['extmetadata']?[key]?['value']?.toString() ?? '')
              .replaceAll(RegExp('<[^>]*>'), '')
              .replaceAll('&amp;', '&')
              .replaceAll('&quot;', '"')
              .replaceAll('&#039;', "'")
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
      final url = Uri.tryParse(info['thumburl']?.toString() ?? '');
      final source = Uri.tryParse(info['descriptionurl']?.toString() ?? '');
      final license = meta('LicenseShortName');
      final licenseUrl = meta('LicenseUrl');
      final author = meta('Attribution').isEmpty
          ? meta('Artist')
          : meta('Attribution');
      if (url?.scheme != 'https' ||
          !const {
            'upload.wikimedia.org',
            'thumb.wikimedia.org',
          }.contains(url!.host) ||
          source?.scheme != 'https' ||
          source!.host != 'commons.wikimedia.org') {
        continue;
      }
      if (!RegExp(
        r'^(CC BY(-SA)? [\d.]+|CC0|Public domain)$',
        caseSensitive: false,
      ).hasMatch(license)) {
        continue;
      }
      if (license.startsWith('CC BY') &&
          (author.isEmpty ||
              !licenseUrl.contains('creativecommons.org/licenses/'))) {
        continue;
      }
      if (!seen.add(url)) continue;
      final title = (page['title'] as String).replaceFirst('File:', '');
      final credit = [
        title,
        if (author.isNotEmpty) author,
        license,
        if (licenseUrl.isNotEmpty) licenseUrl,
        source.toString(),
        '표지 크기에 맞게 표시',
      ].join('\n');
      named.add(entry.value);
      choices.add(CityCoverChoice(entry.value, credit, url));
    }
    return choices;
  }

  Future<TripCoverData> load(CityCoverChoice choice) async => TripCoverData(
    await _boundedImage(await _get(choice.thumbnail, 5 * 1024 * 1024)),
    credit: choice.credit,
    landmarkName: choice.title,
  );

  Future<TripCoverData?> pickGallery() async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1024,
      maxHeight: 1024,
      imageQuality: 85,
    );
    if (file == null) return null;
    if (await file.length() > 12 * 1024 * 1024) {
      throw const FormatException('cover size');
    }
    return TripCoverData(await _boundedImage(await file.readAsBytes()));
  }

  static Future<Uint8List> _boundedImage(Uint8List original) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(original);
    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      try {
        final wide = descriptor.width >= descriptor.height;
        final longest = wide ? descriptor.width : descriptor.height;
        for (final limit in [960, 640, 400]) {
          final target = longest.clamp(1, limit);
          final codec = await descriptor.instantiateCodec(
            targetWidth: wide ? target : null,
            targetHeight: wide ? null : target,
          );
          try {
            final image = (await codec.getNextFrame()).image;
            try {
              if (longest <= limit &&
                  original.length <= TripCoverData.maxBytes &&
                  original.length > 2 &&
                  original[0] == 255 &&
                  original[1] == 216) {
                return original;
              }
              final data = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              if (data != null &&
                  data.lengthInBytes <= TripCoverData.maxBytes) {
                return data.buffer.asUint8List(
                  data.offsetInBytes,
                  data.lengthInBytes,
                );
              }
            } finally {
              image.dispose();
            }
          } finally {
            codec.dispose();
          }
        }
        throw const FormatException('cover size');
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
  }
}
