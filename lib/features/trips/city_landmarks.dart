// Only article links in the selected city's lead are evidence. Photo captions
// take priority over references in the introductory prose.
Map<Uri, bool> cityLandmarkArticles(String lead) {
  final clean = lead.replaceAll(
    RegExp(
      r'<!--.*?-->|<ref\b[^>]*?/>|<ref\b[^>]*>.*?</ref>',
      dotAll: true,
      caseSensitive: false,
    ),
    '',
  );
  final captions = RegExp(
    r'^\s*\|\s*(?:caption\d*|image_caption|image caption|image_skyline_caption)\s*=([^\n]+)',
    multiLine: true,
    caseSensitive: false,
  );
  final links = RegExp(r'\[\[([^\]|#]+)(?:\|[^\]]*)?\]\]');
  final result = <Uri, bool>{};
  var encodedLength = 0;
  void collect(String source, {required bool caption}) {
    for (final link in links.allMatches(source)) {
      final name = link[1]!.trim();
      if (name.isEmpty ||
          name.contains(RegExp(r'[:<>\[\]{}\\]')) ||
          name.length > 100) {
        continue;
      }
      final uri = Uri.https(
        'en.wikipedia.org',
        '/wiki/${name.replaceAll(' ', '_')}',
      );
      if (result.containsKey(uri) ||
          result.length >= 40 ||
          encodedLength + uri.toString().length > 3400) {
        continue;
      }
      result[uri] = caption;
      encodedLength += uri.toString().length;
    }
  }

  for (final caption in captions.allMatches(clean)) {
    collect(caption[1]!, caption: true);
  }
  // Skip infobox fields (e.g. sister cities), navigation and footnotes.
  for (final line in clean.split('\n')) {
    if (line.startsWith("'''") ||
        RegExp(r'^[A-Z\u00c0-\u024f]').hasMatch(line)) {
      collect(line, caption: false);
    }
  }
  return result;
}

// One-hop subclasses also match, e.g. an opera house as a theatre building.
// The group order resolves places with several types, preferring specific ones.
const landmarkKinds = <String, List<String>>{
  'tower': ['Q12518', 'Q1798641', 'Q11303'],
  'bridge': ['Q12280'],
  'historic': ['Q23413', 'Q16560', 'Q839954'],
  'religious': ['Q2977', 'Q44539', 'Q16970', 'Q32815'],
  'culture': ['Q24354', 'Q33506', 'Q207694'],
  'nature': ['Q40080', 'Q22698', 'Q46169', 'Q8502', 'Q8072', 'Q35509'],
  'public space': ['Q174782', 'Q483453', 'Q4989906', 'Q860861'],
  'architecture': ['Q41176'],
  'landmark': ['Q9259', 'Q570116'],
};

typedef LandmarkImage = ({String name, String file, String group});

// Keep the priority order while giving each kind a first opportunity.
List<LandmarkImage> distinctLandmarks(List<LandmarkImage> candidates) {
  final groups = <String>{};
  final seenNames = <String>{};
  final seenFiles = <String>{};
  final first = <LandmarkImage>[], rest = <LandmarkImage>[];
  for (final item in candidates) {
    if (seenNames.contains(item.name) || seenFiles.contains(item.file)) {
      continue;
    }
    seenNames.add(item.name);
    seenFiles.add(item.file);
    (groups.add(item.group) ? first : rest).add(item);
  }
  return [...first, ...rest];
}
