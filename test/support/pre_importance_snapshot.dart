// Project the pre-v12 contract when comparing legacy migration fixtures.
// The new columns, defaults and CHECKs have dedicated v12 and v13 tests.
List<Map<String, Object?>> beforeImportanceRows(
  Iterable<Map<String, Object?>> rows,
) => [for (final row in beforePlanningRows(rows)) row..remove('is_important')];

List<Map<String, Object?>> beforePlanningRows(
  Iterable<Map<String, Object?>> rows,
) => [
  for (final row in rows)
    Map.of(row)
      ..remove('destination')
      ..remove('start_date')
      ..remove('end_date')
      ..remove('weather_selection')
      ..remove('category')
      ..remove('suggested_category')
      ..remove('bounding_box'),
];

Map<String, Object?> beforeImportanceDdl(Map<String, Object?> row) {
  row = beforePlanningDdl(row);
  if (row['name'] != 'packing_items' || row['sql'] is! String) return row;
  return {
    ...row,
    'sql': (row['sql'] as String).replaceAll(
      ', is_important INTEGER NOT NULL DEFAULT 0 CHECK(is_important IN (0, 1))',
      '',
    ),
  };
}

Map<String, Object?> beforePlanningDdl(Map<String, Object?> row) {
  const datePattern = '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]';
  const categories =
      "'unclassified','documents','clothing','toiletries','electronics','other'";
  const additions = {
    'trips': [
      'weather_selection TEXT',
      "destination TEXT NOT NULL DEFAULT '' CHECK(destination=trim(destination))",
      "start_date TEXT CHECK(start_date IS NULL OR start_date GLOB '$datePattern')",
      "end_date TEXT CHECK((start_date IS NULL AND end_date IS NULL) OR (start_date IS NOT NULL AND end_date IS NOT NULL AND end_date GLOB '$datePattern' AND end_date>=start_date))",
    ],
    'packing_items': [
      "category TEXT NOT NULL DEFAULT 'unclassified' CHECK(category IN ($categories))",
    ],
    'open_analysis_subjects': [
      'suggested_category TEXT CHECK(suggested_category IS NULL OR suggested_category IN ($categories))',
    ],
    'open_photo_findings': [
      'bounding_box TEXT CHECK(bounding_box IS NULL OR length(bounding_box)<=256)',
    ],
  };
  final columns = additions[row['name']];
  if (columns == null || row['sql'] is! String) return row;
  var sql = row['sql'] as String;
  for (final column in columns) {
    sql = sql.replaceFirst(', $column', '');
  }
  return {...row, 'sql': sql};
}
