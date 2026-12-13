import 'dart:convert';
import 'package:flutter/material.dart';

typedef FeedbackJson = Map<String, dynamic>;

class FeedbackQuestion {
  String id;
  String text;
  bool enabled;
  bool required;
  int sortOrder;

  FeedbackQuestion({
    required this.id,
    required this.text,
    this.enabled = true,
    this.required = false,
    this.sortOrder = 0,
  });

  factory FeedbackQuestion.fromJson(Map<String, dynamic> json) => FeedbackQuestion(
        id: (json['id'] ?? '').toString(),
        text: (json['text'] ?? '').toString(),
        enabled: json['enabled'] != false,
        required: json['required'] == true,
        sortOrder: (json['sortOrder'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'text': text,
        'enabled': enabled,
        'required': required,
        'sortOrder': sortOrder,
      };

  FeedbackQuestion copy() => FeedbackQuestion(
        id: id,
        text: text,
        enabled: enabled,
        required: required,
        sortOrder: sortOrder,
      );
}

class FeedbackCampaignModel {
  String id;
  String campaignName;
  String status;
  bool isActive;

  // Step 1: Branding & Theme
  String logoUrl;
  String bannerUrl;
  String bannerHeadline;
  String themeColorHex;
  String textColorHex;
  String reviewStyle; // 'stars' | 'emoji' | 'rating_1_5' | 'thumbs'

  // Step 2: Questions & Categories
  List<FeedbackQuestion> questions;
  List<String> categories;
  List<String> discoveryOptions;

  // Step 3: Reward & Rules
  bool rewardEnabled;
  String rewardType; // 'percentage' | 'flat_discount' | 'free_gift' | 'bogo'
  double discountValue;
  String giftItemName;
  String applyOn; // 'whole_bill' | 'chosen_categories' | 'chosen_products'
  bool minSpendEnabled;
  double minSpendAmount;
  int validityDays;
  List<String> termsAndConditions;

  // Step 4: Schedule & WhatsApp Header
  String audience;
  String scheduleMode; // 'instant' | 'scheduled'
  int delayValue;
  String delayUnit; // 'minutes' | 'hours' | 'days'
  String channelType; // 'softcode_shared' | 'business_whatsapp'
  String headerName;
  String templateName;
  String templateStatus;

  // Step 5: Google Review & AI
  bool googleReviewEnabled;
  String businessSearchQuery;
  String googleReviewUrl;
  bool googleReviewVerified;
  bool enableAiFeatures;
  bool googleBonusEnabled;
  String googleBonusRewardType;
  double googleBonusDiscountValue;
  String googleBonusGiftName;

  // Stats
  int sentCount;
  int deliveredCount;
  int readCount;
  int responseCount;
  double totalRewardGiven;

  FeedbackCampaignModel({
    this.id = '',
    this.campaignName = 'Dine-in Feedback',
    this.status = 'active',
    this.isActive = true,
    this.logoUrl = '',
    this.bannerUrl = '',
    this.bannerHeadline = 'Share Your Experience',
    this.themeColorHex = '#0A66FF',
    this.textColorHex = '#0D172A',
    this.reviewStyle = 'stars',
    List<FeedbackQuestion>? questions,
    List<String>? categories,
    List<String>? discoveryOptions,
    this.rewardEnabled = true,
    this.rewardType = 'percentage',
    this.discountValue = 10,
    this.giftItemName = '',
    this.applyOn = 'whole_bill',
    this.minSpendEnabled = true,
    this.minSpendAmount = 500,
    this.validityDays = 30,
    List<String>? termsAndConditions,
    this.scheduleMode = 'instant',
    this.audience = 'recurring',
    this.delayValue = 1,
    this.delayUnit = 'hours',
    this.channelType = 'softcode_shared',
    this.headerName = 'Apna POSS',
    this.templateName = 'apna_pos_order_feedback_utility',
    this.templateStatus = 'APPROVED',
    this.googleReviewEnabled = true,
    this.businessSearchQuery = '',
    this.googleReviewUrl = '',
    this.googleReviewVerified = false,
    this.enableAiFeatures = true,
    this.googleBonusEnabled = true,
    this.googleBonusRewardType = 'percentage',
    this.googleBonusDiscountValue = 10,
    this.googleBonusGiftName = '',
    this.sentCount = 0,
    this.deliveredCount = 0,
    this.readCount = 0,
    this.responseCount = 0,
    this.totalRewardGiven = 0,
  })  : questions = questions ?? defaultQuestions(),
        categories = categories ?? ['Service', 'Food'],
        discoveryOptions =
            discoveryOptions ?? ['Social Platform', 'Internet Search', 'Close Contacts',
              'News Publication', 'Walking By', 'Other'],
        termsAndConditions = termsAndConditions ??
            [
              'Valid only on your next visit.',
              'Discount is non-transferable.',
            ];

  static List<FeedbackQuestion> defaultQuestions() => [
        FeedbackQuestion(
            id: 'q_staff', text: 'Staff Assistance', enabled: true, sortOrder: 0),
        FeedbackQuestion(
            id: 'q_quality', text: 'Overall Quality', enabled: true, sortOrder: 1),
        FeedbackQuestion(
            id: 'q_hygiene', text: 'Hygiene Standards', enabled: true, sortOrder: 2),
        FeedbackQuestion(
            id: 'q_venue', text: 'Venue Location', enabled: false, sortOrder: 3),
        FeedbackQuestion(
            id: 'q_value', text: 'Worth the Price', enabled: true, sortOrder: 4),
      ];

  factory FeedbackCampaignModel.fromJson(Map<String, dynamic> json) {
    final branding = (json['branding'] as Map?)?.cast<String, dynamic>() ?? {};
    final reward = (json['reward'] as Map?)?.cast<String, dynamic>() ?? {};
    final schedule = (json['schedule'] as Map?)?.cast<String, dynamic>() ?? {};
    final wa = (json['whatsappChannel'] as Map?)?.cast<String, dynamic>() ?? {};
    final google = (json['googleReview'] as Map?)?.cast<String, dynamic>() ?? {};
    final ai = (json['aiSettings'] as Map?)?.cast<String, dynamic>() ?? {};
    final bonus =
        (json['googleReviewBonus'] as Map?)?.cast<String, dynamic>() ?? {};
    final stats = (json['stats'] as Map?)?.cast<String, dynamic>() ?? {};

    final parsedQuestions = (json['questions'] as List?)
            ?.map((e) => FeedbackQuestion.fromJson(
                Map<String, dynamic>.from(e as Map)))
            .toList() ??
        defaultQuestions();

    return FeedbackCampaignModel(
      id: (json['_id'] ?? json['id'] ?? '').toString(),
      campaignName: (json['campaignName'] ?? 'Dine-in Feedback').toString(),
      status: (json['status'] ?? 'active').toString(),
      isActive: json['isActive'] != false,
      logoUrl: (branding['logoUrl'] ?? '').toString(),
      bannerUrl: (branding['bannerUrl'] ?? '').toString(),
      bannerHeadline:
          (branding['bannerHeadline'] ?? 'Share Your Experience').toString(),
      themeColorHex: (branding['themeColorHex'] ?? '#0A66FF').toString(),
      textColorHex: (branding['textColorHex'] ?? '#0D172A').toString(),
      reviewStyle: (branding['reviewStyle'] ?? 'stars').toString(),
      questions: parsedQuestions,
      categories: List<String>.from(json['categories'] ?? ['Service', 'Food']),
      discoveryOptions: List<String>.from(
          json['discoveryOptions'] ?? ['Social Platform', 'Internet Search']),
      rewardEnabled: reward['enabled'] != false,
      rewardType: (reward['rewardType'] ?? 'percentage').toString(),
      discountValue: (reward['discountValue'] as num?)?.toDouble() ?? 10.0,
      giftItemName: (reward['giftItemName'] ?? '').toString(),
      applyOn: (reward['applyOn'] ?? 'whole_bill').toString(),
      minSpendEnabled: reward['minSpendEnabled'] == true,
      minSpendAmount: (reward['minSpendAmount'] as num?)?.toDouble() ?? 0.0,
      validityDays: (reward['validityDays'] as num?)?.toInt() ?? 30,
      termsAndConditions: List<String>.from(reward['termsAndConditions'] ??
          [
            'Valid only on your next visit.',
            'Discount is non-transferable.',
          ]),
      scheduleMode: (schedule['mode'] ?? 'instant').toString(),
      audience: (schedule['audience'] ?? 'recurring').toString(),
      delayValue: (schedule['delayValue'] as num?)?.toInt() ?? 1,
      delayUnit: (schedule['delayUnit'] ?? 'hours').toString(),
      channelType: (wa['channelType'] ?? 'softcode_shared').toString(),
      headerName: (wa['headerName'] ?? 'Apna POSS').toString(),
      templateName:
          (wa['templateName'] ?? 'apna_pos_order_feedback_utility').toString(),
      templateStatus: (wa['templateStatus'] ?? 'APPROVED').toString(),
      googleReviewEnabled: google['enabled'] != false,
      businessSearchQuery: (google['businessSearchQuery'] ?? '').toString(),
      googleReviewUrl: (google['reviewUrl'] ?? '').toString(),
      googleReviewVerified: google['verified'] == true,
      enableAiFeatures: ai['enableAiSentiment'] != false,
      googleBonusEnabled: bonus['enabled'] == true,
      googleBonusRewardType: (bonus['rewardType'] ?? 'percentage').toString(),
      googleBonusDiscountValue:
          (bonus['discountValue'] as num?)?.toDouble() ?? 10.0,
      googleBonusGiftName: (bonus['giftItemName'] ?? '').toString(),
      sentCount: (stats['sentCount'] as num?)?.toInt() ?? 0,
      deliveredCount: (stats['deliveredCount'] as num?)?.toInt() ?? 0,
      readCount: (stats['readCount'] as num?)?.toInt() ?? 0,
      responseCount: (stats['responseCount'] as num?)?.toInt() ?? 0,
      totalRewardGiven:
          (stats['totalRewardValueGiven'] as num?)?.toDouble() ?? 0.0,
    );
  }

  Map<String, dynamic> toJson() => {
        if (id.isNotEmpty) 'id': id,
        'campaignName': campaignName.trim(),
        'status': isActive ? 'active' : 'paused',
        'isActive': isActive,
        'branding': {
          'logoUrl': logoUrl.trim(),
          'bannerUrl': bannerUrl.trim(),
          'bannerHeadline': bannerHeadline.trim(),
          'themeColorHex': themeColorHex,
          'textColorHex': textColorHex,
          'reviewStyle': reviewStyle,
        },
        'questions': questions.map((q) => q.toJson()).toList(),
        'categories': categories,
        'discoveryOptions': discoveryOptions,
        'reward': {
          'enabled': rewardEnabled,
          'rewardType': rewardType,
          'discountValue': discountValue,
          'giftItemName': giftItemName.trim(),
          'applyOn': applyOn,
          'minSpendEnabled': minSpendEnabled,
          'minSpendAmount': minSpendAmount,
          'validityDays': validityDays,
          'termsAndConditions': termsAndConditions,
        },
        'schedule': {
          'audience': audience,
          'mode': scheduleMode,
          'delayValue': delayValue,
          'delayUnit': delayUnit,
        },
        'whatsappChannel': {
          'channelType': channelType,
          'headerName': headerName,
          'templateName': templateName,
        },
        'googleReview': {
          'enabled': googleReviewEnabled,
          'businessSearchQuery': businessSearchQuery.trim(),
          'reviewUrl': googleReviewUrl.trim(),
          'verified': googleReviewVerified,
        },
        'aiSettings': {
          'enableAiSentiment': enableAiFeatures,
          'enableSmartReplies': enableAiFeatures,
        },
        'googleReviewBonus': {
          'enabled': googleBonusEnabled,
          'rewardType': googleBonusRewardType,
          'discountValue': googleBonusDiscountValue,
          'giftItemName': googleBonusGiftName.trim(),
        },
      };

  FeedbackCampaignModel clone() =>
      FeedbackCampaignModel.fromJson(jsonDecode(jsonEncode(toJson())));

  Color get themeColor => hexToColor(themeColorHex, const Color(0xFF0A66FF));
  Color get textColor => hexToColor(textColorHex, const Color(0xFF0D172A));

  static Color hexToColor(String hex, Color fallback) {
    final cleaned = hex.replaceAll('#', '').trim();
    if (cleaned.length == 6) {
      final v = int.tryParse('FF$cleaned', radix: 16);
      if (v != null) return Color(v);
    } else if (cleaned.length == 8) {
      final v = int.tryParse(cleaned, radix: 16);
      if (v != null) return Color(v);
    }
    return fallback;
  }

  static String formatSingleReward({
    required bool enabled,
    required String rewardType,
    required double value,
    required String giftName,
    String currency = '₹',
  }) {
    if (!enabled) return '';
    final cleanVal = value % 1 == 0
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
    switch (rewardType) {
      case 'flat_discount':
        return value > 0 ? '$currency$cleanVal off' : '';
      case 'percentage':
        return value > 0 ? '$cleanVal% off' : '';
      case 'free_gift':
        return giftName.trim().isNotEmpty
            ? 'Free ${giftName.trim()}'
            : 'a Free Gift';
      case 'bogo':
        return 'Buy 1 Get 1 Free';
      default:
        return '';
    }
  }

  /// Exact {{3}} benefit parameter string placed inside the WhatsApp UTILITY template
  /// matching both feedback reward and Google review bonus amount.
  String buildRewardSummaryText({String currency = '₹'}) {
    final primary = formatSingleReward(
      enabled: rewardEnabled,
      rewardType: rewardType,
      value: discountValue,
      giftName: giftItemName,
      currency: currency,
    );
    final googleBonus = (googleReviewEnabled && googleBonusEnabled)
        ? formatSingleReward(
            enabled: true,
            rewardType: googleBonusRewardType,
            value: googleBonusDiscountValue,
            giftName: googleBonusGiftName,
            currency: currency,
          )
        : '';

    if (primary.isNotEmpty && googleBonus.isNotEmpty) {
      return '$primary + $googleBonus Google Review Bonus';
    }
    if (primary.isNotEmpty) return primary;
    if (googleBonus.isNotEmpty) return '$googleBonus Google Review Bonus';
    return 'exclusive customer rewards';
  }
}

class FeedbackTrendPoint {
  final String date;
  final int responses;
  final int sent;

  const FeedbackTrendPoint({
    required this.date,
    required this.responses,
    required this.sent,
  });

  factory FeedbackTrendPoint.fromJson(Map<String, dynamic> json) =>
      FeedbackTrendPoint(
        date: (json['date'] ?? '').toString(),
        responses: (json['responses'] as num?)?.toInt() ?? 0,
        sent: (json['sent'] as num?)?.toInt() ?? 0,
      );
}

class FeedbackPerformanceData {
  final int sent;
  final int responses;
  final double responseRate;
  final double rewardGiven;
  final List<FeedbackTrendPoint> trend;

  const FeedbackPerformanceData({
    this.sent = 0,
    this.responses = 0,
    this.responseRate = 0,
    this.rewardGiven = 0,
    this.trend = const [],
  });

  factory FeedbackPerformanceData.fromJson(Map<String, dynamic> json) {
    final kpis = (json['kpis'] as Map?)?.cast<String, dynamic>() ?? {};
    final trendList = (json['trend'] as List?)
            ?.map((e) => FeedbackTrendPoint.fromJson(
                Map<String, dynamic>.from(e as Map)))
            .toList() ??
        const <FeedbackTrendPoint>[];
    return FeedbackPerformanceData(
      sent: (kpis['sent'] as num?)?.toInt() ?? 0,
      responses: (kpis['responses'] as num?)?.toInt() ?? 0,
      responseRate: (kpis['responseRate'] as num?)?.toDouble() ?? 0.0,
      rewardGiven: (kpis['rewardGiven'] as num?)?.toDouble() ?? 0.0,
      trend: trendList,
    );
  }
}

class CategoryRatingSummary {
  final String name;
  final double averageRating;
  final int count;

  const CategoryRatingSummary({
    required this.name,
    required this.averageRating,
    this.count = 0,
  });

  factory CategoryRatingSummary.fromJson(Map<String, dynamic> json) =>
      CategoryRatingSummary(
        name: (json['name'] ?? '').toString(),
        averageRating: (json['averageRating'] as num?)?.toDouble() ?? 0.0,
        count: (json['count'] as num?)?.toInt() ?? 0,
      );
}

class FeedbackSummaryData {
  final int totalResponses;
  final int positiveCount;
  final int neutralCount;
  final int negativeCount;
  final double positivePct;
  final double neutralPct;
  final double negativePct;
  final List<CategoryRatingSummary> categoryRatings;

  const FeedbackSummaryData({
    this.totalResponses = 0,
    this.positiveCount = 0,
    this.neutralCount = 0,
    this.negativeCount = 0,
    this.positivePct = 0,
    this.neutralPct = 0,
    this.negativePct = 0,
    this.categoryRatings = const [],
  });

  factory FeedbackSummaryData.fromJson(Map<String, dynamic> json) {
    return FeedbackSummaryData(
      totalResponses: (json['totalResponses'] as num?)?.toInt() ?? 0,
      positiveCount: (json['positiveCount'] as num?)?.toInt() ?? 0,
      neutralCount: (json['neutralCount'] as num?)?.toInt() ?? 0,
      negativeCount: (json['negativeCount'] as num?)?.toInt() ?? 0,
      positivePct: (json['positivePct'] as num?)?.toDouble() ?? 0.0,
      neutralPct: (json['neutralPct'] as num?)?.toDouble() ?? 0.0,
      negativePct: (json['negativePct'] as num?)?.toDouble() ?? 0.0,
      categoryRatings: (json['categoryRatings'] as List?)
              ?.map((e) => CategoryRatingSummary.fromJson(
                  Map<String, dynamic>.from(e as Map)))
              .toList() ??
          const <CategoryRatingSummary>[],
    );
  }
}

class FeedbackResponseModel {
  final String id;
  final String customerName;
  final String customerPhone;
  final String orderNumber;
  final double rating;
  final String sentiment;
  final String comment;
  final List<String> categories;
  final String discoverySource;
  final String aiSuggestedReply;
  final String merchantReply;
  final String couponCode;
  final bool googleReviewClaimed;
  final DateTime createdAt;

  const FeedbackResponseModel({
    required this.id,
    required this.customerName,
    this.customerPhone = '',
    this.orderNumber = '',
    required this.rating,
    required this.sentiment,
    this.comment = '',
    this.categories = const [],
    this.discoverySource = '',
    this.aiSuggestedReply = '',
    this.merchantReply = '',
    this.couponCode = '',
    this.googleReviewClaimed = false,
    required this.createdAt,
  });

  factory FeedbackResponseModel.fromJson(Map<String, dynamic> json) {
    final reward = (json['rewardIssued'] as Map?)?.cast<String, dynamic>() ?? {};
    return FeedbackResponseModel(
      id: (json['_id'] ?? json['id'] ?? '').toString(),
      customerName: (json['customerName'] ?? 'Guest').toString(),
      customerPhone: (json['customerPhone'] ?? '').toString(),
      orderNumber: (json['orderNumber'] ?? '').toString(),
      rating: (json['normalizedRating'] as num?)?.toDouble() ?? 5.0,
      sentiment: (json['sentiment'] ?? 'Positive').toString(),
      comment: (json['comment'] ?? '').toString(),
      categories: List<String>.from(json['selectedCategories'] ?? const []),
      discoverySource: (json['discoverySource'] ?? '').toString(),
      aiSuggestedReply: (json['aiSuggestedReply'] ?? '').toString(),
      merchantReply: (json['merchantReply'] ?? '').toString(),
      couponCode: (reward['couponCode'] ?? '').toString(),
      googleReviewClaimed: json['googleReviewClaimed'] == true,
      createdAt: DateTime.tryParse((json['createdAt'] ?? '').toString()) ??
          DateTime.now(),
    );
  }
}

class FeedbackOverviewData {
  final String businessName;
  final String logoUrl;
  final String currencySymbol;
  final FeedbackCampaignModel? activeCampaign;
  final List<FeedbackCampaignModel> campaigns;
  final List<Map<String, dynamic>> channels;
  final FeedbackPerformanceData kpis;
  final int totalResponses;
  final double positivePct;
  final String utilityTemplateStatus;

  const FeedbackOverviewData({
    this.businessName = 'My Store',
    this.logoUrl = '',
    this.currencySymbol = '₹',
    this.activeCampaign,
    this.campaigns = const [],
    this.channels = const [],
    this.kpis = const FeedbackPerformanceData(),
    this.totalResponses = 0,
    this.positivePct = 0,
    this.utilityTemplateStatus = 'APPROVED',
  });
}
