import 'package:flutter_test/flutter_test.dart';

import 'package:voictext_assistant/ui/main_window.dart';
import 'package:voictext_assistant/providers/tts_state.dart';

void main() {
  testWidgets('App renders without crashing', (WidgetTester tester) async {
    final ttsState = TtsState();
    await tester.pumpWidget(MainWindow(ttsState: ttsState));
    expect(find.text('Read Aloud'), findsOneWidget);
    ttsState.dispose();
  });
}
