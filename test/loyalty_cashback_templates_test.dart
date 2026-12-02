import 'package:flutter_test/flutter_test.dart';
import 'package:apna_pos/core/models/order_model.dart';
import 'package:apna_pos/core/services/whatsapp_chat_service.dart';

void main() {
  group('Cashback Utility WhatsApp Templates & Order Loyalty Metadata', () {
    test('OrderModel serializes and restores loyalty cashback redemption fields', () {
      final order = OrderModel(
        id: 'ORD-101',
        orderNumber: 'ORD-101',
        orderType: OrderType.dineIn,
        tableNumber: 'T04',
        status: OrderStatus.completed,
        items: const [],
        subtotal: 460,
        taxAmount: 0,
        discountAmount: 60,
        totalAmount: 400,
        createdAt: '2026-12-03T01:00:00Z',
        loyaltyDiscountAmount: 60,
        loyaltyPointsRedeemed: 60,
        loyaltyStageId: 'cashback_custom',
      );

      final json = order.toJson();
      expect(json['loyaltyDiscountAmount'], 60.0);
      expect(json['loyaltyPointsRedeemed'], 60);
      expect(json['loyaltyStageId'], 'cashback_custom');

      final decoded = OrderModel.fromJson(json);
      expect(decoded.loyaltyDiscountAmount, 60.0);
      expect(decoded.loyaltyPointsRedeemed, 60);
      expect(decoded.loyaltyStageId, 'cashback_custom');

      final copied = decoded.copyWith(loyaltyDiscountAmount: 80, loyaltyPointsRedeemed: 80);
      expect(copied.loyaltyDiscountAmount, 80.0);
      expect(copied.loyaltyPointsRedeemed, 80);
      expect(copied.loyaltyStageId, 'cashback_custom');
    });

    test('WhatsAppChatService includes UTILITY templates for cashback earned and redeemed', () async {
      final service = WhatsAppChatService();
      final templates = await service.getApprovedTemplates();

      final earned = templates.where((t) => t.name == 'loyalty_cashback_earned').firstOrNull;
      final redeemed = templates.where((t) => t.name == 'loyalty_cashback_redeemed').firstOrNull;

      expect(earned, isNotNull);
      expect(earned!.category, 'UTILITY');
      expect(earned.body, contains('Cashback Earned:'));
      expect(earned.body, contains('Updated Balance:'));
      expect(earned.body, contains('confirms the cashback activity associated with your transaction'));
      expect(earned.parameters.length, 4);

      expect(redeemed, isNotNull);
      expect(redeemed!.category, 'UTILITY');
      expect(redeemed.body, contains('Cashback Redeemed:'));
      expect(redeemed.body, contains('Cashback Earned:'));
      expect(redeemed.body, contains('Updated Balance:'));
      expect(redeemed.body, contains('confirms the cashback activity associated with your transaction'));
      expect(redeemed.parameters.length, 4);
    });
  });
}
