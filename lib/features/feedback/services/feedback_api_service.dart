import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../../core/database/database_service.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/network/api_exception.dart';
import '../models/feedback_models.dart';

class FeedbackApiService {
  final ApiClient _client = ApiClient();

  bool _isMissingFeedbackRouteError(Object error) {
    if (error is ApiException) {
      return error.statusCode == 404 &&
          (error.message.contains('Route not found') ||
              error.code == 'NOT_FOUND');
    }
    final text = error.toString();
    return text.contains('Route not found') && text.contains('/feedback');
  }

  Future<bool> _supportsFeedbackRoutes(String candidateBaseUrl) async {
    try {
      final res = await http
          .get(
            Uri.parse('$candidateBaseUrl/feedback/public/__probe__'),
            headers: const {
              'Bypass-Tunnel-Reminder': 'true',
              'Accept': 'application/json',
            },
          )
          .timeout(const Duration(milliseconds: 900));
      return !res.body.contains('Route not found');
    } catch (_) {
      return false;
    }
  }

  Future<String?> _findBackendWithFeedbackRoutes() async {
    if (kIsWeb) return null;
    final candidates = <String>{
      'http://${ApiEndpoints.defaultLanIp}:${ApiEndpoints.defaultPort}/api/v1',
      'http://172.16.2.4:${ApiEndpoints.defaultPort}/api/v1',
      'http://127.0.0.1:${ApiEndpoints.defaultPort}/api/v1',
      if (defaultTargetPlatform == TargetPlatform.android)
        'http://10.0.2.2:${ApiEndpoints.defaultPort}/api/v1',
      ApiEndpoints.cloudflareTunnelUrl,
      ApiEndpoints.productionApiUrl,
    };

    for (final url in candidates) {
      if (url == ApiEndpoints.baseUrl) continue;
      if (await _supportsFeedbackRoutes(url)) {
        return url;
      }
    }
    return null;
  }

  Future<T> _runWithRouteRecovery<T>(Future<T> Function() action) async {
    try {
      return await action();
    } catch (e) {
      if (!_isMissingFeedbackRouteError(e)) rethrow;
      final recovered = await _findBackendWithFeedbackRoutes();
      if (recovered != null) {
        await ApiEndpoints.setCustomBaseUrl(recovered);
        _client.dio.options.baseUrl = recovered;
        return await action();
      }
      throw ApiException(
        message:
            'Feedback routes are not live on ${ApiEndpoints.baseUrl} yet (404). Start your local backend (${ApiEndpoints.defaultLanIp}:${ApiEndpoints.defaultPort}) on the same Wi-Fi or deploy the updated backend to Render.',
        code: 'FEEDBACK_ROUTE_NOT_DEPLOYED',
        statusCode: 404,
      );
    }
  }

  Map<String, dynamic> _unwrap(dynamic raw) {
    if (raw is Map<String, dynamic>) {
      final data = raw['data'];
      if (data is Map<String, dynamic>) return data;
      return raw;
    }
    return {};
  }

  Future<FeedbackOverviewData> fetchOverview() async {
    try {
      final res = await _runWithRouteRecovery(
        () => _client.get(ApiEndpoints.feedbackOverview),
      );
      final data = _unwrap(res);
      final campaignsRaw = (data['campaigns'] as List?) ?? const [];
      final campaigns = campaignsRaw
          .map((e) => FeedbackCampaignModel.fromJson(
              Map<String, dynamic>.from(e as Map)))
          .toList();
      final remoteLogo = (data['logoUrl'] ?? '').toString().trim();
      final logo = remoteLogo.isNotEmpty
          ? remoteLogo
          : DatabaseService().restaurant?.logoUrl ?? '';
      for (final campaign in campaigns) {
        if (campaign.logoUrl.trim().isEmpty) campaign.logoUrl = logo;
      }
      final activeRaw = data['activeCampaign'];
      final active = activeRaw is Map
          ? FeedbackCampaignModel.fromJson(Map<String, dynamic>.from(activeRaw))
          : (campaigns.isNotEmpty ? campaigns.first : null);
      final channels = ((data['channels'] as List?) ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      final perfRaw = (data['performance'] as Map?)?.cast<String, dynamic>() ?? {};
      final sumRaw = (data['summary'] as Map?)?.cast<String, dynamic>() ?? {};

      return FeedbackOverviewData(
        businessName: (data['businessName'] ??
                DatabaseService().restaurant?.name ??
                'My Store')
            .toString(),
        logoUrl: logo,
        currencySymbol: (data['currencySymbol'] ??
                DatabaseService().restaurant?.currencySymbol ??
                '₹')
            .toString(),
        activeCampaign: active,
        campaigns: campaigns,
        channels: channels,
        kpis: FeedbackPerformanceData(
          sent: (perfRaw['sent'] as num?)?.toInt() ?? 0,
          responses: (perfRaw['responses'] as num?)?.toInt() ?? 0,
          responseRate: (perfRaw['responseRate'] as num?)?.toDouble() ?? 0.0,
          rewardGiven: (perfRaw['rewardGiven'] as num?)?.toDouble() ?? 0.0,
        ),
        totalResponses: (sumRaw['totalResponses'] as num?)?.toInt() ?? 0,
        positivePct: (sumRaw['positivePct'] as num?)?.toDouble() ?? 0.0,
        utilityTemplateStatus:
            active?.templateStatus ?? 'APPROVED',
      );
    } catch (_) {
      final rest = DatabaseService().restaurant;
      return FeedbackOverviewData(
        businessName: rest?.name ?? 'My Store',
        logoUrl: rest?.logoUrl ?? '',
        currencySymbol: rest?.currencySymbol ?? '₹',
      );
    }
  }

  Future<void> deleteCampaign(String id) async {
    final result = _unwrap(await _client.delete(ApiEndpoints.feedbackCampaignById(id)));
    if (result['deleted'] != true) throw StateError('Deletion was not confirmed');
  }

  Future<FeedbackCampaignModel> saveCampaign(FeedbackCampaignModel model) async {
    return _runWithRouteRecovery(() async {
      final payload = model.toJson();
      final dynamic res;
      if (model.id.isNotEmpty) {
        res = await _client.put(
          ApiEndpoints.feedbackCampaignById(model.id),
          data: payload,
        );
      } else {
        res = await _client.post(
          ApiEndpoints.feedbackCampaigns,
          data: payload,
        );
      }
      final data = _unwrap(res);
      final c = data['campaign'];
      if (c is Map) {
        return FeedbackCampaignModel.fromJson(Map<String, dynamic>.from(c));
      }
      return model;
    });
  }

  Future<FeedbackCampaignModel> toggleStatus(String id, bool isActive) async {
    return _runWithRouteRecovery(() async {
      final res = await _client.patch(
        ApiEndpoints.feedbackCampaignStatus(id),
        data: {'isActive': isActive},
      );
      final data = _unwrap(res);
      final c = data['campaign'];
      if (c is Map) {
        return FeedbackCampaignModel.fromJson(Map<String, dynamic>.from(c));
      }
      throw StateError('Invalid campaign status response');
    });
  }

  Future<Map<String, dynamic>> submitUtilityTemplate({
    String channelType = 'softcode_shared',
  }) async {
    return _runWithRouteRecovery(() async {
      final res = await _client.post(
        ApiEndpoints.feedbackTemplateSubmit,
        data: {'channelType': channelType},
      );
      return _unwrap(res);
    });
  }

  Future<Map<String, dynamic>> getUtilityTemplateStatus({
    String channelType = 'softcode_shared',
  }) async {
    return _runWithRouteRecovery(() async {
      final res = await _client.get(
        '${ApiEndpoints.feedbackTemplateStatus}?channelType=$channelType',
      );
      return _unwrap(res);
    });
  }

  Future<Map<String, dynamic>> lookupGoogleReviewLink(String query) async {
    final res = await _client.post(
      ApiEndpoints.feedbackGoogleLookup,
      data: {'query': query},
    );
    return _unwrap(res);
  }

  Future<FeedbackPerformanceData> fetchPerformance({
    String range = '7d',
    DateTime? from,
    DateTime? to,
  }) async {
    return _runWithRouteRecovery(() async {
      final params = <String>['range=$range'];
      if (from != null) params.add('from=${from.toIso8601String()}');
      if (to != null) params.add('to=${to.toIso8601String()}');
      final res = await _client.get(
        '${ApiEndpoints.feedbackPerformance}?${params.join('&')}',
      );
      return FeedbackPerformanceData.fromJson(_unwrap(res));
    });
  }

  Future<FeedbackSummaryData> fetchSummary({
    DateTime? from,
    DateTime? to,
  }) async {
    return _runWithRouteRecovery(() async {
      final params = <String>[];
      if (from != null) params.add('from=${from.toIso8601String()}');
      if (to != null) params.add('to=${to.toIso8601String()}');
      final suffix = params.isEmpty ? '' : '?${params.join('&')}';
      final res = await _client.get('${ApiEndpoints.feedbackSummary}$suffix');
      return FeedbackSummaryData.fromJson(_unwrap(res));
    });
  }

  Future<({
    List<FeedbackResponseModel> items,
    Map<String, int> counts,
  })> fetchResponses({
    String sentiment = 'all',
    String search = '',
    int page = 1,
  }) async {
    return _runWithRouteRecovery(() async {
      final encoded = Uri.encodeQueryComponent(search);
      final res = await _client.get(
        '${ApiEndpoints.feedbackResponses}?sentiment=$sentiment&search=$encoded&page=$page&limit=30',
      );
      final data = _unwrap(res);
      final list = ((data['items'] as List?) ?? const [])
          .map((e) => FeedbackResponseModel.fromJson(
              Map<String, dynamic>.from(e as Map)))
          .toList();
      final rawCounts =
          (data['counts'] as Map?)?.cast<String, dynamic>() ?? {};
      final counts = {
        'all': (rawCounts['all'] as num?)?.toInt() ?? list.length,
        'positive': (rawCounts['positive'] as num?)?.toInt() ?? 0,
        'neutral': (rawCounts['neutral'] as num?)?.toInt() ?? 0,
        'negative': (rawCounts['negative'] as num?)?.toInt() ?? 0,
      };
      return (items: list, counts: counts);
    });
  }

  Future<String> generateAiReply(String responseId) async {
    final res = await _client.post(
      ApiEndpoints.feedbackResponseAiReply(responseId),
    );
    final data = _unwrap(res);
    return (data['suggestedReply'] ?? '').toString();
  }

  Future<void> sendReply(
    String responseId, {
    required String replyText,
    bool sendWhatsapp = false,
  }) async {
    await _client.post(
      ApiEndpoints.feedbackResponseReply(responseId),
      data: {'replyText': replyText, 'sendWhatsapp': sendWhatsapp},
    );
  }

  Future<String> fetchExportCsv() async {
    final res = await _client.get(ApiEndpoints.feedbackExport);
    if (res is String) return res;
    if (res is Map && res['data'] is String) return res['data'] as String;
    return res.toString();
  }

  // --- Public Customer Web Form Calls ---
  Future<Map<String, dynamic>> fetchPublicForm(String token) async {
    final res = await _client.get(
      ApiEndpoints.feedbackPublicForm(token),
    );
    return _unwrap(res);
  }

  Future<Map<String, dynamic>> submitPublicForm(
    String token, {
    required double rating,
    required String reviewStyle,
    required List<Map<String, dynamic>> questionResponses,
    required List<String> selectedCategories,
    required String discoverySource,
    required String comment,
  }) async {
    final res = await _client.post(
      ApiEndpoints.feedbackPublicSubmit(token),
      data: {
        'rating': rating,
        'reviewStyle': reviewStyle,
        'questionResponses': questionResponses,
        'selectedCategories': selectedCategories,
        'discoverySource': discoverySource,
        'comment': comment,
      },
    );
    return _unwrap(res);
  }

  Future<Map<String, dynamic>> claimGoogleReviewBonus(String token) async {
    final res = await _client.post(
      ApiEndpoints.feedbackPublicGoogleClaim(token),
    );
    return _unwrap(res);
  }
}
