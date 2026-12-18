import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';
import 'package:trucklinkai_orignal/Features/Broker Module/bloc/brokerBloc/brokerCubit.dart';
import 'package:trucklinkai_orignal/Features/Broker Module/bloc/brokerAssignDriverBloc/brokerAssignDriverCubit.dart';
import 'package:trucklinkai_orignal/Features/Broker Module/bloc/brokerAssignDriverBloc/brokerAssignDriverState.dart';

class BrokerAssignDriverPage extends StatefulWidget {
  final Map<String, dynamic> orderData;

  const BrokerAssignDriverPage({super.key, required this.orderData});

  @override
  State<BrokerAssignDriverPage> createState() => _BrokerAssignDriverPageState();
}

class _BrokerAssignDriverPageState extends State<BrokerAssignDriverPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final brokerId = context.read<BrokerCubit>().brokerId;
      final requiredVehicleType =
          (widget.orderData['vehicleType'] ?? widget.orderData['vehicle_type'] ?? '')
              .toString();
      context.read<BrokerAssignDriverCubit>().fetchEligibleDrivers(
            brokerId: brokerId,
            requiredVehicleType: requiredVehicleType,
          );
    });
  }

  double _parseFare(dynamic val) {
    if (val is num) return val.toDouble();
    if (val is String) {
      return double.tryParse(val.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0;
    }
    return 0.0;
  }

  void _showFareOfferSheet(
    BuildContext context,
    Map<String, dynamic> driver,
  ) {
    final TextEditingController fareController = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final String driverName = (driver['name'] ?? driver['driver_name'] ?? 'Driver').toString();
    final String vehicleType = (driver['vehicle_type'] ?? 'Truck').toString();
    final String vehicleNumber = (driver['vehicle_number'] ?? 'Not specified').toString();
    final String brokerId = context.read<BrokerCubit>().brokerId;
    final double shipperAgreedFare = _parseFare(
      widget.orderData['customer_fare'] ??
          widget.orderData['customerFare'] ??
          widget.orderData['accepted_fare'] ??
          widget.orderData['quoteAmount'] ??
          widget.orderData['brokerOffer'] ??
          widget.orderData['fare'],
    );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            final sp = HciModulePalette.of(sheetContext);
            final double enteredOffer = double.tryParse(fareController.text.trim()) ?? 0.0;
            final double margin = shipperAgreedFare - enteredOffer;

            return Container(
              decoration: BoxDecoration(
                color: sp.surface,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                border: Border(top: BorderSide(color: sp.border)),
              ),
              padding: EdgeInsets.fromLTRB(
                22,
                16,
                22,
                24 + MediaQuery.of(sheetContext).viewInsets.bottom,
              ),
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: sp.borderStrong,
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      "Assign Driver Offer",
                      style: AppTextStyles.display(
                        size: 18,
                        weight: FontWeight.w800,
                        color: sp.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      "Enter the fare offer to send to $driverName",
                      style: AppTextStyles.body(size: 13, color: sp.textSecondary),
                    ),
                    const SizedBox(height: 16),

                    // Driver Summary Card
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: sp.nestedSurface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: sp.border),
                      ),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 22,
                            backgroundColor: sp.accentSoft,
                            child: Text(
                              driverName.isNotEmpty ? driverName[0].toUpperCase() : "D",
                              style: AppTextStyles.display(
                                color: sp.accent,
                                weight: FontWeight.w800,
                                size: 16,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  driverName,
                                  style: AppTextStyles.display(
                                    size: 15,
                                    weight: FontWeight.w800,
                                    color: sp.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  "$vehicleType • $vehicleNumber",
                                  style: AppTextStyles.body(
                                    size: 12,
                                    weight: FontWeight.w600,
                                    color: sp.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    if (shipperAgreedFare > 0) ...[
                      const SizedBox(height: 14),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: sp.accentSoft,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: sp.accent.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Column(
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  "Agreed Shipper Fare",
                                  style: AppTextStyles.body(
                                    size: 12.5,
                                    color: sp.textSecondary,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  "PKR ${shipperAgreedFare.toStringAsFixed(0)}",
                                  style: AppTextStyles.display(
                                    size: 13.5,
                                    weight: FontWeight.w800,
                                    color: sp.accent,
                                    tabular: true,
                                  ),
                                ),
                              ],
                            ),
                            if (enteredOffer > 0) ...[
                              const SizedBox(height: 6),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    "Expected Broker Margin",
                                    style: AppTextStyles.body(
                                      size: 12.5,
                                      color: sp.textSecondary,
                                      weight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    "PKR ${margin.toStringAsFixed(0)}",
                                    style: AppTextStyles.display(
                                      size: 13.5,
                                      weight: FontWeight.w800,
                                      color: margin >= 0 ? HciBrand.mint : HciBrand.coral,
                                      tabular: true,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],

                    const SizedBox(height: 16),

                    // Fare Input Field
                    Text(
                      "Driver Offered Amount (PKR)",
                      style: AppTextStyles.body(
                        size: 13,
                        weight: FontWeight.w700,
                        color: sp.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: fareController,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setSheetState(() {}),
                      style: AppTextStyles.display(
                        size: 16,
                        weight: FontWeight.w700,
                        color: sp.textPrimary,
                        tabular: true,
                      ),
                      validator: (val) {
                        if (val == null || val.trim().isEmpty) {
                          return "Please enter a fare amount";
                        }
                        final num = double.tryParse(val.trim());
                        if (num == null || num <= 0) {
                          return "Please enter a valid positive fare amount";
                        }
                        return null;
                      },
                      decoration: InputDecoration(
                        hintText: "e.g. 4000",
                        hintStyle: AppTextStyles.body(color: sp.textMuted, size: 14),
                        prefixIcon: const Icon(Icons.payments_outlined, color: HciBrand.mint),
                        filled: true,
                        fillColor: sp.inputSurface,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: sp.borderStrong),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: sp.borderStrong),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: sp.primaryAction, width: 1.6),
                        ),
                      ),
                    ),

                    const SizedBox(height: 20),

                    HciPrimaryButton(
                      label: "Send Driver Offer",
                      onPressed: () {
                        if (!formKey.currentState!.validate()) return;
                        final fare = double.parse(fareController.text.trim());

                        Navigator.pop(sheetContext);
                        context.read<BrokerAssignDriverCubit>().sendDriverOffer(
                              brokerId: brokerId,
                              orderData: widget.orderData,
                              driverData: driver,
                              fareAmount: fare,
                            );
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    ).whenComplete(() => fareController.dispose());
  }

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    final String requiredVehicle = (widget.orderData['vehicleType'] ??
            widget.orderData['vehicle_type'] ??
            'Any')
        .toString();
    final String orderNo = (widget.orderData['orderNo'] ?? '').toString();

    return Scaffold(
      appBar: HciAppBar(
        title: orderNo.isNotEmpty ? "Assign Driver (#$orderNo)" : "Assign Driver",
        subtitle: "Eligible fleet drivers",
      ),
      body: HciModuleCanvas(
        child: BlocConsumer<BrokerAssignDriverCubit, BrokerAssignDriverState>(
          listener: (listenerContext, state) async {
            if (state is BrokerAssignDriverSuccessState) {
              await showDialog(
                context: listenerContext,
                barrierDismissible: false,
                builder: (ctx) => AlertDialog(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  title: const Row(
                    children: [
                      Icon(Icons.check_circle_rounded, color: HciBrand.mint),
                      SizedBox(width: 8),
                      Expanded(child: Text("Driver Offer Sent", style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17))),
                    ],
                  ),
                  content: Text(
                    "${state.message}\n\nStatus is now \"Waiting for Driver Acceptance\".",
                    style: const TextStyle(fontSize: 13.5),
                  ),
                  actions: [
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: p.accent,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text("Back to Order Details"),
                    ),
                  ],
                ),
              );
              if (listenerContext.mounted) {
                Navigator.pop(listenerContext, true);
              }
            }

            if (state is BrokerAssignDriverErrorState && listenerContext.mounted) {
              ScaffoldMessenger.of(listenerContext).showSnackBar(
                SnackBar(
                  content: Text(state.errorMessage),
                  backgroundColor: HciBrand.coral,
                ),
              );
            }
          },
          builder: (context, state) {
            return Column(
              children: [
                // -------- Required Vehicle Badge --------
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                  child: HciNestedCard(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    child: Row(
                      children: [
                        Icon(Icons.local_shipping_outlined, color: p.accent, size: 19),
                        const SizedBox(width: 10),
                        Text(
                          "Required Vehicle: ",
                          style: AppTextStyles.body(size: 13, color: p.textSecondary, weight: FontWeight.w600),
                        ),
                        Expanded(
                          child: Text(
                            requiredVehicle,
                            style: AppTextStyles.display(size: 13.5, weight: FontWeight.w800, color: p.accent),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 6),

                // -------- Driver List --------
                Expanded(
                  child: _buildDriverList(
                    context: context,
                    state: state,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildDriverList({
    required BuildContext context,
    required BrokerAssignDriverState state,
  }) {
    final p = HciModulePalette.of(context);
    if (state is BrokerAssignDriverLoadingState) {
      return Center(
        child: CircularProgressIndicator(color: p.accent),
      );
    }

    if (state is BrokerAssignDriverLoadedState) {
      final drivers = state.eligibleDrivers;

      if (drivers.isEmpty) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.no_transfer_rounded,
                  size: 48,
                  color: p.textMuted,
                ),
                const SizedBox(height: 12),
                Text(
                  "No Matching Network Drivers",
                  style: AppTextStyles.display(
                    size: 16,
                    weight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  "No driver in your network matches the required vehicle type '${state.requiredVehicleType}'.",
                  textAlign: TextAlign.center,
                  style: AppTextStyles.body(size: 13, color: p.textSecondary),
                ),
              ],
            ),
          ),
        );
      }

      return ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        itemCount: drivers.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, index) {
          final driver = drivers[index];
          final String name = (driver['name'] ?? driver['driver_name'] ?? 'Driver').toString();

          final vehicleMap = (driver['vehicle'] is Map) ? driver['vehicle'] as Map : null;
          final truckMap = (driver['truckDetails'] is Map) ? driver['truckDetails'] as Map : null;

          final rawType = (driver['vehicle_type'] ??
                  driver['vehicleType'] ??
                  driver['truck_type'] ??
                  driver['truckType'] ??
                  driver['vehicle'] ??
                  vehicleMap?['type'] ??
                  vehicleMap?['vehicle_type'] ??
                  truckMap?['vehicleType'] ??
                  truckMap?['type'])
              ?.toString()
              .trim();

          final rawNumber = (driver['vehicle_number'] ??
                  driver['vehicleNumber'] ??
                  driver['truck_id'] ??
                  driver['truckId'] ??
                  driver['license_plate'] ??
                  driver['licensePlate'] ??
                  driver['plate_number'] ??
                  driver['plateNumber'] ??
                  vehicleMap?['number'] ??
                  vehicleMap?['vehicle_number'] ??
                  truckMap?['vehicleNumber'] ??
                  truckMap?['number'])
              ?.toString()
              .trim();

          final String driverId = (driver['driver_id'] ?? driver['id'] ?? '').toString();
          final String driverPhone = (driver['phone'] ?? driver['driver_phone'] ?? 'N/A').toString();
          final String driverEmail = (driver['email'] ?? '').toString();
          final String availStatus = (driver['availability_status'] ?? 'online').toString();
          final String currentAddr = (driver['current_address'] ?? '').toString().trim();
          final double? drvLat = (driver['driver_latitude'] as num?)?.toDouble();
          final double? drvLng = (driver['driver_longitude'] as num?)?.toDouble();
          final String locationDisplay = currentAddr.isNotEmpty
              ? currentAddr
              : ((drvLat != null && drvLng != null && (drvLat != 0.0 || drvLng != 0.0))
                  ? "${drvLat.toStringAsFixed(4)}, ${drvLng.toStringAsFixed(4)}"
                  : "");

          final String vehicleType = (rawType != null && rawType.isNotEmpty && rawType.toLowerCase() != 'null') ? rawType : 'Not specified';
          final String vehicleNumber = (rawNumber != null && rawNumber.isNotEmpty && rawNumber.toLowerCase() != 'null') ? rawNumber : 'Not specified';
          final double rating = (driver['driver_rating'] as num?)?.toDouble() ?? 0.0;
          final int completedTrips = (driver['completed_trips'] as num?)?.toInt() ?? 0;

          return HciCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 23,
                      backgroundColor: HciBrand.mint.withValues(alpha: 0.14),
                      child: Text(
                        name.isNotEmpty ? name[0].toUpperCase() : "D",
                        style: const TextStyle(
                          color: HciBrand.mint,
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  name,
                                  style: AppTextStyles.display(
                                    size: 15,
                                    weight: FontWeight.w800,
                                    color: p.textPrimary,
                                  ),
                                ),
                              ),
                              HciStatusBadge(
                                label: availStatus.toUpperCase(),
                                tone: HciBadgeTone.ok,
                                pulseDot: true,
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            "$vehicleType • $vehicleNumber",
                            style: AppTextStyles.body(
                              size: 12.5,
                              weight: FontWeight.w600,
                              color: p.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            "Phone: $driverPhone${driverEmail.isNotEmpty ? ' • $driverEmail' : ''}",
                            style: AppTextStyles.body(size: 11.5, color: p.textMuted),
                          ),
                          Text(
                            "ID: $driverId",
                            style: AppTextStyles.body(size: 10.5, color: p.textMuted).copyWith(fontFamily: 'monospace'),
                          ),
                          if (locationDisplay.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              "Location: $locationDisplay",
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.body(size: 11.5, color: p.textSecondary),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Divider(height: 1, color: p.border),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Icon(Icons.star_rounded, size: 16, color: HciBrand.amber),
                    const SizedBox(width: 3),
                    Text(
                      rating > 0 ? "$rating ★" : "No rating yet",
                      style: AppTextStyles.display(
                        size: 12.5,
                        weight: FontWeight.w700,
                        color: rating > 0 ? p.textPrimary : p.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Icon(Icons.route_outlined, size: 15, color: p.textMuted),
                    const SizedBox(width: 4),
                    Text(
                      "$completedTrips trips",
                      style: AppTextStyles.body(size: 12.5, color: p.textSecondary),
                    ),
                    const Spacer(),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: p.accent,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                      ),
                      onPressed: () {
                        _showFareOfferSheet(context, driver);
                      },
                      child: Text(
                        "Select & Offer",
                        style: AppTextStyles.display(
                          size: 12.5,
                          weight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      );
    }

    return const SizedBox.shrink();
  }
}
