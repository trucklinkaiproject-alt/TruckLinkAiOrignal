import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:geolocator/geolocator.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Constants/responsiveClass.dart';
import 'package:trucklinkai_orignal/Core/Services/recommendationApiService.dart';
import 'package:trucklinkai_orignal/Core/Services/reverseGeocodingService.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/locationModel.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/savedAddressModel.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/brokerselectionpage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/mapscreenpage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/savedAddressesPage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/CreateReqBloc/createReqcubit.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/CreateReqBloc/createReqstate.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/userBloc/usercubit.dart';


class CreateOrderPage extends StatefulWidget {
  const CreateOrderPage({super.key});

  /// Returns true when two [LocationModel]s represent the same physical location
  /// (within 100 meters or identical normalized address + city).
  static bool areLocationModelsIdentical(LocationModel? a, LocationModel? b) {
    if (a == null || b == null) return false;
    return _CreateOrderPageState.areLocationsIdentical(
      pickupCity: a.city,
      pickupAddress: a.address,
      pickupLat: a.latitude,
      pickupLng: a.longitude,
      dropCity: b.city,
      dropAddress: b.address,
      dropLat: b.latitude,
      dropLng: b.longitude,
    );
  }

  /// Validates that both Pickup and Drop-off have valid coordinates,
  /// resolved human-readable addresses, and are not identical.
  /// Returns null when valid, or a user-facing error message otherwise.
  static String? validateShipmentLocations({
    required String pickupCity,
    required String pickupAddress,
    required double pickupLat,
    required double pickupLng,
    required String dropCity,
    required String dropAddress,
    required double dropLat,
    required double dropLng,
  }) {
    if (!ReverseGeocodingService.areValidCoordinates(pickupLat, pickupLng)) {
      return "Please select a valid Pickup location on the map.";
    }
    if (!ReverseGeocodingService.isValidReadableAddress(pickupAddress) ||
        pickupCity.trim().isEmpty) {
      return "Pickup address could not be verified. Please re-select Pickup on the map.";
    }
    if (!ReverseGeocodingService.areValidCoordinates(dropLat, dropLng)) {
      return "Please select a valid Drop-off location on the map.";
    }
    if (!ReverseGeocodingService.isValidReadableAddress(dropAddress) ||
        dropCity.trim().isEmpty) {
      return "Drop-off address could not be verified. Please re-select Drop-off on the map.";
    }
    if (_CreateOrderPageState.areLocationsIdentical(
      pickupCity: pickupCity,
      pickupAddress: pickupAddress,
      pickupLat: pickupLat,
      pickupLng: pickupLng,
      dropCity: dropCity,
      dropAddress: dropAddress,
      dropLat: dropLat,
      dropLng: dropLng,
    )) {
      return "Pickup and Drop-off locations cannot be the same. Please select a different Drop-off location.";
    }
    return null;
  }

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
    // Wake the AI recommendation service while the shipper fills the form.
    RecommendationApiService().warmUp();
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

  static bool areLocationsIdentical({
    required String pickupCity,
    required String pickupAddress,
    required double pickupLat,
    required double pickupLng,
    required String dropCity,
    required String dropAddress,
    required double dropLat,
    required double dropLng,
  }) {
    final bool hasPickupCoords = pickupLat != 0.0 || pickupLng != 0.0;
    final bool hasDropCoords = dropLat != 0.0 || dropLng != 0.0;
    if (hasPickupCoords && hasDropCoords) {
      final meters = Geolocator.distanceBetween(
        pickupLat,
        pickupLng,
        dropLat,
        dropLng,
      );
      if (meters < 100.0) {
        return true;
      }
    }
    final pAddr = pickupAddress.trim().toLowerCase();
    final dAddr = dropAddress.trim().toLowerCase();
    final pCity = pickupCity.trim().toLowerCase();
    final dCity = dropCity.trim().toLowerCase();
    if (pAddr.isNotEmpty && dAddr.isNotEmpty && pAddr == dAddr && pCity == dCity) {
      return true;
    }
    return false;
  }

  Future<void> _selectLocation({required bool isPickup}) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const MapPickerScreen(),
      ),
    );

    if (result is LocationModel && mounted) {
      if (!ReverseGeocodingService.areValidCoordinates(
            result.latitude,
            result.longitude,
          ) ||
          !ReverseGeocodingService.isValidReadableAddress(result.address)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              "Unable to verify a readable address for this location. Please try again.",
            ),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }

      if (!isPickup &&
          pickupComp.isNotEmpty &&
          areLocationsIdentical(
            pickupCity: pickupCity,
            pickupAddress: pickupComp,
            pickupLat: pickupLat,
            pickupLng: pickupLng,
            dropCity: result.city,
            dropAddress: result.address,
            dropLat: result.latitude,
            dropLng: result.longitude,
          )) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              "Pickup and Drop-off locations cannot be the same. Please select a different Drop-off location.",
            ),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }

      if (isPickup &&
          dropComp.isNotEmpty &&
          areLocationsIdentical(
            pickupCity: result.city,
            pickupAddress: result.address,
            pickupLat: result.latitude,
            pickupLng: result.longitude,
            dropCity: dropCity,
            dropAddress: dropComp,
            dropLat: dropLat,
            dropLng: dropLng,
          )) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              "Pickup and Drop-off locations cannot be the same. Please select a different Drop-off location.",
            ),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }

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
    }
  }

  Future<void> _selectSavedAddress({required bool isPickup}) async {
    final res = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SavedAddressesPage(
          isPickerMode: true,
          pickerTitle: isPickup ? 'Saved Pickup Site' : 'Saved Drop-off Site',
        ),
      ),
    );
    if (res is SavedAddressModel && mounted) {
      setState(() {
        if (isPickup) {
          pickupCity = res.city;
          pickupComp = res.address;
          pickupLat = res.latitude;
          pickupLng = res.longitude;
        } else {
          dropCity = res.city;
          dropComp = res.address;
          dropLat = res.latitude;
          dropLng = res.longitude;
        }
      });
    }
  }

  Future<void> _submitOrder(BuildContext context) async {
    final weightVal = int.tryParse(weightController.text.trim());
    final qtyVal = int.tryParse(quantityController.text.trim());
    final isWeightValid = weightVal != null && weightVal > 0;
    final isQuantityValid = qtyVal != null && qtyVal > 0;

    if (uid.isEmpty ||
        pickupCity.isEmpty ||
        pickupComp.isEmpty ||
        dropCity.isEmpty ||
        dropComp.isEmpty ||
        selectedItemType.isEmpty ||
        selectedVehicleType.isEmpty ||
        weightController.text.trim().isEmpty ||
        quantityController.text.trim().isEmpty ||
        !isWeightValid ||
        !isQuantityValid) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please fill all the fields')),
      );
      return;
    }

    final String? locationError = CreateOrderPage.validateShipmentLocations(
      pickupCity: pickupCity,
      pickupAddress: pickupComp,
      pickupLat: pickupLat,
      pickupLng: pickupLng,
      dropCity: dropCity,
      dropAddress: dropComp,
      dropLat: dropLat,
      dropLng: dropLng,
    );
    if (locationError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(locationError), backgroundColor: HciBrand.coral),
      );
      return;
    }

    await context.read<CreateReqCubit>().createInitialRequest(
          uid,
          pickupCity,
          dropCity,
          pickupComp,
          dropComp,
          selectedItemType,
          selectedVehicleType,
          additionalDetailsController.text,
          weightVal,
          qtyVal,
          pickupLat: pickupLat,
          pickupLng: pickupLng,
          dropLat: dropLat,
          dropLng: dropLng,
        );

    if (!context.mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            BrokerSelectionPage(requiredVehicleType: selectedVehicleType),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    final int vehicleCols = Responsive.isMobile(context) ? 2 : 4;

    return Scaffold(
      appBar: HciAppBar(
        title: 'New shipment',
        showBack: Navigator.canPop(context),
      ),
      body: HciModuleCanvas(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
                child: HciResponsiveContainer(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // ── 1. ROUTE matching HTML `shipper_create` ──
                      HciCard(
                        padding: const EdgeInsets.all(15),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const _SectionLabel('1. ROUTE'),
                            const SizedBox(height: 12),
                            HciLabeledField(
                              label: 'Pickup location',
                              labelTrailing: GestureDetector(
                                onTap: () => _selectSavedAddress(isPickup: true),
                                child: Text(
                                  'Saved sites',
                                  style: AppTextStyles.body(
                                    size: 11.5,
                                    weight: FontWeight.w700,
                                    color: p.accent,
                                  ),
                                ),
                              ),
                              child: _HtmlRouteInputRow(
                                value: pickupComp.isNotEmpty
                                    ? pickupComp
                                    : pickupCity,
                                placeholder: 'Tap to pick pickup on map',
                                onTap: () => _selectLocation(isPickup: true),
                                onMapTap: () => _selectLocation(isPickup: true),
                              ),
                            ),
                            const SizedBox(height: 12),
                            HciLabeledField(
                              label: 'Drop-off location',
                              labelTrailing: GestureDetector(
                                onTap: () => _selectSavedAddress(isPickup: false),
                                child: Text(
                                  'Saved sites',
                                  style: AppTextStyles.body(
                                    size: 11.5,
                                    weight: FontWeight.w700,
                                    color: p.accent,
                                  ),
                                ),
                              ),
                              child: _HtmlRouteInputRow(
                                value: dropComp.isNotEmpty ? dropComp : dropCity,
                                placeholder: 'Tap to pick drop-off on map',
                                onTap: () => _selectLocation(isPickup: false),
                                onMapTap: () => _selectLocation(isPickup: false),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      // ── 2. VEHICLE TYPE ──
                      HciCard(
                        padding: const EdgeInsets.all(15),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const _SectionLabel('2. VEHICLE TYPE'),
                            const SizedBox(height: 12),
                            GridView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              itemCount: vehicleTypes.length,
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: vehicleCols,
                                crossAxisSpacing: 8,
                                mainAxisSpacing: 8,
                                childAspectRatio: 3.1,
                              ),
                              itemBuilder: (context, idx) {
                                final type = vehicleTypes[idx];
                                final sel = selectedVehicleType == type;
                                return InkWell(
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: () => setState(
                                    () => selectedVehicleType = type,
                                  ),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 140),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: sel ? p.accentSoft : p.inputSurface,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: sel ? p.primaryAction : p.border,
                                        width: sel ? 1.5 : 1,
                                      ),
                                    ),
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      type,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTextStyles.body(
                                        size: 12,
                                        weight: FontWeight.w600,
                                        color: sel ? p.accent : p.textPrimary,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      // ── 3. CARGO DETAILS ──
                      HciCard(
                        padding: const EdgeInsets.all(15),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const _SectionLabel('3. CARGO DETAILS'),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 7,
                              runSpacing: 7,
                              children: itemTypes.map((type) {
                                final sel = selectedItemType == type;
                                return InkWell(
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: () =>
                                      setState(() => selectedItemType = type),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 13,
                                      vertical: 7,
                                    ),
                                    decoration: BoxDecoration(
                                      color: sel
                                          ? (p.isDark
                                              ? p.primaryAction
                                              : HciBrand.navy)
                                          : p.surfaceAlt,
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: sel
                                            ? (p.isDark
                                                ? p.primaryAction
                                                : HciBrand.navy)
                                            : p.border,
                                      ),
                                    ),
                                    child: Text(
                                      type,
                                      style: AppTextStyles.body(
                                        size: 11.5,
                                        weight: FontWeight.w600,
                                        color: sel
                                            ? Colors.white
                                            : p.textSecondary,
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                Expanded(
                                  child: _InlineField(
                                    controller: weightController,
                                    label: 'Weight (kg)',
                                    hintText: 'e.g. 14500',
                                    keyboardType: TextInputType.number,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: _InlineField(
                                    controller: quantityController,
                                    label: 'Quantity',
                                    hintText: 'Units',
                                    keyboardType: TextInputType.number,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            HciLabeledField(
                              label: 'Additional details (optional)',
                              child: TextField(
                                controller: additionalDetailsController,
                                maxLines: 3,
                                style: AppTextStyles.body(
                                  size: 13,
                                  color: p.textPrimary,
                                ),
                                decoration: InputDecoration(
                                  hintText:
                                      'Any specific instructions or handling notes',
                                  hintStyle: AppTextStyles.body(
                                    size: 12.5,
                                    color: p.textMuted,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            // ── Sticky Bottom CTA matching `.p-surface` bar ──
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              decoration: BoxDecoration(
                color: p.surface,
                border: Border(top: BorderSide(color: p.border)),
              ),
              child: SafeArea(
                top: false,
                child: HciResponsiveContainer(
                  child: BlocBuilder<CreateReqCubit, CreateReqState>(
                    builder: (context, state) {
                      final isLoading = state is CreateReqLoadingState;
                      return HciPrimaryButton(
                        label: 'Find Best Broker',
                        icon: Icons.arrow_forward_rounded,
                        loading: isLoading,
                        onPressed:
                            isLoading ? null : () => _submitOrder(context),
                      );
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;
  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    return Text(
      text,
      style: AppTextStyles.display(
        size: 11.5,
        weight: FontWeight.w700,
        color: p.textMuted,
      ),
    );
  }
}

class _HtmlRouteInputRow extends StatelessWidget {
  final String value;
  final String placeholder;
  final VoidCallback onTap;
  final VoidCallback onMapTap;

  const _HtmlRouteInputRow({
    required this.value,
    required this.placeholder,
    required this.onTap,
    required this.onMapTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    final hasValue = value.trim().isNotEmpty;
    return Row(
      children: [
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
              decoration: BoxDecoration(
                color: p.inputSurface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: hasValue ? p.borderStrong : p.borderStrong,
                  width: 1.4,
                ),
              ),
              alignment: Alignment.centerLeft,
              child: Text(
                hasValue ? value : placeholder,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.body(
                  size: 13,
                  weight: hasValue ? FontWeight.w600 : FontWeight.w500,
                  color: hasValue ? p.textPrimary : p.textMuted,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 7),
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onMapTap,
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.borderStrong, width: 1.4),
            ),
            child: Icon(
              Icons.location_on_outlined,
              color: p.accent,
              size: 19,
            ),
          ),
        ),
      ],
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
    final p = HciModulePalette.of(context);
    return HciLabeledField(
      label: label,
      child: TextField(
        controller: controller,
        keyboardType: keyboardType,
        style: AppTextStyles.body(
          size: 13.5,
          weight: FontWeight.w600,
          color: p.textPrimary,
          tabular: true,
        ),
        decoration: InputDecoration(
          hintText: hintText,
          hintStyle: AppTextStyles.body(size: 12.5, color: p.textMuted),
        ),
      ),
    );
  }
}