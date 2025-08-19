import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:testsupabserealtime/screens/splash.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Supabase
  await Supabase.initialize(
    url: 'https://vbrdswbpanduhhehbjnt.supabase.co', // Replace with your Supabase URL
    anonKey: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InZicmRzd2JwYW5kdWhoZWhiam50Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3NTQ4Mzg2MTksImV4cCI6MjA3MDQxNDYxOX0.ObxmtgNsD6f3IluiMyx8E15nhdY7ua6GGM3a1pjHD6w', // Replace with your Supabase anon key
    realtimeClientOptions: const RealtimeClientOptions(
      // Enable real-time features
      eventsPerSecond: 10,

    ),
  );

  runApp(MyApp());
}



// Main app
class MyApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Supabase Real-time Demo',
      theme: ThemeData(
        primarySwatch: Colors.blue,
      ),
      home: SplashScreen(),
    );
  }
}
