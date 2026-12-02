import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/locationModel.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/savedAddressModel.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/brokerselectionpage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/mapscreenpage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/savedAddressesPage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Services/savedAddressService.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/CreateReqBloc/createReqcubit.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/CreateReqBloc/createReqstate.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/userBloc/usercubit.dart';


class CreateOrderPage extends StatefulWidget {
  const CreateOrderPage({super.key});

  @override
  State<CreateOrderPage> createState() => _CreateOrderPageState();
}

class _CreateOrderPageState extends State<CreateOrderPage> {
  TextEditingController itemTypeController = TextEditingController();
  TextEditingController weightController = TextEditingController();
  TextEditingController quantityController = TextEditingController();
  TextEditingController additionalDetailsController = TextEditingController();
  TextEditingController pickupCompLocation = TextEditingController();
  TextEditingController dropCompLocation = TextEditingController();
  TextEditingController pickupCityLocation = TextEditingController();
  TextEditingController dropCityLocation = TextEditingController();
  String uid = '';
  String selectedItemType = '';
  String selectedVehicleType = '';
  String pickupCity = '';
  String pickupComp = '';
  String dropCity = '';
  String dropComp = '';
  double pickupLat = 0;
  double pickupLng = 0;

  double dropLat = 0;
  double dropLng = 0;
  final List<String> itemTypes = [
    "Furniture",
    "Plastic",
    "Glass",
    "Iron",
    "Machinery",
    "Other",
  ];
  final List<String> vehicleTypes = [
    "Truck",
    "Van",
    "Trailer",
    "Container",
    "PickUp Truck",
    "Shahzore",
    "Loader Rickshaw",
    "Other",
  ];

  @override
  void initState() {
    super.initState();
    _loadUser();
  }

  @override
  void dispose() {
    itemTypeController.dispose();
    weightController.dispose();
    quantityController.dispose();
    additionalDetailsController.dispose();
    pickupCompLocation.dispose();
    dropCompLocation.dispose();
    pickupCityLocation.dispose();
    dropCityLocation.dispose();
    super.dispose();
  }

  Future<void> _loadUser() async {
    await context.read<UserCubit>().fetchUserData();

    if (!mounted) return;

    setState(() {
      uid = context.read<UserCubit>().userId;
    });
  }

  Future<void> _selectLocation({required bool isPickup}) async {
    final theme = Theme.of(context);
    final String? choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: theme.cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isPickup ? 'Select Pickup Location' : 'Select Drop-off Location',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Choose a saved location or pick a new one on the map.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: theme.dividerColor.withValues(alpha: 0.6)),
                  ),
                  leading: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Appcolors.primaryBlue.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.bookmark_outline_rounded, color: Appcolors.primaryBlue),
                  ),
                  title: const Text('Saved Address', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('Choose from your saved Home, Office, or Warehouse locations'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(sheetCtx, 'saved'),
                ),
                const SizedBox(height: 12),
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: theme.dividerColor.withValues(alpha: 0.6)),
                  ),
                  leading: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Appcolors.secondaryPurple.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.add_location_alt_outlined, color: Appcolors.secondaryPurple),
                  ),
                  title: const Text('New Address', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('Search or pin a new location on the map'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(sheetCtx, 'new'),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (!mounted || choice == null) return;

    if (choice == 'saved') {
      final picked = await Navigator.push<SavedAddressModel>(
        context,
        MaterialPageRoute(
          builder: (_) => SavedAddressesPage(
            isPickerMode: true,
            pickerTitle: isPickup ? 'Saved Pickup Addresses' : 'Saved Drop-off Addresses',
          ),
        ),
      );
      if (picked != null && mounted) {
        final loc = picked.toLocationModel();
        setState(() {
          if (isPickup) {
            pickupCity = loc.city;
            pickupComp = loc.address;
            pickupLat = loc.latitude;
            pickupLng = loc.longitude;
          } else {
            dropCity = loc.city;
            dropComp = loc.address;
            dropLat = loc.latitude;
            dropLng = loc.longitude;
          }
        });
      }
      return;
    }

    // OPTION 2: New Address -> open MapPickerScreen
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const MapPickerScreen(),
      ),
    );

    if (result is LocationModel && mounted) {
      setState(() {
        if (isPickup) {
          pickupCity = result.city;
          pickupComp = result.address;
          pickupLat = result.latitude;
          pickupLng = result.longitude;
        } else {
          dropCity = result.city;
          dropComp = result.address;
          dropLat = result.latitude;
          dropLng = result.longitude;
        }
      });

      // Optional save prompt (user is free to skip and use without saving)
      if (uid.isNotEmpty) {
        await _promptOptionalSave(result);
      }
    }
  }

  Future<void> _promptOptionalSave(LocationModel loc) async {
    final titleCtrl = TextEditingController(text: 'Warehouse');
    final shouldSave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Save This Address?', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${loc.city} — ${loc.address}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12.5),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: titleCtrl,
              decoration: const InputDecoration(
                labelText: 'Title (optional, e.g. Home, Office)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Use Without Saving'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Appcolors.primaryBlue,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save Address'),
          ),
        ],
      ),
    );

    final title = titleCtrl.text.trim().isEmpty ? 'Saved Location' : titleCtrl.text.trim();
    titleCtrl.dispose();

    if (shouldSave == true && uid.isNotEmpty) {
      try {
        await SavedAddressService().saveAddress(
          uid: uid,
          title: title,
          address: loc.address,
          city: loc.city,
          latitude: loc.latitude,
          longitude: loc.longitude,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Saved "$title" to Saved Addresses.'),
              backgroundColor: Appcolors.tertiaryGreen,
              duration: const Duration(seconds: 2),
            ),
          );
        }
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final bool isMobile = width < 600;
            final double horizontalPadding = isMobile ? 22 : width * 0.12;

            return SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: horizontalPadding,
                vertical: 15,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // -------- Header (no back arrow, same as before) --------
                  Text(
                    "Create Order",
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: onSurface,
                    ),
                  ),

                  SizedBox(height: isMobile ? 24 : 30),

                  // -------- Pickup Location --------
                  const _SectionLabel("Pickup Location"),
                  const SizedBox(height: 10),
                  _LocationCard(
                    icon: Icons.trip_origin,
                    color: Appcolors.primaryBlue,
                    city: pickupCity.isEmpty ? "Select Pickup City" : pickupCity,
                    address: pickupComp.isEmpty ? "Tap to choose Saved Address or Map" : pickupComp,
                    latitude: pickupLat != 0.0 ? pickupLat : null,
                    longitude: pickupLng != 0.0 ? pickupLng : null,
                    onTap: () => _selectLocation(isPickup: true),
                  ),

                  SizedBox(height: isMobile ? 24 : 30),

                  // -------- Drop Location --------
                  const _SectionLabel("Drop Location"),
                  const SizedBox(height: 10),
                  _LocationCard(
                    icon: Icons.location_on,
                    color: Appcolors.secondaryPurple,
                    city: dropCity.isEmpty ? "Select Drop City" : dropCity,
                    address: dropComp.isEmpty ? "Tap to choose Saved Address or Map" : dropComp,
                    latitude: dropLat != 0.0 ? dropLat : null,
                    longitude: dropLng != 0.0 ? dropLng : null,
                    onTap: () => _selectLocation(isPickup: false),
                  ),


                  SizedBox(height: isMobile ? 24 : 30),

                  // -------- Item Details --------
                  const _SectionLabel("Item Details"),
                  const SizedBox(height: 12),

                  DropdownButtonFormField<String>(
                    initialValue: selectedItemType.isEmpty ? null : selectedItemType,
                    decoration: InputDecoration(
                      labelText: "Item Type",
                      hintText: "Select Item Type",
                      prefixIcon: const Icon(Icons.inventory_2_outlined),
                      filled: true,
                      fillColor: theme.cardColor,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 16,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide.none,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide(
                          color: theme.dividerColor.withValues(alpha: 0.4),
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide(
                          color: Appcolors.primaryBlue,
                          width: 1.6,
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.keyboard_arrow_down_rounded),
                    borderRadius: BorderRadius.circular(16),
                    dropdownColor: theme.cardColor,
                    isExpanded: true,
                    items: itemTypes.map((type) {
                      return DropdownMenuItem<String>(
                        value: type,
                        child: Text(
                          type,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      );
                    }).toList(),
                    onChanged: (value) {
                      setState(() {
                        selectedItemType = value!;
                      });
                    },
                  ),

                  const SizedBox(height: 14),

                  // -------- Weight / Quantity (same controllers) --------
                  Row(
                    children: [
                      Expanded(
                        child: _InlineField(
                          controller: weightController,
                          label: "Weight",
                          hintText: "kg",
                          keyboardType: TextInputType.number,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _InlineField(
                          controller: quantityController,
                          label: "Quantity",
                          hintText: "Units",
                          keyboardType: TextInputType.number,
                        ),
                      ),
                    ],
                  ),

                  SizedBox(height: isMobile ? 24 : 30),
                  const _SectionLabel("Transportation Details"),
                  const SizedBox(height: 12),

                  DropdownButtonFormField<String>(
                    initialValue: selectedVehicleType.isEmpty ? null : selectedVehicleType,
                    decoration: InputDecoration(
                      labelText: "Vehicle Type",
                      hintText: "Select Vehicle Type",
                      prefixIcon: const Icon(Icons.fire_truck_sharp),
                      filled: true,
                      fillColor: theme.cardColor,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 16,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide.none,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide(
                          color: theme.dividerColor.withValues(alpha: 0.4),
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide(
                          color: Appcolors.primaryBlue,
                          width: 1.6,
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.keyboard_arrow_down_rounded),
                    borderRadius: BorderRadius.circular(16),
                    dropdownColor: theme.cardColor,
                    isExpanded: true,
                    items: vehicleTypes.map((type) {
                      return DropdownMenuItem<String>(
                        value: type,
                        child: Text(
                          type,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      );
                    }).toList(),
                    onChanged: (value) {
                      setState(() {
                        selectedVehicleType = value!;
                      });
                    },
                  ),

                  const SizedBox(height: 14),

                  // -------- Additional Details --------
                  const _SectionLabel("Additional Details"),
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    height: 110,
                    decoration: BoxDecoration(
                      color: theme.cardColor,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.04),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: TextField(
                      controller: additionalDetailsController,
                      maxLines: null,
                      expands: true,
                      style: TextStyle(fontSize: 13.5, color: onSurface),
                      decoration: InputDecoration(
                        filled: false,
                        hintText:
                            "Any specific instructions or details about the shipment",
                        hintStyle: TextStyle(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontSize: 12.5,
                        ),
                        contentPadding: const EdgeInsets.all(14),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                      ),
                    ),
                  ),

                  SizedBox(height: isMobile ? 26 : 32),

                  // -------- Continue (same validation/cubit logic) --------
                  BlocBuilder<CreateReqCubit, CreateReqState>(
                    builder: (context, state) {
                      final isLoading = state is CreateReqLoadingState;

                      return SizedBox(
                        width: double.infinity,
                        height: 54,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Appcolors.primaryBlue,
                            disabledBackgroundColor: Appcolors.primaryBlue
                                .withValues(alpha: 0.6),
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(28),
                            ),
                          ),
                          onPressed: isLoading
                              ? null
                              : () async {
                                  final isWeightValid =
                                      int.tryParse(
                                            weightController.text.trim(),
                                          ) !=
                                          null &&
                                      int.tryParse(
                                            weightController.text.trim(),
                                          )! >
                                          0;

                                  final isQuantityValid =
                                      int.tryParse(
                                            quantityController.text.trim(),
                                          ) !=
                                          null &&
                                      int.tryParse(
                                            quantityController.text.trim(),
                                          )! >
                                          0;

                                  if (uid.isEmpty ||
                                      pickupCity.isEmpty ||
                                      pickupComp.isEmpty ||
                                      dropCity.isEmpty ||
                                      dropComp.isEmpty ||
                                      selectedItemType.isEmpty ||
                                      selectedVehicleType.isEmpty ||
                                      weightController.text.trim().isEmpty ||
                                      quantityController.text
                                          .trim()
                                          .isEmpty ||
                                      !isWeightValid ||
                                      !isQuantityValid) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          "Please fill all the fields",
                                        ),
                                      ),
                                    );
                                    return;
                                  }

                                  await context
                                      .read<CreateReqCubit>()
                                      .createInitialRequest(
                                        uid,
                                        pickupCity,
                                        dropCity,
                                        pickupComp,
                                        dropComp,
                                        selectedItemType,
                                        selectedVehicleType,
                                        additionalDetailsController.text,
                                        int.tryParse(weightController.text) ??
                                            0,
                                        int.tryParse(
                                              quantityController.text,
                                            ) ??
                                            0,
                                        pickupLat: pickupLat,
                                        pickupLng: pickupLng,
                                        dropLat: dropLat,
                                        dropLng: dropLng,
                                      );

                                  if (!context.mounted) return;

                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => BrokerSelectionPage(
                                        requiredVehicleType: selectedVehicleType,
                                      ),
                                    ),
                                  );
                                },
                          child: isLoading
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.4,
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      Colors.white,
                                    ),
                                  ),
                                )
                              : const Text(
                                  "Continue",
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                        ),
                      );
                    },
                  ),

                  const SizedBox(height: 24),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

// =====================================================================
// UI-only helper widgets below, matching the rest of the app's theme.
// No business logic lives in any of these — onTap/callbacks are passed
// straight through from the same logic as before.
// =====================================================================

class _SectionLabel extends StatelessWidget {
  final String text;
  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w800,
        color: Theme.of(context).colorScheme.onSurface,
      ),
    );
  }
}

class _LocationCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String city;
  final String address;
  final double? latitude;
  final double? longitude;
  final VoidCallback onTap;

  const _LocationCard({
    required this.icon,
    required this.color,
    required this.city,
    required this.address,
    this.latitude,
    this.longitude,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bool hasCoordinates = latitude != null &&
        longitude != null &&
        latitude != 0.0 &&
        longitude != 0.0;

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: theme.cardColor,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    city,
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    address,
                    overflow: TextOverflow.ellipsis,
                    maxLines: 2,
                    style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
                  ),
                  if (hasCoordinates) ...[
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        "${latitude!.toStringAsFixed(6)}, ${longitude!.toStringAsFixed(6)}",
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: color,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: theme.colorScheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

class _InlineField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String hintText;
  final TextInputType keyboardType;

  const _InlineField({
    required this.controller,
    required this.label,
    required this.hintText,
    required this.keyboardType,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      height: 60,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: TextField(
        controller: controller,
        keyboardType: keyboardType,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: theme.colorScheme.onSurface),
        decoration: InputDecoration(
          filled: false,
          labelText: label,
          labelStyle: TextStyle(color: theme.colorScheme.onSurfaceVariant, fontSize: 12.5),
          hintText: hintText,
          hintStyle: TextStyle(color: theme.colorScheme.onSurfaceVariant, fontSize: 12.5),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: const EdgeInsets.only(top: 8),
        ),
      ),
    );
  }
}