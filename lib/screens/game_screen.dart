import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/services.dart';
import '../domain/modles.dart';

class GameScreen extends StatefulWidget {
  final String roomId;
  final bool isAdmin;

  const GameScreen({
    Key? key,
    required this.roomId,
    this.isAdmin = false,
  }) : super(key: key);

  @override
  _GameScreenState createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initializeGame();
  }

  final GameService _gameService = GameService();
  final SupabaseClient _supabase = Supabase.instance.client;
  // Subscriptions
  RealtimeChannel? _roomChannel;
  RealtimeChannel? _participantsChannel;
  RealtimeChannel? _gameSessionChannel;

  // Game State
  Map<String, dynamic>? _currentRoom;
  List<Map<String, dynamic>> _participants = [];
  Map<String, dynamic>? _currentGameSession;
  Map<String, dynamic>? _currentQuestion;
  List<Map<String, dynamic>> _playerAnswers = [];
  // UI State
  bool _isLoading = true;
  String? _errorMessage;
  Timer? _questionTimer;
  int _remainingTime = 0;

  // Answer submission
  final TextEditingController _answerController = TextEditingController();
  bool _hasAnswered = false;
  List<String> _revealedHints = [];

  Future<void> _initializeGame() async {
    try {
      await _loadInitialData();
      await _setupRealtimeSubscriptions();
    //  await _updateOnlineStatus(true);
    } catch (error) {
      setState(() {
        _errorMessage = error.toString();
        _isLoading = false;
      });
    }
  }
  Future<void> _loadInitialData() async {
    // Load room data
    final roomResponse = await _supabase
        .from('rooms')
        .select()
        .eq('id', widget.roomId)
        .single();

    _currentRoom = roomResponse;

    // Load participants
    final participantsResponse = await _supabase
        .from('room_participants')
        .select()
        .eq('room_id', widget.roomId)
        .order('joined_at');

    _participants = List<Map<String, dynamic>>.from(participantsResponse);

    // Load current game session if exists
    final sessionResponse = await _supabase
        .from('game_sessions')
        .select('*, questions(*)')
        .eq('room_id', widget.roomId)
        .eq('status', 'active')
        .maybeSingle();

    if (sessionResponse != null) {
      _currentGameSession = sessionResponse;
      _currentQuestion = sessionResponse['questions'];
      await _loadPlayerAnswersForCurrentQuestion();
    }

    setState(() {
      _isLoading = false;
    });
  }
  Future<void> _loadPlayerAnswersForCurrentQuestion() async {
    if (_currentGameSession == null) return;

    final answersResponse = await _supabase
        .from('player_answers')
        .select('*, room_participants(username)')
        .eq('session_id', _currentGameSession!['id']);

    setState(() {
      _playerAnswers = List<Map<String, dynamic>>.from(answersResponse);
      _hasAnswered = _playerAnswers.any((answer) =>
      answer['user_id'] == _supabase.auth.currentUser?.id);
    });
  }
  Future<void> _setupRealtimeSubscriptions() async {
    // Subscribe to room changes
    _roomChannel = _supabase.channel('room_${widget.roomId}')
      ..onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'rooms',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'id',
            value: widget.roomId,
          ),
          callback: (payload) => _handleRoomUpdate(payload))
      ..subscribe();

    // Subscribe to participants changes
    _participantsChannel = _supabase.channel('participants_${widget.roomId}')
      ..onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'room_participants',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'room_id',
            value: widget.roomId,
          ),
          callback: (payload) => _handleParticipantUpdate(payload))
      ..subscribe();

    // Subscribe to game sessions
    _gameSessionChannel = _supabase.channel('game_session_${widget.roomId}')
      ..onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'game_sessions',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'room_id',
            value: widget.roomId,
          ),
          callback: (payload) => _handleGameSessionUpdate(payload))
      ..subscribe();

    // Subscribe to player answers for real-time answer updates
    _supabase.channel('answers_${widget.roomId}')
      ..onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'player_answers',
          callback: (payload) => _handlePlayerAnswerUpdate(payload))
      ..subscribe();
  }
  void _handleRoomUpdate(PostgresChangePayload payload) {
    if (payload.eventType == PostgresChangeEvent.update) {
      setState(() {
        _currentRoom = payload.newRecord;
      });
    }
  }
  void _handleParticipantUpdate(PostgresChangePayload payload) async {
    // Reload participants to get fresh data
    final participantsResponse = await _supabase
        .from('room_participants')
        .select()
        .eq('room_id', widget.roomId)
        .order('joined_at');

    setState(() {
      _participants = List<Map<String, dynamic>>.from(participantsResponse);
    });
  }
  void _handleGameSessionUpdate(PostgresChangePayload payload) async {
    if (payload.eventType == PostgresChangeEvent.insert ||
        payload.eventType == PostgresChangeEvent.update) {
      // Load the full session with question data
      final sessionResponse = await _supabase
          .from('game_sessions')
          .select('*, questions(*)')
          .eq('id', payload.newRecord['id'])
          .single();

      setState(() {
        _currentGameSession = sessionResponse;
        _currentQuestion = sessionResponse['questions'];
        _hasAnswered = false;
        _revealedHints = [];
        _answerController.clear();
      });

      await _loadPlayerAnswersForCurrentQuestion();
      _startQuestionTimer();
    }
  }
  void _handlePlayerAnswerUpdate(PostgresChangePayload payload) async {
    // Only update if it's for the current session
    if (_currentGameSession != null &&
        payload.newRecord['session_id'] == _currentGameSession!['id']) {
      await _loadPlayerAnswersForCurrentQuestion();
    }
  }

  void _startQuestionTimer() {
    _questionTimer?.cancel();
    if (_currentRoom == null) return;

    setState(() {
      _remainingTime = _currentRoom!['time_per_question'] ?? 15;
    });

    _questionTimer = Timer.periodic(Duration(seconds: 1), (timer) {
      setState(() {
        _remainingTime--;
      });

      if (_remainingTime <= 0) {
        timer.cancel();
        // Auto-submit empty answer if not answered
        if (!_hasAnswered) {
          _submitAnswer('');
        }
      }
    });
  }

  Future<void> _startGame() async {
    if (!widget.isAdmin) return;

    try {
      // Get random questions
      final questionsResponse = await _supabase
          .from('questions')
          .select()
          .limit(_currentRoom!['questions_count'] ?? 10);

      final questions = List<Map<String, dynamic>>.from(questionsResponse);
      if (questions.isEmpty) {
        throw Exception('No questions available');
      }

      // Update room status to playing
      await _supabase
          .from('rooms')
          .update({
        'status': 'playing',
        'current_question': 1,
      })
          .eq('id', widget.roomId);

      // Create first game session
      await _createGameSession(questions[0], 1);

    } catch (error) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error starting game: $error'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }
  Future<void> _updateOnlineStatus(bool isOnline) async {
    try {
      await _supabase
          .from('room_participants')
          .update({
        'is_online': isOnline,
        'last_seen': DateTime.now().toIso8601String(),
      })
          .eq('room_id', widget.roomId)
          .eq('user_id', _supabase.auth.currentUser!.id);
    } catch (error) {
      print('Error updating online status: $error');
    }
  }
  Future<void> _createGameSession(Map<String, dynamic> question, int questionNumber) async {
    final timePerQuestion = _currentRoom!['time_per_question'] ?? 15;
    final endsAt = DateTime.now().add(Duration(seconds: timePerQuestion));

    await _supabase.from('game_sessions').insert({
      'room_id': widget.roomId,
      'question_id': question['id'],
      'question_number': questionNumber,
      'ends_at': endsAt.toIso8601String(),
      'status': 'active',
    });
  }

  Future<void> _submitAnswer(String answer) async {
    if (_hasAnswered || _currentGameSession == null) return;

    try {
      final isCorrect = answer.toLowerCase().trim() ==
          _currentQuestion!['answer'].toLowerCase().trim();

      int pointsEarned = 0;
      if (isCorrect) {
        // Calculate points based on time and hints used
        final basePoints = 100;
        final timeBonus = (_remainingTime / (_currentRoom!['time_per_question'] ?? 15) * 50).round();
        final hintPenalty = _revealedHints.length * 10;
        pointsEarned = basePoints + timeBonus - hintPenalty;
        pointsEarned = pointsEarned.clamp(10, 150); // Min 10, max 150 points
      }

      await _supabase.from('player_answers').insert({
        'session_id': _currentGameSession!['id'],
        'user_id': _supabase.auth.currentUser!.id,
        'question_id': _currentQuestion!['id'],
        'answer_text': answer,
        'is_correct': isCorrect,
        'points_earned': pointsEarned,
        'hints_used': _revealedHints.length,
        'hints_revealed': _revealedHints,
        'answered_at': DateTime.now().toIso8601String(),
      });

      // Update total score
      await _supabase.rpc('update_participant_score', params: {
        'p_room_id': widget.roomId,
        'p_user_id': _supabase.auth.currentUser!.id,
        'p_points': pointsEarned,
      });

      setState(() {
        _hasAnswered = true;
      });

    } catch (error) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error submitting answer: $error'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _revealHint(int hintNumber) async {
    if (_revealedHints.contains('hint$hintNumber')) return;

    setState(() {
      _revealedHints.add('hint$hintNumber');
    });
  }

  Future<void> _nextQuestion() async {
    if (!widget.isAdmin) return;

    final currentQuestionNum = _currentRoom!['current_question'] ?? 0;
    final totalQuestions = _currentRoom!['questions_count'] ?? 10;

    if (currentQuestionNum >= totalQuestions) {
      // Game finished
      await _endGame();
      return;
    }

    // Get next question
    final questionsResponse = await _supabase
        .from('questions')
        .select()
        .neq('id', _currentQuestion!['id'])
        .limit(1);

    if (questionsResponse.isNotEmpty) {
      final nextQuestion = questionsResponse[0];
      final nextQuestionNumber = currentQuestionNum + 1;

      // Update room current question
      await _supabase
          .from('rooms')
          .update({'current_question': nextQuestionNumber})
          .eq('id', widget.roomId);

      // Create new game session
      await _createGameSession(nextQuestion, nextQuestionNumber);
    }
  }

  Future<void> _endGame() async {
    if (!widget.isAdmin) return;

    await _supabase
        .from('rooms')
        .update({'status': 'finished'})
        .eq('id', widget.roomId);

    // End current session
    if (_currentGameSession != null) {
      await _supabase
          .from('game_sessions')
          .update({'status': 'finished'})
          .eq('id', _currentGameSession!['id']);
    }
  }

  void _cleanup() {
    _questionTimer?.cancel();
    _roomChannel?.unsubscribe();
    _participantsChannel?.unsubscribe();
    _gameSessionChannel?.unsubscribe();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _updateOnlineStatus(false);
        break;
      case AppLifecycleState.resumed:
        _updateOnlineStatus(true);
        break;
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        appBar: AppBar(title: Text('Loading Game...')),
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (_errorMessage != null) {
      return Scaffold(
        appBar: AppBar(title: Text('Error')),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.error, size: 80, color: Colors.red),
              SizedBox(height: 20),
              Text(
                'Error: $_errorMessage',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16),
              ),
              SizedBox(height: 20),
              ElevatedButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text('Go Back'),
              ),
            ],
          ),
        ),
      );
    }

    if (_currentRoom == null) {
      return Scaffold(
        appBar: AppBar(title: Text('Game')),
        body: Center(child: Text('Room not found')),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text('Game Room'),
        backgroundColor: _currentRoom!['status'] == 'waiting'
            ? Colors.orange
            : _currentRoom!['status'] == 'playing'
            ? Colors.green
            : Colors.grey,
        actions: [
          if (widget.isAdmin && _currentRoom!['status'] == 'playing')
            IconButton(
              icon: Icon(Icons.skip_next),
              onPressed: _nextQuestion,
              tooltip: 'Next Question',
            ),
        ],
      ),
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.blue.shade50,
              Colors.white,
            ],
          ),
        ),
        child: Padding(
          padding: EdgeInsets.all(20),
          child: SingleChildScrollView(
            child: _currentRoom!['status'] == 'waiting'
                ? _buildWaitingRoom()
                : _currentRoom!['status'] == 'playing'
                ? _buildGamePlay()
                : _buildGameFinished(),
          ),
        ),
      ),
    );
  }
  Widget _buildWaitingRoom() {
    return Column(
      children: [
        Text(
          'Room Code: ${_currentRoom!['room_code']}',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.bold,
            letterSpacing: 4,
          ),
        ),
        SizedBox(height: 20),
        Text(
          'Waiting for players...',
          style: TextStyle(fontSize: 18, color: Colors.grey[600]),
        ),
        SizedBox(height: 30),
        _buildParticipantsList(),
        if (widget.isAdmin) ...[
          SizedBox(height: 30),
          ElevatedButton(
            onPressed: _participants.length >= 2 ? _startGame : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.green,
              minimumSize: Size(double.infinity, 50),
            ),
            child: Text(
              'Start Game (${_participants.length} players)',
              style: TextStyle(fontSize: 18),
            ),
          ),
        ],
      ],
    );
  }
  Widget _buildGamePlay() {
    if (_currentQuestion == null) {
      return Center(child: CircularProgressIndicator());
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Timer and Progress
        Card(
          color: _remainingTime <= 5 ? Colors.red.shade100 : Colors.blue.shade50,
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Question ${_currentRoom!['current_question']}/${_currentRoom!['questions_count']}',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: _remainingTime <= 5 ? Colors.red : Colors.blue,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '${_remainingTime}s',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        SizedBox(height: 20),

        // Question
        Card(
          child: Padding(
            padding: EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Question:',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.grey[600],
                  ),
                ),
                SizedBox(height: 10),
                Text(
                  _currentQuestion!['question_text'],
                  style: TextStyle(fontSize: 18),
                ),
              ],
            ),
          ),
        ),

        SizedBox(height: 20),

        // Hints
        if (_revealedHints.isNotEmpty) ...[
          Card(
            color: Colors.yellow.shade50,
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Hints:',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  SizedBox(height: 8),
                  ..._revealedHints.map((hintKey) => Padding(
                    padding: EdgeInsets.only(bottom: 4),
                    child: Text('• ${_currentQuestion![hintKey]}'),
                  )),
                ],
              ),
            ),
          ),
          SizedBox(height: 20),
        ],

        // Hint buttons
        if (!_hasAnswered && _revealedHints.length < 5) ...[
          Wrap(
            spacing: 8,
            children: List.generate(5, (index) {
              final hintKey = 'hint${index + 1}';
              final isRevealed = _revealedHints.contains(hintKey);

              return ElevatedButton(
                onPressed: isRevealed ? null : () => _revealHint(index + 1),
                style: ElevatedButton.styleFrom(
                  backgroundColor: isRevealed ? Colors.grey : Colors.orange,
                ),
                child: Text('Hint ${index + 1}'),
              );
            }),
          ),
          SizedBox(height: 20),
        ],

        // Answer input
        if (!_hasAnswered) ...[
          Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Your Answer:',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  SizedBox(height: 10),
                  TextField(
                    controller: _answerController,
                    decoration: InputDecoration(
                      hintText: 'Type your answer here...',
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (value) => _submitAnswer(value),
                  ),
                  SizedBox(height: 10),
                  ElevatedButton(
                    onPressed: () => _submitAnswer(_answerController.text),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.blue,
                      minimumSize: Size(double.infinity, 45),
                    ),
                    child: Text('Submit Answer'),
                  ),
                ],
              ),
            ),
          ),
        ] else ...[
          Card(
            color: Colors.green.shade50,
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Answer submitted! Waiting for other players...',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Colors.green.shade700,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ],

        SizedBox(height: 20),

        // Players who answered
        _buildAnsweredPlayersList(),

        if (widget.isAdmin && _allPlayersAnswered()) ...[
          SizedBox(height: 20),
          ElevatedButton(
            onPressed: _nextQuestion,
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.purple,
              minimumSize: Size(double.infinity, 50),
            ),
            child: Text(
              'Next Question',
              style: TextStyle(fontSize: 18),
            ),
          ),
        ],
      ],
    );
  }
  Widget _buildAnsweredPlayersList() {
    final answeredUsers = _playerAnswers.map((answer) => answer['user_id']).toSet();
    final unansweredPlayers = _participants.where((p) =>
    !answeredUsers.contains(p['user_id'])).toList();

    return Card(
      child: Padding(
        padding: EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Players Status (${_playerAnswers.length}/${_participants.length} answered)',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            SizedBox(height: 10),
            ...(_playerAnswers.map((answer) => Padding(
              padding: EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Icon(
                    answer['is_correct'] ? Icons.check_circle : Icons.cancel,
                    color: answer['is_correct'] ? Colors.green : Colors.red,
                    size: 20,
                  ),
                  SizedBox(width: 8),
                  Text('${answer['room_participants']['username']} - ${answer['points_earned']} pts'),
                ],
              ),
            ))),
            ...unansweredPlayers.map((player) => Padding(
              padding: EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Icon(Icons.hourglass_empty, color: Colors.orange, size: 20),
                  SizedBox(width: 8),
                  Text('${player['username']} - waiting...'),
                ],
              ),
            )),
          ],
        ),
      ),
    );
  }

  Widget _buildGameFinished() {
    // Sort participants by score
    final sortedParticipants = List<Map<String, dynamic>>.from(_participants)
      ..sort((a, b) => (b['total_score'] ?? 0).compareTo(a['total_score'] ?? 0));

    return Column(
      children: [
        Icon(
          Icons.emoji_events,
          size: 80,
          color: Colors.yellow,
        ),
        SizedBox(height: 20),
        Text(
          'Game Finished!',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.bold,
          ),
        ),
        SizedBox(height: 30),
        Card(
          child: Padding(
            padding: EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Final Scores',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                SizedBox(height: 15),
                ...sortedParticipants.asMap().entries.map((entry) {
                  final index = entry.key;
                  final participant = entry.value;

                  return Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: index == 0 ? Colors.yellow :
                            index == 1 ? Colors.grey[400] :
                            index == 2 ? Colors.brown[300] :
                            Colors.blue[100],
                            shape: BoxShape.circle,
                          ),
                          child: Center(
                            child: Text(
                              '${index + 1}',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: index < 3 ? Colors.white : Colors.black,
                              ),
                            ),
                          ),
                        ),
                        SizedBox(width: 15),
                        Expanded(
                          child: Text(
                            participant['username'],
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: index == 0 ? FontWeight.bold : FontWeight.normal,
                            ),
                          ),
                        ),
                        Text(
                          '${participant['total_score'] ?? 0} pts',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Colors.blue,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ),
          ),
        ),
        SizedBox(height: 30),
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.blue,
            minimumSize: Size(double.infinity, 50),
          ),
          child: Text(
            'Back to Home',
            style: TextStyle(fontSize: 18),
          ),
        ),
      ],
    );
  }

  bool _allPlayersAnswered() {
    return _playerAnswers.length >= _participants.where((p) => p['is_online']).length;
  }
  Widget _buildParticipantsList() {
    return Card(
      child: Padding(
        padding: EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Players (${_participants.length}/${_currentRoom!['max_players']})',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            SizedBox(height: 10),
            ..._participants.map((participant) => Padding(
              padding: EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 16,
                    backgroundColor: participant['is_online']
                        ? Colors.green
                        : Colors.grey,
                    child: Text(
                      participant['username'][0].toUpperCase(),
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          participant['username'],
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'Score: ${participant['total_score'] ?? 0}',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey[600],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (participant['user_id'] == _currentRoom!['admin_id'])
                    Icon(Icons.star, color: Colors.orange, size: 20),
                ],
              ),
            )),
          ],
        ),
      ),
    );
  }
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cleanup();
    _answerController.dispose();
    super.dispose();
  }
}