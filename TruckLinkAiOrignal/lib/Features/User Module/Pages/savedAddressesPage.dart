import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/locationModel.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/savedAddressModel.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/mapscreenpage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Services/savedAddressService.dart';

class SavedAddressesPage extends StatefulWidget {
  final bool isPickerMode;
  final String? pickerTitle;

  const SavedAddressesPage({
    super.key,
    this.isPickerMode = false,
    this.pickerTitle,
  });

  @override
  State<SavedAddressesPage> createState() => _SavedAddressesPageState();
}

class _SavedAddressesPageState extends State<SavedAddressesPage> {
  final SavedAddressService _service = SavedAddressService();

  String get _uid => FirebaseAuth.instance.currentUser?.uid ?? '';

  Future<void> _openAddressEditor({SavedAddressModel? existing}) async {
    if (_uid.isEmpty) return;

    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _AddressEditorSheet(
        uid: _uid,
        existing: existing,
        service: _service,
      ),
    );

    if (result == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(existing == null ? 'Address saved successfully.' : 'Address updated successfully.'),
          backgroundColor: Appcolors.tertiaryGreen,
        ),
      );
    }
  }

  Future<void> _confirmDelete(SavedAddressModel item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Address', style: TextStyle(fontWeight: FontWeight.w800)),
        content: Text('Remove "${item.title}" (${item.city}) from your saved addresses?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await _service.deleteAddress(_uid, item.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Address deleted.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);

    return Scaffold(
      appBar: HciAppBar(
        title: widget.isPickerMode
            ? (widget.pickerTitle ?? 'Select Saved Address')
            : 'Saved addresses',
        actions: [
          HciHeaderPill(
            onTap: () => _openAddressEditor(),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.add_rounded, size: 15, color: Colors.white),
                SizedBox(width: 4),
                Text(
                  'Add',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: p.accent,
        foregroundColor: Colors.white,
        onPressed: () => _openAddressEditor(),
        icon: const Icon(Icons.add_location_alt_outlined),
        label: Text(
          'Add Address',
          style: AppTextStyles.display(size: 13.5, weight: FontWeight.w700, color: Colors.white),
        ),
      ),
      body: HciModuleCanvas(
        child: _uid.isEmpty
            ? Center(
                child: Text(
                  'Please sign in to access saved addresses.',
                  style: AppTextStyles.body(color: p.textSecondary),
                ),
              )
            : StreamBuilder<List<SavedAddressModel>>(
                stream: _service.watchAddresses(_uid),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting &&
                      !snapshot.hasData) {
                    return Center(
                      child: CircularProgressIndicator(color: p.accent),
                    );
                  }

                  final addresses = snapshot.data ?? [];
                  if (addresses.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 78,
                              height: 78,
                              decoration: BoxDecoration(
                                color: p.accentSoft,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.bookmark_border_rounded,
                                size: 36,
                                color: p.accent,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              'No Saved Addresses Yet',
                              style: AppTextStyles.display(size: 17, weight: FontWeight.w800, color: p.textPrimary),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Add your Home, Office, or Warehouse locations for faster shipment booking.',
                              textAlign: TextAlign.center,
                              style: AppTextStyles.body(color: p.textSecondary),
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  return ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 92),
                    itemCount: addresses.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final item = addresses[index];
                      return _SavedAddressCard(
                        item: item,
                        isPickerMode: widget.isPickerMode,
                        onTap: () {
                          if (widget.isPickerMode) {
                            Navigator.pop(context, item);
                          } else {
                            _openAddressEditor(existing: item);
                          }
                        },
                        onEdit: () => _openAddressEditor(existing: item),
                        onDelete: () => _confirmDelete(item),
                        onSetDefault: () async {
                          await _service.setDefaultAddress(_uid, item.id);
                        },
                      );
                    },
                  );
                },
              ),
      ),
    );
  }
}

class _SavedAddressCard extends StatelessWidget {
  final SavedAddressModel item;
  final bool isPickerMode;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onSetDefault;

  const _SavedAddressCard({
    required this.item,
    required this.isPickerMode,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
    required this.onSetDefault,
  });

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);

    return HciCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      borderColor: item.isDefault ? p.accent.withValues(alpha: 0.45) : p.border,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: p.accentSoft,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(Icons.location_on_rounded, color: p.accent, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            item.title,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.display(size: 14.5, weight: FontWeight.w700, color: p.textPrimary),
                          ),
                        ),
                        if (item.isDefault) ...[
                          const SizedBox(width: 8),
                          const HciStatusBadge(
                            label: 'Default',
                            tone: HciBadgeTone.ok,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.city.isNotEmpty ? item.city : 'City not specified',
                      style: AppTextStyles.body(size: 12, weight: FontWeight.w600, color: p.accent),
                    ),
                  ],
                ),
              ),
              if (isPickerMode)
                Icon(Icons.check_circle_outline_rounded, color: p.accent)
              else
                PopupMenuButton<String>(
                  onSelected: (val) {
                    if (val == 'default') onSetDefault();
                    if (val == 'edit') onEdit();
                    if (val == 'delete') onDelete();
                  },
                    itemBuilder: (_) => [
                      if (!item.isDefault)
                        const PopupMenuItem(value: 'default', child: Text('Set as Default')),
                      const PopupMenuItem(value: 'edit', child: Text('Edit Address')),
                      const PopupMenuItem(
                        value: 'delete',
                        child: Text('Delete', style: TextStyle(color: Colors.redAccent)),
                      ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              item.address,
              style: AppTextStyles.body(size: 13, color: p.textPrimary, height: 1.35),
            ),
            if (item.details.trim().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                item.details,
                style: AppTextStyles.body(size: 12, color: p.textSecondary),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              'GPS: ${item.latitude.toStringAsFixed(5)}, ${item.longitude.toStringAsFixed(5)}',
              style: AppTextStyles.body(size: 11, weight: FontWeight.w500, color: p.textMuted),
            ),
          ],
        ),
      );
  }
}

class _AddressEditorSheet extends StatefulWidget {
  final String uid;
  final SavedAddressModel? existing;
  final SavedAddressService service;

  const _AddressEditorSheet({
    required this.uid,
    this.existing,
    required this.service,
  });

  @override
  State<_AddressEditorSheet> createState() => _AddressEditorSheetState();
}

class _AddressEditorSheetState extends State<_AddressEditorSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleCtrl;
  late final TextEditingController _cityCtrl;
  late final TextEditingController _addressCtrl;
  late final TextEditingController _detailsCtrl;
  double _lat = 0.0;
  double _lng = 0.0;
  bool _isDefault = false;
  bool _saving = false;

  static const List<String> _presets = ['Home', 'Office', 'Warehouse', 'Shop'];

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.existing?.title ?? 'Home');
    _cityCtrl = TextEditingController(text: widget.existing?.city ?? '');
    _addressCtrl = TextEditingController(text: widget.existing?.address ?? '');
    _detailsCtrl = TextEditingController(text: widget.existing?.details ?? '');
    _lat = widget.existing?.latitude ?? 0.0;
    _lng = widget.existing?.longitude ?? 0.0;
    _isDefault = widget.existing?.isDefault ?? false;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _cityCtrl.dispose();
    _addressCtrl.dispose();
    _detailsCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickOnMap() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MapPickerScreen(
          initialLocation: (_lat != 0.0 || _lng != 0.0) ? LatLng(_lat, _lng) : null,
        ),
      ),
    );

    if (result is LocationModel && mounted) {
      setState(() {
        _cityCtrl.text = result.city;
        _addressCtrl.text = result.address;
        _lat = result.latitude;
        _lng = result.longitude;
      });
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_lat == 0.0 && _lng == 0.0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please pick the exact location on map to capture GPS coordinates.'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      await widget.service.saveAddress(
        uid: widget.uid,
        existingId: widget.existing?.id,
        title: _titleCtrl.text,
        address: _addressCtrl.text,
        city: _cityCtrl.text,
        latitude: _lat,
        longitude: _lng,
        details: _detailsCtrl.text,
        isDefault: _isDefault,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save address: $e'), backgroundColor: Colors.redAccent),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 18, 20, bottomInset + 20),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    widget.existing == null ? 'Add Saved Address' : 'Edit Saved Address',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context, false),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: _presets.map((preset) {
                  final selected = _titleCtrl.text.trim().toLowerCase() == preset.toLowerCase();
                  return ChoiceChip(
                    label: Text(preset),
                    selected: selected,
                    onSelected: (_) => setState(() => _titleCtrl.text = preset),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _titleCtrl,
                decoration: const InputDecoration(
                  labelText: 'Address Title (e.g. Home, Office, Warehouse)',
                  prefixIcon: Icon(Icons.label_outline_rounded),
                ),
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Title is required' : null,
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _pickOnMap,
                  icon: const Icon(Icons.map_outlined),
                  label: Text(
                    (_lat == 0.0 && _lng == 0.0)
                        ? 'Pick Location on Map (Required)'
                        : 'Update Map Pin (${_lat.toStringAsFixed(4)}, ${_lng.toStringAsFixed(4)})',
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _cityCtrl,
                decoration: const InputDecoration(
                  labelText: 'City',
                  prefixIcon: Icon(Icons.location_city_outlined),
                ),
                validator: (v) => (v == null || v.trim().isEmpty) ? 'City is required' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _addressCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Complete Address',
                  prefixIcon: Icon(Icons.place_outlined),
                ),
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Address is required' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _detailsCtrl,
                decoration: const InputDecoration(
                  labelText: 'Additional Details (Optional: Gate #, Floor, Landmark)',
                  prefixIcon: Icon(Icons.notes_outlined),
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Set as default address', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                value: _isDefault,
                onChanged: (v) => setState(() => _isDefault = v),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Appcolors.primaryBlue,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : Text(
                          widget.existing == null ? 'Save Address' : 'Update Address',
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

