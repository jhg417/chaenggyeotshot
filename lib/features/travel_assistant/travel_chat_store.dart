import 'travel_assistant_gateway.dart';

class TravelChatTurn {
  const TravelChatTurn({
    required this.id,
    required this.question,
    required this.advice,
  });

  final String id;
  final String question;
  final TravelAssistantAdvice advice;
}

abstract interface class TravelChatStore {
  Future<List<TravelChatTurn>> loadChat(String ownerId, int tripId);

  Future<void> saveChat(
    String ownerId,
    int tripId,
    TravelChatTurn turn,
    bool Function() isCurrent,
  );
}
