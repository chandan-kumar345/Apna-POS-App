import 'package:flutter/material.dart';
import '../../../core/services/whatsapp_chat_service.dart';
import '../screens/send_approved_templates_screen.dart';

/// Wrapped compatibility entry point opening [SendApprovedTemplatesScreen].
class WhatsAppTemplatePickerDialog extends StatelessWidget {
  final WhatsAppChatModel? chat;
  final String? customerPhone;
  final String? customerName;
  final String businessName;
  final Function(WhatsAppMessageModel message)? onTemplateSent;
  final Function(
    String renderedText,
    WhatsAppTemplateModel template,
    List<String> parameters,
  )? onTemplateSelected;

  const WhatsAppTemplatePickerDialog({
    super.key,
    this.chat,
    this.customerPhone,
    this.customerName,
    required this.businessName,
    this.onTemplateSent,
    this.onTemplateSelected,
  });

  /// Open full wrapped Send Approved Templates screen for an existing conversation.
  static Future<void> show({
    required BuildContext context,
    required WhatsAppChatModel chat,
    required String businessName,
    required Function(WhatsAppMessageModel message) onTemplateSent,
  }) {
    return SendApprovedTemplatesScreen.show(
      context: context,
      chat: chat,
      businessName: businessName,
      onTemplateSent: onTemplateSent,
    );
  }

  /// Open full wrapped Send Approved Templates screen to pick & configure a template.
  static Future<void> pick({
    required BuildContext context,
    String? customerPhone,
    String? customerName,
    required String businessName,
    required Function(
      String renderedText,
      WhatsAppTemplateModel template,
      List<String> parameters,
    ) onSelected,
  }) {
    return SendApprovedTemplatesScreen.pick(
      context: context,
      customerPhone: customerPhone,
      customerName: customerName,
      businessName: businessName,
      onSelected: onSelected,
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
      backgroundColor: Colors.transparent,
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 680,
          maxHeight: size.height * 0.92,
        ),
        child: SendApprovedTemplatesScreen(
          chat: chat,
          customerPhone: customerPhone,
          customerName: customerName,
          businessName: businessName,
          embedded: true,
          onTemplateSent: onTemplateSent,
          onTemplateSelected: onTemplateSelected,
        ),
      ),
    );
  }
}
