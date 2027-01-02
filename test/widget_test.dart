import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sekawanrimba/main.dart';

void main() {
  testWidgets('Mini ERP smoke test', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MiniErpApp());
    await tester.pump();

    expect(find.text('Dashboard Eksekutif'), findsOneWidget);
    expect(find.text('Modal, Untung Rugi & Margin Toko'), findsOneWidget);
    expect(find.textContaining('Modal kerja'), findsOneWidget);
  });
}
