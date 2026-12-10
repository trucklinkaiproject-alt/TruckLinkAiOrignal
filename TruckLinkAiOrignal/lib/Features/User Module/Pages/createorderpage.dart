import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:geolocator/geolocator.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Core/Services/recommendationApiService.dart';
import 'package:trucklinkai_orignal/Core/Services/reverseGeocodingService.dart';
import 'package:trucklinkai_orignal/Core/Widgets/backArrowButton.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/locationModel.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/brokerselectionpage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/mapscreenpage.dart';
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
                  // -------- Header --------
                  Row(
                    children: [
                      if (Navigator.canPop(context)) ...[
                        BackArrowButton(onTap: () => Navigator.pop(context)),
                        const SizedBox(width: 12),
                      ],
                      Text(
                        "Create Order",
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: onSurface,
                        ),
                      ),
                    ],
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

                                  final String? locationError =
                                      CreateOrderPage.validateShipmentLocations(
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
                                      SnackBar(
                                        content: Text(locationError),
                                        backgroundColor: Colors.red,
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