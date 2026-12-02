import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:apna_pos/features/wallet/wallet_screen.dart';

void main() {
  testWidgets(
    'WalletScreen renders royal-blue hero card, 3D graphics, 6 metrics, Add Amount, and pricing table without overflow',
    (WidgetTester tester) async {
      // Test at realistic mobile phone dimensions matching reference UI
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: WalletScreen(),
        ),
      );

      await tester.pumpAndSettle();

      // 1. Header Verification (back tile, wallet icon tile, title, 3D wallet art)
      expect(find.text('Wallet'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);
      expect(find.byIcon(Icons.account_balance_wallet_outlined), findsAtLeastNWidgets(1));
      expect(find.byKey(const ValueKey('wallet_header_art_box')), findsOneWidget);

      // 2. Hero Balance Card Verification
      expect(find.text('AVAILABLE NOW'), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);
      expect(find.byKey(const ValueKey('wallet_rupee_coins_art')), findsOneWidget);
      expect(find.text('Used Balance'), findsWidgets);
      expect(find.text('Total Spent'), findsOneWidget);
      expect(find.text('Minimum balance to maintain: Rs. 100'), findsOneWidget);
      expect(find.text('View Transactions'), findsOneWidget);

      // 3. 6-Metric Porcelain Grid Verification
      expect(find.text('Khazana Balance'), findsOneWidget);
      expect(find.text('Bonus Amount'), findsOneWidget);
      expect(find.text('Amount on Hold'), findsOneWidget);
      expect(find.text('Used Balance'), findsNWidgets(2));
      expect(find.text('Commission Amount'), findsOneWidget);
      expect(find.text('Cashback Amount'), findsOneWidget);

      // 4. Add Amount (Instant Recharge Card) Verification
      expect(find.text('Add Amount'), findsOneWidget);
      expect(find.text('Instant Recharge'), findsOneWidget);
      expect(find.text('Add Money'), findsOneWidget);
      expect(find.text('Minimum recharge value is Rs. 100'), findsOneWidget);

      // Quick recharge pills
      expect(find.text('+ ₹100'), findsOneWidget);
      expect(find.text('+ ₹200'), findsOneWidget);
      expect(find.text('+ ₹500'), findsOneWidget);
      expect(find.text('+ ₹1000'), findsOneWidget);

      // Interactive test: tap quick pill '+ ₹500' and verify TextField updates
      await tester.tap(find.text('+ ₹500'));
      await tester.pumpAndSettle();
      expect(find.text('500'), findsOneWidget);

      // 5. Scroll down to Communication Pricing & Wallet Rules
      await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -450));
      await tester.pumpAndSettle();

      expect(find.text('Communication Pricing'), findsOneWidget);
      expect(find.text('SMS, Email, WhatsApp Auth & Utility rates (Pull down to refresh)'), findsOneWidget);
      expect(find.text('Channel'), findsOneWidget);
      expect(find.text('Credit'), findsOneWidget);
      expect(find.text('Price (₹)'), findsOneWidget);

      expect(find.text('GST Supplier Lookup'), findsOneWidget);
      expect(find.text('WhatsApp Marketing'), findsOneWidget);
      expect(find.text('SMS'), findsOneWidget);
      expect(find.text('WhatsApp Utility'), findsOneWidget);
      expect(find.text('Email'), findsOneWidget);
      expect(find.text('WhatsApp Authentication'), findsOneWidget);

      expect(find.text('₹2'), findsOneWidget);
      expect(find.text('₹1.09'), findsOneWidget);
      expect(find.text('₹0.16'), findsOneWidget);
      expect(find.text('₹0.215'), findsNWidgets(2));

      expect(find.text('Wallet Rules & Cashback Settings'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Flush any pending network retry/timeout timers
      await tester.pump(const Duration(seconds: 5));
    },
  );
}
