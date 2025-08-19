class Room {
  final String id;
  final String roomCode;
  final String adminId;
  final bool isPublic;
  final int maxPlayers;
  final int questionsCount;
  final int timePerQuestion;
  final String status;
  final int currentQuestion;
  final DateTime createdAt;

  Room({
    required this.id,
    required this.roomCode,
    required this.adminId,
    required this.isPublic,
    required this.maxPlayers,
    required this.questionsCount,
    required this.timePerQuestion,
    required this.status,
    required this.currentQuestion,
    required this.createdAt,
  });

  factory Room.fromJson(Map<String, dynamic> json) {
    return Room(
      id: json['id'],
      roomCode: json['room_code'],
      adminId: json['admin_id'],
      isPublic: json['is_public'],
      maxPlayers: json['max_players'],
      questionsCount: json['questions_count'],
      timePerQuestion: json['time_per_question'],
      status: json['status'],
      currentQuestion: json['current_question'],
      createdAt: DateTime.parse(json['created_at']),
    );
  }
}

// lib/models/question.dart
class GameQuestion {
  final String id;
  final String questionText;
  final String answer;
  final List<String> hints;

  GameQuestion({
    required this.id,
    required this.questionText,
    required this.answer,
    required this.hints,
  });

  factory GameQuestion.fromJson(Map<String, dynamic> json) {
    return GameQuestion(
      id: json['id'],
      questionText: json['question_text'],
      answer: json['answer'],
      hints: [
        json['hint1'],
        json['hint2'],
        json['hint3'],
        json['hint4'],
        json['hint5'],
      ],
    );
  }
}

// lib/models/participant.dart
class RoomParticipant {
  final String id;
  final String roomId;
  final String userId;
  final String username;
  final bool isOnline;
  final int totalScore;
  final DateTime lastSeen;

  RoomParticipant({
    required this.id,
    required this.roomId,
    required this.userId,
    required this.username,
    required this.isOnline,
    required this.totalScore,
    required this.lastSeen,
  });

  factory RoomParticipant.fromJson(Map<String, dynamic> json) {
    return RoomParticipant(
      id: json['id'],
      roomId: json['room_id'],
      userId: json['user_id'],
      username: json['username'],
      isOnline: json['is_online'],
      totalScore: json['total_score'],
      lastSeen: DateTime.parse(json['last_seen']),
    );
  }
}