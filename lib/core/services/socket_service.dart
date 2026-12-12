import 'dart:async';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/widgets.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import '../network/api_endpoints.dart';
import '../models/table_model.dart';
import '../models/order_model.dart';
import '../models/incoming_order_payload.dart';
import '../security/secure_storage_service.dart';
import '../database/database_service.dart';
import 'fcm_service.dart';
import 'local_notification_service.dart';
import 'sound_service.dart';
import '../../features/chat/meta_whatsapp_chat_screen.dart';
import '../../features/notifications/models/notification_model.dart';
import '../../features/orders/whatsapp_order_action_dialog.dart';
import '../../features/orders/incoming_order_accept_screen.dart';

typedef TableUpdateCallback = void Function(TableModel table);
typedef TablesBatchUpdateCallback = void Function(List<TableModel> tables);
typedef TableCreateCallback = void Function(TableModel table);
typedef TableDeleteCallback = void Function(String tableId);
typedef SocketReconnectCallback = void Function();
typedef OrderSettledCallback = void Function(Map<String, dynamic> data);
typedef OrderUpdatedCallback = void Function(Map<String, dynamic> data);
typedef TableItemsAddedCallback = void Function(Map<String, dynamic> data);
typedef OrderCreatedCallback = void Function(OrderModel order);
typedef OrderDeletedCallback = void Function(Map<String, dynamic> data);
typedef SubscriptionUpdateCallback = void Function(Map<String, dynamic> data);
typedef LoyaltyUpdatedCallback = void Function(Map<String, dynamic> data);
typedef WalletUpdatedCallback = void Function(Map<String, dynamic> data);
typedef DeliverySettingsUpdatedCallback = void Function(Map<String, dynamic> data);
typedef PaymentSettingsUpdatedCallback = void Function(Map<String, dynamic> data);
typedef WhatsAppMessageCallback = void Function(Map<String, dynamic> data);
typedef WhatsAppChatUpdateCallback = void Function(Map<String, dynamic> data);
typedef WhatsAppMessageUpdatedCallback = void Function(Map<String, dynamic> data);

class SocketService {
  static final SocketService _instance = SocketService._internal();
  factory SocketService() => _instance;
  SocketService._internal();

  io.Socket? _socket;
  String? _currentBusinessId;
  String? _currentToken;
  bool _isConnecting = false;

  final SecureStorageService _storage = SecureStorageService();
  final Map<String, int> _recentProcessedOrderIds = {};
  bool? _lastHandledSubscriptionState;
  DateTime? _lastHandledSubscriptionTime;

  // Callbacks registered by DatabaseService
  TableUpdateCallback? onTableUpdated;
  TablesBatchUpdateCallback? onTablesBatchUpdated;
  TableCreateCallback? onTableCreated;
  TableDeleteCallback? onTableDeleted;
  SocketReconnectCallback? onReconnected;
  OrderSettledCallback? onOrderSettled;
  OrderUpdatedCallback? onOrderUpdated;
  TableItemsAddedCallback? onTableItemsAdded;
  OrderCreatedCallback? onOrderCreated;
  OrderDeletedCallback? onOrderDeleted;
  SubscriptionUpdateCallback? onSubscriptionUpdated;
  LoyaltyUpdatedCallback? onLoyaltyUpdated;
  WalletUpdatedCallback? onWalletUpdated;
  DeliverySettingsUpdatedCallback? onDeliverySettingsUpdated;
  PaymentSettingsUpdatedCallback? onPaymentSettingsUpdated;
  WhatsAppMessageCallback? onWhatsAppMessage;
  WhatsAppChatUpdateCallback? onWhatsAppChatUpdated;
  WhatsAppMessageUpdatedCallback? onWhatsAppMessageUpdated;

  bool get isConnected => _socket?.connected == true;

  /// Clean server origin URL for Socket.IO connection (strips /api/v1)
  String get _socketBaseUrl {
    final baseUrl = ApiEndpoints.baseUrl;
    var clean = baseUrl.trim();
    if (clean.endsWith('/api/v1')) {
      clean = clean.substring(0, clean.length - 7);
    } else if (clean.endsWith('/api/v1/')) {
      clean = clean.substring(0, clean.length - 8);
    }
    if (clean.endsWith('/')) {
      clean = clean.substring(0, clean.length - 1);
    }
    return clean;
  }

  /// Initialize and connect socket client
  Future<void> connect({String? businessId, String? token}) async {
    if (_isConnecting) return;

    try {
      _isConnecting = true;

      // Extract stored token / businessId if not provided
      final activeToken = token ?? _currentToken ?? await _storage.getAccessToken();
      final activeBusinessId = businessId ?? _currentBusinessId ?? await _storage.getBusinessId();

      _currentToken = activeToken;
      _currentBusinessId = activeBusinessId;

      final serverUrl = _socketBaseUrl;
      debugPrint('[SocketService] Connecting to Socket server: $serverUrl (Business: $activeBusinessId)');

      // If existing socket is connected to the same server, just rejoin room
      if (_socket != null && _socket!.connected) {
        if (activeBusinessId != null && activeBusinessId.isNotEmpty) {
          joinBusinessRoom(activeBusinessId);
        }
        _isConnecting = false;
        return;
      }

      // Dispose any stale socket instance
      _socket?.dispose();

      final options = io.OptionBuilder()
          .setTransports(['websocket', 'polling'])
          .enableAutoConnect()
          .enableReconnection()
          .setReconnectionAttempts(999999)
          .setReconnectionDelay(1000)
          .setReconnectionDelayMax(5000)
          .setTimeout(15000)
          .setAuth({
            if (activeToken != null && activeToken.isNotEmpty) 'token': activeToken,
            if (activeBusinessId != null && activeBusinessId.isNotEmpty) 'businessId': activeBusinessId,
          })
          .setQuery({
            if (activeToken != null && activeToken.isNotEmpty) 'token': activeToken,
            if (activeBusinessId != null && activeBusinessId.isNotEmpty) 'businessId': activeBusinessId,
          })
          .build();

      final socket = io.io(serverUrl, options);
      _socket = socket;

      // Setup Lifecycle Event Listeners
      socket.onConnect((_) {
        debugPrint('[SocketService] Connected successfully to Socket.IO server: $serverUrl');
        joinAllRelevantRooms();
      });

      socket.onReconnect((_) {
        debugPrint('[SocketService] Reconnected to Socket.IO server. Triggering room rejoin and resync...');
        joinAllRelevantRooms();
        // Notify listeners of reconnection so they can reconcile any missed state
        onReconnected?.call();
      });

      socket.onDisconnect((reason) {
        debugPrint('[SocketService] Disconnected from Socket.IO server: $reason');
      });

      socket.onConnectError((err) {
        debugPrint('[SocketService] Connection error: $err');
      });

      socket.onError((err) {
        debugPrint('[SocketService] Socket error: $err');
      });

      // --- REAL-TIME BUSINESS EVENT HANDLERS ---
      
      // Single table updated (status, order total, occupancy, etc.)
      socket.on('table:updated', (data) => _handleSingleTableUpdate(data));

      // Batch tables updated (e.g., table shifting or bulk count sync)
      socket.on('tables:batch_updated', (data) => _handleBatchTablesUpdate(data));

      // Table created
      socket.on('table:created', (data) => _handleTableCreated(data));

      // Table deleted
      socket.on('table:deleted', (data) => _handleTableDeleted(data));

      // Order created, settled & updated events across all naming conventions
      socket.on('order:created', (data) => _handleOrderCreated(data));
      socket.on('order_created', (data) => _handleOrderCreated(data));
      socket.on('new_order', (data) => _handleOrderCreated(data));
      socket.on('newOrder', (data) => _handleOrderCreated(data));
      socket.on('order:settled', (data) => _handleOrderSettled(data));
      socket.on('order:updated', (data) => _handleOrderUpdated(data));
      socket.on('order_updated', (data) => _handleOrderUpdated(data));
      socket.on('table_items_added', (data) => _handleTableItemsAdded(data));
      socket.on('order:deleted', (data) => _handleOrderDeleted(data));

      // Subscription updated events (real-time toggle from MongoDB Compass or API)
      socket.on('subscription:updated', (data) => _handleSubscriptionUpdated(data));

      // Real-time customer loyalty points & cashback balance updates
      socket.on('loyalty:updated', (data) => _handleLoyaltyUpdated(data));

      // Real-time business messaging wallet balance updates
      socket.on('wallet:updated', (data) => _handleWalletUpdated(data));
      socket.on('wallet:balance_updated', (data) => _handleWalletUpdated(data));
      socket.on('wallet_updated', (data) => _handleWalletUpdated(data));

      // Real-time delivery settings updates
      socket.on('delivery_settings_updated', (data) => _handleDeliverySettingsUpdated(data));

      // Real-time payment settings updates
      socket.on('payment_settings_updated', (data) => _handlePaymentSettingsUpdated(data));

      // Instant push notification delivery (<50ms)
      socket.on('notification:new', (data) => _handleNotificationNew(data));

      // Real-time WhatsApp messages & chat updates (<50ms)
      socket.on('whatsapp:message', (data) => _handleWhatsAppMessage(data));
      socket.on('whatsapp:chat_updated', (data) => _handleWhatsAppChatUpdated(data));
      socket.on('whatsapp:message:updated', (data) => _handleWhatsAppMessageUpdated(data));
            socket.on('whatsapp:order:request', (data) => _handleWhatsAppOrderRequest(data));
      socket.on('whatsapp:order:dismiss', (data) => _handleWhatsAppOrderDismiss(data));
      socket.on('whatsapp:order:accepted', (data) => _handleWhatsAppOrderAccepted(data));
      socket.on('whatsapp:order:rejected', (data) => _handleWhatsAppOrderRejected(data));

      socket.connect();
    } catch (e) {
      debugPrint('[SocketService] Failed to initialize socket: $e');
    } finally {
      _isConnecting = false;
    }
  }

  /// Explicitly join business tenant room
  void joinBusinessRoom(String businessId) {
    _currentBusinessId = businessId;
    if (_socket != null && _socket!.connected) {
      debugPrint('[SocketService] Joining room for business: $businessId');
      _socket!.emit('join_business', {'businessId': businessId});
    }
  }

  /// Join all applicable tenant, user, and POS rooms for 100% real-time notification reliability
  Future<void> joinAllRelevantRooms({String? businessId, String? userId}) async {
    try {
      final activeBiz = businessId ?? _currentBusinessId ?? await _storage.getBusinessId();
      final activeUser = userId ?? await _storage.getUserId();

      if (_socket != null && _socket!.connected) {
        if (activeBiz != null && activeBiz.isNotEmpty) {
          debugPrint('[SocketService] Joining room for business: $activeBiz');
          _socket!.emit('join_business', {'businessId': activeBiz});
        }
        if (activeUser != null && activeUser.isNotEmpty && activeUser != activeBiz) {
          debugPrint('[SocketService] Joining room for user: $activeUser');
          _socket!.emit('join_business', {'businessId': activeUser});
        }
        _socket!.emit('join_business', {'businessId': 'rest_001'});
        _socket!.emit('join_business', {'businessId': 'default'});
      }
    } catch (e) {
      debugPrint('[SocketService] Error joining rooms: $e');
    }
  }

  /// Update business ID and rejoin room if changed
  void updateBusinessId(String businessId) {
    if (businessId.trim().isEmpty) return;
    _currentBusinessId = businessId.trim();
    if (_socket != null && _socket!.connected) {
      joinAllRelevantRooms(businessId: _currentBusinessId);
    }
  }

  void _handleLoyaltyUpdated(dynamic data) {
    try {
      if (data == null) return;
      final Map<String, dynamic> rawMap =
          data is Map ? Map<String, dynamic>.from(data) : {};
      if (rawMap.isNotEmpty) {
        debugPrint('[SocketService] Received loyalty:updated event for: ${rawMap['customerPhone']}');
        onLoyaltyUpdated?.call(rawMap);
      }
    } catch (e) {
      debugPrint('[SocketService] Error processing loyalty:updated event: $e');
    }
  }

  void _handleWalletUpdated(dynamic data) {
    try {
      if (data == null) return;
      final Map<String, dynamic> rawMap =
          data is Map ? Map<String, dynamic>.from(data) : {};
      if (rawMap.isNotEmpty) {
        debugPrint('[SocketService] Received wallet:updated event: ${rawMap['balance'] ?? rawMap['walletBalance']}');
        onWalletUpdated?.call(rawMap);
      }
    } catch (e) {
      debugPrint('[SocketService] Error processing wallet:updated event: $e');
    }
  }

  void _handleDeliverySettingsUpdated(dynamic data) {
    try {
      if (data == null) return;
      final Map<String, dynamic> rawMap =
          data is Map ? Map<String, dynamic>.from(data) : {};
      if (rawMap.isNotEmpty) {
        debugPrint('[SocketService] Received delivery_settings_updated event');
        onDeliverySettingsUpdated?.call(rawMap);
      }
    } catch (e) {
      debugPrint('[SocketService] Error processing delivery_settings_updated event: $e');
    }
  }

  void _handlePaymentSettingsUpdated(dynamic data) {
    try {
      final Map<String, dynamic> rawMap =
          data is Map ? Map<String, dynamic>.from(data) : {};
      if (rawMap.isNotEmpty) {
        debugPrint('[SocketService] Received payment_settings_updated event');
        onPaymentSettingsUpdated?.call(rawMap);
      }
    } catch (e) {
      debugPrint('[SocketService] Error processing payment_settings_updated event: $e');
    }
  }

  void _handleSingleTableUpdate(dynamic data) {
    try {
      if (data == null) return;
      final Map<String, dynamic> rawMap = data is Map ? Map<String, dynamic>.from(data) : {};
      final tableMap = rawMap['table'] is Map
          ? Map<String, dynamic>.from(rawMap['table'] as Map)
          : rawMap;

      if (tableMap.isNotEmpty) {
        final tableModel = TableModel.fromJson(tableMap);
        debugPrint('[SocketService] Received table update for: ${tableModel.name} (Status: ${tableModel.status.name})');
        onTableUpdated?.call(tableModel);
      }
    } catch (e) {
      debugPrint('[SocketService] Error processing table:updated event: $e');
    }
  }

  void _handleBatchTablesUpdate(dynamic data) {
    try {
      if (data == null) return;
      final Map<String, dynamic> rawMap = data is Map ? Map<String, dynamic>.from(data) : {};
      final rawList = rawMap['tables'] as List<dynamic>?;
      if (rawList != null && rawList.isNotEmpty) {
        final tables = rawList
            .whereType<Map>()
            .map((m) => TableModel.fromJson(Map<String, dynamic>.from(m)))
            .toList();
        debugPrint('[SocketService] Received batch tables update for ${tables.length} tables');
        onTablesBatchUpdated?.call(tables);
      }
    } catch (e) {
      debugPrint('[SocketService] Error processing tables:batch_updated event: $e');
    }
  }

  void _handleTableCreated(dynamic data) {
    try {
      if (data == null) return;
      final Map<String, dynamic> rawMap = data is Map ? Map<String, dynamic>.from(data) : {};
      if (rawMap['tables'] is List) {
        final rawList = rawMap['tables'] as List<dynamic>;
        for (final item in rawList.whereType<Map>()) {
          final t = TableModel.fromJson(Map<String, dynamic>.from(item));
          onTableCreated?.call(t);
        }
      } else if (rawMap['table'] is Map) {
        final t = TableModel.fromJson(Map<String, dynamic>.from(rawMap['table'] as Map));
        onTableCreated?.call(t);
      }
    } catch (e) {
      debugPrint('[SocketService] Error processing table:created event: $e');
    }
  }

  void _handleTableDeleted(dynamic data) {
    try {
      if (data == null) return;
      final Map<String, dynamic> rawMap = data is Map ? Map<String, dynamic>.from(data) : {};
      final tableId = rawMap['tableId']?.toString() ?? rawMap['id']?.toString() ?? '';
      if (tableId.isNotEmpty) {
        debugPrint('[SocketService] Received table:deleted event for table ID: $tableId');
        onTableDeleted?.call(tableId);
      }
    } catch (e) {
      debugPrint('[SocketService] Error processing table:deleted event: $e');
    }
  }

  void _handleOrderSettled(dynamic data) {
    try {
      if (data == null) return;
      final Map<String, dynamic> rawMap = data is Map ? Map<String, dynamic>.from(data) : {};
      debugPrint('[SocketService] Received order:settled event for: ${rawMap['orderNumber'] ?? rawMap['orderId']} (Table: ${rawMap['tableNumber']})');
      onOrderSettled?.call(rawMap);
    } catch (e) {
      debugPrint('[SocketService] Error processing order:settled event: $e');
    }
  }

    void _handleOrderUpdated(dynamic data) {
    try {
      if (data == null) return;
      final Map<String, dynamic> rawMap = data is Map ? Map<String, dynamic>.from(data) : {};
      final order = rawMap['order'] is Map ? Map<String, dynamic>.from(rawMap['order']) : rawMap;
      final orderId = (rawMap['orderId'] ?? order['_id'] ?? order['id'] ?? '').toString();
      final orderNumber = (rawMap['orderNumber'] ?? order['orderNumber'])?.toString();
      final status = (rawMap['status'] ?? order['status'])?.toString().toLowerCase();

      debugPrint('[SocketService] Received order:updated event for: ${orderNumber ?? orderId} (Status: $status)');

      // If order transitioned out of pending, dismiss modal and stop ringtone on all devices
      if (status != null && status.isNotEmpty && status != 'pending' && (orderId.isNotEmpty || (orderNumber?.isNotEmpty ?? false))) {
        unawaited(recordHandledOrder(orderId, orderNumber));
        SoundService.stopOrderRingtone();
        IncomingOrderAcceptScreen.dismissIfShowing(
          orderId: orderId,
          orderNumber: orderNumber,
          action: status,
        );
        WhatsAppOrderActionDialog.dismissIfShowing(
          orderId: orderId,
          orderNumber: orderNumber,
          action: status,
        );
        if (orderId.isNotEmpty) {
          LocalNotificationService().cancelNotificationForOrder(orderId);
        }
      }

      onOrderUpdated?.call(rawMap);
    } catch (e) {
      debugPrint('[SocketService] Error processing order:updated event: $e');
    }
  }

  void _handleTableItemsAdded(dynamic data) {
    try {
      if (data == null) return;
      final Map<String, dynamic> rawMap =
          data is Map ? Map<String, dynamic>.from(data) : {};
      final orderMap = rawMap['order'] is Map
          ? Map<String, dynamic>.from(rawMap['order'] as Map)
          : rawMap;
      final orderNumber =
          (rawMap['orderNumber'] ?? orderMap['orderNumber'] ?? rawMap['orderId'] ?? '')
              .toString();
      debugPrint('[SocketService] Received table_items_added for: $orderNumber');
      onTableItemsAdded?.call(rawMap);
    } catch (e) {
      debugPrint('[SocketService] Error processing table_items_added event: $e');
    }
  }

  void _handleOrderDeleted(dynamic data) {
    try {
      if (data == null) return;
      final Map<String, dynamic> rawMap = data is Map ? Map<String, dynamic>.from(data) : {};
      debugPrint('[SocketService] Received order:deleted event for: ${rawMap['orderNumber'] ?? rawMap['orderId']}');
      onOrderDeleted?.call(rawMap);
    } catch (e) {
      debugPrint('[SocketService] Error processing order:deleted event: $e');
    }
  }

  Future<void> _handleOrderCreated(dynamic data) async {
    try {
      if (data == null) return;
      final Map<String, dynamic> rawMap = data is Map ? Map<String, dynamic>.from(data) : {};
      final orderMap = rawMap['order'] is Map ? Map<String, dynamic>.from(rawMap['order'] as Map) : rawMap;
      if (orderMap.isNotEmpty) {
        final orderModel = OrderModel.fromJson(orderMap);
        debugPrint('[SocketService] 🛒 Received order:created event for: #${orderModel.orderNumber} (Status: ${orderModel.status.name})');
        onOrderCreated?.call(orderModel);

        // ONLY trigger instant sound, notification, and Accept / Reject popup dialog for external online/WhatsApp orders.
        // In-store dine-in table orders and local counter POS orders should NEVER trigger the incoming order accept screen or ringtones!
        final orderId = orderModel.id.isNotEmpty ? orderModel.id : (rawMap['orderId'] ?? '').toString();
        final orderNum = orderModel.orderNumber.isNotEmpty ? orderModel.orderNumber : (rawMap['orderNumber'] ?? '').toString();
        final oSource = (orderModel.orderSource ?? rawMap['orderSource'] ?? '').toString().toLowerCase();
        final rawOrderType = '${orderModel.orderType.name} ${rawMap['orderType'] ?? ''}'.toLowerCase();
        final cleanType = rawOrderType.replaceAll(RegExp(r'[-_\s]'), '');
        final tblNum = IncomingOrderPayload.tableNumber(rawMap);
        final bool isTable = (tblNum != null && tblNum.trim().isNotEmpty) ||
            oSource.contains('qr') ||
            oSource.contains('table') ||
            cleanType.contains('table') ||
            cleanType.contains('dine');
        final bool isKot = orderModel.paymentMethod.toLowerCase().contains('kot') ||
            orderModel.status == OrderStatus.preparing ||
            rawMap['isKot'] == true;
        final bool isExplicitExternal = orderModel.isExternalOnlineOrder ||
            orderModel.isWhatsAppOrder ||
            orderModel.isProfileOrder ||
            isTable ||
            oSource == 'whatsapp' ||
            oSource == 'profile' ||
            oSource == 'online' ||
            oSource == 'storefront' ||
            oSource == 'qr' ||
            cleanType.contains('whatsapp') ||
            cleanType.contains('profile');
        final bool isPosOrder = !isExplicitExternal && (
            orderModel.isPosOrder ||
            oSource == 'pos' ||
            oSource == 'counter' ||
            oSource == 'local' ||
            DatabaseService.isKnownPosOrder(orderId) ||
            DatabaseService.isKnownPosOrder(orderNum) ||
            DatabaseService.isOrderDismissed(orderId, orderNum));

        final bool isExternalIncomingOrder = isExplicitExternal && !isPosOrder;

        if (isPosOrder || (!isTable && isKot) || !isExternalIncomingOrder) {
          debugPrint('[SocketService] Suppressing incoming alert for local POS / KOT order: #${orderModel.orderNumber}');
          return;
        }

        if (orderModel.status == OrderStatus.pending && isExternalIncomingOrder) {
          final dedupeKeys = <String>[
            if (orderId.isNotEmpty) 'order_$orderId',
            if (orderNum.isNotEmpty) 'ordernum_${orderNum.replaceAll('#', '')}',
          ];
          if (_isDuplicateSocketKey(dedupeKeys, windowMs: 30000)) {
            debugPrint('[SocketService] Suppressing duplicate order:created handling for: $dedupeKeys');
            return;
          }

          final notifTitle = isTable
              ? '🔔 Table $tblNum • #${orderModel.orderNumber} • ₹${orderModel.totalAmount.toStringAsFixed(0)}'
              : '🔔 #${orderModel.orderNumber} • ₹${orderModel.totalAmount.toStringAsFixed(0)}';
          final notifBody = isTable
              ? 'Table Dine-In Order: ${orderModel.customerName ?? "Customer"}'
              : '${orderModel.customerName ?? "Customer"} • ${orderModel.orderType.name.toUpperCase()}';

          final trimmedNotes = orderModel.notes?.trim() ?? '';
          final orderPayload = {
            'type': 'whatsapp_order_request',
            'orderId': orderModel.id,
            'orderNumber': orderModel.orderNumber,
            'customerPhone': orderModel.customerPhone,
            'customerName': orderModel.customerName,
            'totalAmount': orderModel.totalAmount.toString(),
            'orderType': orderModel.orderType.name,
            'orderSource': oSource.isNotEmpty ? oSource : (isTable ? 'storefront' : 'whatsapp'),
            'deliveryAddress': orderModel.deliveryAddress,
            'tableNumber': tblNum,
            'isPaid': orderModel.isPaid,
            'paymentStatus': orderModel.paymentStatus,
            'paymentMethod': orderModel.paymentMethod,
            'items': orderModel.items.map((i) => i.toJson()).toList(),
            if (trimmedNotes.isNotEmpty) 'notes': trimmedNotes,
          };

          await _presentIncomingExternalOrderAlert(
            orderId: orderModel.id,
            orderNumber: orderModel.orderNumber,
            title: notifTitle,
            body: notifBody,
            orderPayload: orderPayload,
            metadata: {
              'orderId': orderModel.id,
              'orderNumber': orderModel.orderNumber,
              'type': 'whatsapp_order_request',
              'orderSource': oSource.isNotEmpty ? oSource : (isTable ? 'storefront' : 'whatsapp'),
              'orderType': orderModel.orderType.name,
              'customerName': orderModel.customerName,
              'customerPhone': orderModel.customerPhone,
              'totalAmount': orderModel.totalAmount.toString(),
              'tableNumber': tblNum,
              'isPaid': orderModel.isPaid,
              'paymentStatus': orderModel.paymentStatus,
              'paymentMethod': orderModel.paymentMethod,
              if (trimmedNotes.isNotEmpty) 'notes': trimmedNotes,
            },
          );
        }
      }
    } catch (e) {
      debugPrint('[SocketService] Error processing order:created event: $e');
    }
  }

  void _handleSubscriptionUpdated(dynamic data) {
    try {
      if (data == null) return;
      final Map<String, dynamic> rawMap = data is Map ? Map<String, dynamic>.from(data) : {};

      bool? newState;
      if (rawMap['isSubscriptionActive'] != null) {
        newState = rawMap['isSubscriptionActive'] == true;
      } else if (rawMap['isActive'] != null) {
        newState = rawMap['isActive'] == true;
      } else if (rawMap['isSubscribed'] != null) {
        newState = rawMap['isSubscribed'] == true;
      } else if (rawMap['status'] != null) {
        newState = rawMap['status'] == 'active';
      }

      final now = DateTime.now();
      if (_lastHandledSubscriptionState == newState &&
          _lastHandledSubscriptionTime != null &&
          now.difference(_lastHandledSubscriptionTime!).inMilliseconds < 1500) {
        // Drop identical duplicate subscription events within 1.5s
        return;
      }

      _lastHandledSubscriptionState = newState;
      _lastHandledSubscriptionTime = now;

      debugPrint('[SocketService] Received subscription:updated event: $rawMap');
      onSubscriptionUpdated?.call(rawMap);
    } catch (e) {
      debugPrint('[SocketService] Error processing subscription:updated event: $e');
    }
  }

  bool _isDuplicateSocketKey(List<String> keys, {int windowMs = 30000}) {
    final validKeys = keys.where((k) => k.trim().isNotEmpty).toList();
    if (validKeys.isEmpty) return false;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final key in validKeys) {
      final prev = _recentProcessedOrderIds[key];
      if (prev != null && now - prev < windowMs) {
        return true;
      }
    }
    for (final key in validKeys) {
      _recentProcessedOrderIds[key] = now;
    }
    if (_recentProcessedOrderIds.length > 150) {
      _recentProcessedOrderIds.removeWhere((_, time) => now - time > 120000);
    }
    return false;
  }

  Future<void> _presentIncomingExternalOrderAlert({
    required String orderId,
    required String orderNumber,
    required String title,
    required String body,
    required Map<String, dynamic> orderPayload,
    required Map<String, dynamic> metadata,
  }) async {
    final encodedPayload = jsonEncode(orderPayload);
    final delivered = await LocalNotificationService().showPushNotification(
      id: orderId.isNotEmpty
          ? orderId.hashCode.abs().remainder(100000)
          : (orderNumber.isNotEmpty
                ? orderNumber.hashCode.abs().remainder(100000)
                : 0),
      tag: 'order_${orderId.isNotEmpty ? orderId : orderNumber}',
      title: title,
      body: body,
      payload: encodedPayload,
      type: NotificationType.whatsappOrderRequest,
      channelId: 'apna_pos_whatsapp_orders_v2',
      metadata: metadata,
      playSound: true,
    );

    if (delivered) {
      SoundService.boostHardwareVolume();
      SoundService.bringAppToFront(payload: encodedPayload, isUrgent: true);
    }
    LocalNotificationService.handlePayloadDirectly(orderPayload);
  }

  bool get _shouldDeferBackgroundSocketPush {
    if (!FcmService.isSupported) return false;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    return lifecycle != null && lifecycle != AppLifecycleState.resumed;
  }

  Future<void> _handleNotificationNew(dynamic data) async {
    try {
      if (data == null) return;
      final Map<String, dynamic> rawMap = data is Map ? Map<String, dynamic>.from(data) : {};
      final notifData = rawMap['notification'] is Map
          ? Map<String, dynamic>.from(rawMap['notification'] as Map)
          : rawMap;
      if (notifData.isEmpty) return;

      final type = notifData['type']?.toString() ?? 'system';
      final title = notifData['title']?.toString() ?? 'Notification';
      final message = notifData['message']?.toString() ?? '';
      final metadata = notifData['metadata'] is Map
          ? Map<String, dynamic>.from(notifData['metadata'] as Map)
          : <String, dynamic>{};

      // Suppress new order push notifications
      if (type == 'new_order' || type == 'newOrder') return;

      final combinedMeta = <String, dynamic>{...metadata, ...notifData};
      final ids = LocalNotificationService.extractIdentifiers(combinedMeta);

      // Multi-room socket guard: a single emission may reach business, user, rest_001, and default rooms.
      final socketNotifKeys = <String>[
        if (ids.notificationId.isNotEmpty) 'sock_notif_${ids.notificationId}',
        if (ids.notificationId.isEmpty && title.trim().isNotEmpty)
          'sock_notif_content_${title.trim().toLowerCase()}_${message.trim().toLowerCase()}_${ids.entityId}',
      ];
      if (_isDuplicateSocketKey(socketNotifKeys, windowMs: 30000)) {
        debugPrint('[SocketService] Suppressing duplicate notification:new socket frame for: "$title"');
        return;
      }

      debugPrint('[SocketService] 🔔 Instant notification received via socket: "$title"');

      // WhatsApp messages are already handled by _handleWhatsAppMessage with 0ms dedicated logic
      if (type == 'whatsapp_message' || notifData['entityType'] == 'whatsapp_chat') {
        debugPrint('[SocketService] Skipping notification:new for whatsapp_message to prevent duplicate banner');
        return;
      }

      // When mobile app is backgrounded, yield briefly so native FCM delivery
      // records/renders first and Socket acts only as fallback without double banners.
      if (_shouldDeferBackgroundSocketPush) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }

      if (type == 'daily_sales_summary' || notifData['entityType'] == 'sales_report') {
        await LocalNotificationService().showPushNotification(
          id: 9991,
          tag: 'daily_sales_summary',
          title: title,
          body: message,
          payload: jsonEncode(notifData),
          type: NotificationType.dailySalesSummary,
          entityType: notifData['entityType']?.toString(),
          entityId: ids.entityId.isNotEmpty ? ids.entityId : notifData['entityId']?.toString(),
          metadata: {
            ...combinedMeta,
            if (ids.notificationId.isNotEmpty) 'notificationId': ids.notificationId,
          },
          playSound: true,
          channelId: 'apna_pos_sales_v2',
          channelName: 'Sales & Business Reports',
          channelDescription: 'Extended high-priority daily sales summaries and business metrics',
        );
        return;
      }

      final entityId = ids.entityId;
      final tagKey = ids.notificationId.isNotEmpty
          ? 'notif_${ids.notificationId}'
          : (entityId.isNotEmpty ? '${notifData['entityType'] ?? type}_$entityId' : null);
      final notifId = ids.notificationId.isNotEmpty
          ? ids.notificationId.hashCode.abs().remainder(100000)
          : (entityId.isNotEmpty ? entityId.hashCode.abs().remainder(100000) : 0);

      await LocalNotificationService().showPushNotification(
        id: notifId,
        tag: tagKey,
        title: title,
        body: message,
        payload: jsonEncode(notifData),
        type: LocalNotificationService().resolveNotificationType(type),
        entityType: notifData['entityType']?.toString(),
        entityId: entityId.isNotEmpty ? entityId : null,
        metadata: {
          ...combinedMeta,
          if (ids.notificationId.isNotEmpty) 'notificationId': ids.notificationId,
        },
        playSound: true,
      );
    } catch (e) {
      debugPrint('[SocketService] Error handling notification:new: $e');
    }
  }

  Future<void> _handleWhatsAppMessage(dynamic data) async {
    try {
      if (data == null) return;
      final Map<String, dynamic> rawMap = data is Map ? Map<String, dynamic>.from(data) : {};
      debugPrint('[SocketService] 💬 WhatsApp message event received via socket');

      final msgMap = rawMap['message'] is Map ? Map<String, dynamic>.from(rawMap['message'] as Map) : null;
      final chatMap = rawMap['chat'] is Map ? Map<String, dynamic>.from(rawMap['chat'] as Map) : null;

      // 1. Forward directly to in-app stream listeners for 0ms chat screen rendering
      onWhatsAppMessage?.call(rawMap);

      // 2. Trigger high-priority push notification for incoming WhatsApp messages
      if (msgMap != null && (msgMap['direction']?.toString().toUpperCase() == 'INCOMING')) {
        final chatId = msgMap['chatId']?.toString() ?? chatMap?['_id']?.toString() ?? chatMap?['id']?.toString() ?? '';
        final messageId = (msgMap['_id'] ?? msgMap['id'] ?? msgMap['messageId'] ?? '').toString().trim();
        final wamid = (msgMap['whatsappMessageId'] ?? msgMap['wamid'] ?? '').toString().trim();
        final notificationId = (rawMap['notificationId'] ?? msgMap['notificationId'] ?? '').toString().trim();
        final customerPhone = msgMap['customerPhone']?.toString() ?? chatMap?['customerPhone']?.toString() ?? '';
        final customerName = chatMap?['customerName']?.toString() ?? '';
        final text = msgMap['text']?.toString() ?? '';
        final messageType = msgMap['messageType']?.toString() ?? 'text';
        final isImage = messageType == 'image' || (msgMap['mediaUrl'] != null && msgMap['mediaUrl'].toString().isNotEmpty);

        // Drop multi-room duplicate socket notifications for the same incoming WhatsApp message
        final waDedupeKeys = <String>[
          if (messageId.isNotEmpty) 'sock_wa_msg_$messageId',
          if (wamid.isNotEmpty) 'sock_wa_wamid_$wamid',
          if (notificationId.isNotEmpty) 'sock_wa_notif_$notificationId',
          if (messageId.isEmpty && wamid.isEmpty && chatId.isNotEmpty)
            'sock_wa_body_${chatId}_${text.trim().toLowerCase()}',
        ];
        if (_isDuplicateSocketKey(waDedupeKeys, windowMs: 30000)) {
          debugPrint('[SocketService] Suppressing duplicate whatsapp:message alert for chat=$chatId msg=$messageId wamid=$wamid');
          return;
        }

        final senderDisplay = customerName.isNotEmpty && !customerName.startsWith('Customer ')
            ? customerName
            : (customerPhone.startsWith('91') && customerPhone.length == 12
                ? '+91 ${customerPhone.substring(2, 7)} ${customerPhone.substring(7)}'
                : customerPhone);

        final body = isImage
            ? (text.isNotEmpty && text != '[Photo]' ? '📷 $text' : '📷 Photo')
            : (text.isNotEmpty ? text : 'New message');

        final isCurrentlyViewingChat = MetaWhatsAppChatScreen.activeChatId != null &&
            MetaWhatsAppChatScreen.activeChatId == chatId;

        if (isCurrentlyViewingChat) {
          // Play in-chat audio chime without blocking screen
          SoundService.playNotificationSound();
        } else {
          // When mobile app is backgrounded, yield briefly so native FCM delivery
          // records/renders first without racing against the Socket isolate.
          if (_shouldDeferBackgroundSocketPush) {
            await Future<void>.delayed(const Duration(milliseconds: 500));
          }

          final deterministicId = chatId.isNotEmpty ? chatId.hashCode.abs().remainder(100000) : 0;
          final deterministicTag = chatId.isNotEmpty ? 'chat_$chatId' : null;

          // Trigger instant floating push notification banner with sound and vibration
          await LocalNotificationService().showPushNotification(
            id: deterministicId,
            tag: deterministicTag,
            title: 'WhatsApp: $senderDisplay',
            body: body,
            payload: jsonEncode({
              'type': 'whatsapp_message',
              'entityType': 'whatsapp_chat',
              'entityId': chatId,
              if (notificationId.isNotEmpty) 'notificationId': notificationId,
              if (messageId.isNotEmpty) 'messageId': messageId,
              if (wamid.isNotEmpty) 'wamid': wamid,
              'notificationTag': deterministicTag,
              'metadata': {
                'chatId': chatId,
                if (notificationId.isNotEmpty) 'notificationId': notificationId,
                if (messageId.isNotEmpty) 'messageId': messageId,
                if (wamid.isNotEmpty) 'wamid': wamid,
                'customerPhone': customerPhone,
                'customerName': senderDisplay,
                'messageType': messageType,
              },
            }),
            type: NotificationType.whatsappMessage,
            entityType: 'whatsapp_chat',
            entityId: chatId,
            metadata: {
              'chatId': chatId,
              if (notificationId.isNotEmpty) 'notificationId': notificationId,
              if (messageId.isNotEmpty) 'messageId': messageId,
              if (wamid.isNotEmpty) 'wamid': wamid,
              'notificationTag': deterministicTag,
              'customerPhone': customerPhone,
              'customerName': senderDisplay,
            },
            playSound: true,
            channelId: 'apna_pos_whatsapp_messages_v1',
            channelName: 'WhatsApp Messages',
          );
        }
      }
    } catch (e) {
      debugPrint('[SocketService] Error processing whatsapp:message: $e');
    }
  }

  void _handleWhatsAppChatUpdated(dynamic data) {
    try {
      if (data == null) return;
      final Map<String, dynamic> rawMap = data is Map ? Map<String, dynamic>.from(data) : {};
      debugPrint('[SocketService] 💬 WhatsApp chat update event received via socket');
      onWhatsAppChatUpdated?.call(rawMap);
    } catch (e) {
      debugPrint('[SocketService] Error processing whatsapp:chat_updated: $e');
    }
  }

  void _handleWhatsAppMessageUpdated(dynamic data) {
    try {
      if (data == null) return;
      final Map<String, dynamic> rawMap = data is Map ? Map<String, dynamic>.from(data) : {};
      debugPrint('[SocketService] 💬 WhatsApp media update event received via socket');
      onWhatsAppMessageUpdated?.call(rawMap);
    } catch (e) {
      debugPrint('[SocketService] Error processing whatsapp:message:updated: $e');
    }
  }

  Future<void> _handleWhatsAppOrderRequest(dynamic data) async {
    try {
      if (data == null) return;
      final Map<String, dynamic> rawMap = data is Map ? Map<String, dynamic>.from(data) : {};
      debugPrint('[SocketService] 🔔 Urgent WhatsApp order request received via socket');

      final orderData = rawMap['order'] is Map ? Map<String, dynamic>.from(rawMap['order'] as Map) : rawMap;
      final orderId = orderData['_id']?.toString() ??
          orderData['id']?.toString() ??
          orderData['orderId']?.toString() ??
          rawMap['orderId']?.toString() ??
          rawMap['_id']?.toString() ??
          rawMap['id']?.toString() ??
          '';
      final orderNumber = orderData['orderNumber']?.toString() ??
          rawMap['orderNumber']?.toString() ??
          '';
      final customerPhone = rawMap['customerPhone']?.toString() ?? orderData['customerPhone']?.toString() ?? '';
      final customerName = rawMap['customerName']?.toString() ?? orderData['customerName']?.toString() ?? 'Customer';
      final totalAmount = double.tryParse(orderData['totalAmount']?.toString() ?? '0') ?? 0.0;
      final orderType = orderData['orderType']?.toString() ?? 'takeaway';
      final deliveryAddress = orderData['deliveryAddress']?.toString() ?? '';
      final notes = (orderData['notes'] ??
              orderData['specialInstructions'] ??
              orderData['deliveryInstructions'] ??
              orderData['kitchenNotes'] ??
              rawMap['notes'] ??
              rawMap['specialInstructions'] ??
              rawMap['deliveryInstructions'] ??
              data['notes'] ??
              '')
          .toString()
          .trim();
      final items = orderData['items'];

      final cleanType = orderType.toLowerCase().replaceAll(RegExp(r'[-_\s]'), '');
      final tblNum = IncomingOrderPayload.tableNumber(rawMap);
      final oSource = (orderData['orderSource'] ?? rawMap['orderSource'] ?? rawMap['source'] ?? data['orderSource'] ?? 'whatsapp').toString().toLowerCase();
      final bool isTable = (tblNum != null && tblNum.isNotEmpty) ||
          oSource.contains('qr') ||
          oSource.contains('table') ||
          cleanType.contains('table') ||
          cleanType.contains('dine');

      final bool isExplicitExternal = oSource == 'whatsapp' ||
          oSource == 'profile' ||
          oSource == 'storefront' ||
          oSource == 'online' ||
          oSource == 'qr' ||
          isTable ||
          rawMap['type'] == 'whatsapp_order_request' ||
          cleanType.contains('whatsapp') ||
          cleanType.contains('profile');

      final bool isPosOrder = !isExplicitExternal && (
          oSource == 'pos' ||
          oSource == 'counter' ||
          oSource == 'local' ||
          DatabaseService.isKnownPosOrder(orderId) ||
          DatabaseService.isKnownPosOrder(orderNumber));

      if (isPosOrder) {
        debugPrint('[SocketService] Suppressing whatsapp:order:request for POS order: $orderNumber / $orderId');
        return;
      }

      final dedupeKeys = <String>[
        if (orderId.isNotEmpty) 'order_$orderId',
        if (orderNumber.isNotEmpty) 'ordernum_${orderNumber.replaceAll('#', '')}',
      ];
      if (_isDuplicateSocketKey(dedupeKeys, windowMs: 30000)) {
        debugPrint('[SocketService] Suppressing duplicate whatsapp:order:request for: $dedupeKeys');
        return;
      }

      final paymentStatusStr = (orderData['paymentStatus'] ?? rawMap['paymentStatus'] ?? 'pending').toString();
      final paymentMethodStr = (orderData['paymentMethod'] ?? rawMap['paymentMethod'] ?? '').toString();
      final isPaidFlag = orderData['isPaid'] == true ||
          orderData['isPaid']?.toString().toLowerCase() == 'true' ||
          rawMap['isPaid'] == true ||
          rawMap['isPaid']?.toString().toLowerCase() == 'true' ||
          paymentStatusStr.toLowerCase() == 'paid';

      final orderPayload = {
        'type': 'whatsapp_order_request',
        'orderId': orderId,
        'orderNumber': orderNumber,
        'customerPhone': customerPhone,
        'customerName': customerName,
        'totalAmount': totalAmount.toString(),
        'orderType': orderType,
        'orderSource': oSource,
        'deliveryAddress': deliveryAddress,
        'tableNumber': tblNum,
        'isPaid': isPaidFlag,
        'paymentStatus': isPaidFlag ? 'paid' : paymentStatusStr,
        'paymentMethod': paymentMethodStr,
        'items': items,
        if (notes.isNotEmpty) 'notes': notes,
      };

      await _presentIncomingExternalOrderAlert(
        orderId: orderId,
        orderNumber: orderNumber,
        title: '🔔 #$orderNumber • ₹${totalAmount.toStringAsFixed(0)}',
        body: '$customerName (${orderType.toUpperCase()})${isPaidFlag ? ' • PAID' : ''}',
        orderPayload: orderPayload,
        metadata: {
          'orderId': orderId,
          'orderNumber': orderNumber,
          'type': 'whatsapp_order_request',
          'orderSource': oSource,
          'orderType': orderType,
          'tableNumber': tblNum,
          'customerName': customerName,
          'customerPhone': customerPhone,
          'totalAmount': totalAmount.toString(),
          'isPaid': isPaidFlag,
          'paymentStatus': isPaidFlag ? 'paid' : paymentStatusStr,
          'paymentMethod': paymentMethodStr,
          if (notes.isNotEmpty) 'notes': notes,
        },
      );
    } catch (e) {
      debugPrint('[SocketService] Error processing whatsapp:order:request: $e');
    }
  }

  void _handleWhatsAppOrderDismiss(dynamic data) {
    try {
      if (data == null) return;
      final Map<String, dynamic> rawMap = data is Map ? Map<String, dynamic>.from(data) : {};
      final orderId = (rawMap['orderId'] ?? rawMap['id'] ?? rawMap['_id'] ?? '').toString();
      final orderNumber = rawMap['orderNumber']?.toString();
      final action = rawMap['action']?.toString() ?? 'handled';
      final reason = rawMap['reason']?.toString();
      if (orderId.isEmpty && (orderNumber?.isEmpty ?? true)) return;
      unawaited(recordHandledOrder(orderId, orderNumber));

      debugPrint('[SocketService] 🔔 Received whatsapp:order:dismiss for order: $orderId (#$orderNumber, Action: $action)');

      // 1. Immediately halt incoming order ringtone on this device
      SoundService.stopOrderRingtone();

      // 2. Programmatically close the dialog/screen if currently visible on this device
      IncomingOrderAcceptScreen.dismissIfShowing(
        orderId: orderId,
        orderNumber: orderNumber,
        action: action,
      );
      WhatsAppOrderActionDialog.dismissIfShowing(
        orderId: orderId,
        orderNumber: orderNumber,
        action: action,
        reason: reason,
      );

      // 3. Clear any lingering system push notification for this order
      if (orderId.isNotEmpty) {
        LocalNotificationService().cancelNotificationForOrder(orderId);
      }
    } catch (e) {
      debugPrint('[SocketService] Error processing whatsapp:order:dismiss: $e');
    }
  }

  void _handleWhatsAppOrderAccepted(dynamic data) {
    try {
      if (data == null) return;
      final Map<String, dynamic> rawMap = data is Map ? Map<String, dynamic>.from(data) : {};
      final orderMap = rawMap['order'] is Map ? Map<String, dynamic>.from(rawMap['order'] as Map) : rawMap;
      final orderId = (orderMap['_id'] ?? orderMap['id'] ?? rawMap['orderId'] ?? '').toString();
      final orderNumber = (orderMap['orderNumber'] ?? rawMap['orderNumber'])?.toString();
      if (orderId.isEmpty && (orderNumber?.isEmpty ?? true)) return;
      unawaited(recordHandledOrder(orderId, orderNumber));

      debugPrint('[SocketService] 🔔 Received whatsapp:order:accepted for order: $orderId (#$orderNumber)');
      SoundService.stopOrderRingtone();
      IncomingOrderAcceptScreen.dismissIfShowing(
        orderId: orderId,
        orderNumber: orderNumber,
        action: 'accepted',
      );
      WhatsAppOrderActionDialog.dismissIfShowing(
        orderId: orderId,
        orderNumber: orderNumber,
        action: 'accepted',
      );
      if (orderId.isNotEmpty) {
        LocalNotificationService().cancelNotificationForOrder(orderId);
      }
    } catch (e) {
      debugPrint('[SocketService] Error processing whatsapp:order:accepted: $e');
    }
  }

  void _handleWhatsAppOrderRejected(dynamic data) {
    try {
      if (data == null) return;
      final Map<String, dynamic> rawMap = data is Map ? Map<String, dynamic>.from(data) : {};
      final orderMap = rawMap['order'] is Map ? Map<String, dynamic>.from(rawMap['order'] as Map) : rawMap;
      final orderId = (orderMap['_id'] ?? orderMap['id'] ?? rawMap['orderId'] ?? '').toString();
      final orderNumber = (orderMap['orderNumber'] ?? rawMap['orderNumber'])?.toString();
      final reason = rawMap['reason']?.toString();
      if (orderId.isEmpty && (orderNumber?.isEmpty ?? true)) return;
      unawaited(recordHandledOrder(orderId, orderNumber));

      debugPrint('[SocketService] 🔔 Received whatsapp:order:rejected for order: $orderId (#$orderNumber)');
      SoundService.stopOrderRingtone();
      IncomingOrderAcceptScreen.dismissIfShowing(
        orderId: orderId,
        orderNumber: orderNumber,
        action: 'rejected',
        reason: reason,
      );
      WhatsAppOrderActionDialog.dismissIfShowing(
        orderId: orderId,
        orderNumber: orderNumber,
        action: 'rejected',
        reason: reason,
      );
      if (orderId.isNotEmpty) {
        LocalNotificationService().cancelNotificationForOrder(orderId);
      }
    } catch (e) {
      debugPrint('[SocketService] Error processing whatsapp:order:rejected: $e');
    }
  }

  /// Remember resolved orders even when their alert has not opened yet.
  /// Native/background delivery reads the same store after resuming.
  static Future<void> _handledWriteQueue = Future.value();

  static Future<void> recordHandledOrder(String id, String? number) {
    DatabaseService.markOrderDismissed(id, number);
    final write = _handledWriteQueue.then((_) => _recordHandledOrder(id, number));
    _handledWriteQueue = write.catchError((Object error) {
      debugPrint('[SocketService] Could not persist handled order: $error');
    });
    return _handledWriteQueue;
  }

  static Future<void> _recordHandledOrder(String id, String? number) async {
    if (id.trim().isEmpty && (number?.trim().isEmpty ?? true)) return;
    DatabaseService.markOrderDismissed(id, number);
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final raw = prefs.getString('apna_handled_order_keys');
    final keys = <String, dynamic>{};
    try {
      if (raw != null) keys.addAll(Map<String, dynamic>.from(jsonDecode(raw)));
    } catch (_) {}
    final now = DateTime.now().millisecondsSinceEpoch;
    keys.removeWhere((_, value) => now - (int.tryParse(value.toString()) ?? 0) >= 86400000);
    for (final key in [id, number ?? ''].where((key) => key.trim().isNotEmpty)) {
      keys[key] = now;
    }
    await prefs.setString('apna_handled_order_keys', jsonEncode(keys));
  }

  /// Broadcast interactive order modal action to the other signed-in devices.
  void emitOrderModalAction({
    required String orderId,
    String? orderNumber,
    required String action,
    int? prepTimeMinutes,
    String? reason,
  }) {
    if (_socket != null && _socket!.connected) {
      _socket!.emit('order:modal_action', {
        'orderId': orderId,
        'orderNumber': orderNumber,
        'action': action,
        'prepTimeMinutes': prepTimeMinutes,
        'reason': reason,
        'businessId': _currentBusinessId,
        'timestamp': DateTime.now().toIso8601String(),
      });
      debugPrint('[SocketService] ⚡ Emitted order:modal_action for order: $orderId ($action)');
    }
  }

  /// Disconnect socket cleanly (e.g. on user logout)
  void disconnect() {
    try {
      if (_socket != null) {
        _socket!.disconnect();
        _socket!.dispose();
        _socket = null;
      }
      _currentBusinessId = null;
      _currentToken = null;
      debugPrint('[SocketService] Socket disconnected and cleaned up');
    } catch (e) {
      debugPrint('[SocketService] Error during disconnect: $e');
    }
  }

  @visibleForTesting
  Future<void> handleOrderCreatedForTest(dynamic data) =>
      _handleOrderCreated(data);

  @visibleForTesting
  Future<void> handleNotificationNewForTest(dynamic data) =>
      _handleNotificationNew(data);

  @visibleForTesting
  Future<void> handleWhatsAppMessageForTest(dynamic data) =>
      _handleWhatsAppMessage(data);

  @visibleForTesting
  Future<void> handleWhatsAppOrderRequestForTest(dynamic data) =>
      _handleWhatsAppOrderRequest(data);

  @visibleForTesting
  void resetDedupeForTests() => _recentProcessedOrderIds.clear();
}
