import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:todo_app/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('子彈筆記首頁啟動測試', (tester) async {
    SharedPreferences.setMockInitialValues({});

    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(JournalApp(prefs: prefs));

    await tester.pumpAndSettle();

    expect(find.text('BULLET JOURNAL  •  個人子彈筆記'), findsOneWidget);

    expect(find.text('新增紀錄'), findsOneWidget);
  });
}
