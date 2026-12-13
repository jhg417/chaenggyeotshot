import 'dart:convert';

import '../analysis/analysis_models.dart';

typedef TravelAssistantHistoryEntry = ({
  String question,
  TravelAssistantAdvice advice,
});

class TravelAssistantInput {
  const TravelAssistantInput({
    required this.ownerId,
    required this.question,
    this.destination = '',
    this.schedule = '',
    this.weather = '',
    this.itemNames = const [],
    this.history = const [],
  });

  final String ownerId, question, destination, schedule, weather;
  final List<String> itemNames;
  final List<TravelAssistantHistoryEntry> history;

  String _json() => jsonEncode({
    'question': question,
    if (destination.isNotEmpty) 'destination': destination,
    if (schedule.isNotEmpty) 'schedule': schedule,
    if (weather.isNotEmpty) 'weather': weather,
    if (itemNames.isNotEmpty) 'itemNames': itemNames,
    if (history.isNotEmpty)
      'history': [
        for (final turn in history)
          {'question': turn.question, ...turn.advice.toJson()},
      ],
  });

  // Keep a contiguous suffix of complete turns so the optional preview and
  // follow-up question retain the order and meaning of the conversation.
  TravelAssistantInput withRecentHistory(
    List<TravelAssistantHistoryEntry> turns,
  ) {
    encodePayload();
    var result = this;
    for (final turn in turns.reversed) {
      final candidate = TravelAssistantInput(
        ownerId: ownerId,
        question: question,
        destination: destination,
        schedule: schedule,
        weather: weather,
        itemNames: itemNames,
        history: List.unmodifiable([turn, ...result.history]),
      );
      if (utf8.encode(candidate._json()).length > 12000) break;
      result = candidate;
    }
    return result;
  }

  String encodePayload() {
    if (question.trim().isEmpty ||
        question.runes.length > 320 ||
        itemNames.length > 20 ||
        itemNames.any((name) => name.trim().isEmpty)) {
      throw const AnalysisFailure('INVALID_INPUT');
    }
    final encoded = _json();
    if (utf8.encode(encoded).length > 12000) {
      throw const AnalysisFailure('INVALID_INPUT');
    }
    return encoded;
  }
}

class TravelAssistantSuggestion {
  const TravelAssistantSuggestion(this.name, this.reason);

  final String name, reason;
}

class TravelAssistantAdvice {
  const TravelAssistantAdvice(this.answer, this.suggestions);

  final String answer;
  final List<TravelAssistantSuggestion> suggestions;

  Map<String, Object> toJson() => {
    'answer': answer,
    'suggestions': [
      for (final item in suggestions)
        {'name': item.name, 'reason': item.reason},
    ],
  };

  static TravelAssistantAdvice parse(String text) {
    try {
      if (utf8.encode(text).length > 16000) throw const FormatException();
      final body = jsonDecode(text);
      if (body is! Map<String, dynamic> ||
          body.length != 2 ||
          body['suggestions'] is! List) {
        throw const FormatException();
      }
      final answer = _text(body['answer'], 600);
      final rows = body['suggestions'] as List;
      if (rows.length > 8) throw const FormatException();
      final seen = <String>{};
      final suggestions = <TravelAssistantSuggestion>[];
      for (final row in rows) {
        if (row is! Map<String, dynamic> || row.length != 2) {
          throw const FormatException();
        }
        final name = _text(row['name'], 80);
        if (seen.add(normalizeTravelItemName(name))) {
          suggestions.add(
            TravelAssistantSuggestion(name, _text(row['reason'], 140)),
          );
        }
      }
      return TravelAssistantAdvice(answer, List.unmodifiable(suggestions));
    } on FormatException {
      throw const AnalysisFailure('INVALID_AI_RESPONSE');
    }
  }

  static String _text(Object? value, int limit) {
    if (value is! String ||
        value.trim().isEmpty ||
        value.runes.length > limit ||
        RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]').hasMatch(value)) {
      throw const FormatException();
    }
    return value.trim();
  }
}

String normalizeTravelItemName(String name) =>
    name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

abstract interface class TravelAssistantGateway {
  Future<TravelAssistantAdvice> askTravelAssistant(TravelAssistantInput input);
}
