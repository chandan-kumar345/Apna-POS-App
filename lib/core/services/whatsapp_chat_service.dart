import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../network/api_client.dart';
import '../network/api_endpoints.dart';
import '../database/database_service.dart';
import 'socket_service.dart';

class WhatsAppChatModel {
  final String id;
  final String customerPhone;
  final String customerName;
  final String lastMessage;
  final DateTime lastMessageAt;
  final String lastMessageDirection; // 'INCOMING' | 'OUTGOING'
  final int unreadCount;
  final String status;
  final String phoneNumberId;
  final String? avatarUrl;
  final DateTime? lastIncomingAt;
  final bool? is24HourWindowActive;

  const WhatsAppChatModel({
    required this.id,
    required this.customerPhone,
    required this.customerName,
    required this.lastMessage,
    required this.lastMessageAt,
    required this.lastMessageDirection,
    this.unreadCount = 0,
    this.status = 'ACTIVE',
    this.phoneNumberId = '',
    this.avatarUrl,
    this.lastIncomingAt,
    this.is24HourWindowActive,
  });

  WhatsAppChatModel copyWith({
    String? id,
    String? customerPhone,
    String? customerName,
    String? lastMessage,
    DateTime? lastMessageAt,
    String? lastMessageDirection,
    int? unreadCount,
    String? status,
    String? phoneNumberId,
    String? avatarUrl,
    DateTime? lastIncomingAt,
    bool? is24HourWindowActive,
  }) {
    return WhatsAppChatModel(
      id: id ?? this.id,
      customerPhone: customerPhone ?? this.customerPhone,
      customerName: customerName ?? this.customerName,
      lastMessage: lastMessage ?? this.lastMessage,
      lastMessageAt: lastMessageAt ?? this.lastMessageAt,
      lastMessageDirection: lastMessageDirection ?? this.lastMessageDirection,
      unreadCount: unreadCount ?? this.unreadCount,
      status: status ?? this.status,
      phoneNumberId: phoneNumberId ?? this.phoneNumberId,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      lastIncomingAt: lastIncomingAt ?? this.lastIncomingAt,
      is24HourWindowActive: is24HourWindowActive ?? this.is24HourWindowActive,
    );
  }

  factory WhatsAppChatModel.fromJson(Map<String, dynamic> json) {
    DateTime parseDate(dynamic d) {
      if (d == null) return DateTime.now();
      if (d is DateTime) return d;
      return DateTime.tryParse(d.toString()) ?? DateTime.now();
    }

    return WhatsAppChatModel(
      id: json['_id']?.toString() ?? json['id']?.toString() ?? '',
      customerPhone: json['customerPhone']?.toString() ?? '',
      customerName: json['customerName']?.toString() ?? '',
      lastMessage: json['lastMessage']?.toString() ?? '',
      lastMessageAt: parseDate(json['lastMessageAt']),
      lastMessageDirection: (json['lastMessageDirection']?.toString() ?? 'INCOMING').toUpperCase(),
      unreadCount: (json['unreadCount'] as num?)?.toInt() ?? 0,
      status: json['status']?.toString() ?? 'ACTIVE',
      phoneNumberId: json['phoneNumberId']?.toString() ?? '',
      avatarUrl: (json['avatarUrl'] ??
              json['profilePictureUrl'] ??
              json['profileImage'] ??
              json['avatar'] ??
              json['photoUrl'])
          ?.toString(),
      lastIncomingAt: json['lastIncomingAt'] != null ? parseDate(json['lastIncomingAt']) : null,
      is24HourWindowActive: json['is24HourWindowActive'] as bool?,
    );
  }

  Map<String, dynamic> toJson() => {
    '_id': id,
    'customerPhone': customerPhone,
    'customerName': customerName,
    'lastMessage': lastMessage,
    'lastMessageAt': lastMessageAt.toIso8601String(),
    'lastMessageDirection': lastMessageDirection,
    'unreadCount': unreadCount,
    'status': status,
    'phoneNumberId': phoneNumberId,
    'avatarUrl': avatarUrl,
    if (lastIncomingAt != null) 'lastIncomingAt': lastIncomingAt!.toIso8601String(),
    if (is24HourWindowActive != null) 'is24HourWindowActive': is24HourWindowActive,
  };

  String get displayName {
    if (customerName.isNotEmpty && !customerName.startsWith('Customer ')) {
      return customerName;
    }
    if (customerPhone.isNotEmpty) {
      if (customerPhone.startsWith('91') && customerPhone.length == 12) {
        return '+91 ${customerPhone.substring(2, 7)} ${customerPhone.substring(7)}';
      }
      return customerPhone;
    }
    return 'Customer';
  }

  String get avatarInitials {
    if (customerName.isNotEmpty && !customerName.startsWith('Customer ')) {
      final parts = customerName.trim().split(' ');
      if (parts.length >= 2) {
        return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
      }
      return parts[0][0].toUpperCase();
    }
    if (customerPhone.isNotEmpty) {
      return customerPhone.substring(customerPhone.length - 2).toUpperCase();
    }
    return 'WA';
  }
}

class WhatsAppMessageModel {
  final String id;
  final String chatId;
  final String customerPhone;
  final String direction; // 'INCOMING' | 'OUTGOING'
  final String text;
  final String messageType;
  final String mediaUrl;
  final String whatsappMessageId;
  final String status; // 'SENT' | 'DELIVERED' | 'READ' | 'FAILED'
  final String? error;
  final DateTime timestamp;

  const WhatsAppMessageModel({
    required this.id,
    required this.chatId,
    required this.customerPhone,
    required this.direction,
    required this.text,
    this.messageType = 'text',
    this.mediaUrl = '',
    this.whatsappMessageId = '',
    this.status = 'SENT',
    this.error,
    required this.timestamp,
  });

  bool get isOutgoing => direction.toUpperCase() == 'OUTGOING';
  bool get isIncoming => direction.toUpperCase() == 'INCOMING';

  WhatsAppMessageModel copyWith({
    String? id,
    String? chatId,
    String? customerPhone,
    String? direction,
    String? text,
    String? messageType,
    String? mediaUrl,
    String? whatsappMessageId,
    String? status,
    String? error,
    DateTime? timestamp,
  }) {
    return WhatsAppMessageModel(
      id: id ?? this.id,
      chatId: chatId ?? this.chatId,
      customerPhone: customerPhone ?? this.customerPhone,
      direction: direction ?? this.direction,
      text: text ?? this.text,
      messageType: messageType ?? this.messageType,
      mediaUrl: mediaUrl ?? this.mediaUrl,
      whatsappMessageId: whatsappMessageId ?? this.whatsappMessageId,
      status: status ?? this.status,
      error: error ?? this.error,
      timestamp: timestamp ?? this.timestamp,
    );
  }

  factory WhatsAppMessageModel.fromJson(Map<String, dynamic> json) {
    DateTime parseDate(dynamic d) {
      if (d == null) return DateTime.now();
      if (d is DateTime) return d;
      return DateTime.tryParse(d.toString()) ?? DateTime.now();
    }

    return WhatsAppMessageModel(
      id: json['_id']?.toString() ?? json['id']?.toString() ?? '',
      chatId: json['chatId']?.toString() ?? '',
      customerPhone: json['customerPhone']?.toString() ?? '',
      direction: (json['direction']?.toString() ?? 'OUTGOING').toUpperCase(),
      text: json['text']?.toString() ?? '',
      messageType: json['messageType']?.toString() ?? 'text',
      mediaUrl: json['mediaUrl']?.toString() ?? '',
      whatsappMessageId: json['whatsappMessageId']?.toString() ?? '',
      status: (json['status']?.toString() ?? 'SENT').toUpperCase(),
      error: json['error']?.toString(),
      timestamp: parseDate(json['timestamp']),
    );
  }

  Map<String, dynamic> toJson() => {
    '_id': id,
    'chatId': chatId,
    'customerPhone': customerPhone,
    'direction': direction,
    'text': text,
    'messageType': messageType,
    'mediaUrl': mediaUrl,
    'whatsappMessageId': whatsappMessageId,
    'status': status,
    'error': error,
    'timestamp': timestamp.toIso8601String(),
  };
}

class WhatsAppConnectionInfo {
  final bool connected;
  final String phoneNumberId;
  final String phoneNumber;
  final String wabaId;
  final String accessToken;
  final String appSecret;
  final bool hasCustomToken;
  final bool hasAppSecret;
  final DateTime? connectedAt;

  const WhatsAppConnectionInfo({
    required this.connected,
    required this.phoneNumberId,
    this.phoneNumber = '',
    this.wabaId = '',
    this.accessToken = '',
    this.appSecret = '',
    this.hasCustomToken = false,
    this.hasAppSecret = false,
    this.connectedAt,
  });

  factory WhatsAppConnectionInfo.fromJson(Map<String, dynamic> json) {
    DateTime? parseDate(dynamic d) {
      if (d == null) return null;
      if (d is DateTime) return d;
      return DateTime.tryParse(d.toString());
    }

    final token = json['accessToken']?.toString() ?? '';
    final secret = json['appSecret']?.toString() ?? '';

    return WhatsAppConnectionInfo(
      connected: json['connected'] == true,
      phoneNumberId: json['phoneNumberId']?.toString() ?? '',
      phoneNumber: json['phoneNumber']?.toString() ?? '',
      wabaId: json['wabaId']?.toString() ?? '',
      accessToken: token,
      appSecret: secret,
      hasCustomToken: json['hasCustomToken'] == true || token.isNotEmpty,
      hasAppSecret: json['hasAppSecret'] == true || secret.isNotEmpty,
      connectedAt: parseDate(json['connectedAt']),
    );
  }

  Map<String, dynamic> toJson() => {
    'connected': connected,
    'phoneNumberId': phoneNumberId,
    'phoneNumber': phoneNumber,
    'wabaId': wabaId,
    'hasCustomToken': hasCustomToken,
    'hasAppSecret': hasAppSecret,
    if (connectedAt != null) 'connectedAt': connectedAt!.toIso8601String(),
  };
}

class WhatsAppTemplateButton {
  final String type;
  final String text;
  final String url;

  const WhatsAppTemplateButton({
    required this.type,
    required this.text,
    this.url = '',
  });

  factory WhatsAppTemplateButton.fromJson(Map<String, dynamic> json) {
    return WhatsAppTemplateButton(
      type: json['type']?.toString().toUpperCase() ?? 'QUICK_REPLY',
      text: json['text']?.toString() ?? '',
      url: json['url']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
    'type': type,
    'text': text,
    if (url.isNotEmpty) 'url': url,
  };
}

class WhatsAppTemplateParam {
  final String key;
  final String label;
  final String example;

  const WhatsAppTemplateParam({
    required this.key,
    required this.label,
    this.example = '',
  });

  factory WhatsAppTemplateParam.fromJson(Map<String, dynamic> json) {
    return WhatsAppTemplateParam(
      key: json['key']?.toString() ?? '',
      label: json['label']?.toString() ?? '',
      example: json['example']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
    'key': key,
    'label': label,
    'example': example,
  };
}

class WhatsAppTemplateModel {
  final String id;
  final String name;
  final String status;
  final String category;
  final String language;
  final String header;
  final String body;
  final String footer;
  final List<WhatsAppTemplateParam> parameters;
  final List<WhatsAppTemplateButton> buttons;

  const WhatsAppTemplateModel({
    required this.id,
    required this.name,
    this.status = 'APPROVED',
    this.category = 'UTILITY',
    this.language = 'en_US',
    this.header = '',
    this.body = '',
    this.footer = '',
    this.parameters = const [],
    this.buttons = const [],
  });

  factory WhatsAppTemplateModel.fromJson(Map<String, dynamic> json) {
    final components = json['components'] as List<dynamic>? ?? const [];
    String resolvedHeader = json['header']?.toString() ?? '';
    String resolvedBody = json['body']?.toString() ?? '';
    String resolvedFooter = json['footer']?.toString() ?? '';
    final List<WhatsAppTemplateButton> resolvedButtons =
        (json['buttons'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map((b) => WhatsAppTemplateButton.fromJson(Map<String, dynamic>.from(b)))
            .toList();

    List<dynamic> exampleBodyParams = const [];
    for (final rawComp in components) {
      if (rawComp is! Map) continue;
      final comp = Map<String, dynamic>.from(rawComp);
      final type = comp['type']?.toString().toUpperCase() ?? '';
      if (type == 'HEADER' && resolvedHeader.isEmpty && comp['format']?.toString().toUpperCase() == 'TEXT') {
        resolvedHeader = comp['text']?.toString() ?? '';
      } else if (type == 'BODY') {
        if (resolvedBody.isEmpty) resolvedBody = comp['text']?.toString() ?? '';
        final ex = comp['example'];
        if (ex is Map && ex['body_text'] is List && (ex['body_text'] as List).isNotEmpty) {
          final first = (ex['body_text'] as List).first;
          if (first is List) exampleBodyParams = first;
        }
      } else if (type == 'FOOTER' && resolvedFooter.isEmpty) {
        resolvedFooter = comp['text']?.toString() ?? '';
      } else if (type == 'BUTTONS' && resolvedButtons.isEmpty && comp['buttons'] is List) {
        for (final rawBtn in comp['buttons'] as List) {
          if (rawBtn is Map) {
            resolvedButtons.add(WhatsAppTemplateButton.fromJson(Map<String, dynamic>.from(rawBtn)));
          }
        }
      }
    }

    if (resolvedBody.isEmpty) {
      resolvedBody = json['description']?.toString() ?? '';
    }

    final paramsList = json['parameters'] as List<dynamic>? ?? [];
    var parsedParams = paramsList
        .whereType<Map>()
        .map((p) => WhatsAppTemplateParam.fromJson(Map<String, dynamic>.from(p)))
        .toList();

    if (parsedParams.isEmpty && resolvedBody.isNotEmpty) {
      final seenKeys = <String>{};
      final matches = RegExp(r'\{\{(\d+)\}\}').allMatches(resolvedBody);
      int idx = 0;
      for (final m in matches) {
        final key = m.group(1) ?? '';
        if (key.isEmpty || !seenKeys.add(key)) continue;
        final example = idx < exampleBodyParams.length ? exampleBodyParams[idx].toString() : '';
        parsedParams.add(WhatsAppTemplateParam(
          key: key,
          label: 'Parameter $key',
          example: example,
        ));
        idx++;
      }
    }

    return WhatsAppTemplateModel(
      id: json['id']?.toString() ?? json['name']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      status: json['status']?.toString() ?? 'APPROVED',
      category: json['category']?.toString() ?? 'UTILITY',
      language: json['language']?.toString() ?? 'en_US',
      header: resolvedHeader,
      body: resolvedBody,
      footer: resolvedFooter,
      parameters: parsedParams,
      buttons: resolvedButtons,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'status': status,
    'category': category,
    'language': language,
    'header': header,
    'body': body,
    'footer': footer,
    'parameters': parameters.map((p) => p.toJson()).toList(),
    if (buttons.isNotEmpty) 'buttons': buttons.map((b) => b.toJson()).toList(),
  };
}

class WhatsAppNotificationTarget {
  final String? chatId;
  final String? customerPhone;
  final String? customerName;

  const WhatsAppNotificationTarget({
    this.chatId,
    this.customerPhone,
    this.customerName,
  });

  bool get hasTarget =>
      (chatId != null && chatId!.isNotEmpty) ||
      (customerPhone != null && customerPhone!.isNotEmpty);
}

class WhatsAppChatService {
  static final RegExp _mongoObjectIdPattern = RegExp(r'^[0-9a-fA-F]{24}$');
  static final RegExp _alphaCharPattern = RegExp(r'[a-zA-Z]');

  /// Extracts normalized dialable phone digits, matching backend WhatsApp normalization.
  static String normalizePhoneDigits(String rawPhone) {
    var digits = rawPhone.replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith('00')) {
      digits = digits.substring(2);
    } else if (digits.startsWith('0') && digits.length == 11) {
      digits = digits.substring(1);
    }
    if (digits.startsWith('910') && digits.length == 13) {
      digits = '91${digits.substring(3)}';
    }
    if (digits.length == 10) {
      digits = '91$digits';
    }
    return digits;
  }

  /// Returns true when [value] is a valid dialable phone number and never a MongoDB ObjectId or alphabetic ID.
  static bool isLikelyValidPhoneNumber(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) return false;
    if (_mongoObjectIdPattern.hasMatch(trimmed) || _alphaCharPattern.hasMatch(trimmed)) {
      return false;
    }
    final digits = normalizePhoneDigits(trimmed);
    return digits.length >= 10 && digits.length <= 15;
  }

  /// Returns the first non-empty non-null string in [candidates].
  static String? firstNonEmptyString(Iterable<dynamic> candidates) {
    for (final raw in candidates) {
      if (raw == null) continue;
      final str = raw.toString().trim();
      if (str.isNotEmpty && str.toLowerCase() != 'null') {
        return str;
      }
    }
    return null;
  }

  /// Resolves safe WhatsApp navigation targets without falling back from a missing phone to entityId.
  static WhatsAppNotificationTarget resolveNotificationTarget({
    Map<String, dynamic> data = const {},
    Map<String, dynamic> metadata = const {},
    String? entityId,
  }) {
    final rawPhone = firstNonEmptyString([
      metadata['customerPhone'],
      metadata['phone'],
      data['customerPhone'],
      data['phone'],
      metadata['senderPhone'],
      data['senderPhone'],
    ]);
    final validPhone = isLikelyValidPhoneNumber(rawPhone) ? rawPhone : null;
    final chatId = firstNonEmptyString([
      metadata['chatId'],
      data['chatId'],
      entityId,
      metadata['entityId'],
      data['entityId'],
    ]);
    final customerName = firstNonEmptyString([
      metadata['customerName'],
      data['customerName'],
      metadata['senderName'],
      data['senderName'],
    ]);
    return WhatsAppNotificationTarget(
      chatId: chatId,
      customerPhone: validPhone,
      customerName: customerName,
    );
  }

  static final WhatsAppChatService _instance = WhatsAppChatService._internal();
  factory WhatsAppChatService() => _instance;
  WhatsAppChatService._internal() {
    _initSocketListeners();
  }

  final ApiClient _apiClient = ApiClient();

  // In-memory instant caching for sub-millisecond retrieval
  List<WhatsAppChatModel>? _chatsCache;
  final Map<String, List<WhatsAppMessageModel>> _messagesCache = {};
  List<WhatsAppTemplateModel>? _templatesCache;
  WhatsAppConnectionInfo? _connectionCache;
  DateTime? _lastChatsSyncedAt;
  final Map<String, DateTime> _lastMessagesSyncedAt = {};

  // Request coalescing to eliminate duplicate network fetches
  Future<List<WhatsAppChatModel>>? _inFlightChatsFetch;
  final Map<String, Future<List<WhatsAppMessageModel>>> _inFlightMessagesFetch = {};
  Future<List<WhatsAppTemplateModel>>? _inFlightTemplatesFetch;

  // Real-time reactive stream controllers
  final StreamController<WhatsAppMessageModel> _messageStreamController =
      StreamController<WhatsAppMessageModel>.broadcast();
  final StreamController<List<WhatsAppChatModel>> _chatsStreamController =
      StreamController<List<WhatsAppChatModel>>.broadcast();
  final StreamController<List<WhatsAppTemplateModel>> _templatesStreamController =
      StreamController<List<WhatsAppTemplateModel>>.broadcast();

  Stream<WhatsAppMessageModel> get onMessageReceived => _messageStreamController.stream;
  Stream<List<WhatsAppChatModel>> get onChatsUpdated => _chatsStreamController.stream;
  Stream<List<WhatsAppTemplateModel>> get onTemplatesUpdated => _templatesStreamController.stream;

  static const String _prefChatsKey = 'cached_wa_chats_v1';
  static const String _prefTemplatesKey = 'cached_wa_templates_v1';
  static const String _prefConnKey = 'cached_wa_conn_v1';
  static String _prefMsgsKey(String chatId) => 'cached_wa_msgs_v1_$chatId';

  List<WhatsAppChatModel>? get cachedChats {
    if (_chatsCache != null) return List.unmodifiable(_chatsCache!);
    final dbChats = DatabaseService().getWhatsAppChats();
    if (dbChats.isNotEmpty) {
      _chatsCache = dbChats;
      return List.unmodifiable(dbChats);
    }
    return null;
  }

  /// Returns cached messages for a conversation synchronously from memory or local DB
  List<WhatsAppMessageModel>? getCachedMessages(String chatId) {
    final list = _messagesCache[chatId];
    if (list != null) return List.unmodifiable(list);
    final dbMsgs = DatabaseService().getWhatsAppMessages(chatId);
    if (dbMsgs.isNotEmpty) {
      _messagesCache[chatId] = dbMsgs;
      return List.unmodifiable(dbMsgs);
    }
    return null;
  }

  List<WhatsAppTemplateModel>? get cachedTemplates =>
      _templatesCache != null ? List.unmodifiable(_templatesCache!) : null;

  WhatsAppConnectionInfo? get cachedConnection => _connectionCache;

  /// Hook into real-time socket events for instantaneous (<50ms) message reception
  void _initSocketListeners() {
    try {
      final socketService = SocketService();
      socketService.onWhatsAppMessage = (data) {
        _handleIncomingSocketMessage(data);
      };
      socketService.onWhatsAppChatUpdated = (data) {
        _handleIncomingSocketChatUpdate(data);
      };
      socketService.onWhatsAppMessageUpdated = (data) {
        _handleIncomingSocketMessageUpdated(data);
      };
    } catch (e) {
      debugPrint('[WhatsAppChatService] Error attaching socket listeners: $e');
    }
  }

  void _handleIncomingSocketMessage(Map<String, dynamic> data) {
    try {
      final chatMap = data['chat'] is Map ? Map<String, dynamic>.from(data['chat'] as Map) : null;
      final msgMap = data['message'] is Map ? Map<String, dynamic>.from(data['message'] as Map) : null;

      if (msgMap == null) return;
      final msg = WhatsAppMessageModel.fromJson(msgMap);

      // 1. Update in-memory and persistent messages cache
      final existingMsgs = _messagesCache[msg.chatId] ?? [];
      final alreadyExists = existingMsgs.any((m) => m.id == msg.id || (m.whatsappMessageId.isNotEmpty && m.whatsappMessageId == msg.whatsappMessageId));
      if (!alreadyExists) {
        existingMsgs.add(msg);
        _messagesCache[msg.chatId] = existingMsgs;
        _saveMessagesToPrefs(msg.chatId, existingMsgs);
      }

      // 2. Update chats list cache
      _chatsCache ??= [];
      final chatIndex = _chatsCache!.indexWhere((c) => c.id == msg.chatId);
      if (chatIndex != -1) {
        final old = _chatsCache![chatIndex];
        final updated = old.copyWith(
          lastMessage: msg.messageType == 'image' ? '📷 Photo' : (msg.text.isNotEmpty ? msg.text : 'New message'),
          lastMessageAt: msg.timestamp,
          lastMessageDirection: msg.direction,
          unreadCount: msg.isIncoming ? old.unreadCount + 1 : old.unreadCount,
        );
        _chatsCache!.removeAt(chatIndex);
        _chatsCache!.insert(0, updated);
      } else if (chatMap != null) {
        final newChat = WhatsAppChatModel.fromJson(chatMap);
        _chatsCache!.insert(0, newChat);
      }
      _saveChatsToPrefs(_chatsCache!);
      _chatsStreamController.add(List.from(_chatsCache!));

      // 3. Emit message event to active chat screen
      _messageStreamController.add(msg);
      debugPrint('[WhatsAppChatService] ⚡ Socket message processed: ${msg.text}');
    } catch (e) {
      debugPrint('[WhatsAppChatService] Error handling socket message: $e');
    }
  }

  void _handleIncomingSocketChatUpdate(Map<String, dynamic> data) {
    try {
      final chatMap = data['chat'] is Map ? Map<String, dynamic>.from(data['chat'] as Map) : null;
      if (chatMap == null) return;
      final updatedChat = WhatsAppChatModel.fromJson(chatMap);

      _chatsCache ??= [];
      final idx = _chatsCache!.indexWhere((c) => c.id == updatedChat.id);
      if (idx != -1) {
        _chatsCache![idx] = updatedChat;
      } else {
        _chatsCache!.insert(0, updatedChat);
      }
      _saveChatsToPrefs(_chatsCache!);
      _chatsStreamController.add(List.from(_chatsCache!));
    } catch (e) {
      debugPrint('[WhatsAppChatService] Error handling socket chat update: $e');
    }
  }

  void _handleIncomingSocketMessageUpdated(Map<String, dynamic> data) {
    try {
      final messageId = data['messageId']?.toString() ?? '';
      final chatId = data['chatId']?.toString() ?? '';
      final mediaUrl = data['mediaUrl']?.toString() ?? '';
      if (chatId.isEmpty || messageId.isEmpty || mediaUrl.isEmpty) return;

      final existingMsgs = _messagesCache[chatId];
      if (existingMsgs != null) {
        final idx = existingMsgs.indexWhere((m) => m.id == messageId);
        if (idx != -1) {
          final updatedMsg = existingMsgs[idx].copyWith(mediaUrl: mediaUrl);
          existingMsgs[idx] = updatedMsg;
          _saveMessagesToPrefs(chatId, existingMsgs);
          _messageStreamController.add(updatedMsg);
          debugPrint('[WhatsAppChatService] 🖼️ Media updated in message: $mediaUrl');
        }
      }
    } catch (e) {
      debugPrint('[WhatsAppChatService] Error handling media update: $e');
    }
  }

  // --- Local Persistence Helpers (DatabaseService & SharedPreferences) ---

  Future<void> _saveChatsToPrefs(List<WhatsAppChatModel> chats) async {
    try {
      await DatabaseService().saveWhatsAppChats(chats, notify: false);
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(chats.map((c) => c.toJson()).toList());
      await prefs.setString(_prefChatsKey, encoded);
    } catch (_) {}
  }

  Future<List<WhatsAppChatModel>> _loadChatsFromPrefs() async {
    try {
      final dbChats = DatabaseService().getWhatsAppChats();
      if (dbChats.isNotEmpty) return dbChats;

      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefChatsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as List<dynamic>;
        return decoded.map((m) => WhatsAppChatModel.fromJson(m as Map<String, dynamic>)).toList();
      }
    } catch (_) {}
    return [];
  }

  Future<void> _saveMessagesToPrefs(String chatId, List<WhatsAppMessageModel> messages) async {
    try {
      await DatabaseService().saveWhatsAppMessages(chatId, messages);
      final prefs = await SharedPreferences.getInstance();
      // Keep most recent 100 messages in local storage for fast instant load
      final slice = messages.length > 100 ? messages.sublist(messages.length - 100) : messages;
      final encoded = jsonEncode(slice.map((m) => m.toJson()).toList());
      await prefs.setString(_prefMsgsKey(chatId), encoded);
    } catch (_) {}
  }

  Future<List<WhatsAppMessageModel>> _loadMessagesFromPrefs(String chatId) async {
    try {
      final dbMsgs = DatabaseService().getWhatsAppMessages(chatId);
      if (dbMsgs.isNotEmpty) return dbMsgs;

      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefMsgsKey(chatId));
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as List<dynamic>;
        return decoded.map((m) => WhatsAppMessageModel.fromJson(m as Map<String, dynamic>)).toList();
      }
    } catch (_) {}
    return [];
  }

  /// Retrieve all conversations with 0ms instant cached load (Stale-While-Revalidate)
  Future<List<WhatsAppChatModel>> getChats({String? search, bool forceRefresh = false}) async {
    final hasSearch = search != null && search.trim().isNotEmpty;

    // 1. Instant Cache hit (0ms UI render!)
    if (!hasSearch && !forceRefresh) {
      if (_chatsCache != null && _chatsCache!.isNotEmpty) {
        // Trigger silent background revalidation without blocking caller
        _revalidateChatsInBackground();
        return List.from(_chatsCache!);
      }
      final localChats = await _loadChatsFromPrefs();
      if (localChats.isNotEmpty) {
        _chatsCache = localChats;
        _revalidateChatsInBackground();
        return List.from(localChats);
      }
    }

    // 2. Fetch fresh from server
    return await _fetchChatsFromServer(search: search);
  }

  Future<void> _revalidateChatsInBackground() async {
    final last = _lastChatsSyncedAt;
    if (last != null && DateTime.now().difference(last) < const Duration(seconds: 3)) {
      return;
    }
    try {
      final fresh = await _fetchChatsFromServer();
      if (fresh.isNotEmpty) {
        _chatsCache = fresh;
        _saveChatsToPrefs(fresh);
        _chatsStreamController.add(List.from(fresh));
      }
    } catch (_) {}
  }

  Future<List<WhatsAppChatModel>> _fetchChatsFromServer({String? search}) async {
    final hasSearch = search != null && search.trim().isNotEmpty;
    if (!hasSearch && _inFlightChatsFetch != null) {
      return _inFlightChatsFetch!;
    }

    Future<List<WhatsAppChatModel>> run() async {
      try {
        final queryParams = <String, dynamic>{
          if (hasSearch) 'search': search.trim(),
        };

        final response = await _apiClient.get(
          ApiEndpoints.whatsappChats,
          queryParameters: queryParams.isNotEmpty ? queryParams : null,
        );

        if (response != null && response is Map<String, dynamic>) {
          final data = response['data'] as Map<String, dynamic>? ?? response;
          final list = data['chats'] as List<dynamic>? ?? [];
          final parsed = list
              .whereType<Map>()
              .map((item) => WhatsAppChatModel.fromJson(Map<String, dynamic>.from(item)))
              .toList();

          if (!hasSearch) {
            _chatsCache = parsed;
            _lastChatsSyncedAt = DateTime.now();
            _saveChatsToPrefs(parsed);
            _chatsStreamController.add(List.from(parsed));
          }
          return parsed;
        }
        return _chatsCache ?? [];
      } catch (e) {
        debugPrint('[WhatsAppChatService] getChats error: $e');
        return _chatsCache ?? [];
      } finally {
        if (!hasSearch) _inFlightChatsFetch = null;
      }
    }

    if (hasSearch) return run();
    return _inFlightChatsFetch = run();
  }

  /// Retrieve messages for a specific conversation with 0ms instant cached render
  Future<List<WhatsAppMessageModel>> getChatMessages(String chatId, {bool forceRefresh = false}) async {
    // 1. Instant Cache hit
    if (!forceRefresh) {
      final cached = getCachedMessages(chatId);
      if (cached != null && cached.isNotEmpty) {
        _revalidateMessagesInBackground(chatId);
        return List.from(cached);
      }
      final localMsgs = await _loadMessagesFromPrefs(chatId);
      if (localMsgs.isNotEmpty) {
        _messagesCache[chatId] = localMsgs;
        _revalidateMessagesInBackground(chatId);
        return List.from(localMsgs);
      }
    }

    // 2. Fetch from server
    return await _fetchMessagesFromServer(chatId);
  }

  Future<void> _revalidateMessagesInBackground(String chatId) async {
    final last = _lastMessagesSyncedAt[chatId];
    if (last != null && DateTime.now().difference(last) < const Duration(seconds: 2)) {
      return;
    }
    try {
      final fresh = await _fetchMessagesFromServer(chatId);
      if (fresh.isNotEmpty) {
        _messagesCache[chatId] = fresh;
        _saveMessagesToPrefs(chatId, fresh);
      }
    } catch (_) {}
  }

  /// Warm local message cache into memory for top conversations so opening any top chat renders in 0ms
  Future<void> prefetchChatsMessages(List<WhatsAppChatModel> chats, {int limit = 4}) async {
    final targets = chats.take(limit).toList();
    for (final chat in targets) {
      if (_messagesCache.containsKey(chat.id)) continue;
      final local = await _loadMessagesFromPrefs(chat.id);
      if (local.isNotEmpty) {
        _messagesCache[chat.id] = local;
      }
    }
  }

  Future<List<WhatsAppMessageModel>> _fetchMessagesFromServer(String chatId) async {
    if (_inFlightMessagesFetch.containsKey(chatId)) {
      return _inFlightMessagesFetch[chatId]!;
    }

    Future<List<WhatsAppMessageModel>> run() async {
      try {
        final response = await _apiClient.get(ApiEndpoints.whatsappChatMessages(chatId));

        if (response != null && response is Map<String, dynamic>) {
          final data = response['data'] as Map<String, dynamic>? ?? response;
          final list = data['messages'] as List<dynamic>? ?? [];
          final parsed = list
              .whereType<Map>()
              .map((item) => WhatsAppMessageModel.fromJson(Map<String, dynamic>.from(item)))
              .toList();

          _messagesCache[chatId] = parsed;
          _lastMessagesSyncedAt[chatId] = DateTime.now();
          _saveMessagesToPrefs(chatId, parsed);

          // Keep chat list preview synchronized with latest message in conversation
          if (parsed.isNotEmpty && _chatsCache != null) {
            final idx = _chatsCache!.indexWhere((c) => c.id == chatId);
            if (idx != -1) {
              final latest = parsed.last;
              final updated = _chatsCache![idx].copyWith(
                lastMessage: latest.messageType == 'image'
                    ? '📷 Photo'
                    : (latest.text.isNotEmpty ? latest.text : 'New message'),
                lastMessageAt: latest.timestamp,
                lastMessageDirection: latest.direction,
              );
              _chatsCache![idx] = updated;
              _saveChatsToPrefs(_chatsCache!);
              _chatsStreamController.add(List.from(_chatsCache!));
            }
          }
          return parsed;
        }
        return _messagesCache[chatId] ?? [];
      } catch (e) {
        debugPrint('[WhatsAppChatService] getChatMessages error: $e');
        return _messagesCache[chatId] ?? [];
      } finally {
        _inFlightMessagesFetch.remove(chatId);
      }
    }

    return _inFlightMessagesFetch[chatId] = run();
  }

  /// Send an outgoing message to a customer with instant optimistic UI update
  Future<WhatsAppMessageModel?> sendMessage(
    String chatId,
    String text, {
    String messageType = 'text',
    String? mediaUrl,
  }) async {
    try {
      final payload = <String, dynamic>{
        'text': text.trim(),
        if (messageType != 'text') 'messageType': messageType,
        if (mediaUrl != null && mediaUrl.isNotEmpty) 'mediaUrl': mediaUrl,
      };

      final response = await _apiClient.post(
        ApiEndpoints.whatsappSendMessage(chatId),
        data: payload,
      );

      if (response != null && response is Map<String, dynamic>) {
        final data = response['data'] as Map<String, dynamic>? ?? response;
        if (data['message'] != null) {
          final msg = WhatsAppMessageModel.fromJson(data['message'] as Map<String, dynamic>);

          // Append to local messages cache
          final list = _messagesCache[chatId] ?? [];
          if (!list.any((m) => m.id == msg.id)) {
            list.add(msg);
            _messagesCache[chatId] = list;
            _saveMessagesToPrefs(chatId, list);
          }

          // Update chat list preview
          if (_chatsCache != null) {
            final idx = _chatsCache!.indexWhere((c) => c.id == chatId);
            if (idx != -1) {
              final old = _chatsCache![idx];
              final updated = old.copyWith(
                lastMessage: msg.messageType == 'image' ? '📷 Photo' : msg.text,
                lastMessageAt: msg.timestamp,
                lastMessageDirection: 'OUTGOING',
              );
              _chatsCache!.removeAt(idx);
              _chatsCache!.insert(0, updated);
              _saveChatsToPrefs(_chatsCache!);
              _chatsStreamController.add(List.from(_chatsCache!));
            }
          }

          return msg;
        }
      }
      return null;
    } catch (e) {
      debugPrint('[WhatsAppChatService] sendMessage error: $e');
      rethrow;
    }
  }

  Future<void> _saveTemplatesToPrefs(List<WhatsAppTemplateModel> templates) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefTemplatesKey,
        jsonEncode(templates.map((t) => t.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<List<WhatsAppTemplateModel>> _loadTemplatesFromPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefTemplatesKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as List<dynamic>;
        return decoded
            .whereType<Map>()
            .map((t) => WhatsAppTemplateModel.fromJson(Map<String, dynamic>.from(t)))
            .toList();
      }
    } catch (_) {}
    return [];
  }

  /// Retrieve Meta-approved message templates with stale-while-revalidate caching
  Future<List<WhatsAppTemplateModel>> getApprovedTemplates({bool forceRefresh = false}) async {
    if (!forceRefresh) {
      if (_templatesCache != null && _templatesCache!.isNotEmpty) {
        unawaited(_fetchTemplatesFromServer(forceRefresh: false));
        return List.from(_templatesCache!);
      }
      final stored = await _loadTemplatesFromPrefs();
      if (stored.isNotEmpty) {
        _templatesCache = stored;
        unawaited(_fetchTemplatesFromServer(forceRefresh: false));
        return List.from(stored);
      }
    }
    return _fetchTemplatesFromServer(forceRefresh: forceRefresh);
  }

  Future<List<WhatsAppTemplateModel>> _fetchTemplatesFromServer({bool forceRefresh = false}) {
    if (!forceRefresh && _inFlightTemplatesFetch != null) {
      return _inFlightTemplatesFetch!;
    }

    Future<List<WhatsAppTemplateModel>> run() async {
      try {
        final response = await _apiClient.get(
          ApiEndpoints.whatsappTemplates,
          queryParameters: forceRefresh ? {'refresh': '1'} : null,
        );
        if (response != null && response is Map<String, dynamic>) {
          final data = response['data'] as Map<String, dynamic>? ?? response;
          final list = data['templates'] as List<dynamic>? ?? [];
          if (list.isNotEmpty) {
            final parsed = list
                .whereType<Map>()
                .map((t) => WhatsAppTemplateModel.fromJson(Map<String, dynamic>.from(t)))
                .toList();
            _templatesCache = parsed;
            _saveTemplatesToPrefs(parsed);
            _templatesStreamController.add(List.from(parsed));
            return parsed;
          }
        }
      } catch (e) {
        debugPrint('[WhatsAppChatService] getApprovedTemplates error: $e');
      } finally {
        _inFlightTemplatesFetch = null;
      }

      if (_templatesCache != null && _templatesCache!.isNotEmpty) {
        return List.from(_templatesCache!);
      }
      return _defaultFallbackTemplates;
    }

    final future = run();
    if (!forceRefresh) {
      _inFlightTemplatesFetch = future;
    }
    return future;
  }

  static final List<WhatsAppTemplateModel> _defaultFallbackTemplates = [
      const WhatsAppTemplateModel(
        id: 'tmpl_customer_support_reopen',
        name: 'customer_support_reopen',
        status: 'APPROVED',
        category: 'UTILITY',
        language: 'en',
        header: 'Customer Support',
        body: 'Hello! Thank you for connecting with us. Please reply to this message to continue our conversation with our team.',
        footer: 'Customer Care',
        parameters: [],
      ),
      const WhatsAppTemplateModel(
        id: 'tmpl_order_update_reconnect',
        name: 'order_update_reconnect',
        status: 'APPROVED',
        category: 'UTILITY',
        language: 'en',
        header: 'Order Update',
        body: 'Hello {{1}}, we are reaching out regarding your inquiry or order with {{2}}. Please reply to this message if you need any assistance.',
        footer: 'Customer Support',
        parameters: [
          WhatsAppTemplateParam(key: '1', label: 'Customer Name', example: 'Valued Customer'),
          WhatsAppTemplateParam(key: '2', label: 'Store Name', example: 'Our Store'),
        ],
      ),
      const WhatsAppTemplateModel(
        id: 'tmpl_ebill_receipt',
        name: 'ebill_receipt',
        status: 'APPROVED',
        category: 'UTILITY',
        language: 'en',
        header: 'Your Digital Bill',
        body: 'Hello {{1}},\n\nYour bill from {{2}} has been generated successfully.\n\nBill Number: {{3}}\nBill Date: {{4}}\nTotal Amount: ₹{{5}}\nPayment Status: {{6}}\nPayment Mode: {{7}}\n\nThank you for your purchase. Please keep this message for your records.',
        footer: 'Thank you for shopping with us.',
        parameters: [
          WhatsAppTemplateParam(key: '1', label: 'Customer Name', example: 'Valued Customer'),
          WhatsAppTemplateParam(key: '2', label: 'Store Name', example: 'Our Store'),
          WhatsAppTemplateParam(key: '3', label: 'Bill Number', example: 'INV-1001'),
          WhatsAppTemplateParam(key: '4', label: 'Bill Date', example: 'Today'),
          WhatsAppTemplateParam(key: '5', label: 'Total Amount', example: '250.00'),
          WhatsAppTemplateParam(key: '6', label: 'Payment Status', example: 'Paid'),
          WhatsAppTemplateParam(key: '7', label: 'Payment Mode', example: 'UPI'),
        ],
      ),
      const WhatsAppTemplateModel(
        id: 'tmpl_loyalty_cashback_earned',
        name: 'loyalty_cashback_earned',
        status: 'APPROVED',
        category: 'UTILITY',
        language: 'en_US',
        header: '',
        body: 'Hi {{1}},\n\nCashback has been credited for your recent purchase at *{{3}}*.\n\nCashback Earned: *₹ {{2}}*\nUpdated Balance: *₹ {{4}}*\n\nThis message confirms the cashback activity associated with your transaction.\n\nThank you!',
        footer: '',
        parameters: [
          WhatsAppTemplateParam(key: '1', label: 'Customer Name', example: 'Rahul Verma'),
          WhatsAppTemplateParam(key: '2', label: 'Cashback Earned', example: '25'),
          WhatsAppTemplateParam(key: '3', label: 'Store Name', example: 'Pizza Da Dabha'),
          WhatsAppTemplateParam(key: '4', label: 'Updated Balance', example: '30.85'),
        ],
      ),
      const WhatsAppTemplateModel(
        id: 'tmpl_loyalty_cashback_redeemed',
        name: 'loyalty_cashback_redeemed',
        status: 'APPROVED',
        category: 'UTILITY',
        language: 'en_US',
        header: '',
        body: 'Hi,\n\nYour cashback redeemed for your recent purchase at *{{1}}*.\n\nCashback Redeemed: *₹ {{2}}*\nCashback Earned: *₹ {{3}}*\nUpdated Balance: *₹ {{4}}*\n\nThis message confirms the cashback activity associated with your transaction.\n\nThank you!',
        footer: '',
        parameters: [
          WhatsAppTemplateParam(key: '1', label: 'Store Name', example: 'Pizza Da Dabha'),
          WhatsAppTemplateParam(key: '2', label: 'Cashback Redeemed', example: '60'),
          WhatsAppTemplateParam(key: '3', label: 'Cashback Earned', example: '20'),
          WhatsAppTemplateParam(key: '4', label: 'Updated Balance', example: '58.81'),
        ],
      ),
      const WhatsAppTemplateModel(
        id: 'tmpl_special_discount_offer',
        name: 'special_discount_offer',
        status: 'APPROVED',
        category: 'MARKETING',
        language: 'en',
        header: 'Special Offer Just For You!',
        body: 'Hello {{1}}! Enjoy a special {{2}}% discount on your next visit at {{3}}. Use coupon code {{4}} at checkout!',
        footer: 'Valid for a limited time. Terms apply.',
        parameters: [
          WhatsAppTemplateParam(key: '1', label: 'Customer Name', example: 'Valued Customer'),
          WhatsAppTemplateParam(key: '2', label: 'Discount %', example: '20'),
          WhatsAppTemplateParam(key: '3', label: 'Store Name', example: 'Our Store'),
          WhatsAppTemplateParam(key: '4', label: 'Coupon Code', example: 'SAVE20'),
        ],
      ),
      const WhatsAppTemplateModel(
        id: 'tmpl_apna_pos_auth_otp_en',
        name: 'apna_pos_auth_otp',
        status: 'APPROVED',
        category: 'AUTHENTICATION',
        language: 'en',
        header: '',
        body: '“{{1}}” is your verification code. For your security, do not share this code with anyone.',
        footer: 'Knowwu / APNA POS',
        parameters: [
        WhatsAppTemplateParam(key: '1', label: 'OTP Code', example: '123456'),
      ],
    ),
  ];

  /// Send an approved Meta message template to customer (bypasses 24-hr window)
  Future<WhatsAppMessageModel?> sendTemplateMessage({
    required String chatId,
    required String templateName,
    String languageCode = 'en_US',
    List<String> parameters = const [],
    List<Map<String, dynamic>> components = const [],
  }) async {
    try {
      final payload = <String, dynamic>{
        'templateName': templateName,
        'languageCode': languageCode,
        'parameters': parameters,
        if (components.isNotEmpty) 'components': components,
      };

      final response = await _apiClient.post(
        ApiEndpoints.whatsappSendTemplate(chatId),
        data: payload,
      );

      if (response != null && response is Map<String, dynamic>) {
        final data = response['data'] as Map<String, dynamic>? ?? response;
        final msgData = data['message'] as Map<String, dynamic>?;
        if (msgData != null) {
          final sentMsg = WhatsAppMessageModel.fromJson(msgData);

          // Update messages cache
          final existing = _messagesCache[chatId] ?? [];
          final alreadyExists = existing.any((m) => m.id == sentMsg.id);
          if (!alreadyExists) {
            existing.add(sentMsg);
            _messagesCache[chatId] = existing;
            _saveMessagesToPrefs(chatId, existing);
          }

          // Update chats cache
          _chatsCache ??= [];
          final idx = _chatsCache!.indexWhere((c) => c.id == chatId);
          if (idx != -1) {
            final old = _chatsCache![idx];
            _chatsCache![idx] = old.copyWith(
              lastMessage: sentMsg.text,
              lastMessageAt: sentMsg.timestamp,
              lastMessageDirection: 'OUTGOING',
            );
            _saveChatsToPrefs(_chatsCache!);
            _chatsStreamController.add(List.from(_chatsCache!));
          }

          return sentMsg;
        }
      }
      return null;
    } catch (e) {
      debugPrint('[WhatsAppChatService] sendTemplateMessage error: $e');
      rethrow;
    }
  }

  /// Upload a chat image file (via file path or raw bytes) to server storage
  Future<String?> uploadChatImage({
    String? filePath,
    Uint8List? fileBytes,
    String? fileName,
  }) async {
    try {
      MultipartFile multipartFile;
      final safeName = fileName ?? 'wa_${DateTime.now().millisecondsSinceEpoch}.jpg';

      if (fileBytes != null && fileBytes.isNotEmpty) {
        multipartFile = MultipartFile.fromBytes(
          fileBytes,
          filename: safeName,
        );
      } else if (filePath != null && filePath.isNotEmpty) {
        multipartFile = await MultipartFile.fromFile(
          filePath,
          filename: safeName,
        );
      } else {
        throw Exception('No image file or bytes provided for upload');
      }

      final formData = FormData.fromMap({
        'image': multipartFile,
      });

      final response = await _apiClient.post(
        ApiEndpoints.uploadImage,
        data: formData,
        queryParameters: {'folder': 'whatsapp'},
      );

      if (response != null && response is Map<String, dynamic>) {
        final data = response['data'] as Map<String, dynamic>? ?? response;
        final imageUrl = data['imageUrl']?.toString() ?? data['url']?.toString();
        if (imageUrl != null && imageUrl.isNotEmpty) {
          return imageUrl;
        }
      }
      return null;
    } catch (e) {
      debugPrint('[WhatsAppChatService] uploadChatImage error: $e');
      rethrow;
    }
  }

  /// Start a new conversation with any phone number
  Future<WhatsAppChatModel?> startNewChat({
    required String customerPhone,
    String? customerName,
    String? initialMessage,
    String? templateName,
    String? languageCode,
    List<String>? parameters,
  }) async {
    if (!isLikelyValidPhoneNumber(customerPhone)) {
      throw ArgumentError('Invalid customer phone number format');
    }
    try {
      final payload = {
        'customerPhone': customerPhone.trim(),
        if (customerName != null && customerName.isNotEmpty) 'customerName': customerName.trim(),
        if (initialMessage != null && initialMessage.isNotEmpty) 'initialMessage': initialMessage.trim(),
        if (templateName != null && templateName.isNotEmpty) 'templateName': templateName.trim(),
        if (languageCode != null && languageCode.isNotEmpty) 'languageCode': languageCode.trim(),
        if (parameters != null && parameters.isNotEmpty) 'parameters': parameters,
      };

      final response = await _apiClient.post(
        ApiEndpoints.whatsappNewChat,
        data: payload,
      );

      if (response != null && response is Map<String, dynamic>) {
        final data = response['data'] as Map<String, dynamic>? ?? response;
        if (data['chat'] != null) {
          final chat = WhatsAppChatModel.fromJson(data['chat'] as Map<String, dynamic>);

          // Insert into local cache
          _chatsCache ??= [];
          final existingIdx = _chatsCache!.indexWhere((c) => c.id == chat.id);
          if (existingIdx != -1) {
            _chatsCache![existingIdx] = chat;
          } else {
            _chatsCache!.insert(0, chat);
          }
          _saveChatsToPrefs(_chatsCache!);
          _chatsStreamController.add(List.from(_chatsCache!));

          return chat;
        }
      }
      return null;
    } catch (e) {
      debugPrint('[WhatsAppChatService] startNewChat error: $e');
      rethrow;
    }
  }

  /// Save and verify Phone Number ID connection
  Future<WhatsAppConnectionInfo> saveConnection({
    required String phoneNumberId,
    String? phoneNumber,
    String? wabaId,
    String? accessToken,
    String? appSecret,
  }) async {
    try {
      final payload = {
        'phoneNumberId': phoneNumberId.trim(),
        if (phoneNumber != null && phoneNumber.isNotEmpty) 'phoneNumber': phoneNumber.trim(),
        if (wabaId != null && wabaId.isNotEmpty) 'wabaId': wabaId.trim(),
        if (accessToken != null && accessToken.isNotEmpty) 'accessToken': accessToken.trim(),
        if (appSecret != null && appSecret.isNotEmpty) 'appSecret': appSecret.trim(),
      };

      final response = await _apiClient.post(
        ApiEndpoints.whatsappConnect,
        data: payload,
      );

      if (response != null && response is Map<String, dynamic>) {
        final data = response['data'] as Map<String, dynamic>? ?? response;
        return WhatsAppConnectionInfo.fromJson(data);
      }
      return WhatsAppConnectionInfo(connected: true, phoneNumberId: phoneNumberId);
    } catch (e) {
      debugPrint('[WhatsAppChatService] saveConnection error: $e');
      rethrow;
    }
  }

  /// Get current connection status from server with fast local cache
  Future<WhatsAppConnectionInfo?> getConnectionStatus({bool forceRefresh = false}) async {
    if (!forceRefresh && _connectionCache != null) {
      unawaited(_fetchConnectionFromServer());
      return _connectionCache;
    }
    if (!forceRefresh && _connectionCache == null) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(_prefConnKey);
        if (raw != null && raw.isNotEmpty) {
          _connectionCache = WhatsAppConnectionInfo.fromJson(
            Map<String, dynamic>.from(jsonDecode(raw) as Map),
          );
          unawaited(_fetchConnectionFromServer());
          return _connectionCache;
        }
      } catch (_) {}
    }
    return _fetchConnectionFromServer();
  }

  Future<WhatsAppConnectionInfo?> _fetchConnectionFromServer() async {
    try {
      final response = await _apiClient.get(ApiEndpoints.whatsappConnectionStatus);
      if (response != null && response is Map<String, dynamic>) {
        final data = response['data'] as Map<String, dynamic>? ?? response;
        final info = WhatsAppConnectionInfo.fromJson(data);
        _connectionCache = info;
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(_prefConnKey, jsonEncode(info.toJson()));
        } catch (_) {}
        return info;
      }
      return _connectionCache;
    } catch (e) {
      debugPrint('[WhatsAppChatService] getConnectionStatus error: $e');
      return _connectionCache;
    }
  }

  /// Mark chat as read with instant optimistic UI update
  Future<void> markRead(String chatId) async {
    try {
      DatabaseService().markWhatsAppChatReadLocally(chatId);
      // Optimistically clear unread count in local cache
      if (_chatsCache != null) {
        final idx = _chatsCache!.indexWhere((c) => c.id == chatId);
        if (idx != -1 && _chatsCache![idx].unreadCount > 0) {
          _chatsCache![idx] = _chatsCache![idx].copyWith(unreadCount: 0);
          _saveChatsToPrefs(_chatsCache!);
          _chatsStreamController.add(List.from(_chatsCache!));
        }
      }
      await _apiClient.put(ApiEndpoints.whatsappMarkChatRead(chatId));
    } catch (e) {
      debugPrint('[WhatsAppChatService] markRead error: $e');
    }
  }

  /// Request backend to resolve and cache contact's WhatsApp DP
  Future<String?> syncChatDp(String chatId) async {
    try {
      final response = await _apiClient.post(ApiEndpoints.whatsappSyncChatDp(chatId));
      if (response != null && response is Map<String, dynamic>) {
        final data = response['data'] as Map<String, dynamic>? ?? response;
        final avatarUrl = data['avatarUrl']?.toString();
        if (avatarUrl != null && avatarUrl.isNotEmpty && _chatsCache != null) {
          final idx = _chatsCache!.indexWhere((c) => c.id == chatId);
          if (idx != -1) {
            _chatsCache![idx] = _chatsCache![idx].copyWith(avatarUrl: avatarUrl);
            _saveChatsToPrefs(_chatsCache!);
            _chatsStreamController.add(List.from(_chatsCache!));
          }
        }
        return avatarUrl;
      }
      return null;
    } catch (e) {
      debugPrint('[WhatsAppChatService] syncChatDp error: $e');
      return null;
    }
  }

  /// Manually update contact's avatar URL or photo path
  Future<bool> updateChatAvatar(String chatId, String avatarUrl) async {
    try {
      // Optimistic cache update
      if (_chatsCache != null) {
        final idx = _chatsCache!.indexWhere((c) => c.id == chatId);
        if (idx != -1) {
          _chatsCache![idx] = _chatsCache![idx].copyWith(avatarUrl: avatarUrl);
          _saveChatsToPrefs(_chatsCache!);
          _chatsStreamController.add(List.from(_chatsCache!));
        }
      }
      await _apiClient.put(
        ApiEndpoints.whatsappUpdateChatAvatar(chatId),
        data: {'avatarUrl': avatarUrl},
      );
      return true;
    } catch (e) {
      debugPrint('[WhatsAppChatService] updateChatAvatar error: $e');
      return false;
    }
  }

  /// Fetch AI Chat Agent settings from backend
  Future<Map<String, dynamic>?> getAiAgentSettings() async {
    try {
      final res = await _apiClient.get(ApiEndpoints.whatsappAiAgent);
      if (res != null && res is Map<String, dynamic>) {
        return (res['data'] as Map<String, dynamic>?) ?? res;
      }
      return null;
    } catch (e) {
      debugPrint('[WhatsAppChatService] getAiAgentSettings error: $e');
      return null;
    }
  }

  /// Update AI Chat Agent settings on backend
  Future<bool> updateAiAgentSettings(Map<String, dynamic> settings) async {
    try {
      final res = await _apiClient.put(
        ApiEndpoints.whatsappAiAgent,
        data: settings,
      );
      return res != null;
    } catch (e) {
      debugPrint('[WhatsAppChatService] updateAiAgentSettings error: $e');
      return false;
    }
  }

  /// Simulate customer chat with AI Agent
  Future<Map<String, dynamic>?> simulateAiChat(String message, [Map<String, dynamic>? settingsOverride]) async {
    try {
      final res = await _apiClient.post(
        ApiEndpoints.whatsappAiAgentSimulate,
        data: {
          'message': message,
          'settings': ?settingsOverride,
        },
      );
      if (res != null && res is Map<String, dynamic>) {
        return (res['data'] as Map<String, dynamic>?) ?? res;
      }
      return null;
    } catch (e) {
      debugPrint('[WhatsAppChatService] simulateAiChat error: $e');
      return null;
    }
  }
}
