/*
class SupabaseRealtimeListener extends StatefulWidget {
  @override
  _SupabaseRealtimeListenerState createState() => _SupabaseRealtimeListenerState();
}

class _SupabaseRealtimeListenerState extends State<SupabaseRealtimeListener> {
  late SupabaseClient supabase;
  RealtimeChannel? channel;
  List<Map<String, dynamic>> messages = [];
  bool isConnected = false;
  String connectionStatus = 'Disconnected';

  @override
  void initState() {
    super.initState();
    initializeSupabase();
  }

  Future<void> initializeSupabase() async {
    try {
      // Initialize Supabase client
      supabase = Supabase.instance.client;
      setupRealtimeConnection();
    } catch (e) {
      setState(() {
        connectionStatus = 'Initialization failed: $e';
      });
    }
  }

  void setupRealtimeConnection() {
    try {
      setState(() {
        connectionStatus = 'Connecting...';
      });

      // Create a channel for real-time updates
      channel = supabase.channel('test-channel');

      // Listen to broadcast messages (custom events)
      channel!.onBroadcast(
        event: 'TestEvent',
        callback: (payload) {
          print('Received TestEvent: $payload');
          setState(() {
            messages.add({
              'type': 'TestEvent',
              'data': payload,
              'timestamp': DateTime.now(),
            });
          });
        },
      );

      // Listen to database changes (if you have a table)
      channel!.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'test_messages', // Replace with your table name
        callback: (payload) {
          print('Database change: $payload');
          setState(() {
            messages.add({
              'type': 'DB_Change',
              'data': payload.newRecord ?? payload.oldRecord ?? {},
              'timestamp': DateTime.now(),
              'eventType': payload.eventType.toString(),
            });
          });
        },
      );

      // Subscribe to the channel
      channel!.subscribe((status, error) {
        if (status == RealtimeSubscribeStatus.subscribed) {
          setState(() {
            isConnected = true;
            connectionStatus = 'Connected & Subscribed';
          });
          print('Successfully subscribed to channel');
        } else if (error != null) {
          setState(() {
            isConnected = false;
            connectionStatus = 'Subscription error: $error';
          });
          print('Subscription error: $error');
        }
      });

    } catch (e) {
      print('Setup error: $e');
      setState(() {
        connectionStatus = 'Setup failed: $e';
      });
    }
  }

  void sendBroadcastMessage() async {
    if (isConnected && channel != null) {
      try {
        final message = {
          'message': 'Hello from Flutter!',
          'timestamp': DateTime.now().toIso8601String(),
          'sender': 'Flutter App'
        };

        await channel!.sendBroadcastMessage(
          event: 'TestEvent',
          payload: message,
        );

        setState(() {
          messages.add({
            'type': 'Sent',
            'data': message,
            'timestamp': DateTime.now(),
          });
        });

        print('Broadcast message sent: $message');
      } catch (e) {
        print('Error sending broadcast: $e');
        setState(() {
          messages.add({
            'type': 'Error',
            'data': {'error': e.toString()},
            'timestamp': DateTime.now(),
          });
        });
      }
    }
  }

  void insertTestRecord() async {
    if (isConnected) {
      try {
        final record = {
          'message': 'Test message from Flutter',
          'sender': 'Flutter App',
          'created_at': DateTime.now().toIso8601String(),
        };

        await supabase.from('test_messages').insert(record);

        setState(() {
          messages.add({
            'type': 'DB_Insert',
            'data': record,
            'timestamp': DateTime.now(),
          });
        });

        print('Record inserted: $record');
      } catch (e) {
        print('Error inserting record: $e');
        setState(() {
          messages.add({
            'type': 'Error',
            'data': {'error': e.toString()},
            'timestamp': DateTime.now(),
          });
        });
      }
    }
  }

  void reconnect() {
    if (channel != null) {
      channel!.unsubscribe();
    }
    setupRealtimeConnection();
  }

  String formatMessageType(String type) {
    switch (type) {
      case 'TestEvent':
        return '🎯';
      case 'DB_Change':
        return '🔄';
      case 'DB_Insert':
        return '➕';
      case 'Sent':
        return '📤';
      case 'Error':
        return '❌';
      default:
        return '📨';
    }
  }

  @override
  void dispose() {
    channel?.unsubscribe();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Supabase Real-time'),
        backgroundColor: isConnected ? Colors.green : Colors.red,
      ),
      body: Column(
        children: [
          // Connection Status
          Container(
            width: double.infinity,
            padding: EdgeInsets.all(16),
            color: isConnected ? Colors.green.shade100 : Colors.red.shade100,
            child: Column(
              children: [
                Text(
                  'Status: $connectionStatus',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: isConnected ? Colors.green.shade800 : Colors.red.shade800,
                  ),
                ),
                SizedBox(height: 8),
                Text(
                  'Listening for TestEvent & database changes',
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),

          // Control Buttons
          Padding(
            padding: EdgeInsets.all(16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                ElevatedButton(
                  onPressed: !isConnected ? reconnect : null,
                  child: Text('Reconnect'),
                ),
                ElevatedButton(
                  onPressed: isConnected ? sendBroadcastMessage : null,
                  child: Text('Send Broadcast'),
                ),
                ElevatedButton(
                  onPressed: isConnected ? insertTestRecord : null,
                  child: Text('Insert Record'),
                ),
                ElevatedButton(
                  onPressed: () {
                    setState(() {
                      messages.clear();
                    });
                  },
                  child: Text('Clear'),
                ),
              ],
            ),
          ),

          // Messages List
          Expanded(
            child: messages.isEmpty
                ? Center(
              child: Text(
                'No messages yet...\nTry sending a broadcast or inserting a record',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey),
              ),
            )
                : ListView.builder(
              padding: EdgeInsets.all(16),
              itemCount: messages.length,
              reverse: true, // Show newest first
              itemBuilder: (context, index) {
                final message = messages[messages.length - 1 - index];
                final type = message['type'] as String;
                final data = message['data'];
                final timestamp = message['timestamp'] as DateTime;

                return Card(
                  margin: EdgeInsets.only(bottom: 8),
                  child: Padding(
                    padding: EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              formatMessageType(type),
                              style: TextStyle(fontSize: 16),
                            ),
                            SizedBox(width: 8),
                            Text(
                              type,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                            Spacer(),
                            Text(
                              '${timestamp.hour.toString().padLeft(2, '0')}:${timestamp.minute.toString().padLeft(2, '0')}:${timestamp.second.toString().padLeft(2, '0')}',
                              style: TextStyle(
                                fontSize: 10,
                                color: Colors.grey.shade600,
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade100,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            _formatData(data),
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  String _formatData(dynamic data) {
    if (data is Map || data is List) {
      return JsonEncoder.withIndent('  ').convert(data);
    }
    return data.toString();
  }
}
 */