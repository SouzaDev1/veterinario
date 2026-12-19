import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:veterinario/main.dart';

void main() {
  testWidgets('shows a clear message when the local database cannot open', (
    tester,
  ) async {
    await tester.pumpWidget(
      VeterinarioApp(
        database: Future<Database>.error(StateError('SQLite unavailable')),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Não foi possível abrir o banco local.'),
      findsOneWidget,
    );
  });
}
