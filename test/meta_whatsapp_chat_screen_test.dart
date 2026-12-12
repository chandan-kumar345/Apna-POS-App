import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:apna_pos/core/database/database_service.dart';
import 'package:apna_pos/features/chat/meta_whatsapp_chat_screen.dart';
import 'package:apna_pos/features/chat/screens/send_approved_templates_screen.dart';
import 'package:apna_pos/core/services/whatsapp_chat_service.dart';
import 'package:apna_pos/core/widgets/neumorphic_top_header.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:apna_pos/core/services/network_service.dart';

void main() {
  tearDown(() {
    NetworkService().dispose();
  });

  testWidgets('MetaWhatsAppChatScreen renders smartphone frame mockup and Apna POS bar', (tester) async {
    await tester.runAsync(() async {
      final mockChat = WhatsAppChatModel(
        id: 'chat_123',
        customerPhone: '919876543210',
        customerName: 'Rahul Verma',
        lastMessage: 'Is my order ready?',
        lastMessageAt: DateTime.now(),
        lastMessageDirection: 'INCOMING',
        unreadCount: 1,
      );

      tester.view.physicalSize = const Size(1280, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: MetaWhatsAppChatScreen(
            enablePolling: false,
            autoLoad: false,
            initialChats: [mockChat],
          ),
        ),
      );
      await tester.pump();

      // Verify Apna POS App Bar: WhatsApp Live badge and tune icon removed per user instructions
      expect(find.textContaining('WhatsApp Live'), findsNothing);
      expect(find.byIcon(Icons.arrow_back_rounded), findsWidgets);
      expect(find.byIcon(Icons.refresh_rounded), findsWidgets);

      // Verify WhatsApp Mobile Title inside phone frame
      expect(find.text('WhatsApp'), findsOneWidget);

      // Verify fake phone time, battery, wifi, and network icons are removed per user instruction
      expect(find.text('9:41'), findsNothing);
      expect(find.byIcon(Icons.battery_full_rounded), findsNothing);
      expect(find.byIcon(Icons.wifi_rounded), findsNothing);
      expect(find.byIcon(Icons.signal_cellular_alt_rounded), findsNothing);

      // Verify Meta AI Search and Filter pills
      expect(find.text('Ask Meta AI or Search'), findsOneWidget);
      expect(find.text('All'), findsOneWidget);
      expect(find.text('Unread'), findsOneWidget);
      expect(find.text('Groups'), findsOneWidget);

      // Verify WhatsApp Bottom Navigation Tabs
      expect(find.text('Chats'), findsOneWidget);
      expect(find.text('Updates'), findsOneWidget);
      expect(find.text('Communities'), findsOneWidget);
      expect(find.text('Calls'), findsOneWidget);

      // Verify New Chat FAB
      expect(find.byIcon(Icons.chat_bubble_rounded), findsWidgets);

      // Verify mock contact is rendered inside the smartphone chat list
      expect(find.text('Rahul Verma'), findsOneWidget);
      expect(find.text('Is my order ready?'), findsOneWidget);

      // Verify opening redesigned New WhatsApp Chat bottom sheet
      await tester.tap(find.byIcon(Icons.person_add_rounded));
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('New WhatsApp Chat'), findsOneWidget);
      expect(find.text('Start a 2-way conversation via Meta API'), findsOneWidget);
      expect(find.text('Recipient Phone Number'), findsOneWidget);
      expect(find.text('Customer Name (Optional)'), findsOneWidget);
      expect(find.text('Initial WhatsApp Message'), findsOneWidget);
      expect(find.text('33/1024'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Start Chat'), findsOneWidget);
      // Verify cross button is removed per user instruction
      expect(find.byIcon(Icons.close_rounded), findsNothing);

      // Dismiss the sheet cleanly
      Navigator.of(tester.element(find.text('New WhatsApp Chat'))).pop();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('New WhatsApp Chat'), findsNothing);

      // Tap on the chat to open conversation view
      await tester.tap(find.text('Rahul Verma'));
      await tester.pump(const Duration(milliseconds: 350));

      // Verify call, video call, and quick replies are removed per user request
      expect(find.byIcon(Icons.call_outlined), findsNothing);
      expect(find.byIcon(Icons.videocam_outlined), findsNothing);
      expect(find.text('Order Ready for Pickup'), findsNothing);
      expect(find.text('Today'), findsOneWidget);
      expect(find.byIcon(Icons.add_rounded), findsWidgets);
      expect(find.byIcon(Icons.send_rounded), findsOneWidget);
      expect(find.text('Type a message...'), findsOneWidget);
    });
  });

  test('WhatsAppTemplateModel parses Meta Graph components and variables cleanly', () {
    final tmpl = WhatsAppTemplateModel.fromJson({
      'id': 'tmpl_1',
      'name': 'order_ready_notice',
      'status': 'APPROVED',
      'category': 'UTILITY',
      'language': 'en_US',
      'components': [
        {'type': 'HEADER', 'format': 'TEXT', 'text': 'Order Ready'},
        {
          'type': 'BODY',
          'text': 'Hi {{1}}, your order {{2}} at Pizza 47 is ready!',
          'example': {
            'body_text': [
              ['Aarav', 'ORD-402'],
            ],
          },
        },
        {'type': 'FOOTER', 'text': 'Thank you for dining with us'},
        {
          'type': 'BUTTONS',
          'buttons': [
            {'type': 'QUICK_REPLY', 'text': 'Interested'},
            {'type': 'URL', 'text': 'View Order', 'url': 'https://apnaposs.vercel.app'},
          ],
        },
      ],
    });

    expect(tmpl.header, 'Order Ready');
    expect(tmpl.body, 'Hi {{1}}, your order {{2}} at Pizza 47 is ready!');
    expect(tmpl.footer, 'Thank you for dining with us');
    expect(tmpl.parameters.length, 2);
    expect(tmpl.parameters[0].example, 'Aarav');
    expect(tmpl.parameters[1].example, 'ORD-402');
    expect(tmpl.buttons.length, 2);
  });

  testWidgets('MetaWhatsAppChatScreen hydrates cached chats on frame 1 without spinner', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() async {
      final db = DatabaseService();
      await db.init();
      final cachedChat = WhatsAppChatModel(
        id: 'cached_chat_1',
        customerPhone: '919811223344',
        customerName: 'Neha Singh',
        lastMessage: 'Please send menu',
        lastMessageAt: DateTime.now(),
        lastMessageDirection: 'INCOMING',
        unreadCount: 2,
      );
      await db.saveWhatsAppChats([cachedChat], notify: false);
      await db.saveWhatsAppMessages('cached_chat_1', [
        WhatsAppMessageModel(
          id: 'm1',
          chatId: 'cached_chat_1',
          customerPhone: '919811223344',
          direction: 'INCOMING',
          text: 'Please send menu',
          timestamp: DateTime.now(),
        ),
      ]);

      tester.view.physicalSize = const Size(412, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        const MaterialApp(
          home: MetaWhatsAppChatScreen(
            enablePolling: false,
            autoLoad: false,
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Neha Singh'), findsOneWidget);
      expect(find.text('Please send menu'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });
  });

  testWidgets('SendApprovedTemplatesScreen wraps cleanly on compact 320px screen without overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final templates = [
      const WhatsAppTemplateModel(
        id: 't1',
        name: 'loyalty_cashback_earned_long_template_name_check',
        status: 'APPROVED',
        category: 'UTILITY',
        language: 'en_US',
        header: 'Cashback Update',
        body: 'Hi {{1}}, you earned ₹{{2}} at {{3}}.',
        footer: 'Pizza 47',
        parameters: [
          WhatsAppTemplateParam(key: '1', label: 'Customer Name', example: 'Priya'),
          WhatsAppTemplateParam(key: '2', label: 'Cashback Earned', example: '25'),
          WhatsAppTemplateParam(key: '3', label: 'Store Name', example: 'Pizza 47'),
        ],
        buttons: [
          WhatsAppTemplateButton(type: 'QUICK_REPLY', text: 'Interested'),
          WhatsAppTemplateButton(type: 'URL', text: 'Open Store'),
        ],
      ),
      const WhatsAppTemplateModel(
        id: 't2',
        name: 'special_discount_offer',
        status: 'APPROVED',
        category: 'MARKETING',
        language: 'en',
        body: 'Enjoy 20% off today!',
      ),
    ];

    final overflowErrors = <FlutterErrorDetails>[];
    final previousOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.exceptionAsString().contains('overflowed')) {
        overflowErrors.add(details);
      }
      previousOnError?.call(details);
    };
    addTearDown(() => FlutterError.onError = previousOnError);

    await tester.pumpWidget(
      MaterialApp(
        home: SendApprovedTemplatesScreen(
          customerPhone: '919876543210',
          customerName: 'Priya',
          businessName: 'Pizza 47',
          autoLoad: false,
          initialTemplates: templates,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Send Approved Templates'), findsOneWidget);
    expect(find.text('All (2)'), findsOneWidget);
    expect(find.text('Utility (1)'), findsOneWidget);
    expect(find.text('Marketing (1)'), findsOneWidget);
    expect(find.text('Auth (0)'), findsOneWidget);
    expect(find.text('Send Approved Template'), findsOneWidget);
    expect(overflowErrors, isEmpty);

    // Filter to Marketing category
    await tester.ensureVisible(find.text('Marketing (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Marketing (1)'));
    await tester.pumpAndSettle();
    expect(find.text('special_discount_offer'), findsWidgets);
    expect(find.text('loyalty_cashback_earned_long_template_name_check'), findsNothing);
    expect(overflowErrors, isEmpty);
  });

  test('WhatsAppChatService rejects ObjectIds/non-phone IDs and resolves notification targets safely', () async {
    expect(WhatsAppChatService.isLikelyValidPhoneNumber('6b16645726723abcde123456'), isFalse);
    expect(WhatsAppChatService.isLikelyValidPhoneNumber('675af01234567890abcdef12'), isFalse);
    expect(WhatsAppChatService.isLikelyValidPhoneNumber('chat_1234567890'), isFalse);
    expect(WhatsAppChatService.isLikelyValidPhoneNumber('9876543210'), isTrue);
    expect(WhatsAppChatService.isLikelyValidPhoneNumber('+91 98765-43210'), isTrue);

    // Top-level FCM data payload (empty nested metadata): extracts real phone and chatId
    final fcmTarget = WhatsAppChatService.resolveNotificationTarget(
      data: {
        'type': 'whatsapp_message',
        'chatId': '6b16645726723abcde123456',
        'entityId': '6b16645726723abcde123456',
        'customerPhone': '919876543210',
        'customerName': 'Pawan',
      },
      metadata: const {},
      entityId: '6b16645726723abcde123456',
    );
    expect(fcmTarget.chatId, '6b16645726723abcde123456');
    expect(fcmTarget.customerPhone, '919876543210');
    expect(fcmTarget.customerName, 'Pawan');

    // Missing/empty phone + ObjectId entityId: never falls back to entityId as phone
    final missingPhoneTarget = WhatsAppChatService.resolveNotificationTarget(
      data: {'type': 'whatsapp_message', 'entityId': '6b16645726723abcde123456'},
      metadata: {'customerPhone': ''},
      entityId: '6b16645726723abcde123456',
    );
    expect(missingPhoneTarget.chatId, '6b16645726723abcde123456');
    expect(missingPhoneTarget.customerPhone, isNull);
    expect(missingPhoneTarget.hasTarget, isTrue);

    await expectLater(
      WhatsAppChatService().startNewChat(customerPhone: '6b16645726723abcde123456'),
      throwsArgumentError,
    );
  });

  testWidgets('MetaWhatsAppChatScreen removes top template grid icons while keeping menu option', (tester) async {
    await tester.runAsync(() async {
      final mockChat = WhatsAppChatModel(
        id: 'chat_mobile_1',
        customerPhone: '919876543210',
        customerName: 'Pawan',
        lastMessage: 'Interested',
        lastMessageAt: DateTime.now(),
        lastMessageDirection: 'INCOMING',
        unreadCount: 1,
      );

      tester.view.physicalSize = const Size(412, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: MetaWhatsAppChatScreen(
            enablePolling: false,
            autoLoad: false,
            initialChats: [mockChat],
          ),
        ),
      );
      await tester.pump();

      // Top capsule header and mobile WhatsApp header no longer display the grid-plus template icon button
      expect(find.byIcon(Icons.dashboard_customize_rounded), findsNothing);
      expect(
        find.descendant(
          of: find.byType(NeumorphicTopHeaderCapsule),
          matching: find.byIcon(Icons.dashboard_customize_rounded),
        ),
        findsNothing,
      );
      expect(find.byIcon(Icons.refresh_rounded), findsWidgets);
      expect(find.byIcon(Icons.more_vert_rounded), findsOneWidget);

      // Approved templates entry remains accessible in the 3-dots popup menu
      await tester.tap(find.byIcon(Icons.more_vert_rounded));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Send Approved Templates'), findsOneWidget);
    });
  });

  testWidgets('MetaWhatsAppChatScreen opens matching chat by initialChatId without phantom creation', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() async {
      final existingChat = WhatsAppChatModel(
        id: '6b16645726723abcde123456',
        customerPhone: '919876543210',
        customerName: 'Pawan',
        lastMessage: 'Interested',
        lastMessageAt: DateTime.now(),
        lastMessageDirection: 'INCOMING',
        unreadCount: 1,
      );

      tester.view.physicalSize = const Size(412, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: MetaWhatsAppChatScreen(
            enablePolling: false,
            autoLoad: false,
            initialChatId: existingChat.id,
            initialChats: [existingChat],
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Pawan'), findsWidgets);
      expect(find.text('Type a message...'), findsOneWidget);
      expect(find.text('Conversation started'), findsNothing);
    });
  });
}
