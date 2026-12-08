import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Core/Services/appLogger.dart';
import 'package:trucklinkai_orignal/Core/Widgets/backArrowButton.dart';
import 'package:trucklinkai_orignal/Features/Auth/AuthBloc/authCubit.dart';
import 'package:trucklinkai_orignal/Features/Auth/Pages/logInPage.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Pages/transporterHomePage.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/bloc/driverBloc/driverCubit.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/bloc/driverBloc/driverState.dart';

const List<String> kVehicleTypes = [
  "Truck",
  "Van",
  "Trailer",
  "Container",
  "PickUp Truck",
  "Shahzore",
  "Loader Rickshaw",
  "Other",
];

class DriverTruckDetailsPage extends StatefulWidget {
  final bool isFirstLogin;

  const DriverTruckDetailsPage({
    super.key,
    this.isFirstLogin = false,
  });

  @override
  State<DriverTruckDetailsPage> createState() => _DriverTruckDetailsPageState();
}

class _DriverTruckDetailsPageState extends State<DriverTruckDetailsPage> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _vehicleNumberController = TextEditingController();
  String? _selectedVehicleType;
  bool _isSaving = false;
  String? _cachedBrokerName;

  @override
  void initState() {
    super.initState();
    _verifyEmailGate();
    _loadInitialData();
  }

  Future<void> _verifyEmailGate() async {
    if (!widget.isFirstLogin) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    try {
      await user.reload();
      final refreshed = FirebaseAuth.instance.currentUser;
      if (refreshed != null && !refreshed.emailVerified && mounted) {
        await FirebaseAuth.instance.signOut();
        if (!mounted) return;
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (_) => const LogInPage()),
          (_) => false,
        );
      }
    } catch (_) {}
  }

  void _loadInitialData() {
    final driverState = context.read<DriverCubit>().state;
    if (driverState is DriverLoadedState) {
      final driver = driverState.driver;
      if (driver.vehicleNumber != null && driver.vehicleNumber!.isNotEmpty) {
        _vehicleNumberController.text = driver.vehicleNumber!;
      }
      if (driver.vehicleType != null &&
          driver.vehicleType!.isNotEmpty &&
          kVehicleTypes.contains(driver.vehicleType)) {
        _selectedVehicleType = driver.vehicleType;
      }
      if (driverState.brokerName != null && driverState.brokerName!.isNotEmpty) {
        _cachedBrokerName = driverState.brokerName;
      } else if (driver.brokerName != null && driver.brokerName!.isNotEmpty) {
        _cachedBrokerName = driver.brokerName;
      } else if (driver.brokerId != null && driver.brokerId!.isNotEmpty) {
        _fetchBrokerName(driver.brokerId!);
      }
    }
  }

  Future<void> _fetchBrokerName(String brokerId) async {
    try {
      final doc = await FirebaseFirestore.instance.collection("Broker").doc(brokerId).get();
      if (doc.exists && mounted) {
        setState(() {
          _cachedBrokerName = doc.data()?['name'] as String? ?? 'Assigned Broker';
        });
      }
    } catch (e, stack) {
      AppLogger.error("Failed to fetch broker name in DriverTruckDetailsPage", e, stack, "DriverTruckDetailsPage");
    }
  }

  @override
  void dispose() {
    _vehicleNumberController.dispose();
    super.dispose();
  }

  Future<void> _handleSave() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selectedVehicleType == null || _selectedVehicleType!.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Please select a vehicle type."),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    setState(() => _isSaving = true);

    final success = await context.read<DriverCubit>().saveTruckDetails(
          vehicleNumber: _vehicleNumberController.text,
          vehicleType: _selectedVehicleType!,
        );

    if (!mounted) return;
    setState(() => _isSaving = false);

    if (success) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Truck details saved successfully!"),
          backgroundColor: Appcolors.tertiaryGreen,
        ),
      );

      if (widget.isFirstLogin) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => const TransporterHomePage(),
          ),
        );
      } else {
        Navigator.pop(context);
      }
    }
  }

  Future<void> _handleLogout() async {
    final shouldLogout = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text("Log Out"),
        content: const Text("Are you sure you want to log out? You can complete truck setup later."),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text("Cancel"),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text("Log Out", style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (shouldLogout == true && mounted) {
      await context.read<AuthCubit>().logOut(context);
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const LogInPage()),
          (route) => false,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !widget.isFirstLogin,
      child: BlocListener<DriverCubit, DriverState>(
      listener: (context, state) {
        if (state is DriverLoadedState) {
          if (_cachedBrokerName == null) {
            if (state.brokerName != null && state.brokerName!.isNotEmpty) {
              setState(() => _cachedBrokerName = state.brokerName);
            } else if (state.driver.brokerId != null && state.driver.brokerId!.isNotEmpty) {
              _fetchBrokerName(state.driver.brokerId!);
            }
          }
        }
      },
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        appBar: AppBar(
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          elevation: 0,
          scrolledUnderElevation: 0,
          automaticallyImplyLeading: false,
          titleSpacing: 16,
          title: Row(
            children: [
              if (!widget.isFirstLogin) ...[
                BackArrowButton(onTap: () => Navigator.pop(context)),
                const SizedBox(width: 12),
              ] else ...[
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: Appcolors.tertiaryGreen.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.local_shipping_rounded,
                    color: Appcolors.tertiaryGreen,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.isFirstLogin ? "Complete Driver Profile" : "Truck / Vehicle Details",
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                    Text(
                      widget.isFirstLogin
                          ? "Step 2 of 2 • Vehicle Information"
                          : "Update your vehicle & plate details",
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.isFirstLogin)
                OutlinedButton.icon(
                  onPressed: _isSaving ? null : _handleLogout,
                  icon: Icon(
                    Icons.logout_rounded,
                    size: 16,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  label: Text(
                    "Log Out",
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    side: BorderSide(
                      color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.35),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
            ],
          ),
        ),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final theme = Theme.of(context);
              final isDark = theme.brightness == Brightness.dark;
              final width = constraints.maxWidth;
              final bool isMobile = width < 600;
              final double horizontalPadding = isMobile ? 20 : 32;

              final driverState = context.watch<DriverCubit>().state;
              String displayBrokerName = _cachedBrokerName ?? 'Assigned Broker';
              String? brokerId;

              if (driverState is DriverLoadedState) {
                brokerId = driverState.driver.brokerId;
                if (driverState.brokerName != null && driverState.brokerName!.isNotEmpty) {
                  displayBrokerName = driverState.brokerName!;
                } else if (driverState.driver.brokerName != null && driverState.driver.brokerName!.isNotEmpty) {
                  displayBrokerName = driverState.driver.brokerName!;
                }
              }

              final bool hasBroker = brokerId != null && brokerId.trim().isNotEmpty;
              final Color cardBg = theme.cardColor;
              final Color borderCol = theme.colorScheme.outline.withValues(alpha: isDark ? 0.25 : 0.16);

              return SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  16,
                  horizontalPadding,
                  32,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // -------- Welcome / Onboarding Banner --------
                          if (widget.isFirstLogin) ...[
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: cardBg,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: Appcolors.tertiaryGreen.withValues(alpha: 0.35),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 44,
                                    height: 44,
                                    decoration: BoxDecoration(
                                      color: Appcolors.tertiaryGreen.withValues(alpha: 0.14),
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.verified_user_outlined,
                                      color: Appcolors.tertiaryGreen,
                                      size: 22,
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          "Email Verified — Almost Ready!",
                                          style: TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w800,
                                            color: theme.colorScheme.onSurface,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          hasBroker
                                              ? "Your account is linked to your broker. Enter your vehicle type and registration plate to start receiving trips."
                                              : "Enter your vehicle type and registration plate below to unlock your Driver dashboard.",
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            color: theme.colorScheme.onSurfaceVariant,
                                            height: 1.4,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 20),
                          ],

                          // -------- Assigned Broker Card (when linked) --------
                          if (hasBroker) ...[
                            Text(
                              "Broker Network",
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                              decoration: BoxDecoration(
                                color: cardBg,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: borderCol),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 38,
                                    height: 38,
                                    decoration: BoxDecoration(
                                      color: Appcolors.secondaryPurple.withValues(alpha: 0.12),
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.business_rounded,
                                      color: Appcolors.secondaryPurple,
                                      size: 20,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          displayBrokerName,
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                            color: theme.colorScheme.onSurface,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          "Linked Broker Network",
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: theme.colorScheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: Appcolors.tertiaryGreen.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.check_circle_outline_rounded,
                                          size: 13,
                                          color: Appcolors.tertiaryGreen,
                                        ),
                                        SizedBox(width: 4),
                                        Text(
                                          "Linked",
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                            color: Appcolors.tertiaryGreen,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 20),
                          ],

                          // -------- Form Card --------
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: cardBg,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: borderCol),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  "Vehicle Details",
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                    color: theme.colorScheme.onSurface,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  "Used by Brokers and Shippers to match loads to your truck.",
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 18),

                                // -------- Vehicle Type Field --------
                                Text(
                                  "Vehicle Type",
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: theme.colorScheme.onSurface,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                DropdownButtonFormField<String>(
                                  initialValue: _selectedVehicleType,
                                  validator: (val) {
                                    if (val == null || val.trim().isEmpty) {
                                      return "Please select your vehicle type";
                                    }
                                    return null;
                                  },
                                  decoration: InputDecoration(
                                    hintText: "Select Vehicle Type",
                                    hintStyle: TextStyle(
                                      color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                                      fontSize: 14,
                                    ),
                                    prefixIcon: Icon(
                                      Icons.fire_truck_outlined,
                                      color: theme.colorScheme.onSurfaceVariant,
                                      size: 20,
                                    ),
                                    filled: true,
                                    fillColor: theme.scaffoldBackgroundColor,
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 15,
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(14),
                                      borderSide: BorderSide.none,
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(14),
                                      borderSide: BorderSide(color: borderCol),
                                    ),
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(14),
                                      borderSide: const BorderSide(
                                        color: Appcolors.tertiaryGreen,
                                        width: 1.6,
                                      ),
                                    ),
                                  ),
                                  icon: const Icon(Icons.keyboard_arrow_down_rounded),
                                  borderRadius: BorderRadius.circular(14),
                                  dropdownColor: cardBg,
                                  isExpanded: true,
                                  items: kVehicleTypes.map((type) {
                                    return DropdownMenuItem<String>(
                                      value: type,
                                      child: Text(
                                        type,
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w500,
                                          color: theme.colorScheme.onSurface,
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                  onChanged: (val) {
                                    setState(() {
                                      _selectedVehicleType = val;
                                    });
                                  },
                                ),

                                const SizedBox(height: 18),

                                // -------- Vehicle Number Field --------
                                Text(
                                  "Vehicle / Truck Number",
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: theme.colorScheme.onSurface,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                TextFormField(
                                  controller: _vehicleNumberController,
                                  textCapitalization: TextCapitalization.characters,
                                  style: TextStyle(
                                    fontSize: 15,
                                    color: theme.colorScheme.onSurface,
                                  ),
                                  validator: (val) {
                                    if (val == null || val.trim().isEmpty) {
                                      return "Please enter your vehicle / truck registration number";
                                    }
                                    return null;
                                  },
                                  decoration: InputDecoration(
                                    hintText: "e.g. KHI-7890 or LEA-1234",
                                    hintStyle: TextStyle(
                                      color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                                      fontSize: 14,
                                    ),
                                    prefixIcon: Icon(
                                      Icons.pin_outlined,
                                      color: theme.colorScheme.onSurfaceVariant,
                                      size: 20,
                                    ),
                                    filled: true,
                                    fillColor: theme.scaffoldBackgroundColor,
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 15,
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(14),
                                      borderSide: BorderSide.none,
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(14),
                                      borderSide: BorderSide(color: borderCol),
                                    ),
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(14),
                                      borderSide: const BorderSide(
                                        color: Appcolors.tertiaryGreen,
                                        width: 1.6,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 24),

                          // -------- Save Button --------
                          SizedBox(
                            width: double.infinity,
                            height: 52,
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Appcolors.tertiaryGreen,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              onPressed: _isSaving ? null : _handleSave,
                              child: _isSaving
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                        color: Colors.white,
                                        strokeWidth: 2.5,
                                      ),
                                    )
                                  : Text(
                                      widget.isFirstLogin
                                          ? "Save & Continue to Dashboard"
                                          : "Save Truck Details",
                                      style: const TextStyle(
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                      ),
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    ),
    );
  }
}
