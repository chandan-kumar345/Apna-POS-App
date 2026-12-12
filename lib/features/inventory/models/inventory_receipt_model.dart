class StockReceiptItemModel {
  final String materialId;
  final String materialName;
  final double purchaseQuantity;
  final String purchaseUnit;
  final double conversionFactor;
  final double baseUnitsReceived;
  final double unitCost;
  final double totalCost;

  const StockReceiptItemModel({
    required this.materialId,
    required this.materialName,
    required this.purchaseQuantity,
    required this.purchaseUnit,
    this.conversionFactor = 1.0,
    this.baseUnitsReceived = 0.0,
    this.unitCost = 0.0,
    this.totalCost = 0.0,
  });

  factory StockReceiptItemModel.fromJson(Map<String, dynamic> json) {
    return StockReceiptItemModel(
      materialId: json['materialId']?.toString() ?? '',
      materialName: json['materialName']?.toString() ?? '',
      purchaseQuantity: (json['purchaseQuantity'] as num?)?.toDouble() ?? 0.0,
      purchaseUnit: json['purchaseUnit']?.toString() ?? 'pcs',
      conversionFactor: (json['conversionFactor'] as num?)?.toDouble() ?? 1.0,
      baseUnitsReceived: (json['baseUnitsReceived'] as num?)?.toDouble() ?? 0.0,
      unitCost: (json['unitCost'] as num?)?.toDouble() ?? 0.0,
      totalCost: (json['totalCost'] as num?)?.toDouble() ?? 0.0,
    );
  }

  Map<String, dynamic> toJson() => {
        'materialId': materialId,
        'materialName': materialName,
        'purchaseQuantity': purchaseQuantity,
        'purchaseUnit': purchaseUnit,
        'conversionFactor': conversionFactor,
        'baseUnitsReceived': baseUnitsReceived,
        'unitCost': unitCost,
        'totalCost': totalCost,
      };
}

class StockReceiptModel {
  final String id;
  final String receiptNumber;
  final String supplierName;
  final String invoiceNumber;
  final DateTime purchaseDate;
  final List<StockReceiptItemModel> items;
  final double subtotalAmount;
  final double taxAmount;
  final double totalAmount;
  final String paymentStatus;
  final String notes;
  final String receivedBy;

  const StockReceiptModel({
    required this.id,
    required this.receiptNumber,
    this.supplierName = '',
    this.invoiceNumber = '',
    required this.purchaseDate,
    this.items = const [],
    this.subtotalAmount = 0.0,
    this.taxAmount = 0.0,
    this.totalAmount = 0.0,
    this.paymentStatus = 'paid',
    this.notes = '',
    this.receivedBy = 'Owner',
  });

  factory StockReceiptModel.fromJson(Map<String, dynamic> json) {
    final total = (json['totalAmount'] as num?)?.toDouble() ?? 0.0;
    final subtotal = (json['subtotalAmount'] as num?)?.toDouble() ?? total;
    return StockReceiptModel(
      id: json['id']?.toString() ?? json['_id']?.toString() ?? '',
      receiptNumber: json['receiptNumber']?.toString() ?? '',
      supplierName: json['supplierName']?.toString() ?? '',
      invoiceNumber: json['invoiceNumber']?.toString() ?? '',
      purchaseDate: json['purchaseDate'] != null
          ? DateTime.tryParse(json['purchaseDate'].toString()) ?? DateTime.now()
          : (json['createdAt'] != null
              ? DateTime.tryParse(json['createdAt'].toString()) ?? DateTime.now()
              : DateTime.now()),
      items: (json['items'] as List<dynamic>?)
              ?.map((e) => StockReceiptItemModel.fromJson(e as Map<String, dynamic>))
              .toList() ??
          const [],
      subtotalAmount: subtotal,
      taxAmount: (json['taxAmount'] as num?)?.toDouble() ?? 0.0,
      totalAmount: total,
      paymentStatus: json['paymentStatus']?.toString() ?? 'paid',
      notes: json['notes']?.toString() ?? '',
      receivedBy: json['receivedBy']?.toString() ?? 'Owner',
    );
  }
}
