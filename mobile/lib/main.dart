import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'core/constants.dart';
import 'core/theme.dart';
import 'providers/history_provider.dart';
import 'providers/quiz_provider.dart';
import 'providers/summary_provider.dart';
import 'views/home_view.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    AppConstants.isBaseUrlUsable
        ? const TextSummarizerApp()
        : const MissingBaseUrlApp(),
  );
}

/// Hiện thay màn hình chính khi bản release được build thiếu `--dart-define=BASE_URL`.
class MissingBaseUrlApp extends StatelessWidget {
  const MissingBaseUrlApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TextSummarizer AI',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Bản cài đặt này chưa được trỏ vào máy chủ.\n\n'
              'Build lại với:\n'
              'flutter build apk --release --split-per-abi '
              '--dart-define=BASE_URL=https://<app>.onrender.com',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15),
            ),
          ),
        ),
      ),
    );
  }
}

class TextSummarizerApp extends StatelessWidget {
  const TextSummarizerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => SummaryProvider()),
        ChangeNotifierProvider(create: (_) => HistoryProvider()),
        ChangeNotifierProvider(create: (_) => QuizProvider()),
      ],
      child: MaterialApp(
        title: 'TextSummarizer AI',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        home: const HomeView(),
      ),
    );
  }
}
