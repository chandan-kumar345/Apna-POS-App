import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/services/upload_service.dart';
import '../models/raw_material_model.dart';
import '../services/restaurant_inventory_service.dart';
import '../widgets/inventory_ui_components.dart';

class AddRawMaterialScreen extends StatefulWidget {
  final RawMaterialModel? editingMaterial;
  final List<String> availableCategories;
  final List<String> knownSuppliers;
  final RestaurantInventoryService inventoryService;
  final String currencySymbol;

  const AddRawMaterialScreen({
    super.key,
    this.editingMaterial,
    required this.availableCategories,
    this.knownSuppliers = const [],
    required this.inventoryService,
    this.currencySymbol = '₹',
  });

  @override
  State<AddRawMaterialScreen> createState() => _AddRawMaterialScreenState();
}

class _AddRawMaterialScreenState extends State<AddRawMaterialScreen> {
  final _nameCtrl = TextEditingController();
  final _skuCtrl = TextEditingController();
  final _conversionCtrl = TextEditingController();
  final _openingStockCtrl = TextEditingController();
  final _minStockCtrl = TextEditingController();
  final _costCtrl = TextEditingController();
  final _supplierCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  final _customCategoryCtrl = TextEditingController();

  late String _category;
  late String _baseUnit;
  late String _purchaseUnit;
  late String _openingInputUnit;
  late String _minAlertInputUnit;
  late String _inventoryMode;
  String _imageUrl = '';
  bool _isCustomCategory = false;
  bool _isUploadingImage = false;
  bool _isSaving = false;
  String? _localPreviewPath;
  Uint8List? _localPreviewBytes;

  bool get _isEdit => widget.editingMaterial != null;

  List<String> get _categories {
    final set = <String>{
      ...InventoryUiPalette.defaultCategories,
      ...widget.availableCategories.where((c) => c.trim().isNotEmpty && c != 'All'),
    };
    if (_category.trim().isNotEmpty && _category != 'All') {
      set.add(_category);
    }
    return set.toList();
  }

  @override
  void initState() {
    super.initState();
    final edit = widget.editingMaterial;
    _nameCtrl.text = edit?.name ?? '';
    _skuCtrl.text = edit?.sku ?? '';
    _category = (edit?.category.isNotEmpty == true) ? edit!.category : 'Dairy';
    _baseUnit = InventoryUiPalette.baseUnits.contains(edit?.baseUnit) ? edit!.baseUnit : 'g';
    _purchaseUnit = edit?.purchaseUnit.isNotEmpty == true
        ? edit!.purchaseUnit
        : (_baseUnit == 'ml' ? 'L' : (_baseUnit == 'pcs' ? 'pcs' : 'kg'));
    final factor = edit?.conversionFactor ?? (_baseUnit == 'pcs' && _purchaseUnit == 'pcs' ? 1.0 : 1000.0);
    _conversionCtrl.text = _fmtNum(factor);

    // Default alert & opening units cleanly in purchaseUnit when factor > 1 and evenly divisible, else baseUnit
    if (edit != null) {
      if (factor > 1 && edit.minimumStock >= factor && (edit.minimumStock % factor).abs() < 0.01) {
        _minAlertInputUnit = _purchaseUnit;
        _minStockCtrl.text = _fmtNum(edit.minimumStock / factor);
      } else {
        _minAlertInputUnit = _baseUnit;
        _minStockCtrl.text = _fmtNum(edit.minimumStock);
      }
    } else {
      _minAlertInputUnit = _purchaseUnit;
      _minStockCtrl.text = _baseUnit == 'pcs' ? '10' : '5';
    }

    _openingInputUnit = _purchaseUnit;
    _openingStockCtrl.text = edit != null ? _fmtNum(edit.currentStock) : '0';
    _costCtrl.text = edit != null ? _fmtNum(edit.averageUnitCost) : '';
    _supplierCtrl.text = edit?.preferredSupplier ?? '';
    _notesCtrl.text = edit?.notes ?? '';
    _inventoryMode = edit?.inventoryMode ?? 'automatic';
    _imageUrl = edit?.imageUrl ?? '';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _skuCtrl.dispose();
    _conversionCtrl.dispose();
    _openingStockCtrl.dispose();
    _minStockCtrl.dispose();
    _costCtrl.dispose();
    _supplierCtrl.dispose();
    _notesCtrl.dispose();
    _customCategoryCtrl.dispose();
    super.dispose();
  }

  String _fmtNum(double v) {
    if ((v - v.roundToDouble()).abs() < 0.005) return v.round().toString();
    return v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  }

  double get _conversionFactor =>
      (double.tryParse(_conversionCtrl.text.trim()) ?? 1.0).clamp(0.0001, 1000000.0);

  double _toBaseUnits(double val, String inputUnit) {
    if (inputUnit.toLowerCase() == _purchaseUnit.toLowerCase()) {
      return val * _conversionFactor;
    }
    return val;
  }

  void _onBaseUnitChanged(String newBase) {
    setState(() {
      _baseUnit = newBase;
      if (newBase == 'g') {
        _purchaseUnit = 'kg';
        _conversionCtrl.text = '1000';
      } else if (newBase == 'ml') {
        _purchaseUnit = 'L';
        _conversionCtrl.text = '1000';
      } else {
        _purchaseUnit = 'pcs';
        _conversionCtrl.text = '1';
      }
      _openingInputUnit = _purchaseUnit;
      _minAlertInputUnit = _purchaseUnit;
    });
  }

  void _onPurchaseUnitChanged(String newPurchase) {
    setState(() {
      _purchaseUnit = newPurchase;
      if (newPurchase == 'kg' && _baseUnit == 'g') {
        _conversionCtrl.text = '1000';
      } else if (newPurchase == 'L' && _baseUnit == 'ml') {
        _conversionCtrl.text = '1000';
      } else if (newPurchase == _baseUnit) {
        _conversionCtrl.text = '1';
      }
      _openingInputUnit = _purchaseUnit;
      _minAlertInputUnit = _purchaseUnit;
    });
  }

  Future<void> _pickImage() async {
    try {
      final picker = ImagePicker();
      final XFile? picked = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 900,
        maxHeight: 900,
        imageQuality: 82,
      );
      if (picked == null || !mounted) return;

      final bytes = await picked.readAsBytes();
      setState(() {
        _localPreviewBytes = bytes;
        _localPreviewPath = picked.path;
        _isUploadingImage = true;
      });

      final uploadedUrl = await UploadService().uploadImageBytes(
        bytes,
        fileName: picked.name,
        folder: 'products',
      );
      if (!mounted) return;
      setState(() {
        _isUploadingImage = false;
        if (uploadedUrl != null && uploadedUrl.isNotEmpty) {
          _imageUrl = uploadedUrl;
        }
      });
      if (uploadedUrl == null || uploadedUrl.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Image preview kept locally; server upload unavailable right now.'),
            backgroundColor: InventoryUiPalette.amber,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isUploadingImage = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not pick image: $e'),
          backgroundColor: InventoryUiPalette.rose,
        ),
      );
    }
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a material name.'),
          backgroundColor: InventoryUiPalette.rose,
        ),
      );
      return;
    }

    final resolvedCategory = _isCustomCategory && _customCategoryCtrl.text.trim().isNotEmpty
        ? _customCategoryCtrl.text.trim()
        : _category;

    final conv = _conversionFactor;
    final avgCost = double.tryParse(_costCtrl.text.trim()) ?? 0.0;
    final minInput = double.tryParse(_minStockCtrl.text.trim()) ?? 0.0;
    final minBaseUnits = _toBaseUnits(minInput, _minAlertInputUnit);

    final openingInput = double.tryParse(_openingStockCtrl.text.trim()) ?? 0.0;
    final openingBaseUnits = _toBaseUnits(openingInput, _openingInputUnit);

    final payload = <String, dynamic>{
      'name': name,
      'sku': _skuCtrl.text.trim(),
      'category': resolvedCategory,
      'baseUnit': _baseUnit,
      'purchaseUnit': _purchaseUnit,
      'conversionFactor': conv,
      'minimumStock': minBaseUnits,
      if (!_isEdit) 'openingStock': openingBaseUnits,
      if (!_isEdit) 'currentStock': openingBaseUnits,
      'averageUnitCost': avgCost,
      'preferredSupplier': _supplierCtrl.text.trim(),
      'inventoryMode': _inventoryMode,
      'notes': _notesCtrl.text.trim(),
      if (_imageUrl.isNotEmpty) 'imageUrl': _imageUrl,
    };

    setState(() => _isSaving = true);
    try {
      RawMaterialModel? saved;
      if (_isEdit) {
        saved = await widget.inventoryService.updateRawMaterial(
          widget.editingMaterial!.id,
          payload,
        );
      } else {
        saved = await widget.inventoryService.createRawMaterial(payload);
      }
      if (!mounted) return;
      Navigator.pop(context, saved ?? true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_isEdit ? 'Raw material updated successfully' : 'Raw material added successfully'),
          backgroundColor: InventoryUiPalette.emerald,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to save material: $e'),
          backgroundColor: InventoryUiPalette.rose,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final costValue = double.tryParse(_costCtrl.text.trim()) ?? 0.0;
    final perBaseCost = _conversionFactor > 0 ? costValue / _conversionFactor : 0.0;
    final openingInput = double.tryParse(_openingStockCtrl.text.trim()) ?? 0.0;
    final openingBase = _toBaseUnits(openingInput, _openingInputUnit);
    final minInput = double.tryParse(_minStockCtrl.text.trim()) ?? 0.0;
    final minBase = _toBaseUnits(minInput, _minAlertInputUnit);

    final unitOptionsForInputs = <String>{_purchaseUnit, _baseUnit}.toList();

    return InventorySubScreenScaffold(
      title: _isEdit ? 'Edit Raw Material' : 'Add Raw Material',
      isLoading: _isSaving,
      bottomBar: InventoryActionButton(
        label: _isEdit ? 'Update Material' : 'Save Material',
        icon: Icons.check_circle_outline_rounded,
        expand: true,
        backgroundColor: InventoryUiPalette.brightBlue,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        fontSize: 14.5,
        onPressed: _isSaving ? null : _save,
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Image Upload Card (Optional)
            InventoryPorcelainCard(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: _isUploadingImage ? null : _pickImage,
                    child: Container(
                      width: 78,
                      height: 78,
                      decoration: BoxDecoration(
                        color: InventoryUiPalette.sunkenSurface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: InventoryUiPalette.pillBorder, width: 1.4),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(15),
                        child: _buildImagePreview(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Ingredient Photo (Optional)',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: InventoryUiPalette.textDark,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Upload a clear photo for quick visual lookup in raw materials and stock summary.',
                          softWrap: true,
                          style: TextStyle(
                            fontSize: 12,
                            color: InventoryUiPalette.textMuted,
                            height: 1.3,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            InventoryActionButton(
                              label: _isUploadingImage
                                  ? 'Uploading...'
                                  : (_imageUrl.isNotEmpty || _localPreviewBytes != null)
                                      ? 'Change Photo'
                                      : 'Add Image',
                              icon: Icons.add_a_photo_outlined,
                              isSecondary: true,
                              fontSize: 12,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                              onPressed: _isUploadingImage ? null : _pickImage,
                            ),
                            if (_imageUrl.isNotEmpty || _localPreviewBytes != null)
                              InventoryActionButton(
                                label: 'Remove',
                                icon: Icons.delete_outline_rounded,
                                isSecondary: true,
                                fontSize: 12,
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                                onPressed: () => setState(() {
                                  _imageUrl = '';
                                  _localPreviewBytes = null;
                                  _localPreviewPath = null;
                                }),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Identity Card
            InventoryPorcelainCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Basic Information',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: InventoryUiPalette.textDark,
                    ),
                  ),
                  const SizedBox(height: 12),
                  InventoryLabeledField(
                    label: 'Material Name *',
                    child: TextField(
                      controller: _nameCtrl,
                      textCapitalization: TextCapitalization.words,
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                      decoration: inventoryInputDecoration(hint: 'e.g. Mozzarella Cheese, Fresh Paneer'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  LayoutBuilder(
                    builder: (context, c) {
                      final isWide = c.maxWidth >= 520;
                      final categoryField = InventoryLabeledField(
                        label: 'Category *',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            DropdownButtonFormField<String>(
                              key: ValueKey(_isCustomCategory ? '__custom__' : _category),
                              initialValue: _isCustomCategory ? '__custom__' : (_categories.contains(_category) ? _category : _categories.first),
                              isExpanded: true,
                              dropdownColor: Colors.white,
                              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                              decoration: inventoryInputDecoration(),
                              items: [
                                ..._categories.map(
                                  (cat) => DropdownMenuItem(value: cat, child: Text(cat)),
                                ),
                                const DropdownMenuItem(
                                  value: '__custom__',
                                  child: Text('+ Custom Category...'),
                                ),
                              ],
                              onChanged: (v) {
                                setState(() {
                                  if (v == '__custom__') {
                                    _isCustomCategory = true;
                                  } else if (v != null) {
                                    _isCustomCategory = false;
                                    _category = v;
                                  }
                                });
                              },
                            ),
                            if (_isCustomCategory) ...[
                              const SizedBox(height: 8),
                              TextField(
                                controller: _customCategoryCtrl,
                                textCapitalization: TextCapitalization.words,
                                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                                decoration: inventoryInputDecoration(hint: 'Enter new category name'),
                              ),
                            ],
                          ],
                        ),
                      );
                      final skuField = InventoryLabeledField(
                        label: 'SKU Code (Optional)',
                        helperText: 'Leave blank to auto-generate (e.g. RM-0001)',
                        child: TextField(
                          controller: _skuCtrl,
                          textCapitalization: TextCapitalization.characters,
                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                          decoration: inventoryInputDecoration(hint: 'Auto-generated if empty'),
                        ),
                      );

                      if (!isWide) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [categoryField, const SizedBox(height: 12), skuField],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: categoryField),
                          const SizedBox(width: 12),
                          Expanded(child: skuField),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Units & Conversion Card
            InventoryPorcelainCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Units & Conversion',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: InventoryUiPalette.textDark,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Purchase in bulk units (kg / L / box) and consume in recipe base units (g / ml / pcs).',
                    softWrap: true,
                    style: TextStyle(fontSize: 12, color: InventoryUiPalette.textMuted),
                  ),
                  const SizedBox(height: 12),
                  LayoutBuilder(
                    builder: (context, c) {
                      final isWide = c.maxWidth >= 560;
                      final baseField = InventoryLabeledField(
                        label: 'Recipe / Base Unit *',
                        child: DropdownButtonFormField<String>(
                          key: ValueKey(_baseUnit),
                          initialValue: _baseUnit,
                          isExpanded: true,
                          dropdownColor: Colors.white,
                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                          decoration: inventoryInputDecoration(),
                          items: const [
                            DropdownMenuItem(value: 'g', child: Text('Gram (g)')),
                            DropdownMenuItem(value: 'ml', child: Text('Millilitre (ml)')),
                            DropdownMenuItem(value: 'pcs', child: Text('Piece (pcs)')),
                          ],
                          onChanged: (v) {
                            if (v != null) _onBaseUnitChanged(v);
                          },
                        ),
                      );
                      final purchaseField = InventoryLabeledField(
                        label: 'Purchase / Stock Unit *',
                        child: DropdownButtonFormField<String>(
                          key: ValueKey(_purchaseUnit),
                          initialValue: InventoryUiPalette.purchaseUnits.contains(_purchaseUnit)
                              ? _purchaseUnit
                              : InventoryUiPalette.purchaseUnits.first,
                          isExpanded: true,
                          dropdownColor: Colors.white,
                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                          decoration: inventoryInputDecoration(),
                          items: const [
                            DropdownMenuItem(value: 'kg', child: Text('Kilogram (kg)')),
                            DropdownMenuItem(value: 'L', child: Text('Litre (L)')),
                            DropdownMenuItem(value: 'pcs', child: Text('Piece (pcs)')),
                            DropdownMenuItem(value: 'box', child: Text('Box')),
                            DropdownMenuItem(value: 'bag', child: Text('Bag')),
                            DropdownMenuItem(value: 'pack', child: Text('Pack')),
                          ],
                          onChanged: (v) {
                            if (v != null) _onPurchaseUnitChanged(v);
                          },
                        ),
                      );
                      final convField = InventoryLabeledField(
                        label: 'Conversion Rate *',
                        helperText: '1 $_purchaseUnit = ${_fmtNum(_conversionFactor)} $_baseUnit',
                        child: TextField(
                          controller: _conversionCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          onChanged: (_) => setState(() {}),
                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                          decoration: inventoryInputDecoration(suffixText: _baseUnit),
                        ),
                      );

                      if (!isWide) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: baseField),
                                const SizedBox(width: 10),
                                Expanded(child: purchaseField),
                              ],
                            ),
                            const SizedBox(height: 12),
                            convField,
                          ],
                        );
                      }

                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: baseField),
                          const SizedBox(width: 10),
                          Expanded(child: purchaseField),
                          const SizedBox(width: 10),
                          Expanded(child: convField),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Stock, Alert Level & Cost Card
            InventoryPorcelainCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Stock & Pricing',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: InventoryUiPalette.textDark,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (!_isEdit) ...[
                    InventoryLabeledField(
                      label: 'Opening Stock',
                      helperText: 'Converted: ${_fmtNum(openingBase)} $_baseUnit will be recorded',
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _openingStockCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              onChanged: (_) => setState(() {}),
                              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                              decoration: inventoryInputDecoration(hint: '0'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          SizedBox(
                            width: 108,
                            child: DropdownButtonFormField<String>(
                              key: ValueKey(_openingInputUnit),
                              initialValue: unitOptionsForInputs.contains(_openingInputUnit)
                                  ? _openingInputUnit
                                  : _baseUnit,
                              isExpanded: true,
                              dropdownColor: Colors.white,
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                              decoration: inventoryInputDecoration(),
                              items: unitOptionsForInputs
                                  .map((u) => DropdownMenuItem(value: u, child: Text(u)))
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) setState(() => _openingInputUnit = v);
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ] else ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: InventoryUiPalette.sunkenSurface.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: InventoryUiPalette.pillBorder),
                      ),
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 6,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Current Stock on Hand:',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: InventoryUiPalette.textBody),
                          ),
                          Text(
                            widget.editingMaterial!.formattedStock,
                            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: InventoryUiPalette.primaryBlue),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  InventoryLabeledField(
                    label: 'Alert Level (Low Stock Threshold)',
                    helperText: 'Triggers alert below ${_fmtNum(minBase)} $_baseUnit',
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _minStockCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            onChanged: (_) => setState(() {}),
                            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                            decoration: inventoryInputDecoration(hint: '5'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(
                          width: 108,
                          child: DropdownButtonFormField<String>(
                            key: ValueKey(_minAlertInputUnit),
                            initialValue: unitOptionsForInputs.contains(_minAlertInputUnit)
                                ? _minAlertInputUnit
                                : _baseUnit,
                            isExpanded: true,
                            dropdownColor: Colors.white,
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                            decoration: inventoryInputDecoration(),
                            items: unitOptionsForInputs
                                .map((u) => DropdownMenuItem(value: u, child: Text(u)))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setState(() => _minAlertInputUnit = v);
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  InventoryLabeledField(
                    label: 'Cost per Unit (${widget.currencySymbol} / $_purchaseUnit)',
                    helperText: 'Effective recipe base cost: ${widget.currencySymbol}${perBaseCost.toStringAsFixed(3)} / $_baseUnit',
                    child: TextField(
                      controller: _costCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setState(() {}),
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                      decoration: inventoryInputDecoration(
                        hint: 'e.g. 380.00',
                        suffixText: 'per $_purchaseUnit',
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Supplier & Inventory Tracking Toggle Card
            InventoryPorcelainCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Supplier & Tracking Options',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: InventoryUiPalette.textDark,
                    ),
                  ),
                  const SizedBox(height: 12),
                  InventoryLabeledField(
                    label: 'Preferred Supplier (Optional)',
                    child: TextField(
                      controller: _supplierCtrl,
                      textCapitalization: TextCapitalization.words,
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: InventoryUiPalette.textDark),
                      decoration: inventoryInputDecoration(hint: 'e.g. Amul Dairy Distributors'),
                    ),
                  ),
                  if (widget.knownSuppliers.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: widget.knownSuppliers.take(6).map((sup) {
                        return InventoryFilterChip(
                          label: sup,
                          isSelected: _supplierCtrl.text.trim().toLowerCase() == sup.toLowerCase(),
                          onTap: () => setState(() => _supplierCtrl.text = sup),
                        );
                      }).toList(),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: InventoryUiPalette.pillBorder),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Track in Inventory (Auto-Deduct on POS Sale)',
                                softWrap: true,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: InventoryUiPalette.textDark,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                _inventoryMode == 'automatic'
                                    ? 'Mode A: Automatically deducts when linked recipes are sold at POS.'
                                    : 'Mode B: Manual tracking & physical count audits only.',
                                softWrap: true,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: InventoryUiPalette.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Switch.adaptive(
                          value: _inventoryMode == 'automatic',
                          activeTrackColor: InventoryUiPalette.brightBlue,
                          onChanged: (val) => setState(
                            () => _inventoryMode = val ? 'automatic' : 'manual',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  InventoryLabeledField(
                    label: 'Notes (Optional)',
                    child: TextField(
                      controller: _notesCtrl,
                      maxLines: 2,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: InventoryUiPalette.textDark),
                      decoration: inventoryInputDecoration(hint: 'Storage temperature, shelf location, brand preference...'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildImagePreview() {
    if (_localPreviewBytes != null) {
      return Image.memory(_localPreviewBytes!, fit: BoxFit.cover);
    }
    if (!kIsWeb && _localPreviewPath != null) {
      final f = File(_localPreviewPath!);
      if (f.existsSync()) return Image.file(f, fit: BoxFit.cover);
    }
    if (_imageUrl.isNotEmpty) {
      return InventoryRawMaterialAvatar(
        material: RawMaterialModel(
          id: '',
          sku: '',
          name: _nameCtrl.text,
          category: _category,
          imageUrl: _imageUrl,
        ),
        size: 78,
        borderRadius: 15,
      );
    }
    return const Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.add_photo_alternate_outlined, size: 26, color: InventoryUiPalette.primaryBlue),
        SizedBox(height: 4),
        Text(
          'Add Photo',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: InventoryUiPalette.primaryBlue),
        ),
      ],
    );
  }
}
