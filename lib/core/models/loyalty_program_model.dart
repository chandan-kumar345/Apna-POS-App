import 'package:flutter/material.dart';

enum LoyaltyType {
  visitMade,
  amountSpent,
  cashback,
  custom,
}

class RewardMilestoneModel {
  final String id;
  final String label;
  final double value;
  final String iconName;
  final String rewardText;
  final double rewardValue;

  RewardMilestoneModel({
    required this.id,
    required this.label,
    required this.value,
    this.iconName = 'cookie',
    this.rewardText = '',
    this.rewardValue = 0.0,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'value': value,
        'iconName': iconName,
        'rewardText': rewardText,
        'rewardValue': rewardValue,
      };

  factory RewardMilestoneModel.fromJson(Map<String, dynamic> json) {
    return RewardMilestoneModel(
      id: json['id']?.toString() ?? '',
      label: json['label']?.toString() ?? '${json['value'] ?? ''} Cookie',
      value: (json['value'] as num?)?.toDouble() ?? 0.0,
      iconName: json['iconName']?.toString() ?? 'cookie',
      rewardText: json['rewardText']?.toString() ?? '',
      rewardValue: (json['rewardValue'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class CashbackDetailsModel {
  final double percentage;
  final double minSpend;
  final String headline;
  final String subtext;
  final String termsNote;
  final String billRewardText;
  final String slabTitle;
  final String goal;
  final String reward;
  final double progressPercent;

  CashbackDetailsModel({
    this.percentage = 10.0,
    this.minSpend = 500.0,
    this.headline = '10% Cashback on sales',
    this.subtext = 'On min. spend of ₹500',
    this.termsNote = 'Cashback will be credited when another coupon or offer is already applied.',
    this.billRewardText = 'Rs 500+ bill earns 10% cashback',
    this.slabTitle = 'STARTER REWARD',
    this.goal = 'On min purchase of Rs 500',
    this.reward = '🎁 Earn 10% cashback',
    this.progressPercent = 65.0,
  });

  Map<String, dynamic> toJson() => {
        'percentage': percentage,
        'minSpend': minSpend,
        'headline': headline,
        'subtext': subtext,
        'termsNote': termsNote,
        'billRewardText': billRewardText,
        'slabTitle': slabTitle,
        'goal': goal,
        'reward': reward,
        'progressPercent': progressPercent,
      };

  factory CashbackDetailsModel.fromJson(Map<String, dynamic> json) {
    return CashbackDetailsModel(
      percentage: (json['percentage'] as num?)?.toDouble() ?? 10.0,
      minSpend: (json['minSpend'] as num?)?.toDouble() ?? 500.0,
      headline: json['headline']?.toString() ?? '10% Cashback on sales',
      subtext: json['subtext']?.toString() ?? 'On min. spend of ₹500',
      termsNote: json['termsNote']?.toString() ??
          'Cashback will be credited when another coupon or offer is already applied.',
      billRewardText: json['billRewardText']?.toString() ?? 'Rs 500+ bill earns 10% cashback',
      slabTitle: json['slabTitle']?.toString() ?? 'STARTER REWARD',
      goal: json['goal']?.toString() ?? 'On min purchase of Rs 500',
      reward: json['reward']?.toString() ?? '🎁 Earn 10% cashback',
      progressPercent: (json['progressPercent'] as num?)?.toDouble() ?? 65.0,
    );
  }
}

class LoyaltyMetaChannelModel {
  final String id;
  final String channelType;
  final String channelId;
  final String headerName;
  final String name;
  final String description;
  final String phoneNumber;
  final String phoneNumberId;
  final String wabaId;
  final bool connected;
  final bool isCompanyChannel;

  const LoyaltyMetaChannelModel({
    required this.id,
    required this.channelType,
    this.channelId = '',
    required this.headerName,
    this.name = '',
    this.description = '',
    this.phoneNumber = '',
    this.phoneNumberId = '',
    this.wabaId = '',
    this.connected = false,
    this.isCompanyChannel = false,
  });

  String get displayLabel {
    if (isCompanyChannel || id == 'softcode_shared') {
      return 'WhatsApp · ${headerName.isNotEmpty ? headerName : 'Apna POSS'} (Company WhatsApp API)';
    }
    final labelName = headerName.isNotEmpty ? headerName : (name.isNotEmpty ? name : 'My Business');
    return 'WhatsApp · $labelName${connected ? '' : ' (Not connected)'}';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'channelType': channelType,
        'channelId': channelId,
        'headerName': headerName,
        'name': name,
        'description': description,
        'phoneNumber': phoneNumber,
        'phoneNumberId': phoneNumberId,
        'wabaId': wabaId,
        'connected': connected,
        'isCompanyChannel': isCompanyChannel,
      };

  factory LoyaltyMetaChannelModel.fromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString() ?? '';
    final isCompany = json['isCompanyChannel'] == true ||
        id == 'softcode_shared' ||
        json['channelType']?.toString() == 'softcode_shared';
    final header = (json['headerName'] ?? json['name'] ?? (isCompany ? 'Apna POSS' : ''))
        .toString()
        .trim();
    return LoyaltyMetaChannelModel(
      id: id.isNotEmpty ? id : (isCompany ? 'softcode_shared' : 'business_whatsapp'),
      channelType: json['channelType']?.toString() ??
          (isCompany ? 'softcode_shared' : 'business_whatsapp'),
      channelId: json['channelId']?.toString() ?? '',
      headerName: header.isNotEmpty ? header : (isCompany ? 'Apna POSS' : 'My Business'),
      name: json['name']?.toString() ?? header,
      description: json['description']?.toString() ?? '',
      phoneNumber: json['phoneNumber']?.toString() ?? '',
      phoneNumberId: json['phoneNumberId']?.toString() ?? '',
      wabaId: json['wabaId']?.toString() ?? '',
      connected: json['connected'] == true || json['isConnected'] == true,
      isCompanyChannel: isCompany,
    );
  }
}

class LoyaltyProgramModel {
  final String id;
  final LoyaltyType type;
  final String title;
  final String description;
  final String earningRule;
  final String rewardCurrency;
  final List<RewardMilestoneModel> milestones;
  final CashbackDetailsModel? cashbackDetails;
  final List<String> gradientColors;
  final bool isActive;
  final int orderIndex;

  // Additional cashback program fields
  final String cashbackType; // 'percentage' or 'fixed'
  final double cashbackPercentage;
  final double cashbackAmount;
  final double minimumOrder;
  final double maximumCashback;
  final String validity;
  final String startedDate;
  final String eligibleCustomers;
  final List<String> orderTypes;
  final String messageTemplate;
  final String metaChannel;
  final String metaChannelType;
  final String metaChannelHeader;
  final String metaPhoneNumberId;
  final bool sendAutoNotification;
  final int ordersCount;
  final double cashbackGiven;
  final double redemptionRate;
  final int membersCount;

  LoyaltyProgramModel({
    required this.id,
    required this.type,
    required this.title,
    this.description = 'Get rewarded on every purchase',
    required this.earningRule,
    this.rewardCurrency = '₹',
    this.milestones = const [],
    this.cashbackDetails,
    this.gradientColors = const ['#08435E', '#166E8D'],
    this.isActive = true,
    this.orderIndex = 0,
    this.cashbackType = 'percentage',
    this.cashbackPercentage = 5.0,
    this.cashbackAmount = 50.0,
    this.minimumOrder = 499.0,
    this.maximumCashback = 150.0,
    this.validity = '01 Nov 2026 – 31 Dec 2026',
    this.startedDate = '',
    this.eligibleCustomers = 'All Customers',
    this.orderTypes = const ['Dine-In', 'Takeaway', 'Delivery'],
    this.messageTemplate = '',
    this.metaChannel = '',
    this.metaChannelType = '',
    this.metaChannelHeader = '',
    this.metaPhoneNumberId = '',
    this.sendAutoNotification = true,
    this.ordersCount = 0,
    this.cashbackGiven = 0.0,
    this.redemptionRate = 0.0,
    this.membersCount = 0,
  });

  LoyaltyProgramModel copyWith({
    String? id,
    LoyaltyType? type,
    String? title,
    String? description,
    String? earningRule,
    String? rewardCurrency,
    List<RewardMilestoneModel>? milestones,
    CashbackDetailsModel? cashbackDetails,
    List<String>? gradientColors,
    bool? isActive,
    int? orderIndex,
    String? cashbackType,
    double? cashbackPercentage,
    double? cashbackAmount,
    double? minimumOrder,
    double? maximumCashback,
    String? validity,
    String? startedDate,
    String? eligibleCustomers,
    List<String>? orderTypes,
    String? messageTemplate,
    String? metaChannel,
    String? metaChannelType,
    String? metaChannelHeader,
    String? metaPhoneNumberId,
    bool? sendAutoNotification,
    int? ordersCount,
    double? cashbackGiven,
    double? redemptionRate,
    int? membersCount,
  }) {
    return LoyaltyProgramModel(
      id: id ?? this.id,
      type: type ?? this.type,
      title: title ?? this.title,
      description: description ?? this.description,
      earningRule: earningRule ?? this.earningRule,
      rewardCurrency: rewardCurrency ?? this.rewardCurrency,
      milestones: milestones ?? this.milestones,
      cashbackDetails: cashbackDetails ?? this.cashbackDetails,
      gradientColors: gradientColors ?? this.gradientColors,
      isActive: isActive ?? this.isActive,
      orderIndex: orderIndex ?? this.orderIndex,
      cashbackType: cashbackType ?? this.cashbackType,
      cashbackPercentage: cashbackPercentage ?? this.cashbackPercentage,
      cashbackAmount: cashbackAmount ?? this.cashbackAmount,
      minimumOrder: minimumOrder ?? this.minimumOrder,
      maximumCashback: maximumCashback ?? this.maximumCashback,
      validity: validity ?? this.validity,
      startedDate: startedDate ?? this.startedDate,
      eligibleCustomers: eligibleCustomers ?? this.eligibleCustomers,
      orderTypes: orderTypes ?? this.orderTypes,
      messageTemplate: messageTemplate ?? this.messageTemplate,
      metaChannel: metaChannel ?? this.metaChannel,
      metaChannelType: metaChannelType ?? this.metaChannelType,
      metaChannelHeader: metaChannelHeader ?? this.metaChannelHeader,
      metaPhoneNumberId: metaPhoneNumberId ?? this.metaPhoneNumberId,
      sendAutoNotification: sendAutoNotification ?? this.sendAutoNotification,
      ordersCount: ordersCount ?? this.ordersCount,
      cashbackGiven: cashbackGiven ?? this.cashbackGiven,
      redemptionRate: redemptionRate ?? this.redemptionRate,
      membersCount: membersCount ?? this.membersCount,
    );
  }

  String get formattedValidTill {
    final raw = validity.trim();
    if (raw.isNotEmpty) {
      if (raw.contains('–')) {
        final end = raw.split('–').last.trim();
        if (end.isNotEmpty) return end;
      }
      if (raw.contains(' - ')) {
        final end = raw.split(' - ').last.trim();
        if (end.isNotEmpty) return end;
      }
      return raw;
    }
    if (startedDate.trim().isNotEmpty) {
      return startedDate.trim();
    }
    return 'Ongoing';
  }

  List<Color> get parsedGradientColors {
    if (gradientColors.isEmpty) {
      return [const Color(0xFF08435E), const Color(0xFF166E8D)];
    }
    return gradientColors.map((hex) {
      try {
        final clean = hex.replaceAll('#', '');
        return Color(int.parse('FF$clean', radix: 16));
      } catch (_) {
        return const Color(0xFF08435E);
      }
    }).toList();
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type == LoyaltyType.visitMade
            ? 'visit_made'
            : type == LoyaltyType.amountSpent
                ? 'amount_spent'
                : type == LoyaltyType.cashback
                    ? 'cashback'
                    : 'custom',
        'title': title,
        'description': description,
        'earningRule': earningRule,
        'rewardCurrency': rewardCurrency,
        'milestones': milestones.map((m) => m.toJson()).toList(),
        'cashbackDetails': cashbackDetails?.toJson(),
        'gradientColors': gradientColors,
        'isActive': isActive,
        'orderIndex': orderIndex,
        'cashbackType': cashbackType,
        'cashbackPercentage': cashbackPercentage,
        'cashbackAmount': cashbackAmount,
        'minimumOrder': minimumOrder,
        'maximumCashback': maximumCashback,
        'validity': validity,
        'startedDate': startedDate,
        'eligibleCustomers': eligibleCustomers,
        'orderTypes': orderTypes,
        'messageTemplate': messageTemplate,
        if (metaChannel.isNotEmpty) 'metaChannel': metaChannel,
        if (metaChannelType.isNotEmpty) 'metaChannelType': metaChannelType,
        if (metaChannelHeader.isNotEmpty) 'metaChannelHeader': metaChannelHeader,
        if (metaPhoneNumberId.isNotEmpty) 'metaPhoneNumberId': metaPhoneNumberId,
        'sendAutoNotification': sendAutoNotification,
        'stats': {
          'ordersCount': ordersCount,
          'cashbackGiven': cashbackGiven,
          'redemptionRate': redemptionRate,
          'membersCount': membersCount,
        },
      };

  factory LoyaltyProgramModel.fromJson(Map<String, dynamic> json) {
    final rawType = (json['type'] ?? '').toString().toLowerCase();
    LoyaltyType parsedType;
    if (rawType.contains('visit') || rawType == 'visit_made') {
      parsedType = LoyaltyType.visitMade;
    } else if (rawType.contains('amount') || rawType.contains('spent') || rawType == 'amount_spent') {
      parsedType = LoyaltyType.amountSpent;
    } else if (rawType.contains('cashback')) {
      parsedType = LoyaltyType.cashback;
    } else {
      parsedType = LoyaltyType.cashback;
    }

    final rawMilestones = json['milestones'] as List?;
    final milestonesList = rawMilestones != null
        ? rawMilestones
            .whereType<Map<String, dynamic>>()
            .map((m) => RewardMilestoneModel.fromJson(m))
            .toList()
        : <RewardMilestoneModel>[];

    CashbackDetailsModel? cbDetails;
    if (json['cashbackDetails'] is Map<String, dynamic>) {
      cbDetails = CashbackDetailsModel.fromJson(json['cashbackDetails'] as Map<String, dynamic>);
    } else if (parsedType == LoyaltyType.cashback) {
      cbDetails = CashbackDetailsModel();
    }

    final rawColors = json['gradientColors'] as List?;
    final colorsList = rawColors != null
        ? rawColors.map((c) => c.toString()).toList()
        : ['#08435E', '#166E8D'];

    final rawStats = json['stats'] as Map<String, dynamic>?;

    final rawOrderTypes = json['orderTypes'] as List?;
    final parsedOrderTypes = rawOrderTypes != null
        ? rawOrderTypes.map((e) => e.toString()).toList()
        : const ['Dine-In', 'Takeaway', 'Delivery'];

    return LoyaltyProgramModel(
      id: json['id']?.toString() ?? '',
      type: parsedType,
      title: json['title']?.toString() ?? (parsedType == LoyaltyType.visitMade ? 'Visit Made' : 'Cashback Program'),
      description: json['description']?.toString() ?? 'Get rewarded on every purchase',
      earningRule: json['earningRule']?.toString() ?? '',
      rewardCurrency: json['rewardCurrency']?.toString() ?? '₹',
      milestones: milestonesList,
      cashbackDetails: cbDetails,
      gradientColors: colorsList,
      isActive: json['isActive'] != false && json['status'] != 'inactive',
      orderIndex: (json['orderIndex'] as num?)?.toInt() ?? 0,
      cashbackType: json['cashbackType']?.toString() ?? 'percentage',
      cashbackPercentage: (json['cashbackPercentage'] as num?)?.toDouble() ?? 5.0,
      cashbackAmount: (json['cashbackAmount'] as num?)?.toDouble() ?? 50.0,
      minimumOrder: (json['minimumOrder'] as num?)?.toDouble() ?? 499.0,
      maximumCashback: (json['maximumCashback'] as num?)?.toDouble() ?? 150.0,
      validity: json['validity']?.toString() ?? '',
      startedDate: json['startedDate']?.toString() ?? '',
      eligibleCustomers: json['eligibleCustomers']?.toString() ?? 'All Customers',
      orderTypes: parsedOrderTypes,
      messageTemplate: json['messageTemplate']?.toString() ?? '',
      metaChannel: json['metaChannel']?.toString() ?? '',
      metaChannelType: json['metaChannelType']?.toString() ?? '',
      metaChannelHeader: json['metaChannelHeader']?.toString() ?? '',
      metaPhoneNumberId: json['metaPhoneNumberId']?.toString() ?? '',
      sendAutoNotification: json['sendAutoNotification'] != false,
      ordersCount: (rawStats?['ordersCount'] as num?)?.toInt() ?? (json['ordersCount'] as num?)?.toInt() ?? 0,
      cashbackGiven: (rawStats?['cashbackGiven'] as num?)?.toDouble() ?? (json['cashbackGiven'] as num?)?.toDouble() ?? 0.0,
      redemptionRate: (rawStats?['redemptionRate'] as num?)?.toDouble() ?? (json['redemptionRate'] as num?)?.toDouble() ?? 0.0,
      membersCount: (rawStats?['membersCount'] as num?)?.toInt() ?? (json['membersCount'] as num?)?.toInt() ?? 0,
    );
  }
}

class LoyaltyBrandingModel {
  final String companyName;
  final String companyLogo;
  final List<LoyaltyProgramModel> programs;
  final List<LoyaltyMetaChannelModel> channels;
  final int members;
  final double totalCashback;
  final int redemptions;
  final double revenue;
  final double? revenueGrowthPercent;

  LoyaltyBrandingModel({
    required this.companyName,
    required this.companyLogo,
    required this.programs,
    this.channels = const [],
    this.members = 0,
    this.totalCashback = 0.0,
    this.redemptions = 0,
    this.revenue = 0.0,
    this.revenueGrowthPercent,
  });

  LoyaltyBrandingModel copyWith({
    String? companyName,
    String? companyLogo,
    List<LoyaltyProgramModel>? programs,
    List<LoyaltyMetaChannelModel>? channels,
    int? members,
    double? totalCashback,
    int? redemptions,
    double? revenue,
    double? revenueGrowthPercent,
    bool clearGrowth = false,
  }) {
    return LoyaltyBrandingModel(
      companyName: companyName ?? this.companyName,
      companyLogo: companyLogo ?? this.companyLogo,
      programs: programs ?? this.programs,
      channels: channels ?? this.channels,
      members: members ?? this.members,
      totalCashback: totalCashback ?? this.totalCashback,
      redemptions: redemptions ?? this.redemptions,
      revenue: revenue ?? this.revenue,
      revenueGrowthPercent: clearGrowth ? null : (revenueGrowthPercent ?? this.revenueGrowthPercent),
    );
  }

  factory LoyaltyBrandingModel.fromJson(Map<String, dynamic> json) {
    final rawPrograms = json['programs'] as List?;
    final programsList = rawPrograms != null
        ? rawPrograms
            .whereType<Map<String, dynamic>>()
            .map((p) => LoyaltyProgramModel.fromJson(p))
            .toList()
        : <LoyaltyProgramModel>[];

    final rawChannels = json['channels'] as List?;
    final channelsList = rawChannels != null
        ? rawChannels
            .whereType<Map<String, dynamic>>()
            .map((c) => LoyaltyMetaChannelModel.fromJson(c))
            .toList()
        : <LoyaltyMetaChannelModel>[];

    final metrics = json['dashboardMetrics'] as Map<String, dynamic>?;

    return LoyaltyBrandingModel(
      companyName: json['companyName']?.toString() ?? '',
      companyLogo: json['companyLogo']?.toString() ?? '',
      programs: programsList,
      channels: channelsList,
      members: (metrics?['members'] as num?)?.toInt() ?? (json['members'] as num?)?.toInt() ?? 0,
      totalCashback: (metrics?['totalCashback'] as num?)?.toDouble() ?? (json['totalCashback'] as num?)?.toDouble() ?? 0.0,
      redemptions: (metrics?['redemptions'] as num?)?.toInt() ?? (json['redemptions'] as num?)?.toInt() ?? 0,
      revenue: (metrics?['revenue'] as num?)?.toDouble() ?? (json['revenue'] as num?)?.toDouble() ?? 0.0,
      revenueGrowthPercent: (metrics?['revenueGrowthPercent'] as num?)?.toDouble() ??
          (json['revenueGrowthPercent'] as num?)?.toDouble(),
    );
  }
}

class LoyaltyDailyChartDataPoint {
  final String date;
  final String day;
  final double redemptions;
  final double revenue;

  LoyaltyDailyChartDataPoint({
    required this.date,
    required this.day,
    this.redemptions = 0.0,
    this.revenue = 0.0,
  });

  factory LoyaltyDailyChartDataPoint.fromJson(Map<String, dynamic> json) {
    return LoyaltyDailyChartDataPoint(
      date: json['date']?.toString() ?? '',
      day: json['day']?.toString() ?? '',
      redemptions: (json['redemptions'] as num?)?.toDouble() ?? 0.0,
      revenue: (json['revenue'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class TopCustomerModel {
  final String phone;
  final String name;
  final int redemptionCount;
  final String badgeText;

  const TopCustomerModel({
    required this.phone,
    this.name = '',
    this.redemptionCount = 0,
    this.badgeText = '',
  });

  factory TopCustomerModel.fromJson(Map<String, dynamic> json) {
    return TopCustomerModel(
      phone: json['phone']?.toString() ?? '+91XXXXXXX00',
      name: json['name']?.toString() ?? '',
      redemptionCount: (json['redemptionCount'] as num?)?.toInt() ?? 1,
      badgeText: json['badgeText']?.toString() ?? '',
    );
  }
}

class RewardScoreboardItem {
  final String rewardText;
  final int claimCount;
  final String rewardType;

  const RewardScoreboardItem({
    required this.rewardText,
    this.claimCount = 0,
    this.rewardType = 'Redeem cash discount',
  });

  factory RewardScoreboardItem.fromJson(Map<String, dynamic> json) {
    return RewardScoreboardItem(
      rewardText: json['rewardText']?.toString() ?? '',
      claimCount: (json['claimCount'] as num?)?.toInt() ?? 0,
      rewardType: json['rewardType']?.toString() ?? 'Redeem cash discount',
    );
  }
}

class RecentActivityModel {
  final String id;
  final String customerPhone;
  final String action; // 'Redeem' or 'Earn'
  final String status; // 'Redeemed' or 'Earned'
  final String points; // '-100' or '+38'
  final String orderType; // 'Quick Payment', 'Takeaway', 'Dine-in'
  final String orderId;
  final String orderNumber;
  final double orderValue;
  final double cashbackAmount;
  final String whatsappStatus;
  final String whatsappMessageId;
  final String whatsappError;
  final String whatsappErrorCode;
  final int whatsappAttempts;
  final String date; // 'Aug 20, 2025 3:10 PM'
  final String createdAt;

  const RecentActivityModel({
    this.id = '',
    required this.customerPhone,
    required this.action,
    this.status = '',
    required this.points,
    required this.orderType,
    this.orderId = '',
    this.orderNumber = '',
    this.orderValue = 0.0,
    this.cashbackAmount = 0.0,
    this.whatsappStatus = 'not_applicable',
    this.whatsappMessageId = '',
    this.whatsappError = '',
    this.whatsappErrorCode = '',
    this.whatsappAttempts = 0,
    required this.date,
    this.createdAt = '',
  });

  factory RecentActivityModel.fromJson(Map<String, dynamic> json) {
    final action = json['action']?.toString() ?? 'Earn';
    final isRedeem = action.toLowerCase().contains('redeem') ||
        (json['status']?.toString().toLowerCase().contains('redeem') ?? false);
    final rawCashback = (json['cashbackAmount'] as num?)?.toDouble();
    final fallbackPts = double.tryParse(
          (json['points']?.toString() ?? '0').replaceAll(RegExp(r'[^0-9.]'), ''),
        ) ??
        0.0;

    return RecentActivityModel(
      id: json['id']?.toString() ?? '',
      customerPhone: json['customerPhone']?.toString() ?? '+91XXXXXXX00',
      action: action,
      status: json['status']?.toString().isNotEmpty == true
          ? json['status'].toString()
          : (isRedeem ? 'Redeemed' : 'Earned'),
      points: json['points']?.toString() ?? '+0',
      orderType: json['orderType']?.toString() ?? 'Dine-in',
      orderId: json['orderId']?.toString() ?? '',
      orderNumber: json['orderNumber']?.toString() ?? '',
      orderValue: (json['orderValue'] as num?)?.toDouble() ?? 0.0,
      cashbackAmount: rawCashback ?? fallbackPts,
      whatsappStatus: json['whatsappStatus']?.toString() ?? 'not_applicable',
      whatsappMessageId: json['whatsappMessageId']?.toString() ?? '',
      whatsappError: json['whatsappError']?.toString() ?? '',
      whatsappErrorCode: json['whatsappErrorCode']?.toString() ?? '',
      whatsappAttempts: (json['whatsappAttempts'] as num?)?.toInt() ?? 0,
      date: json['date']?.toString() ?? '',
      createdAt: json['createdAt']?.toString() ?? '',
    );
  }
}

class CashbackCustomerItemModel {
  final String name;
  final String phone;
  final double cashbackEarned;
  final double cashbackRedeemed;
  final double cashbackBalance;
  final int ordersCount;
  final String lastActivityAt;

  const CashbackCustomerItemModel({
    required this.name,
    required this.phone,
    this.cashbackEarned = 0.0,
    this.cashbackRedeemed = 0.0,
    this.cashbackBalance = 0.0,
    this.ordersCount = 0,
    this.lastActivityAt = '',
  });

  factory CashbackCustomerItemModel.fromJson(Map<String, dynamic> json) {
    final rawName = (json['name'] ?? json['customerName'] ?? '').toString().trim();
    return CashbackCustomerItemModel(
      name: rawName.isNotEmpty ? rawName : 'Customer',
      phone: (json['phone'] ?? json['customerPhone'] ?? '').toString().trim(),
      cashbackEarned: (json['cashbackEarned'] as num?)?.toDouble() ?? 0.0,
      cashbackRedeemed: (json['cashbackRedeemed'] as num?)?.toDouble() ?? 0.0,
      cashbackBalance: (json['cashbackBalance'] as num?)?.toDouble() ?? 0.0,
      ordersCount: (json['ordersCount'] as num?)?.toInt() ?? 0,
      lastActivityAt: json['lastActivityAt']?.toString() ?? '',
    );
  }
}

class CashbackMetricsModel {
  final int totalCustomers;
  final int ordersCount;
  final double cashbackGiven;
  final double cashbackRedeemed;
  final double redemptionRate;
  final double totalRevenue;
  final double? revenueGrowthPercent;
  final double avgRevenuePerRedemption;
  final String dateRangeStart;
  final String dateRangeEnd;
  final List<CashbackCustomerItemModel> customers;

  const CashbackMetricsModel({
    this.totalCustomers = 0,
    this.ordersCount = 0,
    this.cashbackGiven = 0.0,
    this.cashbackRedeemed = 0.0,
    this.redemptionRate = 0.0,
    this.totalRevenue = 0.0,
    this.revenueGrowthPercent,
    this.avgRevenuePerRedemption = 0.0,
    this.dateRangeStart = '',
    this.dateRangeEnd = '',
    this.customers = const [],
  });

  factory CashbackMetricsModel.fromJson(Map<String, dynamic> json) {
    final rawCustomers = json['customers'] as List<dynamic>? ?? const [];
    final parsedCustomers = rawCustomers
        .whereType<Map<String, dynamic>>()
        .map(CashbackCustomerItemModel.fromJson)
        .toList();
    return CashbackMetricsModel(
      totalCustomers: (json['totalCustomers'] as num?)?.toInt() ?? 0,
      ordersCount: (json['ordersCount'] as num?)?.toInt() ?? 0,
      cashbackGiven: (json['cashbackGiven'] as num?)?.toDouble() ?? 0.0,
      cashbackRedeemed: (json['cashbackRedeemed'] as num?)?.toDouble() ?? 0.0,
      redemptionRate: (json['redemptionRate'] as num?)?.toDouble() ?? 0.0,
      totalRevenue: (json['totalRevenue'] as num?)?.toDouble() ?? 0.0,
      revenueGrowthPercent: (json['revenueGrowthPercent'] as num?)?.toDouble(),
      avgRevenuePerRedemption: (json['avgRevenuePerRedemption'] as num?)?.toDouble() ?? 0.0,
      dateRangeStart: json['dateRangeStart']?.toString() ?? '',
      dateRangeEnd: json['dateRangeEnd']?.toString() ?? '',
      customers: parsedCustomers,
    );
  }
}

class ProgramLibraryItemModel {
  final String id;
  final String name;
  final String status; // 'active', 'inactive', 'draft'
  final String createDate;
  final String category; // 'Cashback', 'Visit Made'
  final String channel; // 'Store Visit', 'WhatsApp'
  final List<String> orderTypes;
  final String bannerImageUrl;
  final String logoUrl;
  final String pointsName;
  final int pointsPerVisit;
  final String slogan;
  final String bgGradientStart;
  final String bgGradientEnd;
  final String rewardColorStart;
  final String rewardColorEnd;
  final String starterRewardTitle;
  final String starterRewardSubtext;
  final bool isActive;

  const ProgramLibraryItemModel({
    required this.id,
    required this.name,
    this.status = 'active',
    this.createDate = '',
    this.category = 'Visit Made',
    this.channel = 'Store Visit',
    this.orderTypes = const ['Dine-In', 'Takeaway'],
    this.bannerImageUrl = '',
    this.logoUrl = '',
    this.pointsName = 'Cookie',
    this.pointsPerVisit = 10,
    this.slogan = 'Get rewarded on every purchase',
    this.bgGradientStart = '#4A082F',
    this.bgGradientEnd = '#8E1449',
    this.rewardColorStart = '#0F766E',
    this.rewardColorEnd = '#064E3B',
    this.starterRewardTitle = '🎁 Level 1 Offer',
    this.starterRewardSubtext = 'Starter Reward',
    this.isActive = true,
  });

  factory ProgramLibraryItemModel.fromJson(Map<String, dynamic> json) {
    return ProgramLibraryItemModel(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Loyalty Program',
      status: json['status']?.toString() ?? 'active',
      createDate: json['createDate']?.toString() ?? '',
      category: json['category']?.toString() ?? 'Visit Made',
      channel: json['channel']?.toString() ?? 'Store Visit',
      orderTypes: (json['orderTypes'] as List<dynamic>?)?.map((e) => e.toString()).toList() ??
          const ['Dine-In', 'Takeaway'],
      bannerImageUrl: json['bannerImageUrl']?.toString() ?? '',
      logoUrl: json['logoUrl']?.toString() ?? '',
      pointsName: json['pointsName']?.toString() ?? 'Cookie',
      pointsPerVisit: (json['pointsPerVisit'] as num?)?.toInt() ?? 10,
      slogan: json['slogan']?.toString() ?? 'Get rewarded on every purchase',
      bgGradientStart: json['bgGradientStart']?.toString() ?? '#4A082F',
      bgGradientEnd: json['bgGradientEnd']?.toString() ?? '#8E1449',
      rewardColorStart: json['rewardColorStart']?.toString() ?? '#0F766E',
      rewardColorEnd: json['rewardColorEnd']?.toString() ?? '#064E3B',
      starterRewardTitle: json['starterRewardTitle']?.toString() ?? '🎁 Level 1 Offer',
      starterRewardSubtext: json['starterRewardSubtext']?.toString() ?? 'Starter Reward',
      isActive: json['isActive'] == true || json['status'] == 'active',
    );
  }
}

class LoyaltyPerformanceModel {
  final int activeProgramsCount;
  final int inactiveProgramsCount;
  final int draftProgramsCount;
  final int totalProgramsCount;
  final int healthScore;
  final String healthScoreStatus;
  final String dateRangeText;
  final double totalRevenue;
  final int totalRedemptions;
  final int totalParticipants;
  final String redemptionRate;
  final int pointsRedeemed;
  final int pointsIssued;
  final double avgRewardPerRedemption;
  final List<LoyaltyDailyChartDataPoint> chartData;
  final List<TopCustomerModel> topRedeemingCustomers;
  final List<RewardScoreboardItem> rewardScoreboard;
  final List<RecentActivityModel> recentActivity;
  final List<ProgramLibraryItemModel> programLibrary;

  // Backwards compatible fields
  final int totalMembers;
  final int activeMembers;
  final int rewardsClaimed;
  final String repeatVisitRate;
  final int totalPointsIssued;
  final double totalCashbackGiven;
  final double loyaltyRevenue;
  final String roiPercentage;
  final CashbackMetricsModel cashbackMetrics;

  const LoyaltyPerformanceModel({
    this.activeProgramsCount = 0,
    this.inactiveProgramsCount = 0,
    this.draftProgramsCount = 0,
    this.totalProgramsCount = 0,
    this.healthScore = 0,
    this.healthScoreStatus = 'Healthy score starts from 80+',
    this.dateRangeText = 'Last 7 Days',
    this.totalRevenue = 0.0,
    this.totalRedemptions = 0,
    this.totalParticipants = 0,
    this.redemptionRate = '0%',
    this.pointsRedeemed = 0,
    this.pointsIssued = 0,
    this.avgRewardPerRedemption = 0.0,
    this.chartData = const [],
    this.topRedeemingCustomers = const [],
    this.rewardScoreboard = const [],
    this.recentActivity = const [],
    this.programLibrary = const [],
    this.totalMembers = 0,
    this.activeMembers = 0,
    this.rewardsClaimed = 0,
    this.repeatVisitRate = '0%',
    this.totalPointsIssued = 0,
    this.totalCashbackGiven = 0.0,
    this.loyaltyRevenue = 0.0,
    this.roiPercentage = '0%',
    this.cashbackMetrics = const CashbackMetricsModel(),
  });

  factory LoyaltyPerformanceModel.fromJson(Map<String, dynamic> json) {
    // 1. Status Section
    final statusSec = json['statusSection'] as Map<String, dynamic>?;
    final activeCount = (statusSec?['activeCount'] ?? json['activeProgramsCount']) as num? ?? 0;
    final inactiveCount = (statusSec?['inactiveCount'] ?? json['inactiveProgramsCount']) as num? ?? 0;
    final draftCount = (statusSec?['draftCount'] ?? json['draftProgramsCount']) as num? ?? 0;
    final totalCount = (statusSec?['totalCount'] ?? json['totalProgramsCount']) as num? ?? (activeCount + inactiveCount + draftCount);

    // 2. Health Score Section
    final healthSec = json['healthScoreSection'] as Map<String, dynamic>?;
    final score = (healthSec?['score'] ?? json['healthScore']) as num? ?? 0;
    final scoreStatus = healthSec?['status']?.toString() ?? json['healthScoreStatus']?.toString() ?? 'Healthy score starts from 80+';

    // 3. Overview Section
    final overviewSec = json['overviewSection'] as Map<String, dynamic>?;
    final dateRange = overviewSec?['dateRange']?.toString() ?? json['dateRangeText']?.toString() ?? 'Last 7 Days';
    final revenue = (overviewSec?['totalRevenue'] ?? json['totalRevenue']) as num? ?? 0.0;
    final redemptions = (overviewSec?['totalRedemptions'] ?? json['totalRedemptions']) as num? ?? 0;
    final participants = (overviewSec?['totalParticipants'] ?? json['totalParticipants']) as num? ?? 0;

    // 4. Summary Chart Section
    final chartSec = json['summaryChartSection'] as Map<String, dynamic>?;
    final chartRawList = (chartSec?['chartData'] ?? json['chartData']) as List<dynamic>?;
    final chartList = chartRawList
            ?.map((e) => LoyaltyDailyChartDataPoint.fromJson(e as Map<String, dynamic>))
            .toList() ??
        [];

    // 5. KPI Metrics Section
    final kpiSec = json['kpiMetricsSection'] as Map<String, dynamic>?;
    final rRate = kpiSec?['redemptionRate']?.toString() ?? json['redemptionRate']?.toString() ?? '0%';
    final pRedeemed = (kpiSec?['pointsRedeemed'] ?? json['pointsRedeemed']) as num? ?? 0;
    final pIssued = (kpiSec?['pointsIssued'] ?? json['pointsIssued']) as num? ?? 0;
    final avgReward = (kpiSec?['avgRewardPerRedemption'] ?? json['avgRewardPerRedemption']) as num? ?? 0.0;

    // 6. Top Customers Section
    final topSec = json['topCustomersSection'] as Map<String, dynamic>?;
    final topRawList = (topSec?['customers'] ?? json['topRedeemingCustomers']) as List<dynamic>?;
    final topCustomers = topRawList
            ?.map((e) => TopCustomerModel.fromJson(e as Map<String, dynamic>))
            .toList() ??
        [];

    // 7. Reward Scoreboard Section
    final rewardSec = json['rewardScoreboardSection'] as Map<String, dynamic>?;
    final scoreboardRawList = (rewardSec?['rewards'] ?? json['rewardScoreboard']) as List<dynamic>?;
    final scoreboard = scoreboardRawList
            ?.map((e) => RewardScoreboardItem.fromJson(e as Map<String, dynamic>))
            .toList() ??
        [];

    // 8. Recent Activity Section
    final activitySec = json['recentActivitySection'] as Map<String, dynamic>?;
    final activityRawList = (activitySec?['activities'] ?? json['recentActivity']) as List<dynamic>?;
    final activity = activityRawList
            ?.map((e) => RecentActivityModel.fromJson(e as Map<String, dynamic>))
            .toList() ??
        [];

    // 9. Program Library Section
    final libSec = json['programLibrarySection'] as Map<String, dynamic>?;
    final libRawList = (libSec?['programs'] ?? json['programLibrary']) as List<dynamic>?;
    final lib = libRawList
            ?.map((e) => ProgramLibraryItemModel.fromJson(e as Map<String, dynamic>))
            .toList() ??
        [];

    final cbSec = json['cashbackMetrics'] as Map<String, dynamic>?;
    final cbMetrics = cbSec != null
        ? CashbackMetricsModel.fromJson(cbSec)
        : CashbackMetricsModel(
            totalCustomers: participants.toInt(),
            ordersCount: redemptions.toInt(),
            cashbackGiven: (json['totalCashbackGiven'] as num?)?.toDouble() ?? 0.0,
            totalRevenue: revenue.toDouble(),
            avgRevenuePerRedemption: avgReward.toDouble(),
          );

    return LoyaltyPerformanceModel(
      activeProgramsCount: activeCount.toInt(),
      inactiveProgramsCount: inactiveCount.toInt(),
      draftProgramsCount: draftCount.toInt(),
      totalProgramsCount: totalCount.toInt(),
      healthScore: score.toInt(),
      healthScoreStatus: scoreStatus,
      dateRangeText: dateRange,
      totalRevenue: revenue.toDouble(),
      totalRedemptions: redemptions.toInt(),
      totalParticipants: participants.toInt(),
      redemptionRate: rRate,
      pointsRedeemed: pRedeemed.toInt(),
      pointsIssued: pIssued.toInt(),
      avgRewardPerRedemption: avgReward.toDouble(),
      chartData: chartList,
      topRedeemingCustomers: topCustomers,
      rewardScoreboard: scoreboard,
      recentActivity: activity,
      programLibrary: lib,
      totalMembers: participants.toInt(),
      activeMembers: (overviewSec?['uniqueRedeemingCustomers'] ?? json['activeMembers']) as int? ?? (participants > 0 ? 1 : 0),
      rewardsClaimed: redemptions.toInt(),
      repeatVisitRate: json['repeatVisitRate']?.toString() ?? '0%',
      totalPointsIssued: pIssued.toInt(),
      totalCashbackGiven: (json['totalCashbackGiven'] as num?)?.toDouble() ?? 0.0,
      loyaltyRevenue: revenue.toDouble(),
      roiPercentage: json['roiPercentage']?.toString() ?? '0%',
      cashbackMetrics: cbMetrics,
    );
  }
}

class RewardStageModel {
  final String id;
  final int visitCount;
  final String rewardType;
  final double rewardValue;
  final double minimumPurchase;
  final int expiryDays;
  final String freeItemName;
  final String discountScope;
  final bool minSpendRedemptionEnabled;
  final List<String> applicableProductIds;

  const RewardStageModel({
    required this.id,
    required this.visitCount,
    this.rewardType = 'Redeem cash discount',
    required this.rewardValue,
    this.minimumPurchase = 100.0,
    this.expiryDays = 30,
    this.freeItemName = '',
    this.discountScope = 'Whole bill',
    this.minSpendRedemptionEnabled = false,
    this.applicableProductIds = const [],
  });

  String get rewardDisplayTitle {
    if (rewardType.contains('Free') || rewardType.toLowerCase().contains('free item')) {
      return freeItemName.isNotEmpty ? freeItemName : 'Free Item';
    } else if (rewardType.contains('%') || rewardType.toLowerCase().contains('percent')) {
      final valStr = rewardValue.truncateToDouble() == rewardValue ? rewardValue.toInt().toString() : rewardValue.toStringAsFixed(1);
      return '$valStr% OFF';
    } else if (rewardType.contains('Cashback')) {
      final valStr = rewardValue.truncateToDouble() == rewardValue ? rewardValue.toInt().toString() : rewardValue.toStringAsFixed(2);
      return '₹$valStr Cashback';
    } else if (rewardType.contains('Coupon') || rewardType.contains('Voucher')) {
      final valStr = rewardValue.truncateToDouble() == rewardValue ? rewardValue.toInt().toString() : rewardValue.toStringAsFixed(2);
      return '₹$valStr Voucher';
    } else {
      final valStr = rewardValue.truncateToDouble() == rewardValue ? rewardValue.toInt().toString() : rewardValue.toStringAsFixed(2);
      return '₹$valStr OFF';
    }
  }

  String get previewSubtitle {
    if (freeItemName.isNotEmpty) return freeItemName;
    final valStr = rewardValue.truncateToDouble() == rewardValue ? rewardValue.toInt().toString() : rewardValue.toStringAsFixed(2);
    if (rewardType.contains('%') || rewardType.toLowerCase().contains('percent')) {
      return 'Cheers ! $valStr% off on your purchase.';
    } else if (rewardType.contains('Free') || rewardType.toLowerCase().contains('free item')) {
      return 'Cheers ! Enjoy a free item.';
    } else {
      return 'Cheers ! Rs $valStr off on your purchase.';
    }
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'visitCount': visitCount,
        'rewardType': rewardType,
        'rewardValue': rewardValue,
        'minimumPurchase': minimumPurchase,
        'expiryDays': expiryDays,
        'freeItemName': freeItemName,
        'discountScope': discountScope,
        'minSpendRedemptionEnabled': minSpendRedemptionEnabled,
        'applicableProductIds': applicableProductIds,
      };

  factory RewardStageModel.fromJson(Map<String, dynamic> json) {
    return RewardStageModel(
      id: json['id']?.toString() ?? '',
      visitCount: (json['visitCount'] as num?)?.toInt() ?? 1,
      rewardType: json['rewardType']?.toString() ?? 'Redeem cash discount',
      rewardValue: (json['rewardValue'] as num?)?.toDouble() ?? 100.0,
      minimumPurchase: (json['minimumPurchase'] as num?)?.toDouble() ?? 100.0,
      expiryDays: (json['expiryDays'] as num?)?.toInt() ?? 30,
      freeItemName: json['freeItemName']?.toString() ?? '',
      discountScope: json['discountScope']?.toString() ?? 'Whole bill',
      minSpendRedemptionEnabled: json['minSpendRedemptionEnabled'] == true,
      applicableProductIds: (json['applicableProductIds'] as List?)?.map((e) => e.toString()).toList() ?? const [],
    );
  }

  RewardStageModel copyWith({
    String? id,
    int? visitCount,
    String? rewardType,
    double? rewardValue,
    double? minimumPurchase,
    int? expiryDays,
    String? freeItemName,
    String? discountScope,
    bool? minSpendRedemptionEnabled,
    List<String>? applicableProductIds,
  }) {
    return RewardStageModel(
      id: id ?? this.id,
      visitCount: visitCount ?? this.visitCount,
      rewardType: rewardType ?? this.rewardType,
      rewardValue: rewardValue ?? this.rewardValue,
      minimumPurchase: minimumPurchase ?? this.minimumPurchase,
      expiryDays: expiryDays ?? this.expiryDays,
      freeItemName: freeItemName ?? this.freeItemName,
      discountScope: discountScope ?? this.discountScope,
      minSpendRedemptionEnabled: minSpendRedemptionEnabled ?? this.minSpendRedemptionEnabled,
      applicableProductIds: applicableProductIds ?? this.applicableProductIds,
    );
  }
}

class VisitRewardConfig {
  final String programName;
  final String slogan;
  final String visitTrigger;
  final double triggerMinSpend;
  final int visitCount;
  final String rewardType;
  final double rewardValue;
  final double minimumPurchase;
  final List<RewardStageModel> rewardStages;
  final String bannerImageUrl;
  final String logoUrl;
  final String bgGradientStart;
  final String bgGradientEnd;
  final String rewardColorStart;
  final String rewardColorEnd;
  final String pointsName;
  final int pointsPerVisit;
  final String orderType;
  final String termsNote;
  final bool minSpendConditionEnabled;
  final double minSpendCondition;
  final bool pointEarningGapEnabled;
  final int pointEarningGap;
  final bool maxCashbackLimitEnabled;
  final double maxCashbackLimit;
  final bool bonusPointsEnabled;
  final double bonusPointsAmount;
  final List<String> bonusRequiredFields;
  final String status;
  final bool isActive;
  final bool isConfigured;

  const VisitRewardConfig({
    this.programName = 'THE ROYAL GARDENIA',
    this.slogan = 'Get rewarded on every purchase',
    this.visitTrigger = 'Every Visit',
    this.triggerMinSpend = 100.0,
    this.visitCount = 3,
    this.rewardType = '₹ Discount',
    this.rewardValue = 100.0,
    this.minimumPurchase = 100.0,
    this.rewardStages = const [],
    this.bannerImageUrl = '',
    this.logoUrl = '',
    this.bgGradientStart = '#4A082F',
    this.bgGradientEnd = '#8E1449',
    this.rewardColorStart = '#4A082F',
    this.rewardColorEnd = '#8E1449',
    this.pointsName = 'Cookie',
    this.pointsPerVisit = 10,
    this.orderType = 'Dine-In',
    this.termsNote = 'Terms and conditions apply.\nMinimum purchase of ₹100 required.\n3 offers cannot be clubbed.',
    this.minSpendConditionEnabled = false,
    this.minSpendCondition = 0.0,
    this.pointEarningGapEnabled = false,
    this.pointEarningGap = 24,
    this.maxCashbackLimitEnabled = false,
    this.maxCashbackLimit = 0.0,
    this.bonusPointsEnabled = true,
    this.bonusPointsAmount = 100.0,
    this.bonusRequiredFields = const ['name', 'phone', 'gender', 'birthday', 'anniversary'],
    this.status = 'active',
    this.isActive = true,
    this.isConfigured = false,
  });

  Map<String, dynamic> toJson() => {
        'programName': programName,
        'slogan': slogan,
        'visitTrigger': visitTrigger,
        'triggerMinSpend': triggerMinSpend,
        'visitCount': visitCount,
        'rewardType': rewardType,
        'rewardValue': rewardValue,
        'minimumPurchase': minimumPurchase,
        'rewardStages': rewardStages.map((s) => s.toJson()).toList(),
        'bannerImageUrl': bannerImageUrl,
        'logoUrl': logoUrl,
        'bgGradientStart': bgGradientStart,
        'bgGradientEnd': bgGradientEnd,
        'rewardColorStart': rewardColorStart,
        'rewardColorEnd': rewardColorEnd,
        'pointsName': pointsName,
        'pointsPerVisit': pointsPerVisit,
        'orderType': orderType,
        'termsNote': termsNote,
        'minSpendConditionEnabled': minSpendConditionEnabled,
        'minSpendCondition': minSpendCondition,
        'pointEarningGapEnabled': pointEarningGapEnabled,
        'pointEarningGap': pointEarningGap,
        'maxCashbackLimitEnabled': maxCashbackLimitEnabled,
        'maxCashbackLimit': maxCashbackLimit,
        'bonusPointsEnabled': bonusPointsEnabled,
        'bonusPointsAmount': bonusPointsAmount,
        'bonusRequiredFields': bonusRequiredFields,
        'status': status,
        'isActive': isActive,
        'isConfigured': isConfigured,
      };

  factory VisitRewardConfig.fromJson(Map<String, dynamic> json) {
    final rawStages = json['rewardStages'] as List?;
    final stages = rawStages != null
        ? rawStages
            .whereType<Map<String, dynamic>>()
            .map((s) => RewardStageModel.fromJson(s))
            .toList()
        : <RewardStageModel>[];

    return VisitRewardConfig(
      programName: json['programName']?.toString() ?? 'THE ROYAL GARDENIA',
      slogan: json['slogan']?.toString() ?? 'Get rewarded on every purchase',
      visitTrigger: json['visitTrigger']?.toString() ?? 'Every Visit',
      triggerMinSpend: (json['triggerMinSpend'] as num?)?.toDouble() ?? 100.0,
      visitCount: (json['visitCount'] as num?)?.toInt() ?? 3,
      rewardType: json['rewardType']?.toString() ?? '₹ Discount',
      rewardValue: (json['rewardValue'] as num?)?.toDouble() ?? 100.0,
      minimumPurchase: (json['minimumPurchase'] as num?)?.toDouble() ?? 100.0,
      rewardStages: stages,
      bannerImageUrl: json['bannerImageUrl']?.toString() ?? '',
      logoUrl: json['logoUrl']?.toString() ?? '',
      bgGradientStart: json['bgGradientStart']?.toString() ?? '#4A082F',
      bgGradientEnd: json['bgGradientEnd']?.toString() ?? '#8E1449',
      rewardColorStart: json['rewardColorStart']?.toString() ?? '#4A082F',
      rewardColorEnd: json['rewardColorEnd']?.toString() ?? '#8E1449',
      pointsName: json['pointsName']?.toString() ?? 'Cookie',
      pointsPerVisit: (json['pointsPerVisit'] as num?)?.toInt() ?? 10,
      orderType: json['orderType']?.toString() ?? 'Dine-In',
      termsNote: json['termsNote']?.toString() ??
          'Terms and conditions apply.\nMinimum purchase of ₹100 required.\n3 offers cannot be clubbed.',
      minSpendConditionEnabled: json['minSpendConditionEnabled'] == true,
      minSpendCondition: (json['minSpendCondition'] as num?)?.toDouble() ?? 0.0,
      pointEarningGapEnabled: json['pointEarningGapEnabled'] == true,
      pointEarningGap: (json['pointEarningGap'] as num?)?.toInt() ?? 24,
      maxCashbackLimitEnabled: json['maxCashbackLimitEnabled'] == true,
      maxCashbackLimit: (json['maxCashbackLimit'] as num?)?.toDouble() ?? 0.0,
      bonusPointsEnabled: json['bonusPointsEnabled'] != false,
      bonusPointsAmount: (json['bonusPointsAmount'] as num?)?.toDouble() ?? 100.0,
      bonusRequiredFields: (json['bonusRequiredFields'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const ['name', 'phone', 'gender', 'birthday', 'anniversary'],
      status: json['status']?.toString() ?? 'active',
      isActive: json['isActive'] != false,
      isConfigured: json['isConfigured'] == true,
    );
  }

  VisitRewardConfig copyWith({
    String? programName,
    String? slogan,
    String? visitTrigger,
    double? triggerMinSpend,
    int? visitCount,
    String? rewardType,
    double? rewardValue,
    double? minimumPurchase,
    List<RewardStageModel>? rewardStages,
    String? bannerImageUrl,
    String? logoUrl,
    String? bgGradientStart,
    String? bgGradientEnd,
    String? rewardColorStart,
    String? rewardColorEnd,
    String? pointsName,
    int? pointsPerVisit,
    String? orderType,
    String? termsNote,
    bool? minSpendConditionEnabled,
    double? minSpendCondition,
    bool? pointEarningGapEnabled,
    int? pointEarningGap,
    bool? maxCashbackLimitEnabled,
    double? maxCashbackLimit,
    bool? bonusPointsEnabled,
    double? bonusPointsAmount,
    List<String>? bonusRequiredFields,
    String? status,
    bool? isActive,
    bool? isConfigured,
  }) {
    return VisitRewardConfig(
      programName: programName ?? this.programName,
      slogan: slogan ?? this.slogan,
      visitTrigger: visitTrigger ?? this.visitTrigger,
      triggerMinSpend: triggerMinSpend ?? this.triggerMinSpend,
      visitCount: visitCount ?? this.visitCount,
      rewardType: rewardType ?? this.rewardType,
      rewardValue: rewardValue ?? this.rewardValue,
      minimumPurchase: minimumPurchase ?? this.minimumPurchase,
      rewardStages: rewardStages ?? this.rewardStages,
      bannerImageUrl: bannerImageUrl ?? this.bannerImageUrl,
      logoUrl: logoUrl ?? this.logoUrl,
      bgGradientStart: bgGradientStart ?? this.bgGradientStart,
      bgGradientEnd: bgGradientEnd ?? this.bgGradientEnd,
      rewardColorStart: rewardColorStart ?? this.rewardColorStart,
      rewardColorEnd: rewardColorEnd ?? this.rewardColorEnd,
      pointsName: pointsName ?? this.pointsName,
      pointsPerVisit: pointsPerVisit ?? this.pointsPerVisit,
      orderType: orderType ?? this.orderType,
      termsNote: termsNote ?? this.termsNote,
      minSpendConditionEnabled: minSpendConditionEnabled ?? this.minSpendConditionEnabled,
      minSpendCondition: minSpendCondition ?? this.minSpendCondition,
      pointEarningGapEnabled: pointEarningGapEnabled ?? this.pointEarningGapEnabled,
      pointEarningGap: pointEarningGap ?? this.pointEarningGap,
      maxCashbackLimitEnabled: maxCashbackLimitEnabled ?? this.maxCashbackLimitEnabled,
      maxCashbackLimit: maxCashbackLimit ?? this.maxCashbackLimit,
      bonusPointsEnabled: bonusPointsEnabled ?? this.bonusPointsEnabled,
      bonusPointsAmount: bonusPointsAmount ?? this.bonusPointsAmount,
      bonusRequiredFields: bonusRequiredFields ?? this.bonusRequiredFields,
      status: status ?? this.status,
      isActive: isActive ?? this.isActive,
      isConfigured: isConfigured ?? this.isConfigured,
    );
  }
}

class AvailableRewardStageModel {
  final String id;
  final int requiredPoints;
  final String rewardType;
  final double rewardValue;
  final double minimumPurchase;
  final String freeItemName;
  final bool isUnlocked;

  const AvailableRewardStageModel({
    required this.id,
    required this.requiredPoints,
    this.rewardType = '₹ Discount',
    required this.rewardValue,
    this.minimumPurchase = 100.0,
    required this.freeItemName,
    required this.isUnlocked,
  });

  factory AvailableRewardStageModel.fromJson(Map<String, dynamic> json) {
    return AvailableRewardStageModel(
      id: json['id']?.toString() ?? '',
      requiredPoints: (json['requiredPoints'] as num?)?.toInt() ?? 0,
      rewardType: json['rewardType']?.toString() ?? '₹ Discount',
      rewardValue: (json['rewardValue'] as num?)?.toDouble() ?? 100.0,
      minimumPurchase: (json['minimumPurchase'] as num?)?.toDouble() ?? 100.0,
      freeItemName: json['freeItemName']?.toString() ?? '',
      isUnlocked: json['isUnlocked'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'requiredPoints': requiredPoints,
        'rewardType': rewardType,
        'rewardValue': rewardValue,
        'minimumPurchase': minimumPurchase,
        'freeItemName': freeItemName,
        'isUnlocked': isUnlocked,
      };
}

class CustomerLoyaltyModel {
  final String customerPhone;
  final String customerName;
  final int pointsBalance;
  final double cashbackBalance;
  final double totalCashbackEarned;
  final double totalCashbackRedeemed;
  final int totalVisits;
  final int totalPointsEarned;
  final int totalPointsRedeemed;
  final String pointsName;
  final String programName;
  final bool isProgramActive;
  final bool hasActiveCashback;
  final List<String> orderTypes;
  final List<String> unlockedStages;
  final List<AvailableRewardStageModel> availableStages;

  const CustomerLoyaltyModel({
    required this.customerPhone,
    this.customerName = '',
    this.pointsBalance = 0,
    this.cashbackBalance = 0.0,
    this.totalCashbackEarned = 0.0,
    this.totalCashbackRedeemed = 0.0,
    this.totalVisits = 0,
    this.totalPointsEarned = 0,
    this.totalPointsRedeemed = 0,
    this.pointsName = 'Cookie',
    this.programName = 'THE ROYAL GARDENIA',
    this.isProgramActive = true,
    this.hasActiveCashback = false,
    this.orderTypes = const ['DineIn', 'Takeaway'],
    this.unlockedStages = const [],
    this.availableStages = const [],
  });

  bool get hasUnlockedStages => availableStages.any((s) => s.isUnlocked);
  bool get hasAvailableCashback => cashbackBalance > 0;

  List<AvailableRewardStageModel> get claimableStages =>
      availableStages.where((s) => s.isUnlocked).toList();

  factory CustomerLoyaltyModel.fromJson(Map<String, dynamic> json) {
    final rawStages = json['availableStages'] as List?;
    final stages = rawStages != null
        ? rawStages
            .whereType<Map<String, dynamic>>()
            .map((s) => AvailableRewardStageModel.fromJson(s))
            .toList()
        : <AvailableRewardStageModel>[];

    final rawUnlocked = json['unlockedStages'] as List?;
    final unlocked = rawUnlocked != null
        ? rawUnlocked.map((e) => e.toString()).toList()
        : <String>[];

    final rawOrderTypes = json['orderTypes'] as List?;
    final parsedOrderTypes = rawOrderTypes != null
        ? rawOrderTypes.map((e) => e.toString()).toList()
        : <String>['DineIn', 'Takeaway'];

    return CustomerLoyaltyModel(
      customerPhone: json['customerPhone']?.toString() ?? '',
      customerName: json['customerName']?.toString() ?? '',
      pointsBalance: 0,
      cashbackBalance: (json['cashbackBalance'] as num?)?.toDouble() ?? 0.0,
      totalCashbackEarned: (json['totalCashbackEarned'] as num?)?.toDouble() ?? 0.0,
      totalCashbackRedeemed: (json['totalCashbackRedeemed'] as num?)?.toDouble() ?? 0.0,
      totalVisits: (json['totalVisits'] as num?)?.toInt() ?? 0,
      totalPointsEarned: 0,
      totalPointsRedeemed: 0,
      pointsName: 'Cashback',
      programName: json['programName']?.toString() ?? 'Cashback Rewards',
      isProgramActive: json['isProgramActive'] != false,
      hasActiveCashback: json['hasActiveCashback'] == true,
      orderTypes: parsedOrderTypes,
      unlockedStages: const [],
      availableStages: const [],
    );
  }

  Map<String, dynamic> toJson() => {
        'customerPhone': customerPhone,
        'customerName': customerName,
        'pointsBalance': 0,
        'cashbackBalance': cashbackBalance,
        'totalCashbackEarned': totalCashbackEarned,
        'totalCashbackRedeemed': totalCashbackRedeemed,
        'totalVisits': totalVisits,
        'totalPointsEarned': 0,
        'totalPointsRedeemed': 0,
        'pointsName': 'Cashback',
        'programName': programName,
        'isProgramActive': isProgramActive,
        'hasActiveCashback': hasActiveCashback,
        'orderTypes': orderTypes,
        'unlockedStages': unlockedStages,
        'availableStages': availableStages.map((s) => s.toJson()).toList(),
      };
}

