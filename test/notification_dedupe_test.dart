import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:apna_pos/features/notifications/models/notification_model.dart';
import 'package:apna_pos/features/notifications/services/notification_service.dart';
import 'package:apna_pos/core/services/fcm_service.dart';
import 'package:apna_pos/core/services/local_notification_service.dart';
import 'package:apna_pos/core/services/socket_service.dart';
import 'package:apna_pos/core/services/sound_service.dart';
import 'package:apna_pos/core/database/database_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const localNotifChannel = MethodChannel(
    'dexterous.com/flutter/local_notifications',
  );
  const orderAlertChannel = MethodChannel('com.apnapos.app/order_alert');
  const incomingOrderChannel = MethodChannel('com.apnapos.app/incoming_order');

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    LocalNotificationService.resetDedupeStateForTests();
    LocalNotificationService.onNotificationDisplayed = null;
    SocketService().resetDedupeForTests();
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(localNotifChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(orderAlertChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(incomingOrderChannel, null);
  });

  test(
    'concurrent shouldSuppressDuplicate calls allow only the first call',
    () async {
      final results = await Future.wait([
        LocalNotificationService.shouldSuppressDuplicate(
          notificationId: 'notif_concurrent_1',
          type: 'system',
          title: 'Low Stock Alert',
          body: 'Mozzarella is low',
        ),
        LocalNotificationService.shouldSuppressDuplicate(
          notificationId: 'notif_concurrent_1',
          type: 'system',
          title: 'Low Stock Alert',
          body: 'Mozzarella is low',
        ),
        LocalNotificationService.shouldSuppressDuplicate(
          notificationId: 'notif_concurrent_1',
          type: 'system',
          title: 'Low Stock Alert',
          body: 'Mozzarella is low',
        ),
      ]);

      expect(results, [false, true, true]);
    },
  );

  test(
    'shouldSuppressDuplicate honors cross-isolate SharedPreferences and native order cache',
    () async {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      SharedPreferences.setMockInitialValues({
        'notif_dedupe_notif_doc_backend_42': nowMs - 1000,
        'apna_native_order_alerts': '{"ord_native_99": $nowMs}',
      });

      final suppressedDoc =
          await LocalNotificationService.shouldSuppressDuplicate(
            notificationId: 'backend_42',
            type: 'system',
            title: 'Campaign Sent',
            body: '120 messages delivered',
          );
      expect(suppressedDoc, isTrue);

      final suppressedNativeOrder =
          await LocalNotificationService.shouldSuppressDuplicate(
            orderId: 'ord_native_99',
            orderNumber: '#99',
            type: 'whatsapp_order_request',
            title: 'New Order #99',
            body: 'Amit placed an order',
          );
      expect(suppressedNativeOrder, isTrue);
    },
  );

  test(
    'extractIdentifiers resolves backend notification IDs and order IDs accurately',
    () {
      final notifIds = LocalNotificationService.extractIdentifiers({
        '_id': 'notif_abc_1',
        'type': 'system',
        'title': 'Backup complete',
      });
      expect(notifIds.notificationId, 'notif_abc_1');
      expect(notifIds.entityId, 'notif_abc_1');
      expect(notifIds.orderId, isEmpty);

      final orderIds = LocalNotificationService.extractIdentifiers({
        '_id': 'ord_500',
        'orderNumber': '500',
        'type': 'whatsapp_order_request',
      });
      expect(orderIds.orderId, 'ord_500');
      expect(orderIds.orderNumber, '500');
      expect(orderIds.notificationId, isEmpty);
    },
  );

  test(
    'WhatsApp chat deduplicates twins (Socket + untagged FCM) without blocking distinct identical replies',
    () async {
      // 1. Socket message arrives with explicit messageId
      final first = await LocalNotificationService.shouldSuppressDuplicate(
        id: 'chat_1'.hashCode.abs().remainder(100000),
        tag: 'chat_chat_1',
        entityId: 'chat_1',
        messageId: 'wamid.1',
        type: NotificationType.whatsappMessage.name,
        title: 'WhatsApp: Rahul',
        body: 'Ok',
      );
      expect(first, isFalse);

      // 2. Untagged FCM twin for the SAME message arrives without messageId -> suppressed
      final fcmTwin = await LocalNotificationService.shouldSuppressDuplicate(
        id: 'chat_1'.hashCode.abs().remainder(100000),
        tag: 'chat_chat_1',
        entityId: 'chat_1',
        type: NotificationType.whatsappMessage.name,
        title: 'WhatsApp: Rahul',
        body: 'Ok',
      );
      expect(fcmTwin, isTrue);

      // 3. New distinct customer message in the same chat with same body "Ok" -> allowed
      final secondMessage =
          await LocalNotificationService.shouldSuppressDuplicate(
            id: 'chat_1'.hashCode.abs().remainder(100000),
            tag: 'chat_chat_1',
            entityId: 'chat_1',
            messageId: 'wamid.2',
            type: NotificationType.whatsappMessage.name,
            title: 'WhatsApp: Rahul',
            body: 'Ok',
          );
      expect(secondMessage, isFalse);

      // 4. Duplicate delivery of wamid.2 -> suppressed
      final secondDuplicate =
          await LocalNotificationService.shouldSuppressDuplicate(
            id: 'chat_1'.hashCode.abs().remainder(100000),
            tag: 'chat_chat_1',
            entityId: 'chat_1',
            messageId: 'wamid.2',
            type: NotificationType.whatsappMessage.name,
            title: 'WhatsApp: Rahul',
            body: 'Ok',
          );
      expect(secondDuplicate, isTrue);
    },
  );

  testWidgets(
    'Order created across Socket + WhatsApp Socket + FCM posts tray notification and rings only ONCE',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      final localNotifShowCalls = <Map<dynamic, dynamic>>[];
      final ringtoneCalls = <String>[];

      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        localNotifChannel,
        (call) async {
          if (call.method == 'show') {
            localNotifShowCalls.add(
              Map<dynamic, dynamic>.from(call.arguments as Map),
            );
          } else if (call.method == 'initialize') {
            return true;
          }
          return null;
        },
      );
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        orderAlertChannel,
        (call) async {
          ringtoneCalls.add(call.method);
          return true;
        },
      );
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        incomingOrderChannel,
        (call) async => null,
      );

      SharedPreferences.setMockInitialValues({'sound_feedback_enabled': true});
      DatabaseService.unmarkOrderDismissed('ord_multi_1', '777');
      await SoundService().init();
      await SoundService().updateSoundPreferences(
        orderRingtoneUrl: 'sounds/order_recieve_ringtone.mp3',
        orderVolume: 0.8,
        soundEnabled: true,
      );
      await LocalNotificationService().init();

      // 1. Socket order:created
      await SocketService().handleOrderCreatedForTest({
        '_id': 'ord_multi_1',
        'orderNumber': '777',
        'status': 'pending',
        'orderSource': 'whatsapp',
        'orderType': 'delivery',
        'customerName': 'Neha',
        'customerPhone': '919876543210',
        'totalAmount': 450,
        'items': [
          {'name': 'Paneer Pizza', 'quantity': 1, 'price': 450},
        ],
      });

      // 2. Socket whatsapp:order:request for same order
      await SocketService().handleWhatsAppOrderRequestForTest({
        'orderId': 'ord_multi_1',
        'orderNumber': '777',
        'orderSource': 'whatsapp',
        'orderType': 'delivery',
        'customerName': 'Neha',
        'customerPhone': '919876543210',
        'totalAmount': 450,
        'items': [],
      });

      // 3. FCM foreground delivery for same order
      await FcmService().handleForegroundMessageForTest(
        const RemoteMessage(
          messageId: 'fcm_msg_777',
          notification: RemoteNotification(
            title: 'New Order #777',
            body: 'Neha placed an order',
          ),
          data: {
            'type': 'whatsapp_order_request',
            'orderId': 'ord_multi_1',
            'orderNumber': '777',
            'orderSource': 'whatsapp',
            'customerName': 'Neha',
            'totalAmount': '450',
          },
        ),
      );

      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }

      expect(localNotifShowCalls, hasLength(1));
      expect(
        ringtoneCalls.where((m) => m == 'startOrderRingtone'),
        hasLength(1),
      );
      SoundService.stopOrderRingtone();
      await tester.pump();
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets(
    'General notification:new across multi-room Socket and FCM displays ONCE with deterministic ID',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      final showIds = <int>[];

      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        localNotifChannel,
        (call) async {
          if (call.method == 'show') {
            final args = Map<dynamic, dynamic>.from(call.arguments as Map);
            showIds.add(args['id'] as int);
          } else if (call.method == 'initialize') {
            return true;
          }
          return null;
        },
      );
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        incomingOrderChannel,
        (call) async => null,
      );

      SharedPreferences.setMockInitialValues({'sound_feedback_enabled': false});
      await SoundService().init();
      await SoundService().updateSoundPreferences(soundEnabled: false);
      await LocalNotificationService().init();

      final displayedIds = <String>[];
      LocalNotificationService.onNotificationDisplayed = displayedIds.add;

      final socketNotifPayload = {
        'notification': {
          '_id': 'notif_room_99',
          'type': 'system',
          'title': 'Daily Settlement Ready',
          'message': 'Your payout has been processed.',
          'metadata': {'payoutId': 'pay_1'},
        },
      };

      // Simulated duplicate multi-room Socket broadcasts
      await SocketService().handleNotificationNewForTest(socketNotifPayload);
      await SocketService().handleNotificationNewForTest(socketNotifPayload);

      // Simulated FCM twin carrying notificationId
      await FcmService().handleForegroundMessageForTest(
        const RemoteMessage(
          notification: RemoteNotification(
            title: 'Daily Settlement Ready',
            body: 'Your payout has been processed.',
          ),
          data: {
            'notificationId': 'notif_room_99',
            'type': 'system',
          },
        ),
      );

      // Simulated NotificationService polling attempting same notification again
      final secondPollAttempt =
          await LocalNotificationService().showPushNotification(
            tag: 'notif_notif_room_99',
            title: 'Daily Settlement Ready',
            body: 'Your payout has been processed.',
            metadata: {'notificationId': 'notif_room_99'},
            playSound: false,
          );

      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }

      expect(secondPollAttempt, isFalse);
      expect(showIds, ['notif_room_99'.hashCode.abs().remainder(100000)]);
      expect(displayedIds, contains('notif_room_99'));
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets(
    'deliverWelcomeNotificationOnLogin fires push notification only ONCE per session',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      final showIds = <int>[];

      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        localNotifChannel,
        (call) async {
          if (call.method == 'show') {
            final args = Map<dynamic, dynamic>.from(call.arguments as Map);
            showIds.add(args['id'] as int);
          } else if (call.method == 'initialize') {
            return true;
          }
          return null;
        },
      );
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        incomingOrderChannel,
        (call) async => null,
      );

      SharedPreferences.setMockInitialValues({'sound_feedback_enabled': false});
      await SoundService().init();
      await SoundService().updateSoundPreferences(soundEnabled: false);
      await LocalNotificationService().init();

      await tester.runAsync(() async {
        await Future.wait([
          LocalNotificationService().deliverWelcomeNotificationOnLogin(
            userName: 'Chef',
          ),
          LocalNotificationService().deliverWelcomeNotificationOnLogin(
            userName: 'Chef',
          ),
        ]);
      });

      expect(showIds, [1002]);
      NotificationService().stopPollingForTests();
      debugDefaultTargetPlatformOverride = null;
    },
  );

  test(
    'NotificationService deduplicates alerted IDs and rapid local additions',
    () {
      final service = NotificationService();
      service.stopPollingForTests();

      service.markNotificationAlerted('notif_sync_1');
      expect(service.hasAlerted('notif_sync_1'), isTrue);

      final beforeCount = service.notifications.length;
      service.addLocalNotification(
        title: 'Printer Connected',
        message: 'Epson TM-T82 ready',
        type: NotificationType.system,
      );
      service.addLocalNotification(
        title: 'Printer Connected',
        message: 'Epson TM-T82 ready',
        type: NotificationType.system,
      );
      expect(service.notifications.length, beforeCount + 1);
    },
  );

  testWidgets(
    'WhatsApp FCM transport messageId does not bypass body dedupe against Socket message _id',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      final showCalls = <Map<dynamic, dynamic>>[];

      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        localNotifChannel,
        (call) async {
          if (call.method == 'show') {
            showCalls.add(Map<dynamic, dynamic>.from(call.arguments as Map));
          } else if (call.method == 'initialize') {
            return true;
          }
          return null;
        },
      );
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        incomingOrderChannel,
        (call) async => null,
      );

      SharedPreferences.setMockInitialValues({'sound_feedback_enabled': false});
      await SoundService().init();
      await SoundService().updateSoundPreferences(soundEnabled: false);
      await LocalNotificationService().init();

      // 1. FCM push arrives with transport messageId "0:1796..." and NO domain messageId in data
      await FcmService().handleForegroundMessageForTest(
        const RemoteMessage(
          messageId: '0:1796489565286138%e3cbb638e3cbb638',
          notification: RemoteNotification(
            title: 'WhatsApp: Chandan',
            body: 'Hi',
          ),
          data: {
            'customerPhone': '919709593705',
            'chatId': '6ad5b422a48b44160eb5d402',
            'entityId': '6ad5b422a48b44160eb5d402',
            'notificationTag': 'chat_6ad5b422a48b44160eb5d402',
            'type': 'whatsapp_message',
            'title': 'WhatsApp: Chandan',
            'message': 'Hi',
            'customerName': 'Chandan',
          },
        ),
      );

      // 2. Socket whatsapp:message for the SAME message arrives carrying Mongo _id
      await SocketService().handleWhatsAppMessageForTest({
        'chat': {
          '_id': '6ad5b422a48b44160eb5d402',
          'customerPhone': '919709593705',
          'customerName': 'Chandan',
        },
        'message': {
          '_id': '693a11112222333344445555',
          'chatId': '6ad5b422a48b44160eb5d402',
          'customerPhone': '919709593705',
          'direction': 'INCOMING',
          'messageType': 'text',
          'text': 'Hi',
        },
      });

      expect(showCalls, hasLength(1));
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets(
    'Background Socket whatsapp:message yields and suppresses when Android native NotificationDedupeStore claims FCM',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      final showCalls = <Map<dynamic, dynamic>>[];
      var nativeCheckCount = 0;

      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        localNotifChannel,
        (call) async {
          if (call.method == 'show') {
            showCalls.add(Map<dynamic, dynamic>.from(call.arguments as Map));
          } else if (call.method == 'initialize') {
            return true;
          }
          return null;
        },
      );
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        incomingOrderChannel,
        (call) async {
          if (call.method == 'checkAndReserveNotification') {
            nativeCheckCount++;
            return true; // Simulated background OS notification recorded by OrderWakeBroadcastReceiver
          }
          return null;
        },
      );

      SharedPreferences.setMockInitialValues({'sound_feedback_enabled': false});
      await SoundService().init();
      await SoundService().updateSoundPreferences(soundEnabled: false);
      await LocalNotificationService().init();

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);

      await tester.runAsync(() async {
        await SocketService().handleWhatsAppMessageForTest({
          'chat': {
            '_id': '6ad5b422a48b44160eb5d402',
            'customerPhone': '919709593705',
            'customerName': 'Chandan',
          },
          'message': {
            '_id': '693a99998888777766665555',
            'chatId': '6ad5b422a48b44160eb5d402',
            'customerPhone': '919709593705',
            'direction': 'INCOMING',
            'messageType': 'text',
            'text': 'Hi',
          },
        });
      });

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(nativeCheckCount, 1);
      expect(showCalls, isEmpty);
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets(
    'Android UI isolate checkAndReserveNotification returning false allows first WhatsApp notification and suppresses second twin',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      final showCalls = <Map<dynamic, dynamic>>[];
      final displayedIds = <String>[];
      LocalNotificationService.onNotificationDisplayed = displayedIds.add;

      final nativeSeenKeys = <String>{};
      final nativeBodyMsgIds = <String, String>{};
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        localNotifChannel,
        (call) async {
          if (call.method == 'show') {
            showCalls.add(Map<dynamic, dynamic>.from(call.arguments as Map));
          } else if (call.method == 'initialize') {
            return true;
          }
          return null;
        },
      );
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        incomingOrderChannel,
        (call) async {
          if (call.method == 'checkAndReserveNotification') {
            final args = Map<String, dynamic>.from(call.arguments as Map);
            final keyMap = Map<String, dynamic>.from(args['keyWindowsMs'] as Map);
            final bodyKeys = (args['chatBodyKeys'] as List).map((e) => e.toString()).toSet();
            final msgId = (args['messageId'] ?? '').toString();
            final hit = keyMap.keys.any((k) {
              if (!nativeSeenKeys.contains(k)) return false;
              if (bodyKeys.contains(k) &&
                  msgId.isNotEmpty &&
                  (nativeBodyMsgIds[k] ?? '').isNotEmpty &&
                  nativeBodyMsgIds[k] != msgId) {
                return false;
              }
              return true;
            });
            if (hit) return true;
            nativeSeenKeys.addAll(keyMap.keys);
            for (final bk in bodyKeys) {
              nativeBodyMsgIds[bk] = msgId;
            }
            return false;
          }
          return null;
        },
      );

      SharedPreferences.setMockInitialValues({'sound_feedback_enabled': false});
      await SoundService().init();
      await SoundService().updateSoundPreferences(soundEnabled: false);
      await LocalNotificationService().init();

      // 1. Socket whatsapp:message arrives first
      await SocketService().handleWhatsAppMessageForTest({
        'notificationId': 'notif_wa_701',
        'chat': {
          '_id': 'chat_wa_701',
          'customerPhone': '919709593705',
          'customerName': 'Chandan',
        },
        'message': {
          '_id': 'msg_wa_701',
          'whatsappMessageId': 'wamid.701',
          'chatId': 'chat_wa_701',
          'customerPhone': '919709593705',
          'direction': 'INCOMING',
          'messageType': 'text',
          'text': '👍',
        },
      });

      // 2. FCM foreground push for the exact same emoji message arrives second
      await FcmService().handleForegroundMessageForTest(
        const RemoteMessage(
          messageId: '0:1796489565999',
          data: {
            'type': 'whatsapp_message',
            'notificationId': 'notif_wa_701',
            'messageId': 'msg_wa_701',
            'wamid': 'wamid.701',
            'chatId': 'chat_wa_701',
            'entityId': 'chat_wa_701',
            'notificationTag': 'chat_chat_wa_701',
            'title': 'WhatsApp: Chandan',
            'message': '👍',
            'customerPhone': '919709593705',
            'customerName': 'Chandan',
          },
        ),
      );

      expect(showCalls, hasLength(1));
      expect(displayedIds, contains('notif_wa_701'));

      // 3. A second distinct emoji message "👍" with new wamid/messageId IS delivered
      await SocketService().handleWhatsAppMessageForTest({
        'notificationId': 'notif_wa_702',
        'chat': {
          '_id': 'chat_wa_701',
          'customerPhone': '919709593705',
          'customerName': 'Chandan',
        },
        'message': {
          '_id': 'msg_wa_702',
          'whatsappMessageId': 'wamid.702',
          'chatId': 'chat_wa_701',
          'customerPhone': '919709593705',
          'direction': 'INCOMING',
          'messageType': 'text',
          'text': '👍',
        },
      });

      expect(showCalls, hasLength(2));
      expect(showCalls[0]['id'], showCalls[1]['id']);
      debugDefaultTargetPlatformOverride = null;
    },
  );

  test(
    'NotificationService never re-pushes whatsapp_message items during inbox list refresh',
    () {
      final service = NotificationService();
      service.stopPollingForTests();

      final waItem = NotificationItem(
        id: 'notif_wa_poll_1',
        title: 'WhatsApp: Rahul',
        message: 'Hello',
        type: NotificationType.whatsappMessage,
        rawType: 'whatsapp_message',
        timestamp: DateTime.now(),
        isRead: false,
        entityType: 'whatsapp_chat',
        entityId: 'chat_1',
      );
      final systemItem = NotificationItem(
        id: 'notif_sys_poll_1',
        title: 'Low Stock Alert',
        message: 'Cheese is low',
        type: NotificationType.lowStock,
        rawType: 'low_stock',
        timestamp: DateTime.now(),
        isRead: false,
        entityType: 'inventory',
        entityId: 'inv_1',
      );

      expect(service.shouldAlertFetchedNotification(waItem), isFalse);
      expect(service.shouldAlertFetchedNotification(systemItem), isTrue);
    },
  );
}
