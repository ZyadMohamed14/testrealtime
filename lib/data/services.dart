import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:testsupabserealtime/domain/modles.dart';

class GameService {
  // Private constructor
  GameService._internal();

  // The single instance
  static final GameService _instance = GameService._internal();
  final SupabaseClient _client = Supabase.instance.client;

  // Factory constructor to return the same instance
  factory GameService() {
    print('create GameService with addressed $_instance');
    return _instance;
  }

  // Example method
  void startGame() {
    print("Game started!");
  }
  String _generateRoomCode() {
    final random = Random();
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    return List.generate(6, (index) => chars[random.nextInt(chars.length)]).join();
  }
  Future<Room> createRoom({
    required bool isPublic,
    required int questionsCount,
    required int timePerQuestion,
    required int maxPlayers,
  })async {
    final roomCode = _generateRoomCode();
    final userId = _client.auth.currentUser!.id;

    final response = await _client.from('rooms').insert({
      'room_code': roomCode,
      'admin_id': userId,
      'is_public': isPublic,
      'questions_count': questionsCount,
      'time_per_question': timePerQuestion,
      'max_players': maxPlayers,
    }).select().single();

    // Add creator as participant
    await _client.from('room_participants').insert({
      'room_id': response['id'],
      'user_id': userId,
      'username': _client.auth.currentUser!.userMetadata?['username'] ?? 'Player',
    });

    return Room.fromJson(response);
  }
  Future<Room> joinRoom(String roomCode, String username) async {
    final userId = _client.auth.currentUser!.id;

    // Get room
    final roomResponse = await _client
        .from('rooms')
        .select()
        .eq('room_code', roomCode)
        .single();

    // Check if room is full
    // final participantsCount = await _client
    //     .from('room_participants')
    //     .select()
    //     .eq('room_id', roomResponse['id'])
    //     .count();



    // Join room
    await _client.from('room_participants').insert({
      'room_id': roomResponse['id'],
      'user_id': userId,
      'username': username,
    });
    print('room response $roomResponse');
    return Room.fromJson(roomResponse);
  }
}
