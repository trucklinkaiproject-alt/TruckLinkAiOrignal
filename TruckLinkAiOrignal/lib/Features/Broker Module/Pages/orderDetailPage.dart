import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Core/Theme/appTheme.dart';
import 'package:trucklinkai_orignal/Core/Services/reviewService.dart';
import 'package:trucklinkai_orignal/Core/Widgets/appSkeleton.dart';
import 'package:trucklinkai_orignal/Core/Widgets/backArrowButton.dart';
import 'package:trucklinkai_orignal/Features/Broker Module/Pages/brokerAssignDriverPage.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/bloc/brokerBloc/brokerCubit.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/bloc/brokerQuoteBloc/brokerQuoteCubit.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/bloc/brokerQuoteBloc/brokerQuoteStates.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/utils/brokerDateFormatter.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/utils/brokerOrderStatus.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/brokerchatpage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/orderTrackingPage.dart';

class OrderDetailsPage extends StatefulWidget {
  final Map<String, dynamic> orderReqData;

  const OrderDetailsPage({super.key, required this.orderReqData});

  @override
  State<OrderDetailsPage> createState() => _OrderDetailsPageState();
}

class _OrderDetailsPageState extends State<OrderDetailsPage> {
  final TextEditingController quoteController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _markRequestViewed();
  }

  /// Persists the per-request "viewed" state behind the dashboard "New" badge.
  /// Only the Broker's own IncomingRequests copy gets `broker_viewed_at`;
  /// the order status and the mirrored User/Orders documents are untouched.
  Future<void> _markRequestViewed() async {
    final data = widget.orderReqData;
    if (data['broker_viewed_at'] != null) return;
    if (BrokerOrderStatus.normalize(data['status']) != 'pending') return;

    final String uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    final String brokerId = (data['brokerId'] ?? uid).toString();
    final String orderId = (data['orderId'] ?? data['id'] ?? '').toString();
    if (uid.isEmpty || brokerId != uid || orderId.isEmpty) return;

    try {
      await FirebaseFirestore.instance
          .collection('Broker')
          .doc(brokerId)
          .collection('IncomingRequests')
          .doc(orderId)
          .update({'broker_viewed_at': FieldValue.serverTimestamp()});
    } catch (e) {
      debugPrint('[OrderDetailsPage] Could not persist viewed state: $e');
    }
  }

  @override
  void dispose() {
    quoteController.dispose();
    super.dispose();
  }

  double _parseAmount(dynamic val) {
    if (val == null) return 0.0;
    if (val is num) return val.toDouble();
    if (val is String) {
      final cleaned = val.replaceAll(RegExp(r'[^0-9.]'), '');
      return double.tryParse(cleaned) ?? 0.0;
    }
    return 0.0;
  }

  String _formatCurrency(double amount) {
    final String str = amount.toStringAsFixed(0);
    return str.replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (Match m) => '${m[1]},');
  }

  /// Quotation + customer fare rows of "Shipment Financials", derived only from
  /// the stored order decision fields. A shipper's quotation rejection is shown
  /// as a rejected quote with no customer fare credited — never as an agreed
  /// fare and never as a payment failure (no payment fields exist on orders).
  Widget _buildFinancialStatusRows(
    BuildContext context,
    String rawStatus,
    Map<String, dynamic> docData,
  ) {
    final String decision = (docData['shipper_decision'] ?? '').toString().toLowerCase().trim();
    final bool isRejected = BrokerOrderStatus.rejected.contains(rawStatus);
    final bool isShipperRejected = isRejected &&
        (docData['rejection_actor'] == 'shipper' || decision == 'rejected');
    final bool isAwaitingShipper = BrokerOrderStatus.awaitingShipper.contains(rawStatus);
    final bool isShipperCancelled =
        rawStatus == 'cancelled' && (docData['cancelled_by'] ?? '').toString() == 'shipper';
    // Set only when the shipper cancelled after accepting the quotation: the
    // exact customer fare that had been shown as credited.
    final double reversedAmount = _parseAmount(docData['credit_reversal_amount']);
    final bool isShipperAccepted = !isRejected &&
        (decision == 'accepted' ||
            BrokerOrderStatus.active.contains(rawStatus) ||
            BrokerOrderStatus.completed.contains(rawStatus));

    final double quoted = _parseAmount(docData['brokerOffer'] ?? docData['quoteAmount']);
    final double agreed = _parseAmount(docData['customer_fare'] ??
        docData['customerFare'] ??
        docData['accepted_fare'] ??
        docData['quoteAmount'] ??
        docData['brokerOffer'] ??
        docData['fare']);

    final Color quoteColor;
    final String quoteStatus;
    if (isShipperRejected) {
      quoteColor = Colors.red;
      quoteStatus = 'Rejected by Shipper';
    } else if (rawStatus == 'cancelled') {
      quoteColor = Colors.red;
      quoteStatus = isShipperCancelled ? 'Cancelled by Shipper' : 'Order Cancelled';
    } else if (isRejected) {
      quoteColor = Colors.red;
      quoteStatus = 'Request Rejected';
    } else if (isAwaitingShipper) {
      quoteColor = Appcolors.primaryBlue;
      quoteStatus = 'Awaiting Shipper Decision';
    } else if (isShipperAccepted) {
      quoteColor = Appcolors.tertiaryGreen;
      quoteStatus = 'Accepted by Shipper';
    } else {
      quoteColor = Colors.grey;
      quoteStatus = 'Not Submitted';
    }

    final String customerFareNote;
    if (isShipperAccepted) {
      customerFareNote = '';
    } else if (isShipperRejected) {
      customerFareNote = 'Not credited — the shipper rejected this quotation.';
    } else if (isRejected) {
      customerFareNote = rawStatus == 'cancelled'
          ? (isShipperCancelled
              ? (reversedAmount > 0
                  ? 'Reversed — the shipper cancelled before driver assignment.'
                  : 'Not credited — the shipper cancelled this request.')
              : 'Not credited — this order was cancelled.')
          : 'Not credited — this request was rejected.';
    } else if (isAwaitingShipper) {
      customerFareNote = 'Pending — credited once the shipper accepts the quotation.';
    } else {
      customerFareNote = 'Not credited yet.';
    }

    final TextStyle labelStyle = TextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w600,
      color: Theme.of(context).colorScheme.onSurface,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Broker quotation and its real decision state
        Row(
          children: [
            const Icon(Icons.request_quote_outlined, size: 18, color: Appcolors.secondaryPurple),
            const SizedBox(width: 8),
            Expanded(child: Text("Broker Quotation", style: labelStyle)),
            Text(
              quoted > 0 ? "PKR ${_formatCurrency(quoted)}" : "—",
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
                color: isRejected ? Colors.grey[500] : Appcolors.secondaryPurple,
                decoration: isShipperRejected ? TextDecoration.lineThrough : null,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.only(left: 26),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(
              color: quoteColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              quoteStatus,
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: quoteColor),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Divider(height: 1, color: Colors.grey.withValues(alpha: 0.15)),
        const SizedBox(height: 12),
        // Customer fare — only an agreed amount once the shipper accepted
        Row(
          children: [
            const Icon(Icons.person_outline_rounded, size: 18, color: Appcolors.secondaryPurple),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                isShipperAccepted ? "Customer Agreed Fare" : "Customer Fare",
                style: labelStyle,
              ),
            ),
            Text(
              isShipperAccepted ? "PKR ${_formatCurrency(agreed)}" : "Not credited",
              style: TextStyle(
                fontSize: isShipperAccepted ? 15.5 : 13,
                fontWeight: FontWeight.w800,
                color: isShipperAccepted
                    ? Appcolors.secondaryPurple
                    : (isRejected ? Colors.red[700] : Colors.grey[600]),
              ),
            ),
          ],
        ),
        if (customerFareNote.isNotEmpty) ...[
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 26),
            child: Text(
              customerFareNote,
              style: TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
        ],
        // Shipper cancellation after acceptance: original credit, its
        // reversal and the net effect, all from the stored order fields.
        if (isShipperCancelled && reversedAmount > 0) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.red.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.red.withValues(alpha: 0.18)),
            ),
            child: Column(
              children: [
                _reversalRow(context, 'Original credit (agreed fare)', '+PKR ${_formatCurrency(reversedAmount)}',
                    Appcolors.secondaryPurple),
                const SizedBox(height: 6),
                _reversalRow(context, 'Order Cancellation Reversal', '−PKR ${_formatCurrency(reversedAmount)}',
                    Colors.red[700]!),
                Divider(height: 16, color: Colors.grey.withValues(alpha: 0.2)),
                _reversalRow(context, 'Net for this order', 'PKR 0', Theme.of(context).colorScheme.onSurface,
                    bold: true),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _reversalRow(BuildContext context, String label, String value, Color color, {bool bold = false}) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
        Text(value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: color)),
      ],
    );
  }

  void submitQuote() {
    final quote = quoteController.text.trim();

    if (quote.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("Please enter your quote.")));
      return;
    }

    final amount = double.tryParse(quote);

    if (amount == null || amount <= 0) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("Enter a valid amount.")));
      return;
    }

    context.read<BrokerQuoteCubit>().submitQuote(
      userUid: widget.orderReqData["userUid"] ?? widget.orderReqData["user_uid"],
      orderId: widget.orderReqData["orderId"] ?? widget.orderReqData["id"],
      brokerId: widget.orderReqData["brokerId"] ?? FirebaseAuth.instance.currentUser?.uid,
      amount: amount,
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.orderReqData;

    final String orderNo = (data["orderNo"] ?? data["order_no"] ?? data["orderId"] ?? "N/A").toString();
    final requestId = "Order No # $orderNo";
    final createdAt = BrokerDateFormatter.formatRequestDate(data, fallback: "Time not available");

    final String userUid = (data["userUid"] ?? data["userId"] ?? data["user_uid"] ?? data["shipperId"] ?? "").toString();

    final pickupCity = (data["pickupCity"] ?? data["pickup_city"] ?? "Pickup city not available").toString();
    final dropCity = (data["dropCity"] ?? data["drop_city"] ?? "Drop city not available").toString();
    final pickupComp = (data["pickupComp"] ?? data["pickup_comp"] ?? data["pickupLocation"] ?? pickupCity).toString();
    final dropComp = (data["dropComp"] ?? data["drop_comp"] ?? data["dropoffLocation"] ?? dropCity).toString();
    final double? pickupLat = (data["pickupLat"] ?? data["pickup_lat"] ?? data["pickupLatitude"] as num?)?.toDouble();
    final double? pickupLng = (data["pickupLng"] ?? data["pickup_lng"] ?? data["pickupLongitude"] as num?)?.toDouble();
    final double? dropLat = (data["dropLat"] ?? data["drop_lat"] ?? data["dropLatitude"] as num?)?.toDouble();
    final double? dropLng = (data["dropLng"] ?? data["drop_lng"] ?? data["dropLongitude"] as num?)?.toDouble();

    final itemType = (data["itemType"] ?? data["item_type"] ?? "Unknown").toString();
    final weight = (data["weight"] ?? "0").toString();
    final quantity = (data["quantity"] ?? "0").toString();
    final String vehicleType = (data["vehicleType"] ?? data["vehicle_type"] ?? "").toString().trim();
    final description = (data["additionalInfo"] ?? data["additional_info"] ?? "No description available.").toString();

    final String orderId = (data["orderId"] ?? data["id"] ?? data["orderNo"] ?? "").toString();
    final String brokerId = (data["brokerId"] ?? FirebaseAuth.instance.currentUser?.uid ?? "").toString();

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final bool isMobile = width < 600;
            final double horizontalPadding = isMobile ? 22 : width * 0.12;

            return SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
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
                      BackArrowButton(onTap: () => Navigator.pop(context)),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          "Request Details",
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),

                  SizedBox(height: isMobile ? 24 : 30),

                  // -------- Order # + time --------
                  Text(
                    requestId,
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    createdAt,
                    style: TextStyle(color: Colors.grey[500], fontSize: 12.5),
                  ),

                  SizedBox(height: isMobile ? 24 : 30),

                  // -------- Customer Information (REAL USER PROFILE FETCH) --------
                  const _SectionLabel("Customer Information"),
                  const SizedBox(height: 10),
                  FutureBuilder<DocumentSnapshot?>(
                    future: userUid.isNotEmpty
                        ? FirebaseFirestore.instance.collection("User").doc(userUid).get()
                        : Future<DocumentSnapshot?>.value(null),
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting &&
                          !snapshot.hasData) {
                        return const BrokerInfoCardSkeleton();
                      }
                      String customerName = "Loading...";
                      String phone = "Loading...";
                      String customerEmail = "Loading...";

                      if (snapshot.connectionState == ConnectionState.done) {
                        final userDoc = snapshot.data;
                        if (userDoc != null && userDoc.exists) {
                          final userData = userDoc.data() as Map<String, dynamic>? ?? {};
                          customerName = (userData['name'] ?? userData['fullName'] ?? userData['user_name'] ?? userData['userName'] ?? data['userName'] ?? 'Customer').toString();
                          phone = (userData['phone'] ?? userData['phone_number'] ?? userData['phoneNumber'] ?? data['userPhone'] ?? data['phone'] ?? 'Not Available').toString();
                          customerEmail = (userData['email'] ?? data['userEmail'] ?? 'Not Available').toString();
                        } else {
                          customerName = (data['userName'] ?? data['shipper_name'] ?? (userUid.isNotEmpty ? 'Customer' : 'Not specified')).toString();
                          phone = (data['userPhone'] ?? data['phone'] ?? 'Not Available').toString();
                          customerEmail = (data['userEmail'] ?? 'Not Available').toString();
                        }
                      }

                      return _InfoCard(
                        icon: Icons.person_pin_circle_outlined,
                        iconColor: Appcolors.primaryBlue,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "Customer Name",
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.grey[600],
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              customerName,
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              "Phone Number",
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.grey[600],
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              phone,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.grey[800],
                              ),
                            ),
                            if (customerEmail.isNotEmpty && customerEmail != 'Loading...') ...[
                              const SizedBox(height: 6),
                              Text(
                                "Email Address",
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Colors.grey[600],
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                customerEmail,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.grey[700],
                                ),
                              ),
                            ],
                            if (userUid.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                "Customer ID: $userUid",
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Colors.grey[500],
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ],
                            if (userUid.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              SizedBox(
                                width: double.infinity,
                                height: 42,
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: Appcolors.primaryBlue,
                                    side: BorderSide(
                                      color: Appcolors.primaryBlue.withValues(alpha: 0.4),
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(21),
                                    ),
                                  ),
                                  onPressed: () {
                                    final String chatId = getDeterministicChatId(brokerId, userUid);
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => BrokerChatPage(
                                          chatId: chatId,
                                          receiverId: userUid,
                                          receiverName: customerName,
                                          receiverRole: 'User',
                                          orderId: orderNo,
                                          isBrokerMode: true,
                                        ),
                                      ),
                                    );
                                  },
                                  icon: const Icon(Icons.chat_bubble_outline_rounded, size: 17),
                                  label: const Text(
                                    "Chat with User",
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),

                  SizedBox(height: isMobile ? 22 : 26),

                  // -------- Complete Route Information --------
                  const _SectionLabel("Route Information"),
                  const SizedBox(height: 10),
                  _InfoCard(
                    icon: Icons.route_outlined,
                    iconColor: Appcolors.secondaryPurple,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "PICKUP LOCATION",
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: Appcolors.tertiaryGreen,
                            letterSpacing: 0.4,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          pickupComp.isNotEmpty ? pickupComp : pickupCity,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: Theme.of(context).colorScheme.onSurface,
                            height: 1.35,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          "City: $pickupCity${(pickupLat != null && pickupLng != null && (pickupLat != 0.0 || pickupLng != 0.0)) ? '  •  GPS: ${pickupLat.toStringAsFixed(5)}, ${pickupLng.toStringAsFixed(5)}' : ''}",
                          style: TextStyle(fontSize: 11.5, color: Colors.grey[600]),
                        ),
                        const SizedBox(height: 12),
                        Divider(height: 1, color: Colors.grey.withValues(alpha: 0.18)),
                        const SizedBox(height: 12),
                        Text(
                          "DROP-OFF LOCATION",
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: Appcolors.secondaryPurple,
                            letterSpacing: 0.4,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          dropComp.isNotEmpty ? dropComp : dropCity,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: Theme.of(context).colorScheme.onSurface,
                            height: 1.35,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          "City: $dropCity${(dropLat != null && dropLng != null && (dropLat != 0.0 || dropLng != 0.0)) ? '  •  GPS: ${dropLat.toStringAsFixed(5)}, ${dropLng.toStringAsFixed(5)}' : ''}",
                          style: TextStyle(fontSize: 11.5, color: Colors.grey[600]),
                        ),
                      ],
                    ),
                  ),

                  SizedBox(height: isMobile ? 22 : 26),

                  // -------- Item Details --------
                  const _SectionLabel("Item Details"),
                  const SizedBox(height: 10),
                  _InfoCard(
                    icon: Icons.inventory_2_outlined,
                    iconColor: Appcolors.tertiaryGreen,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          itemType,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          "Weight: $weight kg",
                          style: TextStyle(
                            fontSize: 13,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          "Quantity: $quantity",
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.grey[700],
                          ),
                        ),
                        Text(
                          "Required Vehicle: ${vehicleType.isNotEmpty ? vehicleType : 'Not specified'}",
                          style: TextStyle(
                            fontSize: 13,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          description,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: Colors.grey[500],
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),

                  SizedBox(height: isMobile ? 26 : 32),

                  // -------- Real-Time Stream for Status & Actions --------
                  StreamBuilder<DocumentSnapshot>(
                    stream: (brokerId.isNotEmpty && orderId.isNotEmpty)
                        ? FirebaseFirestore.instance
                            .collection("Broker")
                            .doc(brokerId)
                            .collection("IncomingRequests")
                            .doc(orderId)
                            .snapshots()
                        : const Stream.empty(),
                    builder: (context, streamSnapshot) {
                      final Map<String, dynamic> docData = (streamSnapshot.hasData && streamSnapshot.data?.data() != null)
                          ? (streamSnapshot.data!.data() as Map<String, dynamic>)
                          : data;

                      final String rawStatus = (docData["status"] ?? "pending").toString().toLowerCase();
                      final bool isPending = rawStatus == "pending";

                      final String? assignedDriverId = docData["assigned_driver_id"] ?? docData["assignedDriverId"] ?? docData["driverId"];

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // -------- "Your Quote" section - ONLY shown when status == pending --------
                          if (isPending) ...[
                            const _SectionLabel("Your Quote (PKR)"),
                            const SizedBox(height: 10),
                            TextField(
                              controller: quoteController,
                              keyboardType: TextInputType.number,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                              ),
                              decoration: InputDecoration(
                                hintText: "Enter Your Quote",
                                hintStyle: TextStyle(
                                  color: Colors.grey[400],
                                  fontWeight: FontWeight.normal,
                                  fontSize: 15,
                                ),
                                filled: true,
                                fillColor: AppTheme.inputSurface(context),
                                contentPadding: const EdgeInsets.symmetric(vertical: 16),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: BorderSide.none,
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: BorderSide(
                                    color: Colors.grey.withValues(alpha: 0.2),
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: BorderSide(
                                    color: Appcolors.secondaryPurple,
                                    width: 1.6,
                                  ),
                                ),
                              ),
                            ),

                            SizedBox(height: isMobile ? 22 : 26),

                            BlocListener<BrokerQuoteCubit, BrokerQuoteState>(
                              listener: (context, state) {
                                if (state is BrokerQuoteSuccess) {
                                  Navigator.pop(context);
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        "Quote Submitted: PKR ${state.amount.toStringAsFixed(0)}",
                                      ),
                                    ),
                                  );
                                } else if (state is BrokerQuoteError) {
                                  ScaffoldMessenger.of(
                                    context,
                                  ).showSnackBar(SnackBar(content: Text(state.error)));
                                }
                              },
                              child: BlocBuilder<BrokerQuoteCubit, BrokerQuoteState>(
                                builder: (context, state) {
                                  final bool loading = state is BrokerQuoteLoading;

                                  return SizedBox(
                                    width: double.infinity,
                                    height: 54,
                                    child: ElevatedButton(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Appcolors.secondaryPurple,
                                        disabledBackgroundColor: Appcolors.secondaryPurple
                                            .withValues(alpha: 0.6),
                                        elevation: 0,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(28),
                                        ),
                                      ),
                                      onPressed: loading ? null : submitQuote,
                                      child: loading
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
                                              "Submit Quote",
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
                            ),

                            SizedBox(height: isMobile ? 20 : 24),
                          ],                          // -------- BROKER REQUEST STATUS SECTION --------
                          const _SectionLabel("Broker Request Status"),
                          const SizedBox(height: 10),
                          Builder(
                            builder: (_) {
                              final bool isOfferSent = rawStatus == 'fare_offered' || rawStatus == 'offer_sent_by_broker';
                              final bool isRejectedOrCancelled = rawStatus == 'rejected' || rawStatus == 'cancelled';
                              final bool isShipperCancelled = rawStatus == 'cancelled' &&
                                  (docData['cancelled_by'] ?? '').toString() == 'shipper';
                              final bool isShipperRejected = !isShipperCancelled &&
                                  isRejectedOrCancelled &&
                                  (docData['rejection_actor'] == 'shipper' || docData['shipper_decision'] == 'rejected');
                              final String shipperName = (docData['shipper_name'] ?? docData['userName'] ?? '').toString().trim();

                              final Color statusColor;
                              final IconData statusIcon;
                              final String statusTitle;
                              final String statusSubtitle;

                              if (isRejectedOrCancelled) {
                                statusColor = Colors.red;
                                statusIcon = Icons.cancel_rounded;
                                statusTitle = isShipperCancelled
                                    ? "Cancelled by Shipper"
                                    : isShipperRejected
                                        ? "Rejected by Shipper"
                                        : (rawStatus == 'cancelled' ? "Order Cancelled" : "Request Rejected");
                                statusSubtitle = isShipperCancelled
                                    ? "The shipper cancelled this request before a driver was assigned. No further action is possible."
                                    : isShipperRejected
                                        ? "The shipper declined your quote."
                                        : "This request was declined or cancelled.";
                              } else if (isPending) {
                                statusColor = Colors.amber[700]!;
                                statusIcon = Icons.hourglass_top_rounded;
                                statusTitle = "Pending Broker Action";
                                statusSubtitle = "Submit a quote or accept the request to proceed.";
                              } else if (isOfferSent) {
                                statusColor = Appcolors.primaryBlue;
                                statusIcon = Icons.mark_email_read_outlined;
                                statusTitle = "Offer Sent by Broker";
                                statusSubtitle = "Waiting for Shipper Response";
                              } else if (rawStatus == 'accepted') {
                                statusColor = Appcolors.tertiaryGreen;
                                statusIcon = Icons.check_circle_rounded;
                                statusTitle = shipperName.isNotEmpty
                                    ? "Accepted by Shipper – $shipperName"
                                    : "Accepted by Shipper";
                                statusSubtitle = "Shipper accepted your offer. Ready to assign a driver.";
                              } else if (rawStatus == 'driver_offer_sent') {
                                statusColor = Appcolors.primaryBlue;
                                statusIcon = Icons.send_rounded;
                                statusTitle = shipperName.isNotEmpty
                                    ? "Accepted by Shipper – $shipperName"
                                    : "Accepted by Shipper";
                                statusSubtitle = "Driver offer sent — Waiting for Driver Acceptance.";
                              } else {
                                statusColor = Appcolors.secondaryPurple;
                                statusIcon = Icons.check_circle_rounded;
                                statusTitle = "Confirmed & Active";
                                statusSubtitle = "Order is confirmed and progressing under your management.";
                              }

                              return Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: statusColor.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: statusColor.withValues(alpha: 0.3),
                                    width: 1.2,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: statusColor,
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(statusIcon, color: Colors.white, size: 18),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            statusTitle,
                                            style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w800,
                                              color: statusColor,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            statusSubtitle,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: Colors.grey[700],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),

                          SizedBox(height: isMobile ? 22 : 26),

                          // -------- SHIPMENT FINANCIALS (CUSTOMER FARE & DRIVER PAYMENT) --------
                          if (!isPending) ...[
                            const _SectionLabel("Shipment Financials"),
                            const SizedBox(height: 10),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: Theme.of(context).cardColor,
                                borderRadius: BorderRadius.circular(18),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.04),
                                    blurRadius: 10,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                              ),
                              child: Column(
                                children: [
                                  _buildFinancialStatusRows(context, rawStatus, docData),
                                  if (docData["driver_fare"] != null || docData["driverFare"] != null || docData["assigned_fare"] != null) ...[
                                    const SizedBox(height: 12),
                                    Divider(height: 1, color: Colors.grey.withValues(alpha: 0.15)),
                                    const SizedBox(height: 12),
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Row(
                                          children: [
                                            const Icon(Icons.badge_outlined, size: 18, color: Appcolors.tertiaryGreen),
                                            const SizedBox(width: 8),
                                            Text(
                                              "Driver Payment / Fare",
                                              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: Theme.of(context).colorScheme.onSurface),
                                            ),
                                          ],
                                        ),
                                        Text(
                                          "PKR ${_formatCurrency(_parseAmount(docData["driver_fare"] ?? docData["driverFare"] ?? docData["assigned_fare"]))}",
                                          style: const TextStyle(
                                            fontSize: 15.5,
                                            fontWeight: FontWeight.w800,
                                            color: Appcolors.tertiaryGreen,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            SizedBox(height: isMobile ? 22 : 26),
                          ],

                          // -------- DRIVER ASSIGNMENT & LIFECYCLE STATUS SECTION --------
                          const _SectionLabel("Driver Assignment & Status"),
                          const SizedBox(height: 10),
                          _buildDriverLifecycleCard(
                            rawStatus: rawStatus,
                            assignedDriverId: assignedDriverId,
                            assignedDriverName: docData["assigned_driver_name"] ?? docData["driverName"] ?? docData["assignedDriverName"],
                            driverOfferedFare: docData["driver_fare"] ?? docData["assigned_fare"] ?? docData["driverFare"],
                            driverAcceptedFare: docData["driver_accepted_fare"] ?? docData["driver_fare"] ?? docData["assigned_fare"],
                          ),

                          SizedBox(height: isMobile ? 22 : 26),

                          // -------- ORDER STATUS TIMELINE --------
                          const _SectionLabel("Order Status Timeline"),
                          const SizedBox(height: 10),
                          _OrderStatusTimeline(docData: docData),

                          SizedBox(height: isMobile ? 22 : 26),

                          // -------- DRIVER DETAILS CARD (Only when Driver Accepted / Assigned) --------
                          if (assignedDriverId != null &&
                              assignedDriverId.toString().isNotEmpty &&
                              rawStatus != 'driver_offer_sent') ...[
                            const _SectionLabel("Assigned Driver Details"),
                            const SizedBox(height: 10),
                            _buildDriverInfoCard(
                              context: context,
                              driverId: assignedDriverId.toString(),
                              fallbackName: (docData["assigned_driver_name"] ?? docData["driverName"] ?? "Driver").toString(),
                              fallbackPhone: (docData["assigned_driver_phone"] ?? docData["driverPhone"] ?? "").toString(),
                              fare: docData["driver_accepted_fare"] ?? docData["driver_fare"] ?? docData["assigned_fare"] ?? docData["brokerOffer"],
                              orderNo: orderNo,
                              brokerId: brokerId,
                            ),
                            SizedBox(height: isMobile ? 22 : 26),
                          ],

                          // -------- LIVE DRIVER GPS TRACKING (Active rides only - NOT completed) --------
                          if (assignedDriverId != null &&
                              assignedDriverId.toString().isNotEmpty &&
                              rawStatus != 'completed' &&
                              rawStatus != 'delivered' &&
                              (rawStatus == 'in_transit' || rawStatus == 'in_progress' || rawStatus == 'accepted_by_driver')) ...[
                            const _SectionLabel("Live Driver GPS Tracking"),
                            const SizedBox(height: 10),
                            StreamBuilder<DocumentSnapshot>(
                              stream: FirebaseFirestore.instance
                                  .collection("Driver")
                                  .doc(assignedDriverId.toString())
                                  .snapshots(),
                              builder: (context, locSnapshot) {
                                double? lat;
                                double? lng;

                                if (locSnapshot.hasData && locSnapshot.data != null && locSnapshot.data!.exists) {
                                  final lData = locSnapshot.data!.data() as Map<String, dynamic>? ?? {};
                                  final numRawLat = lData['driver_latitude'] ?? lData['latitude'] ?? lData['lat'];
                                  final numRawLng = lData['driver_longitude'] ?? lData['longitude'] ?? lData['lng'];
                                  if (numRawLat != null && numRawLng != null) {
                                    lat = (numRawLat as num).toDouble();
                                    lng = (numRawLng as num).toDouble();
                                  }
                                }

                                final bool hasLocation = lat != null && lng != null && (lat != 0.0 || lng != 0.0);

                                return Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: Theme.of(context).cardColor,
                                    borderRadius: BorderRadius.circular(18),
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
                                        width: 44,
                                        height: 44,
                                        decoration: BoxDecoration(
                                          color: hasLocation
                                              ? Appcolors.tertiaryGreen.withValues(alpha: 0.12)
                                              : Colors.grey.withValues(alpha: 0.12),
                                          shape: BoxShape.circle,
                                        ),
                                        child: Icon(
                                          hasLocation ? Icons.my_location_rounded : Icons.location_off_outlined,
                                          color: hasLocation ? Appcolors.tertiaryGreen : Colors.grey[600],
                                          size: 22,
                                        ),
                                      ),
                                      const SizedBox(width: 14),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Text(
                                                  hasLocation ? "Live Driver GPS Active" : "Location Unavailable",
                                                  style: TextStyle(
                                                    fontSize: 14.5,
                                                    fontWeight: FontWeight.w800,
                                                    color: hasLocation ? Theme.of(context).colorScheme.onSurface : Colors.grey[700],
                                                  ),
                                                ),
                                                if (hasLocation) ...[
                                                  const SizedBox(width: 6),
                                                  Container(
                                                    width: 8,
                                                    height: 8,
                                                    decoration: const BoxDecoration(
                                                      color: Appcolors.tertiaryGreen,
                                                      shape: BoxShape.circle,
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              hasLocation
                                                  ? "Latitude: ${lat.toStringAsFixed(5)}°, Longitude: ${lng.toStringAsFixed(5)}°"
                                                  : "Driver location not yet received / GPS disabled",
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                color: hasLocation ? Colors.grey[800] : Colors.grey[500],
                                                fontWeight: hasLocation ? FontWeight.w600 : FontWeight.normal,
                                              ),
                                            ),
                                            const SizedBox(height: 10),
                                            SizedBox(
                                              width: double.infinity,
                                              height: 38,
                                              child: OutlinedButton.icon(
                                                style: OutlinedButton.styleFrom(
                                                  foregroundColor: Appcolors.primaryBlue,
                                                  side: BorderSide(
                                                    color: Appcolors.primaryBlue.withValues(alpha: 0.35),
                                                  ),
                                                  shape: RoundedRectangleBorder(
                                                    borderRadius: BorderRadius.circular(19),
                                                  ),
                                                ),
                                                onPressed: () {
                                                  Navigator.push(
                                                    context,
                                                    MaterialPageRoute(
                                                      builder: (_) => OrderTrackingPage(
                                                        orderStatusDetail: docData,
                                                      ),
                                                    ),
                                                  );
                                                },
                                                icon: const Icon(Icons.map_outlined, size: 16),
                                                label: const Text(
                                                  "Live Map Tracking",
                                                  style: TextStyle(
                                                    fontSize: 12.5,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                            SizedBox(height: isMobile ? 22 : 26),
                          ],

                          // -------- Reject / Assign Driver Action Buttons --------
                          if (rawStatus == "pending")
                            SizedBox(
                              width: double.infinity,
                              height: 50,
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.red[700],
                                  side: BorderSide(color: Colors.red.withValues(alpha: 0.4)),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(25),
                                  ),
                                ),
                                onPressed: () async {
                                  await context.read<BrokerCubit>().rejectRequest(docData);
                                  if (context.mounted) {
                                    Navigator.pop(context);
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text("Request Rejected"),
                                        backgroundColor: Colors.redAccent,
                                      ),
                                    );
                                  }
                                },
                                icon: const Icon(Icons.cancel_outlined, size: 18),
                                label: const Text(
                                  "Reject",
                                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                                ),
                              ),
                            )
                          else if ((rawStatus == "accepted" || rawStatus == "driver_rejected") &&
                              (assignedDriverId == null || assignedDriverId.toString().isEmpty))
                            SizedBox(
                              width: double.infinity,
                              height: 52,
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Appcolors.tertiaryGreen,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(26),
                                  ),
                                ),
                                onPressed: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => BrokerAssignDriverPage(
                                        orderData: docData,
                                      ),
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.person_add_alt_1_rounded, color: Colors.white, size: 20),
                                label: const Text(
                                  "Assign Driver to Order",
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            )
                          else if (rawStatus == "accepted_by_driver" || rawStatus == "in_progress")
                            SizedBox(
                              width: double.infinity,
                              height: 52,
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF1565C0),
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(26),
                                  ),
                                ),
                                onPressed: () async {
                                  final confirm = await showDialog<bool>(
                                    context: context,
                                    builder: (ctx) => AlertDialog(
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(18),
                                      ),
                                      title: const Text(
                                        "Mark Order as Completed?",
                                        style: TextStyle(fontWeight: FontWeight.w800),
                                      ),
                                      content: const Text(
                                        "This will mark the order as successfully completed and update all records. This action cannot be undone.",
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () => Navigator.pop(ctx, false),
                                          child: const Text("Cancel"),
                                        ),
                                        ElevatedButton(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: const Color(0xFF1565C0),
                                            shape: RoundedRectangleBorder(
                                              borderRadius: BorderRadius.circular(12),
                                            ),
                                          ),
                                          onPressed: () => Navigator.pop(ctx, true),
                                          child: const Text(
                                            "Confirm",
                                            style: TextStyle(color: Colors.white),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                  if (confirm == true && context.mounted) {
                                    await context.read<BrokerCubit>().completeOrder(docData);
                                    if (context.mounted) {
                                      Navigator.pop(context);
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                          content: Text("Order marked as Completed ✓"),
                                          backgroundColor: Color(0xFF1565C0),
                                        ),
                                      );
                                    }
                                  }
                                },
                                icon: const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
                                label: const Text(
                                  "Mark as Completed",
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            )
                          else if (rawStatus == "completed" || rawStatus == "delivered") ...[
                            // Delivery Duration Summary
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: Theme.of(context).cardColor,
                                borderRadius: BorderRadius.circular(18),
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
                                    width: 38,
                                    height: 38,
                                    decoration: BoxDecoration(
                                      color: Appcolors.tertiaryGreen.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: const Icon(Icons.timer_outlined, color: Appcolors.tertiaryGreen, size: 20),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          "Actual Delivery Time",
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: Colors.grey,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          docData["delivery_duration_seconds"] != null
                                              ? _formatDurationSeconds((docData["delivery_duration_seconds"] as num).toInt())
                                              : "Delivered successfully",
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w800,
                                            color: Theme.of(context).colorScheme.onSurface,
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
                                    child: const Text(
                                      "Completed",
                                      style: TextStyle(
                                        color: Appcolors.tertiaryGreen,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),

                            // Rate Driver Button
                            if (assignedDriverId != null &&
                                assignedDriverId.toString().isNotEmpty &&
                                docData['broker_reviewed_driver'] != true) ...[
                              SizedBox(
                                width: double.infinity,
                                height: 50,
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Appcolors.secondaryPurple,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(25),
                                    ),
                                    elevation: 0,
                                  ),
                                  onPressed: () {
                                    final String dName = (docData["assigned_driver_name"] ??
                                            docData["driverName"] ??
                                            docData["driver_name"] ??
                                            'Driver')
                                        .toString();
                                    _showRateDriverDialog(
                                      context: context,
                                      orderId: orderId,
                                      driverId: assignedDriverId.toString(),
                                      driverName: dName,
                                      brokerId: brokerId,
                                    );
                                  },
                                  icon: const Icon(Icons.star_rounded, color: Colors.white, size: 20),
                                  label: const Text(
                                    "Rate Driver",
                                    style: TextStyle(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            ] else if (docData['broker_reviewed_driver'] == true) ...[
                              SizedBox(
                                width: double.infinity,
                                height: 50,
                                child: OutlinedButton.icon(
                                  onPressed: null,
                                  style: OutlinedButton.styleFrom(
                                    disabledForegroundColor: Appcolors.secondaryPurple,
                                    backgroundColor: Appcolors.secondaryPurple.withValues(alpha: 0.08),
                                    side: BorderSide(
                                      color: Appcolors.secondaryPurple.withValues(alpha: 0.35),
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(25),
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.check_circle_rounded,
                                    color: Appcolors.secondaryPurple,
                                    size: 20,
                                  ),
                                  label: const Text(
                                    "Review Submitted",
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: Appcolors.secondaryPurple,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ],

                      );
                    },
                  ),

                  const SizedBox(height: 20),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildDriverLifecycleCard({
    required String rawStatus,
    required String? assignedDriverId,
    required dynamic assignedDriverName,
    required dynamic driverOfferedFare,
    required dynamic driverAcceptedFare,
  }) {
    final bool hasDriver = assignedDriverId != null && assignedDriverId.toString().isNotEmpty;

    // 1. Not assigned
    if (!hasDriver) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.amber.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.amber.withValues(alpha: 0.3), width: 1.2),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.amber[700],
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.person_outline_rounded, color: Colors.white, size: 18),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Driver Not Assigned",
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: Colors.amber[900],
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    "Assign an eligible driver from your network to handle transit.",
                    style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    // 2. Offer Sent
    if (rawStatus == 'driver_offer_sent') {
      final fareStr = driverOfferedFare != null ? "PKR $driverOfferedFare" : "Fare Pending";
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF1565C0).withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFF1565C0).withValues(alpha: 0.3), width: 1.2),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: const BoxDecoration(
                color: Color(0xFF1565C0),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.send_rounded, color: Colors.white, size: 18),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    "Waiting for Driver Acceptance",
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF1565C0),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    "Offer sent to $assignedDriverName. Offered Fare: $fareStr",
                    style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    // 3. Driver Rejected
    if (rawStatus == 'driver_rejected') {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.red.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.red.withValues(alpha: 0.3), width: 1.2),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: const BoxDecoration(
                color: Colors.red,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.cancel_outlined, color: Colors.white, size: 18),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    "Driver Declined Offer",
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: Colors.red,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    "$assignedDriverName declined this offer. You can re-assign another driver.",
                    style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    // 4. Accepted by Driver
    if (rawStatus == 'accepted_by_driver') {
      final fareStr = driverAcceptedFare != null ? "PKR $driverAcceptedFare" : "Agreed Fare";
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Appcolors.tertiaryGreen.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Appcolors.tertiaryGreen.withValues(alpha: 0.3), width: 1.2),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: const BoxDecoration(
                color: Appcolors.tertiaryGreen,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.check_circle_rounded, color: Colors.white, size: 18),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    "Driver Confirmed / Accepted",
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: Appcolors.tertiaryGreen,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    "$assignedDriverName confirmed. Driver Fare: $fareStr",
                    style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    // 5. In Transit
    if (rawStatus == 'in_transit' || rawStatus == 'in_progress') {
      final fareStr = driverAcceptedFare != null ? "PKR $driverAcceptedFare" : "Agreed Fare";
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Appcolors.primaryBlue.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Appcolors.primaryBlue.withValues(alpha: 0.3), width: 1.2),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: const BoxDecoration(
                color: Appcolors.primaryBlue,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.local_shipping_rounded, color: Colors.white, size: 18),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    "In Transit",
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: Appcolors.primaryBlue,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    "Goods are currently in transit with $assignedDriverName ($fareStr).",
                    style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    // 6. Completed
    if (rawStatus == 'completed' || rawStatus == 'delivered') {
      final fareStr = driverAcceptedFare != null ? "PKR $driverAcceptedFare" : "Agreed Fare";
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Appcolors.tertiaryGreen.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Appcolors.tertiaryGreen.withValues(alpha: 0.3), width: 1.2),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: const BoxDecoration(
                color: Appcolors.tertiaryGreen,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.task_alt_rounded, color: Colors.white, size: 18),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    "Delivery Completed",
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: Appcolors.tertiaryGreen,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    "Completed by $assignedDriverName. Final Driver Fare: $fareStr",
                    style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return const SizedBox.shrink();
  }

  Widget _buildDriverInfoCard({
    required BuildContext context,
    required String driverId,
    required String fallbackName,
    required String fallbackPhone,
    required dynamic fare,
    required String orderNo,
    required String brokerId,
  }) {
    return FutureBuilder<DocumentSnapshot?>(
      future: driverId.isNotEmpty
          ? FirebaseFirestore.instance.collection("Driver").doc(driverId).get()
          : Future<DocumentSnapshot?>.value(null),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const BrokerInfoCardSkeleton();
        }
        String driverName = fallbackName;
        String phone = fallbackPhone;
        String vehicle = "Not specified";
        String plate = "Not specified";

        if (snapshot.connectionState == ConnectionState.done && snapshot.data != null && snapshot.data!.exists) {
          final dData = snapshot.data!.data() as Map<String, dynamic>? ?? {};
          driverName = (dData['name'] ?? dData['driver_name'] ?? fallbackName).toString();
          phone = (dData['phone'] ?? dData['driver_phone'] ?? fallbackPhone).toString();
          vehicle = (dData['vehicle_type'] ?? dData['vehicleType'] ?? 'Not specified').toString();
          plate = (dData['vehicle_number'] ?? dData['vehicleNumber'] ?? 'Not specified').toString();
        }

        final fareDisplay = fare != null ? "PKR $fare" : "Not specified";

        return _InfoCard(
          icon: Icons.badge_outlined,
          iconColor: Appcolors.primaryBlue,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                driverName,
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                "Phone: $phone",
                style: TextStyle(fontSize: 13, color: Colors.grey[700]),
              ),
              const SizedBox(height: 2),
              Text(
                "Vehicle: $vehicle ($plate)",
                style: TextStyle(fontSize: 13, color: Colors.grey[700]),
              ),
              const SizedBox(height: 2),
              Text(
                "Driver Fare: $fareDisplay",
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Appcolors.tertiaryGreen,
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 40,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Appcolors.primaryBlue,
                    side: BorderSide(
                      color: Appcolors.primaryBlue.withValues(alpha: 0.4),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                  onPressed: () {
                    final String chatId = getDeterministicChatId(brokerId, driverId);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => BrokerChatPage(
                          chatId: chatId,
                          receiverId: driverId,
                          receiverName: driverName,
                          receiverRole: 'Driver',
                          orderId: orderNo,
                          isBrokerMode: true,
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.chat_bubble_outline_rounded, size: 17),
                  label: const Text(
                    "Chat with Driver",
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  String _formatDurationSeconds(int seconds) {
    if (seconds < 60) return "$seconds seconds";
    final int minutes = seconds ~/ 60;
    if (minutes < 60) return "$minutes min${minutes > 1 ? 's' : ''}";
    final int hours = minutes ~/ 60;
    final int remMin = minutes % 60;
    if (remMin == 0) return "$hours hr${hours > 1 ? 's' : ''}";
    return "$hours hr $remMin min";
  }

  void _showRateDriverDialog({
    required BuildContext context,
    required String orderId,
    required String driverId,
    required String driverName,
    required String brokerId,
  }) {
    double rating = 5.0;
    final TextEditingController commentCtrl = TextEditingController();
    bool isSubmitting = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          return Container(
            decoration: BoxDecoration(
              color: Theme.of(context).cardColor,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            ),
            padding: EdgeInsets.fromLTRB(
              20,
              20,
              20,
              20 + MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey[300],
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    "Rate Driver: $driverName",
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    "Rate the driver's performance on Order #$orderId",
                    style: TextStyle(fontSize: 12.5, color: Colors.grey[600]),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(5, (index) {
                      final starVal = index + 1.0;
                      return IconButton(
                        icon: Icon(
                          starVal <= rating ? Icons.star_rounded : Icons.star_outline_rounded,
                          color: Colors.amber[600],
                          size: 34,
                        ),
                        onPressed: () => setModalState(() => rating = starVal),
                      );
                    }),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: commentCtrl,
                    maxLines: 3,
                    decoration: InputDecoration(
                      hintText: "Add feedback on driving, punctuality, and communication...",
                      hintStyle: TextStyle(fontSize: 12.5, color: Colors.grey[400]),
                      filled: true,
                      fillColor: AppTheme.nestedSurface(context),
                      contentPadding: const EdgeInsets.all(14),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: Colors.grey.withValues(alpha: 0.2)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Appcolors.secondaryPurple,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                      ),
                      onPressed: isSubmitting
                          ? null
                          : () async {
                              setModalState(() => isSubmitting = true);
                              final currentUser = FirebaseAuth.instance.currentUser;
                              final brokerUid = currentUser?.uid ?? brokerId;
                              final brokerName = currentUser?.displayName ?? 'Broker';

                              final ok = await ReviewService().submitDriverReview(
                                orderId: orderId,
                                driverId: driverId,
                                reviewerId: brokerUid,
                                reviewerName: brokerName,
                                reviewerRole: 'broker',
                                rating: rating,
                                comment: commentCtrl.text,
                                brokerId: brokerId,
                              );

                              if (ctx.mounted) {
                                Navigator.pop(ctx);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(ok
                                        ? "Driver rated successfully ✓"
                                        : "Review already recorded for this order."),
                                    backgroundColor: ok ? Appcolors.tertiaryGreen : Colors.grey[700],
                                  ),
                                );
                              }
                            },
                      child: isSubmitting
                          ? const CircularProgressIndicator(color: Colors.white)
                          : const Text(
                              "Submit Driver Rating",
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ).whenComplete(() => commentCtrl.dispose());
  }
}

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

class _InfoCard extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final Widget child;

  const _InfoCard({
    required this.icon,
    required this.iconColor,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: iconColor, size: 19),
          ),
          const SizedBox(width: 14),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _TimelineStep {
  final String title;
  final String? timeLabel;
  final Color color;
  final IconData icon;
  final bool isCurrent;

  const _TimelineStep({
    required this.title,
    this.timeLabel,
    required this.color,
    required this.icon,
    this.isCurrent = false,
  });
}

class _OrderStatusTimeline extends StatelessWidget {
  final Map<String, dynamic> docData;
  const _OrderStatusTimeline({required this.docData});

  String? _fmtTs(dynamic ts, {String? fallbackText}) {
    if (ts is Timestamp) {
      return DateFormat('dd MMM yyyy, hh:mm a').format(ts.toDate());
    }
    if (ts is DateTime) {
      return DateFormat('dd MMM yyyy, hh:mm a').format(ts);
    }
    if (fallbackText != null && fallbackText.trim().isNotEmpty) {
      return fallbackText.trim();
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final String status = (docData['status'] ?? 'pending').toString().trim().toLowerCase();
    final List<_TimelineStep> steps = [];

    // 1. Request Received
    steps.add(_TimelineStep(
      title: 'Request Received',
      timeLabel: _fmtTs(docData['created_at'] ?? docData['createdAt'], fallbackText: docData['date']?.toString()),
      color: Appcolors.tertiaryGreen,
      icon: Icons.inbox_rounded,
      isCurrent: status == 'pending',
    ));

    // 2. Offer Sent by Broker
    final bool hasOffer = docData['quote_submitted_at'] != null ||
        docData['brokerOffer'] != null ||
        docData['quoteAmount'] != null ||
        status != 'pending';
    // A quotation rejected by the shipper was still sent, so keep that step.
    final bool quoteRejectedByShipper = status == 'rejected' &&
        (docData['rejection_actor'] == 'shipper' || docData['shipper_decision'] == 'rejected');
    if (hasOffer && (status != 'rejected' || quoteRejectedByShipper)) {
      steps.add(_TimelineStep(
        title: 'Offer Sent by Broker',
        timeLabel: _fmtTs(docData['quote_submitted_at']),
        color: Appcolors.primaryBlue,
        icon: Icons.mark_email_read_outlined,
      ));
    }

    // 3. Waiting for Shipper Response
    if (status == 'fare_offered' || status == 'offer_sent_by_broker') {
      steps.add(const _TimelineStep(
        title: 'Waiting for Shipper Response',
        color: Appcolors.primaryBlue,
        icon: Icons.hourglass_top_rounded,
        isCurrent: true,
      ));
    }

    // Alternative: Rejected by Shipper / Broker
    if (status == 'rejected') {
      final bool byShipper =
          docData['rejection_actor'] == 'shipper' || docData['shipper_decision'] == 'rejected';
      steps.add(_TimelineStep(
        title: byShipper ? 'Rejected by Shipper' : 'Request Rejected',
        timeLabel: _fmtTs(docData['rejected_at']),
        color: Colors.red,
        icon: Icons.cancel_rounded,
        isCurrent: true,
      ));
    }

    // 4. Accepted by Shipper
    final bool shipperAccepted = docData['accepted_at'] != null ||
        const [
          'accepted',
          'driver_offer_sent',
          'driver_rejected',
          'accepted_by_driver',
          'in_transit',
          'in_progress',
          'arrived_at_pickup',
          'heading_to_drop',
          'completed',
          'delivered',
        ].contains(status);
    if (shipperAccepted) {
      steps.add(_TimelineStep(
        title: 'Accepted by Shipper',
        timeLabel: _fmtTs(docData['accepted_at']),
        color: Appcolors.tertiaryGreen,
        icon: Icons.thumb_up_alt_rounded,
        isCurrent: status == 'accepted',
      ));
    }

    // Alternative: Driver Rejected
    if (status == 'driver_rejected' || docData['driver_rejected_at'] != null) {
      steps.add(_TimelineStep(
        title: 'Rejected by Driver (Ready for Re-assignment)',
        timeLabel: _fmtTs(docData['driver_rejected_at']),
        color: Colors.orange[800]!,
        icon: Icons.person_off_outlined,
        isCurrent: status == 'driver_rejected',
      ));
    }

    // 5 & 6. Driver Offer Sent + Waiting for Driver Acceptance
    final bool driverOfferSent = docData['driver_offer_sent_at'] != null ||
        const [
          'driver_offer_sent',
          'accepted_by_driver',
          'in_transit',
          'in_progress',
          'arrived_at_pickup',
          'heading_to_drop',
          'completed',
          'delivered',
        ].contains(status);
    if (driverOfferSent) {
      steps.add(_TimelineStep(
        title: 'Driver Offer Sent',
        timeLabel: _fmtTs(docData['driver_offer_sent_at']),
        color: Appcolors.secondaryPurple,
        icon: Icons.send_rounded,
      ));
      if (status == 'driver_offer_sent') {
        steps.add(const _TimelineStep(
          title: 'Waiting for Driver Acceptance',
          color: Appcolors.primaryBlue,
          icon: Icons.hourglass_bottom_rounded,
          isCurrent: true,
        ));
      }
    }

    // 7 & 8. Accepted by Driver & Driver Assigned
    final bool driverAccepted = docData['driver_accepted_at'] != null ||
        const [
          'accepted_by_driver',
          'in_transit',
          'in_progress',
          'arrived_at_pickup',
          'heading_to_drop',
          'completed',
          'delivered',
        ].contains(status);
    if (driverAccepted) {
      steps.add(_TimelineStep(
        title: 'Accepted by Driver',
        timeLabel: _fmtTs(docData['driver_accepted_at']),
        color: Appcolors.tertiaryGreen,
        icon: Icons.verified_user_rounded,
      ));
      steps.add(_TimelineStep(
        title: 'Driver Assigned',
        timeLabel: _fmtTs(docData['driver_accepted_at']),
        color: Appcolors.tertiaryGreen,
        icon: Icons.local_shipping_outlined,
        isCurrent: status == 'accepted_by_driver',
      ));
    }

    // 9. In Transit
    final bool inTransit = docData['ride_started_at'] != null ||
        const [
          'in_transit',
          'in_progress',
          'arrived_at_pickup',
          'heading_to_drop',
          'completed',
          'delivered',
        ].contains(status);
    if (inTransit) {
      steps.add(_TimelineStep(
        title: 'In Transit',
        timeLabel: _fmtTs(docData['ride_started_at']),
        color: Appcolors.primaryBlue,
        icon: Icons.navigation_rounded,
        isCurrent: const ['in_transit', 'in_progress', 'arrived_at_pickup', 'heading_to_drop'].contains(status),
      ));
    }

    // 10. Completed
    if (status == 'completed' || status == 'delivered') {
      steps.add(_TimelineStep(
        title: 'Completed',
        timeLabel: _fmtTs(docData['completed_at']),
        color: Appcolors.tertiaryGreen,
        icon: Icons.task_alt_rounded,
        isCurrent: true,
      ));
    }

    // Alternative: Cancelled
    if (status == 'cancelled') {
      steps.add(_TimelineStep(
        title: (docData['cancelled_by'] ?? '').toString() == 'shipper'
            ? 'Cancelled by Shipper'
            : 'Order Cancelled',
        timeLabel: _fmtTs(docData['cancelled_at'] ?? docData['updated_at']),
        color: Colors.red,
        icon: Icons.block_rounded,
        isCurrent: true,
      ));
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        children: List.generate(steps.length, (i) {
          final step = steps[i];
          final bool isLast = i == steps.length - 1;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: step.color.withValues(alpha: step.isCurrent ? 1.0 : 0.14),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      step.icon,
                      size: 15,
                      color: step.isCurrent ? Colors.white : step.color,
                    ),
                  ),
                  if (!isLast)
                    Container(
                      width: 2,
                      height: 26,
                      color: step.color.withValues(alpha: 0.25),
                    ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(bottom: isLast ? 0 : 12, top: 2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        step.title,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: step.isCurrent ? FontWeight.w800 : FontWeight.w700,
                          color: step.isCurrent ? step.color : Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                      if (step.timeLabel != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          step.timeLabel!,
                          style: TextStyle(fontSize: 11.5, color: Colors.grey[600]),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          );
        }),
      ),
    );
  }
}
