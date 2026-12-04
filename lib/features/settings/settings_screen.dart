import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/theme/glass_theme.dart';
import '../../core/widgets/glass_widgets.dart';
import '../../core/database/database_service.dart';
import '../../core/models/restaurant_model.dart';
import '../../core/services/sound_service.dart';
import 'printer_settings_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final db = DatabaseService();

  late TextEditingController _nameController;
  late TextEditingController _taglineController;
  late TextEditingController _phoneController;
  late TextEditingController _addressController;
  late TextEditingController _taxController;
  late TextEditingController _upiIdController;

  @override
  void initState() {
    super.initState();
    final rest = db.restaurant;
    _nameController = TextEditingController(text: rest?.name ?? '');
    _taglineController = TextEditingController(text: rest?.tagline ?? '');
    _phoneController = TextEditingController(text: rest?.phone ?? '');
    _addressController = TextEditingController(text: rest?.address ?? '');
    _taxController = TextEditingController(text: rest?.taxRate.toString() ?? '5.0');
    _upiIdController = TextEditingController(text: rest?.upiId ?? 'apnapos@upi');
  }

  @override
  void dispose() {
    _nameController.dispose();
    _taglineController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    _taxController.dispose();
    _upiIdController.dispose();
    super.dispose();
  }

  Future<void> _saveSettings() async {
    final updated = (db.restaurant ?? RestaurantModel(
      id: 'rest_001',
      name: '',
      tagline: '',
      phone: '',
      address: '',
      cuisineType: 'Indian',
    )).copyWith(
      name: _nameController.text.trim(),
      tagline: _taglineController.text.trim(),
      phone: _phoneController.text.trim(),
      address: _addressController.text.trim(),
      taxRate: double.tryParse(_taxController.text) ?? 5.0,
      upiId: _upiIdController.text.trim().isEmpty ? 'apnapos@upi' : _upiIdController.text.trim(),
    );

    await db.updateRestaurantProfile(updated);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Restaurant profile & Payment settings updated successfully!')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 800;

          Widget configSection = GlassContainer(
            padding: const EdgeInsets.all(20),
            borderRadius: 20,
            blurStrength: 16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Restaurant Outlet Configuration',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Colors.white),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Update business name, receipt details, and tax rules',
                  style: TextStyle(fontSize: 12, color: GlassTheme.textMedium),
                ),
                const SizedBox(height: 14),

                // Business ID Key Banner
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF010E2E).withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFF38BDF8).withValues(alpha: 0.35)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.vpn_key_rounded, color: Color(0xFF38BDF8), size: 16),
                      const SizedBox(width: 8),
                      const Text(
                        'Business ID: ',
                        style: TextStyle(
                          color: Color(0xFF94A3B8),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Expanded(
                        child: SelectableText(
                          db.currentBusinessId,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            color: Color(0xFF38BDF8),
                            fontSize: 13.5,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      InkWell(
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: db.currentBusinessId));
                          HapticFeedback.lightImpact();
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              backgroundColor: const Color(0xFF0F172A),
                              behavior: SnackBarBehavior.floating,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              content: Row(
                                children: [
                                  const Icon(Icons.check_circle_outline_rounded, color: Color(0xFF10B981), size: 18),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      'Business ID copied to clipboard: ${db.currentBusinessId}',
                                      style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                ],
                              ),
                              duration: const Duration(seconds: 2),
                            ),
                          );
                        },
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                          decoration: BoxDecoration(
                            color: const Color(0xFF38BDF8).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFF38BDF8).withValues(alpha: 0.4)),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.copy_rounded, color: Color(0xFF38BDF8), size: 13),
                              SizedBox(width: 4),
                              Text(
                                'Copy Key',
                                style: TextStyle(
                                  color: Color(0xFF38BDF8),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                GlassTextField(controller: _nameController, labelText: 'Restaurant Outlet Name', hintText: 'Apna POS Diner'),
                const SizedBox(height: 12),
                GlassTextField(controller: _taglineController, labelText: 'Slogan / Receipt Header Tagline', hintText: 'Taste the Perfection'),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(child: GlassTextField(controller: _phoneController, labelText: 'Contact Phone', hintText: '+91 98765 43210')),
                    const SizedBox(width: 12),
                    Expanded(child: GlassTextField(controller: _taxController, labelText: 'GST / Tax Rate (%)', hintText: '5.0', keyboardType: TextInputType.number)),
                  ],
                ),
                const SizedBox(height: 12),
                GlassTextField(controller: _addressController, labelText: 'Restaurant Address', hintText: 'Connaught Place, New Delhi', maxLines: 2),

                const SizedBox(height: 16),
                const Divider(color: GlassTheme.glassBorder),
                const SizedBox(height: 12),
                const Text(
                  'Payment Methods Configuration',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white),
                ),
                const SizedBox(height: 3),
                const Text(
                  'Add your merchant UPI ID to receive payments directly to your bank account when customers scan QR code.',
                  style: TextStyle(fontSize: 11.5, color: GlassTheme.textMedium),
                ),
                const SizedBox(height: 12),
                GlassTextField(
                  controller: _upiIdController,
                  labelText: 'Merchant UPI VPA ID (to Receive Payments)',
                  hintText: 'e.g. merchant@okicici, 9876543210@paytm',
                  prefixIcon: Icons.qr_code_2_rounded,
                ),

                const SizedBox(height: 20),
                GlassButton(
                  label: 'Save Profile Settings',
                  icon: Icons.save_rounded,
                  height: 44,
                  onPressed: _saveSettings,
                ),
              ],
            ),
          );

          Widget dbHealthSection = GlassContainer(
            padding: const EdgeInsets.all(20),
            borderRadius: 20,
            blurStrength: 16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Database Health & Storage',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                ),
                const SizedBox(height: 12),
                _buildDbStatRow('Engine Type', 'Apna POS Local Database'),
                _buildDbStatRow('Menu Records', '${db.menuItems.length} Dishes'),
                _buildDbStatRow('Tables Registered', '${db.tables.length} Tables'),
                _buildDbStatRow('Total Orders Logged', '${db.orders.length} Bills'),
                _buildDbStatRow('Inventory Items', '${db.inventoryItems.length} Raw Stock Items'),
                const SizedBox(height: 14),
                const Divider(color: GlassTheme.glassBorder),
                const SizedBox(height: 10),

                GlassButton(
                  label: 'Load Sample Demo Data',
                  icon: Icons.restart_alt_rounded,
                  isSecondary: true,
                  height: 42,
                  onPressed: () async {
                    db.seedDemoTestingData();
                    if (!mounted) return;
                    setState(() {});
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Sample demo data loaded successfully!')),
                    );
                  },
                ),
                const SizedBox(height: 16),
                const Divider(color: GlassTheme.glassBorder),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: GlassTheme.primaryCyan.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.volume_up_rounded, color: GlassTheme.primaryCyan, size: 20),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('iOS Premium Click Sound', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                          Text('Click sound & haptic feel on buttons and text fields', style: TextStyle(color: GlassTheme.textMedium, fontSize: 11)),
                        ],
                      ),
                    ),
                    Switch(
                      value: SoundService.soundEnabled,
                      activeThumbColor: GlassTheme.primaryCyan,
                      onChanged: (val) {
                        setState(() {
                          SoundService.setSoundEnabled(val);
                        });
                        if (val) {
                          SoundService.playButtonClick();
                        }
                      },
                    ),
                  ],
                ),
              ],
            ),
          );

          Widget printerSection = GlassContainer(
            padding: const EdgeInsets.all(20),
            borderRadius: 20,
            blurStrength: 16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.print_rounded, color: GlassTheme.primaryCyan, size: 22),
                        SizedBox(width: 10),
                        Text(
                          'Bluetooth Thermal Printer',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                        ),
                      ],
                    ),
                    GlassButton(
                      label: 'Setup Printer',
                      icon: Icons.bluetooth_searching_rounded,
                      height: 36,
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const PrinterSettingsScreen(),
                          ),
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'Pair and connect your mobile phone to a 58mm or 80mm ESC/POS Bluetooth thermal printer for auto-printing bills.',
                  style: TextStyle(fontSize: 11.5, color: GlassTheme.textMedium),
                ),
              ],
            ),
          );

          if (isNarrow) {
            return Column(
              children: [
                configSection,
                const SizedBox(height: 14),
                printerSection,
                const SizedBox(height: 14),
                dbHealthSection,
              ],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: Column(
                  children: [
                    configSection,
                    const SizedBox(height: 14),
                    printerSection,
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(flex: 2, child: dbHealthSection),
            ],
          );
        },
      ),
    ),
  );
}

  Widget _buildDbStatRow(String key, String val) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(key, style: const TextStyle(color: GlassTheme.textMedium, fontSize: 12)),
          Text(val, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)),
        ],
      ),
    );
  }
}
