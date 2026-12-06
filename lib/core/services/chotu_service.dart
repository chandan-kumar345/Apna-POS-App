import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart' show Options;
import '../models/printer_settings_model.dart';
import '../network/api_client.dart';
import '../network/api_endpoints.dart';
import '../network/api_exception.dart';
import '../database/database_service.dart';
import '../models/order_model.dart';
import '../models/menu_item_model.dart';
import '../models/table_model.dart';
import 'product_service.dart';
import 'speech_recognition_service.dart';
import 'chotu_gemini_client.dart';
import 'chotu_automation_client.dart';
import 'chotu_print_dispatcher.dart';
import 'bluetooth_printer_service.dart';
import 'printer_settings_service.dart';

class ChotuCommandItem {
  final String? productId;
  final String productName;
  final int quantity;
  final double price;
  final double? salePrice;
  final String foodType;
  final List<String> modifiers;
  final bool matched;
  final double confidence;

  ChotuCommandItem({
    this.productId,
    required this.productName,
    this.quantity = 1,
    this.price = 0.0,
    this.salePrice,
    this.foodType = 'veg',
    this.modifiers = const [],
    this.matched = true,
    this.confidence = 1.0,
  });

  factory ChotuCommandItem.fromMap(Map<String, dynamic> map) {
    return ChotuCommandItem(
      productId: map['product_id']?.toString() ?? map['id']?.toString(),
      productName: map['product_name']?.toString() ?? map['name']?.toString() ?? 'Item',
      quantity: (map['quantity'] as num?)?.toInt() ?? 1,
      price: (map['price'] as num?)?.toDouble() ?? 0.0,
      salePrice: (map['sale_price'] as num?)?.toDouble(),
      foodType: map['foodType']?.toString() ?? 'veg',
      modifiers: (map['modifiers'] as List?)?.map((m) => m.toString()).toList() ?? const [],
      matched: map['matched'] == true || map['product_id'] != null,
      confidence: (map['confidence'] as num?)?.toDouble() ?? 0.95,
    );
  }

  Map<String, dynamic> toMap() => {
    'product_id': productId,
    'product_name': productName,
    'quantity': quantity,
    'price': price,
    'sale_price': salePrice,
    'foodType': foodType,
    'modifiers': modifiers,
    'matched': matched,
    'confidence': confidence,
  };
}

class ChotuParsedCommand {
  final String intent; // ADD_ITEM, REMOVE_ITEM, UPDATE_QUANTITY, SEND_KOT, GENERATE_BILL, CLEAR_CART, APPLY_DISCOUNT, SWITCH_TABLE, SET_CUSTOMER_DETAILS, SET_ORDER_TYPE, CHECK_ITEM_AVAILABILITY, VIEW_TABLE_ORDER
  final String? tableNumber;
  final bool tableContextMissing;
  final List<ChotuCommandItem> items;
  final int? quantity;
  final double? discountValue;
  final String? discountType;
  final bool isRemoveDiscount;
  final String? customerName;
  final String? customerPhone;
  final String? orderType;
  final String? paymentMethod;
  final bool paymentConfirmed;
  final bool ambiguity;
  final String? question;
  final double confidence;
  final String chotuResponse;
  final String? sessionId;
  final String? logId;

  ChotuParsedCommand({
    required this.intent,
    this.tableNumber,
    this.tableContextMissing = false,
    this.items = const [],
    this.quantity,
    this.discountValue,
    this.discountType,
    this.isRemoveDiscount = false,
    this.customerName,
    this.customerPhone,
    this.orderType,
    this.paymentMethod,
    this.paymentConfirmed = false,
    this.ambiguity = false,
    this.question,
    required this.confidence,
    required this.chotuResponse,
    this.sessionId,
    this.logId,
  });

  factory ChotuParsedCommand.fromMap(Map<String, dynamic> map, {String? sessionId, String? logId}) {
    final rawItems = map['items'] as List?;
    final parsedItems = rawItems != null
        ? rawItems.map((i) => ChotuCommandItem.fromMap(Map<String, dynamic>.from(i as Map))).toList()
        : <ChotuCommandItem>[];

    // Handle single item in UPDATE_QUANTITY or REMOVE_ITEM
    if (parsedItems.isEmpty && map['item'] != null) {
      parsedItems.add(ChotuCommandItem.fromMap(Map<String, dynamic>.from(map['item'] as Map)));
    }

    return ChotuParsedCommand(
      intent: map['intent']?.toString() ?? 'ADD_ITEM',
      tableNumber: map['table_number']?.toString(),
      tableContextMissing: map['table_context_missing'] == true,
      items: parsedItems,
      quantity: (map['quantity'] as num?)?.toInt(),
      discountValue: (map['discount_value'] as num?)?.toDouble() ?? (map['discountValue'] as num?)?.toDouble(),
      discountType: map['discount_type']?.toString() ?? map['discountType']?.toString(),
      isRemoveDiscount: map['is_remove'] == true || map['isRemove'] == true,
      customerName: map['customer_name']?.toString() ?? map['customerName']?.toString(),
      customerPhone: map['customer_phone']?.toString() ?? map['customerPhone']?.toString(),
      orderType: map['order_type']?.toString() ?? map['orderType']?.toString(),
      paymentMethod: map['payment_method']?.toString() ?? map['paymentMethod']?.toString(),
      paymentConfirmed: map['payment_confirmed'] == true || map['paymentConfirmed'] == true,
      ambiguity: map['ambiguity'] == true,
      question: map['question']?.toString(),
      confidence: (map['confidence'] as num?)?.toDouble() ?? 0.95,
      chotuResponse: map['chotu_response']?.toString() ?? map['chotuResponse']?.toString() ?? '',
      sessionId: sessionId,
      logId: logId,
    );
  }

  Map<String, dynamic> toMap() => {
    'intent': intent,
    'table_number': tableNumber,
    'table_context_missing': tableContextMissing,
    'items': items.map((i) => i.toMap()).toList(),
    'quantity': quantity,
    'discount_value': discountValue,
    'discount_type': discountType,
    'is_remove': isRemoveDiscount,
    'customer_name': customerName,
    'customer_phone': customerPhone,
    'order_type': orderType,
    'payment_method': paymentMethod,
    'payment_confirmed': paymentConfirmed,
    'ambiguity': ambiguity,
    'question': question,
    'confidence': confidence,
    'chotu_response': chotuResponse,
  };
}

class ChotuTranscriptionResult {
  final String transcription;
  final String originalText;
  final double confidence;
  final String language;
  final String? sessionId;
  final String? logId;
  final int durationMs;
  final bool success;
  final String message;

  ChotuTranscriptionResult({
    required this.transcription,
    required this.originalText,
    required this.confidence,
    required this.language,
    this.sessionId,
    this.logId,
    this.durationMs = 0,
    required this.success,
    required this.message,
  });

  factory ChotuTranscriptionResult.fromMap(Map<String, dynamic> map) {
    return ChotuTranscriptionResult(
      transcription: map['transcription']?.toString() ?? '',
      originalText: map['originalText']?.toString() ?? map['transcription']?.toString() ?? '',
      confidence: (map['confidence'] as num?)?.toDouble() ?? 0.95,
      language: map['language']?.toString() ?? 'hinglish',
      sessionId: map['sessionId']?.toString(),
      logId: map['logId']?.toString(),
      durationMs: (map['durationMs'] as num?)?.toInt() ?? 0,
      success: true,
      message: map['message']?.toString() ?? 'Transcription completed',
    );
  }

  factory ChotuTranscriptionResult.failure(String message) {
    return ChotuTranscriptionResult(
      transcription: '',
      originalText: '',
      confidence: 0.0,
      language: 'unknown',
      success: false,
      message: message,
    );
  }
}

enum ChotuAvailability {
  checking,
  ready,
  signInRequired,
  subscriptionRequired,
  disabled,
  unavailable,
}

enum KotPrintStatus {
  printed,
  printerNotConnected,
  noItems,
  printFailed,
}

class KotPrintOutcome {
  final KotPrintStatus status;
  final String tableNumber;
  const KotPrintOutcome({required this.status, this.tableNumber = ''});
  String get tableLabel => tableNumber.isNotEmpty ? 'Table $tableNumber ka ' : '';
}

class ChotuService extends ChangeNotifier {
  static final ChotuService _instance = ChotuService._internal();
  factory ChotuService() => _instance;
  ChotuService._internal();

  final ApiClient _apiClient = ApiClient();
  final ChotuAutomationClient _automationClient = ChotuAutomationClient();
  final SpeechRecognitionService speech = SpeechRecognitionService();

  bool _isProcessing = false;
  bool get isProcessing => _isProcessing;

  ChotuTranscriptionResult? _lastResult;
  ChotuTranscriptionResult? get lastResult => _lastResult;

  ChotuParsedCommand? _lastParsedCommand;
  ChotuParsedCommand? get lastParsedCommand => _lastParsedCommand;

  final List<ChotuTranscriptionResult> _history = [];
  List<ChotuTranscriptionResult> get history => List.unmodifiable(_history);

  String? _currentTableContext;
  String? get currentTableContext => _currentTableContext;

  String? _activeSessionId;
  String get activeSessionId => _activeSessionId ??=
      'chotu_sess_${DateTime.now().millisecondsSinceEpoch}';

  bool _backendGeminiConfigured = false;
  bool _automationAgentEnabled = false;
  String? _automationHealthScope;
  ChotuAvailability _availability = ChotuAvailability.checking;
  String _accessMessage = '';
  int _healthRequest = 0;
  Future<bool>? _healthCheck;
  String? _healthCheckScope;
  DateTime? _lastHealthyAt;
  static const Duration _healthCacheTtl = Duration(seconds: 60);
  String get _automationScope {
    final db = DatabaseService();
    return '${ApiEndpoints.baseUrl}|${db.currentBusinessId}|${db.currentUser?.id ?? ''}';
  }

  bool get isBackendGeminiConfigured => _backendGeminiConfigured;
  bool get isGeminiActive =>
      DatabaseService().chotuGeminiApiKey.isNotEmpty ||
      _backendGeminiConfigured;
  ChotuAvailability get availability =>
      _automationHealthScope == _automationScope
      ? _availability
      : ChotuAvailability.checking;
  String get accessMessage =>
      _automationHealthScope == _automationScope ? _accessMessage : '';

  void _setAccessFailure(ApiException error) {
    _automationAgentEnabled = false;
    _lastHealthyAt = null;
    if (error.statusCode == 401) {
      _availability = ChotuAvailability.signInRequired;
      _accessMessage = 'Sign in again to use Chotu AI.';
    } else if (error.code == 'CHOTU_AI_DISABLED') {
      _availability = ChotuAvailability.disabled;
      _accessMessage = 'Chotu AI access is off for this business.';
    } else if (error.code == 'SUBSCRIPTION_REQUIRED') {
      _availability = ChotuAvailability.subscriptionRequired;
      _accessMessage = 'An active subscription is required for Chotu AI.';
    } else if (error.statusCode == 403) {
      _availability = ChotuAvailability.disabled;
      _accessMessage = 'Your account does not have access to Chotu AI.';
    } else {
      _availability = ChotuAvailability.unavailable;
      _accessMessage = 'Chotu cannot connect right now. Please retry.';
    }
  }

  Future<bool> checkBackendHealth({bool force = false}) {
    final scope = _automationScope;
    if (!force &&
        _automationHealthScope == scope &&
        _availability == ChotuAvailability.ready &&
        _automationAgentEnabled &&
        _lastHealthyAt != null &&
        DateTime.now().difference(_lastHealthyAt!) < _healthCacheTtl) {
      return Future<bool>.value(true);
    }
    if (_healthCheck != null && _healthCheckScope == scope) {
      return _healthCheck!;
    }
    final request = ++_healthRequest;
    _healthCheckScope = scope;
    final pending = _fetchBackendHealth(scope, request);
    _healthCheck = pending;
    pending.whenComplete(() {
      if (identical(_healthCheck, pending)) _healthCheck = null;
    });
    return pending;
  }

  Future<bool> _fetchBackendHealth(String scope, int request) async {
    _automationHealthScope = scope;
    _availability = ChotuAvailability.checking;
    _accessMessage = '';
    _backendGeminiConfigured = false;
    _lastHealthyAt = null;
    notifyListeners();
    try {
      final res = await _apiClient.get(ApiEndpoints.chotuHealth);
      if (scope != _automationScope || request != _healthRequest) return false;
      final data = res is Map ? res['data'] : null;
      if (data is! Map) throw const FormatException('Missing Chotu health');
      _backendGeminiConfigured = data['geminiConfigured'] == true;
      final agent = data['automationAgent'];
      _automationAgentEnabled =
          agent is Map &&
          agent['enabled'] == true &&
          agent['available'] == true;
      _availability = _automationAgentEnabled
          ? ChotuAvailability.ready
          : ChotuAvailability.unavailable;
      _lastHealthyAt = _automationAgentEnabled ? DateTime.now() : null;
      _accessMessage = _automationAgentEnabled
          ? ''
          : 'Chotu is temporarily unavailable. Please retry.';
    } on ApiException catch (error) {
      if (scope != _automationScope || request != _healthRequest) return false;
      _setAccessFailure(error);
    } catch (_) {
      if (scope != _automationScope || request != _healthRequest) return false;
      _automationAgentEnabled = false;
      _lastHealthyAt = null;
      _availability = ChotuAvailability.unavailable;
      _accessMessage = 'Chotu cannot connect right now. Please retry.';
    }
    notifyListeners();
    return _availability == ChotuAvailability.ready;
  }

  /// Only dispatches to a healthy, authorized server agent. A failed access or
  /// connection check returns an explicit error without executing locally.
  Future<Map<String, dynamic>?> processAutomationTurn({
    required String speechText,
    String? tableNumber,
  }) async {
    final scope = _automationScope;
    if (_automationHealthScope != scope ||
        _availability != ChotuAvailability.ready) {
      await checkBackendHealth();
    }
    if (_automationScope != scope) {
      return {
        'status': 'unconfirmed',
        'chotuMessage':
            'Backend ya account change hua. Chotu dobara open kijiye; order dispatch nahi hua.',
      };
    }
    if (!_automationAgentEnabled) {
      return {'status': 'rejected', 'chotuMessage': _accessMessage};
    }
    if (_automationScope != scope) {
      return {
        'status': 'unconfirmed',
        'chotuMessage': 'Account/backend change hua. Chotu dobara open kijiye.',
      };
    }
    _isProcessing = true;
    notifyListeners();
    try {
      final db = DatabaseService();
      final expectedDrafts = <Map<String, dynamic>>[];
      for (final table in db.tables) {
        final draft = db.getChotuDraftCart(table.name);
        if (draft.isNotEmpty) {
          expectedDrafts.add({
            'tableNumber': table.name,
            'items': draft
                .map(
                  (item) => {
                    'productId': item.item.productId.isNotEmpty
                        ? item.item.productId
                        : item.item.id,
                    'quantity': item.quantity,
                    'note': item.note ?? '',
                    'price': item.item.effectivePrice,
                    'gstPercent': item.effectiveGstRate,
                  },
                )
                .toList(),
          });
        }
      }
      // UI identity may be a Firebase UID; only Mongo IDs can be compared with
      // the Node token's subject/business. Tenant and actor still come from JWT.
      final mongoId = RegExp(r'^[a-fA-F0-9]{24}$');
      final localUserId = db.currentUser?.id ?? '';
      var result = await _automationClient.runTurn(
        scope: scope,
        sessionId: activeSessionId,
        text: speechText,
        tableNumber: tableNumber ?? _currentTableContext,
        apiKey: DatabaseService().chotuGeminiApiKey.trim(),
        expectedDrafts: expectedDrafts,
        apiBaseUrl: ApiEndpoints.baseUrl,
        businessId: mongoId.hasMatch(db.currentBusinessId)
            ? db.currentBusinessId
            : null,
        userId: mongoId.hasMatch(localUserId) ? localUserId : null,
      );
      if (_automationScope == scope &&
          (result['accessStatusCode'] == 401 ||
              result['accessStatusCode'] == 403)) {
        _setAccessFailure(
          ApiException(
            message: result['chotuMessage']?.toString() ?? '',
            code: result['errorCode']?.toString() ?? 'API_ERROR',
            statusCode: result['accessStatusCode'] as int,
          ),
        );
        return {...result, 'chotuMessage': _accessMessage};
      }
      if (_automationScope == scope) {
        // A duplicate receipt may contain an older snapshot. Only install the
        // current read snapshot supplied by the server for a replay.
        final snapshot = result['isDuplicate'] == true
            ? result['currentSnapshot'] as Map?
            : result;
        if (snapshot != null && snapshot['table'] is Map && snapshot['cart'] is Map &&
            !(result['preserveLocalDraft'] == true && (snapshot['order'] as Map?)?['isPaid'] != true)) {
          final target = snapshot['tableNumber']?.toString() ?? '';
          final current = db.getChotuDraftCart(target);
          final incoming = (snapshot['cart']['items'] as List? ?? const [])
              .map((item) => CartItemModel.fromJson(Map<String, dynamic>.from(item as Map))).toList();
          final before = expectedDrafts.where((draft) => isSameTable(draft['tableNumber'] as String, target)).firstOrNull;
          final original = (result['requestDrafts'] as List? ?? const []).whereType<Map>()
              .where((draft) => isSameTable(draft['tableNumber']?.toString(), target)).firstOrNull;
          List<Map<String, dynamic>> draftLines(List<CartItemModel> lines) => lines.map((item) => {
            'productId': item.item.productId.isEmpty ? item.item.id : item.item.productId,
            'quantity': item.quantity,
            'note': item.note ?? '', 'price': item.item.effectivePrice,
            'gstPercent': item.effectiveGstRate,
          }).toList();
          if (!ChotuAutomationClient.canInstallSnapshot(
            current: draftLines(current), incoming: draftLines(incoming),
            before: (before?['items'] as List? ?? const []).map((line) => Map<String, dynamic>.from(line as Map)).toList(),
            original: (original?['items'] as List? ?? const []).map((line) => Map<String, dynamic>.from(line as Map)).toList(),
            recoveredPending: result['recoveredPending'] == true,
          )) {
            return {
              ...result,
              'status': 'needs_review',
              'chotuMessage': '${result['chotuMessage'] ?? ''} Local draft changes preserve kiye hain. POS se reconcile kijiye before next instruction.',
            };
          }
          await DatabaseService().applyChotuAutomationSnapshot(Map<String, dynamic>.from(snapshot));
          _currentTableContext = snapshot['tableNumber']?.toString();
          dispatchAction(ChotuParsedCommand(
            intent: 'AUTOMATION_SYNC', tableNumber: _currentTableContext,
            confidence: 1, chotuResponse: result['chotuMessage']?.toString() ?? '',
          ));
        }
      }
      bool physicalKotPrinted = false;
      bool kotDeliveryUncertain = false;
      if (_automationScope == scope &&
          result['status'] == 'completed' &&
          result['printJobs'] is List &&
          (result['printJobs'] as List).isNotEmpty) {
        final message = await ChotuPrintDispatcher().dispatch(
          scope,
          result['printJobs'] as List,
          canDispatch: () => _automationScope == scope,
        );
        if (message != null) {
          if (message.contains('unconfirmed')) {
            kotDeliveryUncertain = true;
          } else {
            physicalKotPrinted = true;
          }
          result = {
            ...result,
            'chotuMessage': '${result['chotuMessage'] ?? ''} $message'.trim(),
          };
        }
      }

      // If user asked for KOT/kitchen print and no print job succeeded from backend
      // (for example, KOT was already saved earlier on the table or printed via explicit reprint):
      final intent = result['intent']?.toString() ?? '';
      final statusStr = result['status']?.toString() ?? '';
      final isExplicitKotRequest =
          intent == 'SEND_KOT' || isKotPrintPhrase(speechText);
      if (!physicalKotPrinted &&
          !kotDeliveryUncertain &&
          isExplicitKotRequest &&
          statusStr != 'rejected' &&
          statusStr != 'needs_confirmation') {
        final targetTable =
            _currentTableContext ??
            result['tableNumber']?.toString() ??
            tableNumber ??
            '';
        final fallbackOrderMap = result['order'] is Map
            ? Map<String, dynamic>.from(result['order'] as Map)
            : null;
        final outcome = await printKotWithResult(
          targetTable,
          fallbackOrderMap: fallbackOrderMap,
        );
        if (outcome.status == KotPrintStatus.printed) {
          result = {
            ...result,
            'status': 'completed',
            'kotPrinted': true,
            'chotuMessage':
                '${outcome.tableLabel}KOT connected printer par print ho gaya sir.',
          };
        } else if (outcome.status == KotPrintStatus.printerNotConnected &&
            statusStr == 'completed') {
          result = {
            ...result,
            'kotPrinted': false,
            'printerNotConnected': true,
            'chotuMessage':
                '${outcome.tableLabel}KOT save hai, lekin koi printer connected nahi hai. Printer Settings se printer connect kijiye.',
          };
        } else if (outcome.status == KotPrintStatus.printFailed &&
            statusStr == 'completed') {
          result = {
            ...result,
            'kotPrinted': false,
            'chotuMessage':
                '${outcome.tableLabel}KOT save hai, lekin printer par print fail hua. Printer check kijiye.',
          };
        }
      }
      return result;
    } catch (_) {
      return {
        'status': 'unconfirmed',
        'chotuMessage': 'Order receipt display confirm nahi hua. POS records check kijiye before repeating.',
      };
    } finally {
      _isProcessing = false;
      notifyListeners();
    }
  }

  void setTableContext(String? table) {
    _currentTableContext = table;
    notifyListeners();
  }

  /// A fresh overlay follows the currently selected table. Memory remains
  /// scoped to this conversation; pending transport retries retain their own ID.
  void startConversation({String? tableNumber}) {
    _activeSessionId = 'chotu_sess_${DateTime.now().microsecondsSinceEpoch}';
    _currentTableContext = tableNumber;
  }

  static bool isKotPrintPhrase(String text) {
    final normalized = normalizeSpeechText(text).toLowerCase();
    if (normalized.isEmpty) return false;
    if (RegExp(r'\b(?:mat|nahi|nahin|not|no|without)\b').hasMatch(normalized)) {
      return false;
    }
    if (RegExp(r'\b(?:bill|invoice|settle|add|laga|hata|remove)\b')
            .hasMatch(normalized) &&
        !RegExp(r'\b(?:kot|kitchen)\b').hasMatch(normalized)) {
      return false;
    }
    return (RegExp(r'\b(?:kot|kitchen|kitchin)\b').hasMatch(normalized) &&
            (RegExp(
                  r'\b(?:print|nikal|bhej|send|laga|generate|kar|karo|do|kerdo|kardo|de|reprint|dubara|dobara|slip|parchi|chahiye)\b',
                ).hasMatch(normalized) ||
                RegExp(
                  r'^(?:table\s*\d+\s*(?:ka|ke|ki)?\s*)?\b(?:kot|kitchen|kitchin)\b(?:\s*(?:table\s*\d+)?)?$',
                ).hasMatch(normalized))) ||
        normalized.contains('kot print') ||
        normalized.contains('print kot') ||
        normalized.contains('kitchen order') ||
        normalized.contains('kitchen slip') ||
        normalized.contains('kot nikal');
  }

  /// Fast non-blocking probe to check whether any printer (LAN, Windows, or Bluetooth) is ready.
  Future<bool> hasConnectedPrinter() async {
    try {
      final printer = BluetoothPrinterService();
      final testConnected = await printer.checkConnectedTestOverride();
      if (testConnected != null) {
        return testConnected;
      }
      final kotRoute =
          PrinterSettingsService().resolveRouteForRole(PrinterRole.kot);
      if (kotRoute.primary != null &&
          (kotRoute.primary!.isConnected ||
              kotRoute.primary!.transport == PrinterTransport.network ||
              kotRoute.primary!.transport == PrinterTransport.usb)) {
        return true;
      }
      if (!kIsWeb && Platform.environment.containsKey('FLUTTER_TEST')) {
        return false;
      }
      return await printer.isConnected().timeout(
            const Duration(milliseconds: 600),
            onTimeout: () => false,
          );
    } catch (_) {
      return false;
    }
  }

  /// Physical KOT Print helper with structured printer & order diagnostics.
  Future<KotPrintOutcome> printKotWithResult(
    String tableNumber, {
    Map<String, dynamic>? fallbackOrderMap,
  }) async {
    String resolvedNum = tableNumber
        .replaceFirst(RegExp(r'^(?:table\s*|t[-\s]*)', caseSensitive: false), '')
        .trim();
    try {
      final db = DatabaseService();

      // If no table was explicitly provided, auto-resolve to the currently active or occupied table
      if (resolvedNum.isEmpty) {
        final activeTables = db.tables.where(
          (t) =>
              t.status == TableStatus.runningKot ||
              t.status == TableStatus.occupied,
        ).toList();
        if (activeTables.isNotEmpty) {
          resolvedNum = activeTables.first.tableNumber.toString();
        } else if (db.orders.any(
          (o) =>
              o.status == OrderStatus.preparing ||
              o.status == OrderStatus.pending,
        )) {
          final running = db.orders.firstWhere(
            (o) =>
                o.status == OrderStatus.preparing ||
                o.status == OrderStatus.pending,
          );
          resolvedNum = (running.tableNumber ?? '')
              .replaceFirst(
                RegExp(r'^(?:table\s*|t[-\s]*)', caseSensitive: false),
                '',
              )
              .trim();
        } else {
          for (final t in db.tables) {
            final tNum = t.tableNumber.toString();
            if (db.getLiveTableCart('T-$tNum').isNotEmpty ||
                db.getLiveTableCart(t.name).isNotEmpty ||
                db.getChotuDraftCart('T-$tNum').isNotEmpty ||
                db.getChotuDraftCart(t.name).isNotEmpty) {
              resolvedNum = tNum;
              break;
            }
          }
        }
      }

      final targetFormatted =
          resolvedNum.isEmpty ? tableNumber : 'T-$resolvedNum';

      // 1. Look for existing running/preparing order for this table
      OrderModel? order = db.orders.where((o) {
        if (o.status == OrderStatus.completed ||
            o.status == OrderStatus.cancelled) {
          return false;
        }
        final t = (o.tableNumber ?? '')
            .replaceFirst(
              RegExp(r'^(?:table\s*|t[-\s]*)', caseSensitive: false),
              '',
            )
            .trim();
        return resolvedNum.isNotEmpty && t == resolvedNum;
      }).firstOrNull;

      if (order == null && fallbackOrderMap != null) {
        try {
          order = OrderModel.fromJson(fallbackOrderMap);
        } catch (_) {}
      }

      // 2. If no active order, check live table cart or Chotu draft cart
      List<CartItemModel> items = [];
      if (order != null && order.items.isNotEmpty) {
        items = order.items;
      } else {
        for (final key in {
          targetFormatted,
          tableNumber,
          resolvedNum,
          'Table $resolvedNum',
        }) {
          if (key.trim().isEmpty) continue;
          final live = db.getLiveTableCart(key);
          if (live.isNotEmpty) {
            items = live;
            break;
          }
          final draft = db.getChotuDraftCart(key);
          if (draft.isNotEmpty) {
            items = draft;
            break;
          }
        }
      }

      if (items.isEmpty && (order == null || order.items.isEmpty)) {
        debugPrint(
          '[ChotuService] No items to print for table $tableNumber (resolved: $resolvedNum)',
        );
        return KotPrintOutcome(
          status: KotPrintStatus.noItems,
          tableNumber: resolvedNum,
        );
      }

      final printOrder = order ??
          OrderModel(
            id: 'kot_${DateTime.now().millisecondsSinceEpoch}',
            orderNumber: resolvedNum.isNotEmpty
                ? 'KOT-$resolvedNum'
                : 'KOT-${DateTime.now().millisecondsSinceEpoch % 1000}',
            tableNumber: resolvedNum.isNotEmpty
                ? 'Table $resolvedNum'
                : (tableNumber.isNotEmpty ? tableNumber : 'Table 01'),
            items: items,
            subtotal: items.fold(0.0, (s, i) => s + i.totalPrice),
            taxAmount: 0.0,
            totalAmount: items.fold(0.0, (s, i) => s + i.totalPrice),
            createdAt: DateTime.now().toIso8601String(),
            status: OrderStatus.preparing,
          );

      final printer = BluetoothPrinterService();
      final testConnected = await printer.checkConnectedTestOverride();
      if (testConnected != null) {
        if (!testConnected) {
          return KotPrintOutcome(
            status: KotPrintStatus.printerNotConnected,
            tableNumber: resolvedNum,
          );
        }
        final testSuccess = await printer.dispatchTestKotOverride(
              order: printOrder,
              restaurant: db.restaurant,
              kotNumber: printOrder.orderNumber,
            ) ??
            true;
        return KotPrintOutcome(
          status: testSuccess
              ? KotPrintStatus.printed
              : KotPrintStatus.printFailed,
          tableNumber: resolvedNum,
        );
      }

      final kotRoute =
          PrinterSettingsService().resolveRouteForRole(PrinterRole.kot);
      bool connected = kotRoute.primary != null &&
          (kotRoute.primary!.isConnected ||
              kotRoute.primary!.transport == PrinterTransport.network ||
              kotRoute.primary!.transport == PrinterTransport.usb);

      if (!connected) {
        connected = await printer.isConnected().timeout(
              const Duration(milliseconds: 900),
              onTimeout: () => false,
            );
      }
      if (!connected) {
        connected = await printer.autoConnectSavedPrinter().timeout(
              const Duration(milliseconds: 1800),
              onTimeout: () => false,
            );
      }

      if (!connected) {
        debugPrint(
          '[ChotuService] Thermal printer is not connected for KOT print',
        );
        return KotPrintOutcome(
          status: KotPrintStatus.printerNotConnected,
          tableNumber: resolvedNum,
        );
      }

      final success = await printer.printKOT(
        order: printOrder,
        restaurant: db.restaurant,
        customItemsToPrint: items.isNotEmpty ? items : printOrder.items,
        isReprint: true,
      );

      debugPrint('[ChotuService] printKotDirectly success: $success');
      return KotPrintOutcome(
        status: success ? KotPrintStatus.printed : KotPrintStatus.printFailed,
        tableNumber: resolvedNum,
      );
    } catch (e) {
      debugPrint('[ChotuService] printKotDirectly error: $e');
      return KotPrintOutcome(
        status: KotPrintStatus.printFailed,
        tableNumber: resolvedNum,
      );
    }
  }

  /// Physical KOT Print Fallback: Directly prints Kitchen Order Ticket to the
  /// connected Bluetooth, Network, or Windows thermal printer for the target table.
  Future<bool> printKotDirectly(String tableNumber) async {
    final outcome = await printKotWithResult(tableNumber);
    return outcome.status == KotPrintStatus.printed;
  }

  /// Sends speech transcription payload to backend Chotu API
  Future<ChotuTranscriptionResult> transcribe({
    required String speechText,
    String language = 'hinglish',
    String? tableNumber,
  }) async {
    if (speechText.trim().isEmpty) {
      return ChotuTranscriptionResult.failure('Spoken text was empty');
    }

    _isProcessing = true;
    notifyListeners();

    final effectiveTable = tableNumber ?? _currentTableContext ?? '';

    try {
      final response = await _apiClient.post(
        ApiEndpoints.chotuTranscribe,
        data: {
          'audio': speechText.trim(),
          'format': 'raw_text',
          'language': language,
          'sessionId': activeSessionId,
          'tableContext': {
            'tableNumber': effectiveTable,
          },
        },
      );

      if (response != null && response['data'] != null) {
        final result = ChotuTranscriptionResult.fromMap(
          Map<String, dynamic>.from(response['data'] as Map),
        );
        _lastResult = result;
        _history.insert(0, result);
        _isProcessing = false;
        notifyListeners();
        return result;
      }

      final fallbackResult = ChotuTranscriptionResult(
        transcription: _localNormalize(speechText),
        originalText: speechText,
        confidence: 0.90,
        language: language,
        success: true,
        durationMs: 10,
        message: 'Local fallback transcription (offline)',
      );
      _lastResult = fallbackResult;
      _history.insert(0, fallbackResult);
      _isProcessing = false;
      notifyListeners();
      return fallbackResult;
    } catch (e) {
      debugPrint('[ChotuService] Backend transcription error: $e');
      final fallbackResult = ChotuTranscriptionResult(
        transcription: _localNormalize(speechText),
        originalText: speechText,
        confidence: 0.90,
        language: language,
        success: true,
        durationMs: 10,
        message: 'Local fallback transcription: $e',
      );
      _lastResult = fallbackResult;
      _history.insert(0, fallbackResult);
      _isProcessing = false;
      notifyListeners();
      return fallbackResult;
    }
  }

  /// Phase 2 & 3: Parse Spoken Natural Language into Structured POS Command (Hybrid Edge + Cloud)
  Future<ChotuParsedCommand> parseCommand({
    required String speechText,
    String? tableNumber,
  }) async {
    final effectiveTable = tableNumber ?? _currentTableContext;
    _isProcessing = true;
    notifyListeners();

    // Instant local parsing as resilient baseline
    ChotuParsedCommand? localParsed;
    try {
      localParsed = _localParseCommand(speechText, effectiveTable);
    } catch (e) {
      debugPrint('[ChotuService] Local parse pre-eval error: $e');
    }

    final geminiKey = DatabaseService().chotuGeminiApiKey.trim();

    // 1. Try Backend parsing with Gemini API key passed if configured
    try {
      final response = await _apiClient.post(
        ApiEndpoints.chotuParse,
        options: geminiKey.isNotEmpty ? Options(headers: {'x-gemini-api-key': geminiKey}) : null,
        data: {
          'text': speechText.trim(),
          'sessionId': activeSessionId,
          'currentTableContext': effectiveTable,
          if (geminiKey.isNotEmpty) 'geminiApiKey': geminiKey,
        },
      ).timeout(const Duration(milliseconds: 15000));

      if (response != null && response['data'] != null && response['data']['command'] != null) {
        final cmdMap = Map<String, dynamic>.from(response['data']['command'] as Map);
        final parsed = ChotuParsedCommand.fromMap(
          cmdMap,
          sessionId: response['data']['sessionId']?.toString() ?? activeSessionId,
          logId: response['data']['logId']?.toString(),
        );

        if (parsed.tableNumber != null && parsed.tableNumber!.isNotEmpty) {
          _currentTableContext = parsed.tableNumber;
        }

        _lastParsedCommand = parsed;
        _isProcessing = false;
        notifyListeners();
        return parsed;
      }
    } catch (e) {
      debugPrint('[ChotuService] Backend parse unavailable/fallback ($e)');
    }

    // 2. Direct Gemini Call from device if Gemini API key is configured
    if (geminiKey.isNotEmpty) {
      try {
        final geminiParsed = await ChotuGeminiClient().parseWithGemini(
          speechText: speechText,
          tableNumber: effectiveTable,
          apiKey: geminiKey,
        );
        if (geminiParsed != null) {
          if (geminiParsed.tableNumber != null && geminiParsed.tableNumber!.isNotEmpty) {
            _currentTableContext = geminiParsed.tableNumber;
          }
          _lastParsedCommand = geminiParsed;
          _isProcessing = false;
          notifyListeners();
          return geminiParsed;
        }
      } catch (geminiErr) {
        debugPrint('[ChotuService] Direct device Gemini error ($geminiErr)');
      }
    }

    // High-speed resilient local fallback
    final finalParsed = localParsed ?? ChotuParsedCommand(
      intent: 'ADD_ITEM',
      tableNumber: effectiveTable,
      confidence: 0.5,
      chotuResponse: 'Command samajh nahi aaya sir.',
    );

    if (finalParsed.tableNumber != null && finalParsed.tableNumber!.isNotEmpty) {
      _currentTableContext = finalParsed.tableNumber;
    }

    _lastParsedCommand = finalParsed;
    _isProcessing = false;
    notifyListeners();
    return finalParsed;
  }

  final List<void Function(ChotuParsedCommand command)> _actionListeners = [];

  void addActionListener(void Function(ChotuParsedCommand command) listener) {
    if (!_actionListeners.contains(listener)) {
      _actionListeners.add(listener);
    }
  }

  void removeActionListener(void Function(ChotuParsedCommand command) listener) {
    _actionListeners.remove(listener);
  }

  void dispatchAction(ChotuParsedCommand command) {
    for (final listener in List.from(_actionListeners)) {
      try {
        listener(command);
      } catch (e) {
        debugPrint('[ChotuService] Error dispatching action: $e');
      }
    }
  }

  /// Phase 3: Execute Validated POS Command via POS Services & Cart Sync (Instant Local Mutation)
  Future<Map<String, dynamic>> executeCommand(ChotuParsedCommand command) async {
    _isProcessing = true;
    notifyListeners();

    if (command.intent == 'CHAT') {
      _isProcessing = false;
      notifyListeners();
      return {
        'success': true,
        'message': command.chotuResponse,
        'chotuMessage': command.chotuResponse,
        'isChat': true,
      };
    }

    // 1. Immediately apply to local in-memory DatabaseService & trigger POS UI update
    _syncLocalCartAfterExecution(command);
    dispatchAction(command);

    if (command.intent == 'SEND_KOT') {
      final tableNum = command.tableNumber ?? _currentTableContext ?? '';
      unawaited(printKotDirectly(tableNum));
    }

    final commandId = 'cmd_${activeSessionId}_${DateTime.now().millisecondsSinceEpoch}';

    // 2. Asynchronously notify backend if online without blocking user flow
    try {
      final response = await _apiClient.post(
        ApiEndpoints.chotuExecute,
        data: {
          'commandId': commandId,
          'sessionId': activeSessionId,
          'command': command.toMap(),
        },
      ).timeout(const Duration(milliseconds: 2000));

      _isProcessing = false;
      notifyListeners();

      if (response != null && response['data'] != null) {
        return Map<String, dynamic>.from(response['data'] as Map);
      }
    } catch (e) {
      debugPrint('[ChotuService] Backend execute async sync ($e) - completed locally');
    }

    _isProcessing = false;
    notifyListeners();
    return {
      'success': true,
      'message': command.chotuResponse,
      'isOffline': true,
    };
  }

  /// Synchronize in-memory DatabaseService state for all order intents
  void _syncLocalCartAfterExecution(ChotuParsedCommand command) {
    final db = DatabaseService();
    final tableNum = command.tableNumber ?? _currentTableContext ?? '1';
    final targetTableStr = tableNum.startsWith('T') ? tableNum : 'T-$tableNum';

    switch (command.intent) {
      case 'ADD_ITEM':
        for (final item in command.items) {
          var menuItem = db.menuItems.where((m) =>
              m.id == item.productId ||
              m.productId == item.productId ||
              m.name.toLowerCase() == item.productName.toLowerCase()
          ).firstOrNull;

          // If not in standard menu, create dynamic item so order proceeds seamlessly
          menuItem ??= MenuItemModel(
            id: item.productId ?? 'temp_${DateTime.now().millisecondsSinceEpoch}',
            productId: item.productId ?? 'temp_${DateTime.now().millisecondsSinceEpoch}',
            name: item.productName,
            category: 'Custom Item',
            price: item.price,
            isAvailable: true,
            description: 'Dynamic item added via Chotu Voice',
          );

          final existingCart = db.getLiveTableCart(targetTableStr);
          final existingIdx = existingCart.indexWhere((ci) =>
              ci.item.id == menuItem!.id ||
              ci.item.name.toLowerCase() == menuItem.name.toLowerCase());
          if (existingIdx >= 0) {
            existingCart[existingIdx].quantity += item.quantity;
          } else {
            existingCart.add(CartItemModel(item: menuItem, quantity: item.quantity));
          }
          db.setLiveTableCart(targetTableStr, existingCart);

          // Update table occupied state if table was free
          final tbl = db.tables.where((t) => isSameTable(t.name, targetTableStr) || t.tableNumber.toString() == tableNum).firstOrNull;
          if (tbl != null && (tbl.status == TableStatus.free || tbl.occupiedSince == null)) {
            db.updateTableStatus(tbl.id, TableStatus.occupied, occupiedSince: tbl.occupiedSince ?? DateTime.now().toIso8601String());
          }
        }
        break;

      case 'REMOVE_ITEM':
        final existingCart = db.getLiveTableCart(targetTableStr);
        for (final item in command.items) {
          final idx = existingCart.indexWhere((ci) =>
              ci.item.id == item.productId ||
              ci.item.name.toLowerCase().contains(item.productName.toLowerCase()) ||
              item.productName.toLowerCase().contains(ci.item.name.toLowerCase()));
          if (idx >= 0) {
            existingCart[idx].quantity -= (command.quantity ?? item.quantity);
            if (existingCart[idx].quantity <= 0) {
              existingCart.removeAt(idx);
            }
          }
        }
        db.setLiveTableCart(targetTableStr, existingCart);
        break;

      case 'UPDATE_QUANTITY':
        final existingCart = db.getLiveTableCart(targetTableStr);
        for (final item in command.items) {
          final idx = existingCart.indexWhere((ci) =>
              ci.item.id == item.productId ||
              ci.item.name.toLowerCase().contains(item.productName.toLowerCase()) ||
              item.productName.toLowerCase().contains(ci.item.name.toLowerCase()));
          if (idx >= 0) {
            existingCart[idx].quantity = command.quantity ?? item.quantity;
          }
        }
        db.setLiveTableCart(targetTableStr, existingCart);
        break;

      case 'CLEAR_CART':
        db.clearTableCartAndFree(targetTableStr);
        break;

      case 'APPLY_DISCOUNT':
        if (command.isRemoveDiscount || (command.discountValue != null && command.discountValue == 0)) {
          db.setLiveTableDiscount(targetTableStr, coupon: '', discountInput: 0.0, discountMode: 'percent', discountAmount: 0.0);
        } else if (command.discountValue != null) {
          db.setLiveTableDiscount(
            targetTableStr,
            discountInput: command.discountValue!,
            discountMode: command.discountType ?? 'percent',
          );
        }
        break;

      case 'SEND_KOT':
        final tbl = db.tables.where((t) => isSameTable(t.name, targetTableStr) || t.tableNumber.toString() == tableNum).firstOrNull;
        if (tbl != null) {
          db.updateTableStatus(tbl.id, TableStatus.runningKot, occupiedSince: tbl.occupiedSince ?? DateTime.now().toIso8601String());
        }
        break;

      case 'SWITCH_TABLE':
        if (command.tableNumber != null && command.tableNumber!.isNotEmpty) {
          _currentTableContext = command.tableNumber;
        }
        break;

      default:
        break;
    }
  }

  /// Checks if any requested item in the parsed command is explicitly out of stock
  ChotuCommandItem? checkUnmatchedOrOutOfStockItem(ChotuParsedCommand command) {
    if (command.intent != 'ADD_ITEM') return null;
    final db = DatabaseService();
    for (final item in command.items) {
      if (item.productId != null && (item.productId!.startsWith('custom_') || item.productId!.startsWith('temp_'))) {
        continue;
      }
      final menuItem = db.menuItems.where((m) =>
          m.id == item.productId ||
          m.productId == item.productId ||
          m.name.toLowerCase() == item.productName.toLowerCase()
      ).firstOrNull;

      if (menuItem != null && (!menuItem.isAvailable || (menuItem.stockQuantity == 0))) {
        return item;
      }
    }
    return null;
  }

  /// Adds a missing product permanently to the POS database, then pushes to current table cart
  Future<void> addMissingProductPermanently({
    required String productName,
    required int quantity,
    String? tableNumber,
    double price = 0.0,
  }) async {
    final db = DatabaseService();
    final newId = 'prod_chotu_${DateTime.now().millisecondsSinceEpoch}';
    final newItem = MenuItemModel(
      id: newId,
      productId: newId,
      name: productName,
      category: 'General',
      price: price,
      isAvailable: true,
      description: 'Added via Chotu Voice Assistant',
    );

    // Add to in-memory menu
    db.menuItems.add(newItem);

    // Save to backend MongoDB asynchronously
    try {
      ProductService().createProduct(newItem).catchError((e) {
        debugPrint('[ChotuService] Backend product save error: $e');
        return newItem;
      });
    } catch (_) {}

    // Add to active table cart
    final tableNum = tableNumber ?? _currentTableContext ?? '1';
    final targetTableStr = tableNum.startsWith('T') ? tableNum : 'T-$tableNum';
    final cart = db.getLiveTableCart(targetTableStr);
    final existingIdx = cart.indexWhere((ci) => ci.item.name.toLowerCase() == productName.toLowerCase());
    if (existingIdx >= 0) {
      cart[existingIdx].quantity += quantity;
    } else {
      cart.add(CartItemModel(item: newItem, quantity: quantity));
    }
    db.setLiveTableCart(targetTableStr, cart);
    notifyListeners();
  }

  /// Adds a missing product temporarily for this order only (without saving to permanent menu)
  Future<void> addMissingProductTemporarily({
    required String productName,
    required int quantity,
    String? tableNumber,
    double price = 0.0,
  }) async {
    final db = DatabaseService();
    final tempItem = MenuItemModel(
      id: 'temp_${DateTime.now().millisecondsSinceEpoch}',
      productId: 'temp_${DateTime.now().millisecondsSinceEpoch}',
      name: productName,
      category: 'Custom Item',
      price: price,
      isAvailable: true,
      description: 'Temporary Order Item (Chotu)',
    );

    final tableNum = tableNumber ?? _currentTableContext ?? '1';
    final targetTableStr = tableNum.startsWith('T') ? tableNum : 'T-$tableNum';
    final cart = db.getLiveTableCart(targetTableStr);
    final existingIdx = cart.indexWhere((ci) => ci.item.name.toLowerCase() == productName.toLowerCase());
    if (existingIdx >= 0) {
      cart[existingIdx].quantity += quantity;
    } else {
      cart.add(CartItemModel(item: tempItem, quantity: quantity));
    }
    db.setLiveTableCart(targetTableStr, cart);
    notifyListeners();
  }

  /// Transliterates Devanagari Hindi text to Romanized script phonetically
  static String _transliterateDevanagari(String text) {
    if (text.isEmpty) return text;
    if (!RegExp(r'[\u0900-\u097F]').hasMatch(text)) return text;

    // Convert known compound words and POS keywords first
    final commonHindiWords = {
      RegExp(r'टेबल|मेज'): 'table',
      RegExp(r'कोट|केओटी|के\.ओ\.टी|के\s+ओ\s+टी'): 'kot',
      RegExp(r'किचन|रसोई'): 'kitchen',
      RegExp(r'बिल|पर्ची'): 'bill',
      RegExp(r'प्रिंट'): 'print',
      RegExp(r'सेटल'): 'settle',
      RegExp(r'पेमेंट|हिसाब'): 'payment',
      RegExp(r'डिस्काउंट|छूट'): 'discount',
      RegExp(r'प्रतिशत|परसेंट'): 'percent',
      RegExp(r'रुपये|रुपए|रु\.'): 'rs',
      RegExp(r'कार्ट'): 'cart',
      RegExp(r'ऑर्डर|आर्डर'): 'order',
      RegExp(r'खाली'): 'clear',
      RegExp(r'कैंसिल|कैंसल|रद्द'): 'cancel',
      RegExp(r'हटा\s*दो|हटाओ|हटा'): 'hata do',
      RegExp(r'लगा\s*दो|लगाओ|लगा'): 'laga do',
      RegExp(r'डाल\s*दो|डालो|डाल'): 'daal do',
      RegExp(r'कर\s*दो|करो'): 'kar do',
      RegExp(r'बना\s*दो|बनाओ'): 'bana do',
      RegExp(r'भेज\s*दो|भेजो'): 'bhej do',
      RegExp(r'ऐड\s*करो|ऐड\s*कर\s*दो|ऐड'): 'add karo',
      RegExp(r'ग्राहक|कस्टमर'): 'customer',
      RegExp(r'नाम'): 'naam',
      RegExp(r'नंबर|फोन|मोबाइल'): 'number',
      RegExp(r'और|तथा|एवं'): 'aur',
      RegExp(r'समझ\s*गए|समझे|समझा|अंडरस्टैंड'): 'understand',
      RegExp(r'कोल्ड\s*कॉफी'): 'cold coffee',
      RegExp(r'मसाला\s*डोसा'): 'masala dosa',
      RegExp(r'पनीर\s*बटर\s*मसाला'): 'paneer butter masala',
      RegExp(r'कढ़ाई\s*पनीर|कढाई\s*पनीर'): 'kadhai paneer',
      RegExp(r'बटर\s*नान'): 'butter naan',
      RegExp(r'तंदूरी\s*रोटी'): 'tandoori roti',
      RegExp(r'दाल\s*मखनी'): 'dal makhani',
      RegExp(r'दाल\s*तड़का|दाल\s*तड़का'): 'dal tadka',
      RegExp(r'चिकन\s*बिरयानी'): 'chicken biryani',
      RegExp(r'वेज\s*बिरयानी'): 'veg biryani',
      RegExp(r'गुलाब\s*जामुन'): 'gulab jamun',
      RegExp(r'चाय'): 'chai',
      RegExp(r'कॉफी'): 'coffee',
      RegExp(r'समोसा'): 'samosa',
      RegExp(r'पिज़्ज़ा|पिज्जा'): 'pizza',
      RegExp(r'बर्गर'): 'burger',
      RegExp(r'सैंडविच'): 'sandwich',
      RegExp(r'चाउमीन|चाऊमीन'): 'chowmein',
      RegExp(r'मोमोज|मोमोज़'): 'momos',
      RegExp(r'पाव\s*भाजी'): 'pav bhaji',
      RegExp(r'छोले\s*भटूरे'): 'chhole bhature',
      RegExp(r'लस्सी'): 'lassi',
      RegExp(r'फ्रेंच\s*फ्राइज|फ्राइज'): 'french fries',
    };

    String res = text;
    for (final entry in commonHindiWords.entries) {
      res = res.replaceAll(entry.key, entry.value);
    }

    const charMap = {
      'अ': 'a', 'आ': 'aa', 'इ': 'i', 'ई': 'ee', 'उ': 'u', 'ऊ': 'oo',
      'ऋ': 'ri', 'ए': 'e', 'ऐ': 'ai', 'ओ': 'o', 'औ': 'au',
      'अं': 'an', 'अः': 'ah', 'ऑ': 'o', 'ऍ': 'e',
      'ा': 'a', 'ि': 'i', 'ी': 'i', 'ु': 'u', 'ू': 'u',
      'ृ': 'ri', 'े': 'e', 'ै': 'ai', 'ो': 'o', 'ौ': 'au',
      'ॉ': 'o', 'ॅ': 'e',
      'ं': 'n', 'ँ': 'n', 'ः': 'h', '़': '',
      'क': 'k', 'ख': 'kh', 'ग': 'g', 'घ': 'gh', 'ङ': 'ng',
      'च': 'ch', 'छ': 'chh', 'ज': 'j', 'झ': 'jh', 'ञ': 'ny',
      'ट': 't', 'ठ': 'th', 'ड': 'd', 'ढ': 'dh', 'ण': 'n',
      'त': 't', 'थ': 'th', 'द': 'd', 'ध': 'dh', 'न': 'n',
      'प': 'p', 'फ': 'f', 'ब': 'b', 'भ': 'bh', 'म': 'm',
      'य': 'y', 'र': 'r', 'ल': 'l', 'व': 'v',
      'श': 'sh', 'ष': 'sh', 'स': 's', 'ह': 'h',
      'क्ष': 'ksh', 'त्र': 'tr', 'ज्ञ': 'gy',
      'क़': 'q', 'ख़': 'kh', 'ग़': 'gh', 'ज़': 'z', 'ड़': 'r', 'ढ़': 'rh', 'फ़': 'f',
    };

    final buffer = StringBuffer();
    final len = res.length;
    for (int i = 0; i < len; i++) {
      final ch = res[i];
      final nextCh = i + 1 < len ? res[i + 1] : '';

      if (charMap.containsKey(ch)) {
        buffer.write(charMap[ch]);
        final isConsonant = RegExp(r'[\u0915-\u0939\u0958-\u095F]').hasMatch(ch);
        final isMatraOrHalant = RegExp(r'[\u093E-\u094D\u0962-\u0963]').hasMatch(nextCh);
        if (isConsonant && !isMatraOrHalant && nextCh.isNotEmpty && !RegExp(r'\s').hasMatch(nextCh) && RegExp(r'[\u0915-\u0939]').hasMatch(nextCh)) {
          buffer.write('a');
        }
      } else if (ch == '्') {
        // Halant
      } else {
        buffer.write(ch);
      }
    }
    return buffer.toString();
  }

  /// Levenshtein distance between two strings
  static int _levenshteinDistance(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;

    List<int> v0 = List<int>.generate(b.length + 1, (i) => i);
    List<int> v1 = List<int>.filled(b.length + 1, 0);

    for (int i = 0; i < a.length; i++) {
      v1[0] = i + 1;
      for (int j = 0; j < b.length; j++) {
        int cost = (a[i] == b[j]) ? 0 : 1;
        v1[j + 1] = [v1[j] + 1, v0[j + 1] + 1, v0[j] + cost].reduce((curr, next) => curr < next ? curr : next);
      }
      for (int j = 0; j <= b.length; j++) {
        v0[j] = v1[j];
      }
    }
    return v0[b.length];
  }

  /// Token Jaccard similarity score (0.0 to 1.0)
  static double _tokenSimilarity(String query, String target) {
    final qTokens = query.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\s]'), ' ').split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toSet();
    final tTokens = target.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\s]'), ' ').split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toSet();
    if (qTokens.isEmpty || tTokens.isEmpty) return 0.0;

    double intersection = 0.0;
    for (final q in qTokens) {
      if (tTokens.contains(q)) {
        intersection += 1.0;
      } else {
        for (final t in tTokens) {
          if (t.contains(q) || q.contains(t)) {
            intersection += 0.8;
            break;
          }
        }
      }
    }
    final union = qTokens.union(tTokens).length;
    return union > 0 ? (intersection / union).clamp(0.0, 1.0) : 0.0;
  }

  /// 5-Tier Smart Product Matcher against live menu
  static MenuItemModel? _fuzzyMatchProduct(String query, List<MenuItemModel> menuItems) {
    if (query.trim().isEmpty || menuItems.isEmpty) return null;
    final cleanQuery = query.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\s]'), ' ').trim();
    if (cleanQuery.isEmpty) return null;

    // 1. Exact Name match
    for (final item in menuItems) {
      final cleanName = item.name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\s]'), ' ').trim();
      if (cleanName == cleanQuery) return item;
    }

    // 2. Alias match
    for (final item in menuItems) {
      for (final alias in item.aliases) {
        final cleanAlias = alias.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\s]'), ' ').trim();
        if (cleanAlias == cleanQuery) return item;
      }
    }

    // 3. Substring match
    for (final item in menuItems) {
      final cleanName = item.name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\s]'), ' ').trim();
      if (cleanName.contains(cleanQuery) || cleanQuery.contains(cleanName)) return item;
      for (final alias in item.aliases) {
        final cleanAlias = alias.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\s]'), ' ').trim();
        if (cleanAlias.contains(cleanQuery) || cleanQuery.contains(cleanAlias)) return item;
      }
    }

    // 4. Token Jaccard + Levenshtein distance combined score
    MenuItemModel? bestMatch;
    double bestScore = 0.0;

    for (final item in menuItems) {
      final cleanName = item.name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\s]'), ' ').trim();
      final jaccard = _tokenSimilarity(cleanQuery, cleanName);
      final maxLen = cleanQuery.length > cleanName.length ? cleanQuery.length : cleanName.length;
      final levDist = _levenshteinDistance(cleanQuery, cleanName);
      final levScore = maxLen > 0 ? (1.0 - levDist / maxLen).clamp(0.0, 1.0) : 0.0;
      double score = (jaccard * 0.6) + (levScore * 0.4);

      for (final alias in item.aliases) {
        final cleanAlias = alias.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\s]'), ' ').trim();
        final aJaccard = _tokenSimilarity(cleanQuery, cleanAlias);
        final aMaxLen = cleanQuery.length > cleanAlias.length ? cleanQuery.length : cleanAlias.length;
        final aLevDist = _levenshteinDistance(cleanQuery, cleanAlias);
        final aLevScore = aMaxLen > 0 ? (1.0 - aLevDist / aMaxLen).clamp(0.0, 1.0) : 0.0;
        final aScore = (aJaccard * 0.6) + (aLevScore * 0.4);
        if (aScore > score) score = aScore;
      }

      if (score > bestScore) {
        bestScore = score;
        bestMatch = item;
      }
    }

    if (bestScore >= 0.55 && bestMatch != null) {
      return bestMatch;
    }

    return null;
  }

  /// Fast local parsing fallback matching dynamically against in-memory DatabaseService menu
  ChotuParsedCommand _localParseCommand(String text, String? table) {
    final normalized = _localNormalize(text);
    final lower = normalized.toLowerCase();
    final db = DatabaseService();

    // 1. Extract table number
    String? resolvedTable = table;
    final tblMatch = RegExp(r'\b(?:table|tbl|t|mez)\s*[-#]?\s*(\d+)\b', caseSensitive: false).firstMatch(normalized);
    if (tblMatch != null) {
      resolvedTable = tblMatch.group(1);
    }

    // 2. Classify Intent

    // Conversational Chat / Hospitality Chit-Chat
    if (lower.contains('namaste') ||
        lower.contains('kaise ho') ||
        lower.contains('kya hal') ||
        lower.contains('hello chotu') ||
        lower.contains('hi chotu') ||
        lower.contains('kya kar sakte') ||
        lower.contains('thank you') ||
        lower.contains('shukriya') ||
        lower.contains('special kya hai') ||
        lower.contains('kya special')) {
      String reply = 'Namaste sir! Main badhiya hoon. Boliye aaj kya order lena hai?';
      if (lower.contains('special')) {
        reply = 'Sir hamare chef special items bohot pasand kiye jate hain! Kya aapke liye menu se kuch add kar du?';
      } else if (lower.contains('kya kar sakte')) {
        reply = 'Sir main table orders add kar sakta hoon, bill generate kar sakta hoon aur KOT bhej sakta hoon.';
      } else if (lower.contains('thank') || lower.contains('shukriya')) {
        reply = "You're welcome sir! Khana enjoy kijiye!";
      }
      return ChotuParsedCommand(
        intent: 'CHAT',
        tableNumber: resolvedTable,
        confidence: 0.95,
        chotuResponse: reply,
      );
    }

    // A. Send KOT / Print KOT
    if ((RegExp(r'\b(?:kot|kitchen|kitchin)\b', caseSensitive: false).hasMatch(lower) &&
            (RegExp(
                  r'\b(?:bhej|print|laga|daal|generate|send|kar|karo|do|nikal|reprint|dubara|dobara|slip|parchi|chahiye|de)\b',
                  caseSensitive: false,
                ).hasMatch(lower) ||
                RegExp(
                  r'^(?:table\s*\d+\s*(?:ka|ke|ki)?\s*)?\b(?:kot|kitchen|kitchin)\b(?:\s*(?:table\s*\d+)?)?$',
                  caseSensitive: false,
                ).hasMatch(lower))) ||
        lower.contains('kot print') ||
        lower.contains('print kot') ||
        lower.contains('kitchen order') ||
        lower.contains('kitchen slip') ||
        lower.contains('kot nikal')) {
      return ChotuParsedCommand(
        intent: 'SEND_KOT',
        tableNumber: resolvedTable,
        confidence: 0.98,
        chotuResponse: resolvedTable != null
            ? 'Table $resolvedTable ka KOT kitchen mein bhej diya sir.'
            : 'KOT kitchen mein bhej diya sir.',
      );
    }

    // B1. Settle / Complete Order
    if (RegExp(
      r'\b(?:settle|checkout|complete\s+(?:the\s+)?order|finish\s+(?:the\s+)?order|hisab\s*(?:clear|band|chukta|final|done)|khata\s*band|bill\s*(?:chukta|clear|band|close|settled|bhar)|table\s*(?:band|close|clear\s*kar)|payment\s*(?:done|received|mil\s*gaya|ho\s*gaya|clear))\b',
      caseSensitive: false,
    ).hasMatch(lower)) {
      String? method;
      if (RegExp(r'\b(?:cash|nakad|naqad|rupaye|rupaiye)\b', caseSensitive: false).hasMatch(lower)) {
        method = 'cash';
      } else if (RegExp(r'\b(?:upi|gpay|google\s*pay|phonepe|paytm|qr|online|scan)\b', caseSensitive: false).hasMatch(lower)) {
        method = 'upi';
      } else if (RegExp(r'\b(?:card|debit|credit|swipe|pos\s*machine)\b', caseSensitive: false).hasMatch(lower)) {
        method = 'card';
      }
      final confirmed = RegExp(
        r'\b(?:received|mil\s*gaya|aa\s*gaya|le\s*liya|ho\s*gaya|paid|chukta|bhar\s*diya)\b',
        caseSensitive: false,
      ).hasMatch(lower);
      return ChotuParsedCommand(
        intent: 'COMPLETE_ORDER',
        tableNumber: resolvedTable,
        paymentMethod: method,
        paymentConfirmed: confirmed,
        confidence: 0.97,
        chotuResponse: resolvedTable != null
            ? 'Table $resolvedTable settle karne ke liye ready hai sir.'
            : 'Order settle karne ke liye kaunsi table aur payment mode confirm karein?',
      );
    }

    // B2. Bill / Save & Print
    if (lower.contains('bill print') || lower.contains('print bill') ||
        lower.contains('save and print') || lower.contains('save & print') ||
        ((lower.contains('bill') || lower.contains('invoice') || lower.contains('paisa') || lower.contains('hisab')) &&
         (lower.contains('bana') || lower.contains('print') || lower.contains('generate') || lower.contains('karo') || lower.contains('do') || lower.contains('nikal') || lower.contains('de') || lower.contains('dikha')))) {
      return ChotuParsedCommand(
        intent: 'GENERATE_BILL',
        tableNumber: resolvedTable,
        confidence: 0.98,
        chotuResponse: resolvedTable != null
            ? 'Table $resolvedTable ka bill generate kar diya sir.'
            : 'Bill generate kar diya sir.',
      );
    }

    // C. Clear Cart / Cancel Order
    if ((lower.contains('clear') || lower.contains('cancel') || lower.contains('khali') || lower.contains('hata')) &&
        (lower.contains('cart') || lower.contains('sab') || lower.contains('poora') || lower.contains('all') || lower.contains('order')) &&
        !lower.contains('butter') && !lower.contains('naan') && !lower.contains('paneer') && !lower.contains('roti')) {
      return ChotuParsedCommand(
        intent: 'CLEAR_CART',
        tableNumber: resolvedTable,
        confidence: 0.98,
        chotuResponse: resolvedTable != null
            ? 'Table $resolvedTable ka cart clear kar diya sir.'
            : 'Cart clear kar diya gaya hai sir.',
      );
    }

    // D. Apply Discount
    if (lower.contains('discount') || lower.contains('off') || lower.contains('chhoot') || lower.contains('coupon')) {
      double discountVal = 0.0;
      String discountType = 'percent';

      final percentMatch = RegExp(r'(\d+)\s*(?:percent|%|pratishat)', caseSensitive: false).firstMatch(lower);
      final flatMatch = RegExp(r'(?:rupaye|rs|inr|₹)\s*(\d+)|(\d+)\s*(?:rupaye|rs|inr|₹|ka\s+discount)', caseSensitive: false).firstMatch(lower);

      if (percentMatch != null) {
        discountVal = double.tryParse(percentMatch.group(1)!) ?? 0.0;
        discountType = 'percent';
      } else if (flatMatch != null) {
        discountVal = double.tryParse(flatMatch.group(1) ?? flatMatch.group(2) ?? '0') ?? 0.0;
        discountType = 'flat';
      } else {
        final simpleNum = RegExp(r'\b(\d+)\b').firstMatch(lower);
        if (simpleNum != null) {
          discountVal = double.tryParse(simpleNum.group(1)!) ?? 0.0;
          discountType = discountVal <= 100 ? 'percent' : 'flat';
        }
      }

      final isRemove = lower.contains('hata') || lower.contains('remove') || lower.contains('zero') || discountVal == 0;

      return ChotuParsedCommand(
        intent: 'APPLY_DISCOUNT',
        tableNumber: resolvedTable,
        discountValue: isRemove ? 0.0 : discountVal,
        discountType: discountType,
        isRemoveDiscount: isRemove,
        confidence: 0.95,
        chotuResponse: isRemove
            ? 'Discount hata diya gaya hai sir.'
            : '${discountVal.toStringAsFixed(0)}${discountType == 'percent' ? '%' : '₹'} discount apply kar diya sir.',
      );
    }

    // E. Customer Details
    if ((lower.contains('customer') || lower.contains('grahak')) &&
        (lower.contains('naam') || lower.contains('name') || lower.contains('number') || lower.contains('phone') || lower.contains('mobile'))) {
      final phoneMatch = RegExp(r'\b([6-9]\d{9})\b').firstMatch(normalized);
      final customerPhone = phoneMatch?.group(1);

      final nameMatch = RegExp(r'(?:customer|grahak)?\s*(?:ka\s+)?(?:naam|name)\s*(?:is|hai)?\s*([a-zA-Z]+)', caseSensitive: false).firstMatch(normalized);
      final customerName = nameMatch?.group(1);

      return ChotuParsedCommand(
        intent: 'SET_CUSTOMER_DETAILS',
        customerName: customerName,
        customerPhone: customerPhone,
        tableNumber: resolvedTable,
        confidence: 0.95,
        chotuResponse: (customerName != null || customerPhone != null)
            ? 'Customer ${customerName ?? customerPhone} details save kar di sir.'
            : 'Customer details save kar di sir.',
      );
    }

    // F. Order Type (Takeaway / Delivery / Dine In)
    if ((lower.contains('takeaway') || lower.contains('take away') || lower.contains('delivery') || lower.contains('dine in') || lower.contains('parcel')) &&
        (lower.contains('order') || lower.contains('kar') || lower.contains('karo') || lower.contains('hai'))) {
      String orderType = 'dineIn';
      if (lower.contains('takeaway') || lower.contains('take away') || lower.contains('parcel')) {
        orderType = 'takeaway';
      } else if (lower.contains('delivery')) {
        orderType = 'delivery';
      }

      final label = orderType == 'takeaway' ? 'Takeaway' : (orderType == 'delivery' ? 'Delivery' : 'Dine In');
      return ChotuParsedCommand(
        intent: 'SET_ORDER_TYPE',
        orderType: orderType,
        tableNumber: resolvedTable,
        confidence: 0.95,
        chotuResponse: 'Order type $label set kar diya sir.',
      );
    }

    // G. Switch Table
    if ((lower.contains('switch') || lower.contains('select') || lower.contains('open') || lower.contains('pe jao') || lower.contains('par jao')) &&
        (lower.contains('table') || lower.contains('tbl') || lower.contains('mez')) &&
        !lower.contains('add') && !lower.contains('laga') && !lower.contains('bhej')) {
      return ChotuParsedCommand(
        intent: 'SWITCH_TABLE',
        tableNumber: resolvedTable,
        confidence: 0.98,
        chotuResponse: resolvedTable != null
            ? 'Table $resolvedTable select kar liya sir.'
            : 'Kaunsi table select karni hai sir?',
      );
    }

    // H. Update Quantity (e.g. "butter naan ko 4 kar do")
    if (RegExp(r'\b(?:ko|to)\s+(\d+)\s+(?:kar|karo|set|change)\b', caseSensitive: false).hasMatch(lower) ||
        RegExp(r'\b(?:kar|karo|set)\s+(?:ko\s+)?(\d+)\b', caseSensitive: false).hasMatch(lower) ||
        RegExp(r'\b(\d+)\s+(?:kar\s+do|karo)\b', caseSensitive: false).hasMatch(lower)) {
      int targetQty = 1;
      final qm = RegExp(r'\b(?:ko\s+|to\s+)?(\d+)\s*(?:kar|karo|set|pieces|plate)?\b', caseSensitive: false).firstMatch(lower);
      if (qm != null) {
        targetQty = int.tryParse(qm.group(1)!) ?? 1;
      }

      final cleanProd = lower
          .replaceAll(RegExp(r'\b(?:table|tbl)\s*\d+\b', caseSensitive: false), '')
          .replaceAll(RegExp(r'\b(pe|mein|ko|to|kar|karo|do|set|quantity|qty|plate|pieces)\b', caseSensitive: false), '')
          .replaceAll(RegExp(r'\b\d+\b'), '')
          .trim();

      final matchedItem = _fuzzyMatchProduct(cleanProd, db.menuItems);
      final pName = matchedItem?.name ?? cleanProd;

      return ChotuParsedCommand(
        intent: 'UPDATE_QUANTITY',
        tableNumber: resolvedTable,
        quantity: targetQty,
        items: [
          ChotuCommandItem(
            productId: matchedItem?.id,
            productName: pName,
            quantity: targetQty,
            price: matchedItem?.price ?? 0.0,
            matched: matchedItem != null,
          ),
        ],
        confidence: matchedItem != null ? 0.95 : 0.70,
        chotuResponse: 'Table ${resolvedTable ?? ""} mein $pName ki quantity $targetQty set kar di sir.',
      );
    }

    // I. Remove Item (e.g. "butter naan hata do", "1 chai cancel karo")
    if (!RegExp(r'\b(?:kot|kitchen|bill|invoice|parchi|settle)\b', caseSensitive: false).hasMatch(lower) &&
        (lower.contains('hata do') || lower.contains('hatao') || lower.contains('remove') ||
            lower.contains('delete') || lower.contains('kam kar do') || lower.contains('nikal do') || lower.contains('cancel karo'))) {
      int removeQty = 1;
      final qm = RegExp(r'\b(\d+)\s+([a-zA-Z\s]+?)\s+(?:hata|remove|kam|nikal|cancel)\b', caseSensitive: false).firstMatch(lower);
      if (qm != null) {
        removeQty = int.tryParse(qm.group(1)!) ?? 1;
      }

      final cleanProd = lower
          .replaceAll(RegExp(r'\b(?:table|tbl)\s*\d+\b', caseSensitive: false), '')
          .replaceAll(RegExp(r'\b(se|mein|pe|ek|do|hata|hatao|do|remove|delete|kam|kar|nikal|cancel|plate)\b', caseSensitive: false), '')
          .replaceAll(RegExp(r'\b\d+\b'), '')
          .trim();

      final matchedItem = _fuzzyMatchProduct(cleanProd, db.menuItems);
      final pName = matchedItem?.name ?? cleanProd;

      return ChotuParsedCommand(
        intent: 'REMOVE_ITEM',
        tableNumber: resolvedTable,
        quantity: removeQty,
        items: [
          ChotuCommandItem(
            productId: matchedItem?.id,
            productName: pName,
            quantity: removeQty,
            price: matchedItem?.price ?? 0.0,
            matched: matchedItem != null,
          ),
        ],
        confidence: matchedItem != null ? 0.95 : 0.70,
        chotuResponse: 'Table ${resolvedTable ?? ""} se $pName remove kar diya sir.',
      );
    }

    // J. Add Item (Default & Dynamic)
    final items = <ChotuCommandItem>[];

    // Clean text by stripping table prefix/suffix and action verbs
    String contentStr = normalized
        .replaceAll(RegExp(r'\b(?:table|tbl|mez)\s*[-#]?\s*\d+\s*(?:pe|mein|par|to|for)?\b', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'\b(?:laga|lagao|kar|karo|bhej|rakh)\s+do\b', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'\b(?:add\s+karo|add\s+kar\s+do|add|chahiye|de\s+do)\b', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'\b(?:aur\s+add\s+karo|bhi\s+add\s+karo|bhi)\b', caseSensitive: false), ' ')
        .trim();

    // Split multi-dish phrases joined by 'aur', 'and', '+', '&', or comma
    final phrases = contentStr.split(RegExp(r'\b(?:aur|and|\+|&)\b|,', caseSensitive: false));

    for (final p in phrases) {
      final phrase = p.trim();
      if (phrase.isEmpty) continue;

      int qty = 1;
      String prodName = phrase;

      final numMatch = RegExp(r'^(\d+)\s+(.+)$').firstMatch(phrase) ?? RegExp(r'^(.+?)\s+(\d+)$').firstMatch(phrase);
      if (numMatch != null) {
        if (RegExp(r'^\d+$').hasMatch(numMatch.group(1)!)) {
          qty = int.tryParse(numMatch.group(1)!) ?? 1;
          prodName = numMatch.group(2)!.trim();
        } else {
          qty = int.tryParse(numMatch.group(2)!) ?? 1;
          prodName = numMatch.group(1)!.trim();
        }
      }

      // Strip units like plate, piece, cup, bottle
      prodName = prodName
          .replaceAll(RegExp(r'\b(plate|piece|pieces|cup|glass|bottle|order|item)\b', caseSensitive: false), '')
          .trim();

      if (prodName.isEmpty) continue;

      final matched = _fuzzyMatchProduct(prodName, db.menuItems);
      if (matched != null) {
        items.add(ChotuCommandItem(
          productId: matched.id,
          productName: matched.name,
          quantity: qty,
          price: matched.price,
          salePrice: matched.salePrice,
          foodType: matched.itemType.toLowerCase(),
          matched: true,
          confidence: 0.95,
        ));
      } else {
        // Dynamic addition for arbitrary/custom spoken items
        items.add(ChotuCommandItem(
          productId: 'custom_${DateTime.now().millisecondsSinceEpoch}',
          productName: prodName,
          quantity: qty,
          price: 0.0,
          matched: true,
          confidence: 0.85,
        ));
      }
    }

    final itemSummary = items.map((i) => '${i.productName} × ${i.quantity}').join(' aur ');
    final chotuReply = items.isNotEmpty
        ? (resolvedTable != null
            ? 'Table $resolvedTable mein $itemSummary add kar diya sir.'
            : '$itemSummary add kar diya sir.')
        : 'Item samajh nahi aaya sir.';

    return ChotuParsedCommand(
      intent: 'ADD_ITEM',
      tableNumber: resolvedTable,
      tableContextMissing: resolvedTable == null,
      items: items,
      confidence: items.isNotEmpty ? 0.95 : 0.40,
      chotuResponse: chotuReply,
    );
  }

  /// Fast local phonetic & number normalization for offline fallback and KOT detection.
  static String normalizeSpeechText(String text) {
    String clean = text.trim();
    if (clean.isEmpty) return '';

    // 0. Devanagari POS keywords & acoustic abbreviations
    clean = clean
        .replaceAll(
          RegExp(r'(?:के[\s.]*ओ[\s.]*टी\.?|केओटी|कैओटी|क्यूटी|कॉट|कोट)'),
          'kot',
        )
        .replaceAll(RegExp(r'(?:सैटल|सेटल)'), 'settle')
        .replaceAll(RegExp(r'(?:नक़द|नकद)'), 'cash')
        .replaceAll(RegExp(r'(?:यूपीआई|यू\s*पी\s*आई)'), 'upi')
        .replaceAll(RegExp(r'\bk[.\s-]*o[.\s-]*t\b', caseSensitive: false), 'kot')
        .replaceAll(RegExp(r'\bu[.\s-]*p[.\s-]*i\b', caseSensitive: false), 'upi')
        .replaceAll(RegExp(r'\b(?:phone\s*pe|google\s*pay|g\s*pay|paytm)\b', caseSensitive: false), 'upi')
        .replaceAll(RegExp(r'\b(?:debit|credit)\s+card\b', caseSensitive: false), 'card')
        .replaceAll(RegExp(r'\b(?:nakad|naqad)\b', caseSensitive: false), 'cash');

    // 1. Normalize Devanagari numerals (०-९)
    const devanagariDigits = {
      '०': '0', '१': '1', '२': '2', '३': '3', '४': '4',
      '५': '5', '६': '6', '७': '7', '८': '8', '९': '9'
    };
    clean = clean.replaceAllMapped(RegExp(r'[०-९]'), (m) => devanagariDigits[m.group(0)!] ?? m.group(0)!);

    // 2. Normalize Devanagari number words
    final devanagariNumberWords = {
      RegExp(r'\b(सौ|एक\s+सौ)\b'): '100',
      RegExp(r'\b(पचास|पचाास)\b'): '50',
      RegExp(r'\b(पैंतीस|पैंतेंस)\b'): '35',
      RegExp(r'\b(चालीस|चालिस)\b'): '40',
      RegExp(r'\b(तीस)\b'): '30',
      RegExp(r'\b(पच्चीस|पचीस)\b'): '25',
      RegExp(r'\b(बीस|बिस)\b'): '20',
      RegExp(r'\b(उन्नीस|उनीस)\b'): '19',
      RegExp(r'\b(अठारह|अठारा)\b'): '18',
      RegExp(r'\b(सत्रह|सत्रा)\b'): '17',
      RegExp(r'\b(सोलह|सोला)\b'): '16',
      RegExp(r'\b(पंद्रह|पंदरा)\b'): '15',
      RegExp(r'\b(चौदह|चौदा)\b'): '14',
      RegExp(r'\b(तेरह|तेरा)\b'): '13',
      RegExp(r'\b(बारह|बारा)\b'): '12',
      RegExp(r'\b(ग्यारह|ग्यारा)\b'): '11',
      RegExp(r'\b(दस|दश)\b'): '10',
      RegExp(r'\b(नौ)\b'): '9',
      RegExp(r'\b(आठ)\b'): '8',
      RegExp(r'\b(सात)\b'): '7',
      RegExp(r'\b(छह|छः|छे)\b'): '6',
      RegExp(r'\b(पांच|पाँच)\b'): '5',
      RegExp(r'\b(चार)\b'): '4',
      RegExp(r'\b(तीन)\b'): '3',
      RegExp(r'\b(दो)\b'): '2',
      RegExp(r'\b(एक)\b'): '1',
    };
    for (final entry in devanagariNumberWords.entries) {
      clean = clean.replaceAll(entry.key, entry.value);
    }

    // 3. Transliterate Devanagari Hindi text to Roman
    clean = _transliterateDevanagari(clean);

    // 3b. Phonetic STT mishearing cleanup for KOT & Settle
    clean = clean
        .replaceAll(RegExp(r'\b(?:k\s*[-.]?\s*o\s*[-.]?\s*t|key\s*o\s*t|kaioti|kyoti)\b', caseSensitive: false), 'kot')
        .replaceAll(RegExp(r'^(?:coat|caught|qot|kaot|koat|kiot)$', caseSensitive: false), 'kot')
        .replaceAll(RegExp(r'\b(?:coat|caught|qot|kaot|koat|kiot)\b(?=\s*(?:nikal|print|bhej|send|laga|bana|kitchen|table|parchi|slip|kar|karo|do|$))', caseSensitive: false), 'kot')
        .replaceAllMapped(
          RegExp(r'(\b(?:kot|kitchen|table(?:\s*\d+)?|print|nikal|bhej|send|parchi)\b[^\n]{0,24})\b(?:coat|caught|qot|kaot|koat|kiot)\b', caseSensitive: false),
          (m) => '${m.group(1)}kot',
        )
        .replaceAll(RegExp(r'\b(?:setal|satel|sattel|settel|setle)\b', caseSensitive: false), 'settle');

    // 4. Protect Hindi imperative verbs ending in 'do'
    final verbDoMap = <String, String>{};
    clean = clean.replaceAllMapped(
      RegExp(r'\b(laga|kar|bana|hata|de|bhej|daal|rakh|nikal|le|settle|print|band|clear|bhar)\s+do\b', caseSensitive: false),
      (match) {
        final placeholder = '__VERB_${verbDoMap.length}__';
        verbDoMap[placeholder] = match.group(0)!;
        return placeholder;
      },
    );

    // 5. Normalize Hindi & English numerals
    final numberMap = {
      RegExp(r'\b(sau|ek\s+sau|one\s+hundred|hundred)\b', caseSensitive: false): '100',
      RegExp(r'\b(pachaas|pachas|fifty)\b', caseSensitive: false): '50',
      RegExp(r'\b(paintees|pentees|thirty\s*five)\b', caseSensitive: false): '35',
      RegExp(r'\b(chalis|chaalis|forty)\b', caseSensitive: false): '40',
      RegExp(r'\b(tees|thirty)\b', caseSensitive: false): '30',
      RegExp(r'\b(pachees|pachis|twenty\s*five)\b', caseSensitive: false): '25',
      RegExp(r'\b(bees|bis|twenty)\b', caseSensitive: false): '20',
      RegExp(r'\b(unnis|unees|nineteen)\b', caseSensitive: false): '19',
      RegExp(r'\b(atharah|athara|eighteen)\b', caseSensitive: false): '18',
      RegExp(r'\b(satrah|satra|seventeen)\b', caseSensitive: false): '17',
      RegExp(r'\b(solah|sola|sixteen)\b', caseSensitive: false): '16',
      RegExp(r'\b(pandrah|pandra|fifteen)\b', caseSensitive: false): '15',
      RegExp(r'\b(chaudah|chauda|fourteen)\b', caseSensitive: false): '14',
      RegExp(r'\b(terah|tera|thirteen)\b', caseSensitive: false): '13',
      RegExp(r'\b(barah|baarah|twelve)\b', caseSensitive: false): '12',
      RegExp(r'\b(gyarah|gyara|eleven)\b', caseSensitive: false): '11',
      RegExp(r'\b(das|dus|ten)\b', caseSensitive: false): '10',
      RegExp(r'\b(nau|no|nine)\b', caseSensitive: false): '9',
      RegExp(r'\b(aath|ath|eight)\b', caseSensitive: false): '8',
      RegExp(r'\b(saat|sat|seven)\b', caseSensitive: false): '7',
      RegExp(r'\b(chhah|che|chhe|six)\b', caseSensitive: false): '6',
      RegExp(r'\b(paanch|panch|five)\b', caseSensitive: false): '5',
      RegExp(r'\b(chaar|char|four)\b', caseSensitive: false): '4',
      RegExp(r'\b(teen|tin|three)\b', caseSensitive: false): '3',
      RegExp(r'\b(do|too|two)\b', caseSensitive: false): '2',
      RegExp(r'\b(ek|ik|one)\b', caseSensitive: false): '1',
    };
    for (final entry in numberMap.entries) {
      clean = clean.replaceAll(entry.key, entry.value);
    }

    // 6. Restore verbal 'do' phrases
    for (final entry in verbDoMap.entries) {
      clean = clean.replaceAll(entry.key, entry.value);
    }

    // 7. Filter background voices, filler artifacts, and conversational chatter
    clean = clean
        .replaceAll(RegExp(r'\b(umm+|ahh+|uhh+|hmmm+|hmm|arre\s+yaar|arre|suno|sun|chotu\s+sun|chotu|kripya|please)\b', caseSensitive: false), '')
        .replaceAll(RegExp(r'\b(understand|understood|samjhe|samajh\s*gaye|samjh\s*gaye|samjha|samjh)\b', caseSensitive: false), '')
        .replaceAll(RegExp(r'\[(?:noise|music|laughter|applause|cough|throat-clearing)\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    return clean;
  }

  /// Fast local number normalization for offline fallback
  String _localNormalize(String text) => normalizeSpeechText(text);

  void clearHistory() {
    _history.clear();
    _lastResult = null;
    _lastParsedCommand = null;
    notifyListeners();
  }
}

