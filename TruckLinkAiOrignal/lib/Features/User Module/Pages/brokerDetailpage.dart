// import 'package:flutter/material.dart';
// import 'package:flutter_bloc/flutter_bloc.dart';
// import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
// import 'package:trucklinkai_orignal/Features/Auth/Widgets/continueButton.dart';
// import 'package:trucklinkai_orignal/Features/User%20Module/Pages/brokerchatpage.dart';
// import 'package:trucklinkai_orignal/Features/User%20Module/Widgets/appBar.dart';
// import 'package:trucklinkai_orignal/Features/User%20Module/Widgets/heading.dart';
// import 'package:trucklinkai_orignal/Features/User%20Module/Widgets/shipperbottomnavbar.dart';
// import 'package:trucklinkai_orignal/Features/User%20Module/bloc/CreateReqBloc/createReqcubit.dart';
// import 'package:trucklinkai_orignal/Features/User%20Module/bloc/CreateReqBloc/createReqstate.dart';

// class BrokerDetailPage extends StatefulWidget {
//   const BrokerDetailPage({super.key, required this.brokerData});
//   final Map<String, dynamic> brokerData;

//   @override
//   State<BrokerDetailPage> createState() => _BrokerDetailPageState();
// }

// class _BrokerDetailPageState extends State<BrokerDetailPage> {
//   @override
//   Widget build(BuildContext context) {
//     return Scaffold(
//       body: SafeArea(
//         child: SingleChildScrollView(
//           physics: BouncingScrollPhysics(),
//           child: Container(
//             padding: EdgeInsets.symmetric(horizontal: 35),
//             color: Appcolors.background,
//             child: Column(
//               mainAxisAlignment: MainAxisAlignment.start,
//               crossAxisAlignment: CrossAxisAlignment.start,
//               children: [
//                 AppBarContainer(
//                   title: widget.brokerData["name"],
//                   backArrow: true,
//                 ),

//                 SizedBox(height: 20),
//                 Heading(text: "Broker Details"),
//                 SizedBox(height: 10),
//                 Container(
//                   width: double.infinity,

//                   padding: EdgeInsets.all(15),
//                   decoration: BoxDecoration(
//                     color: Colors.white,
//                     borderRadius: BorderRadius.circular(10),
//                   ),
//                   child: Column(
//                     mainAxisAlignment: MainAxisAlignment.center,
//                     crossAxisAlignment: CrossAxisAlignment.start,
//                     children: [
//                       Row(
//                         children: [
//                           Text(
//                             "Broker ID #  ",
//                             style: TextStyle(
//                               color: Colors.black,
//                               fontSize: 12,
//                               fontWeight: FontWeight.bold,
//                             ),
//                           ),
//                           Text(
//                             widget.brokerData["uid"],
//                             style: TextStyle(
//                               color: const Color.fromARGB(255, 45, 45, 45),
//                               fontSize: 10,
//                             ),
//                           ),
//                         ],
//                       ),
//                       SizedBox(height: 5),
//                       Row(
//                         children: [
//                           Text(
//                             "Location: ",
//                             style: TextStyle(
//                               color: Colors.black,
//                               fontSize: 12,
//                               fontWeight: FontWeight.bold,
//                             ),
//                           ),
//                           Text(
//                             widget.brokerData["location"] ??
//                                 "Not specify by broker",
//                             style: TextStyle(
//                               color: const Color.fromARGB(255, 45, 45, 45),
//                               fontSize: 10,
//                             ),
//                           ),
//                         ],
//                       ),
//                       SizedBox(height: 5),
//                       Row(
//                         children: [
//                           Text(
//                             "Contact No: ",
//                             style: TextStyle(
//                               color: Colors.black,
//                               fontSize: 12,
//                               fontWeight: FontWeight.bold,
//                             ),
//                           ),
//                           Text(
//                             widget.brokerData["phone"],
//                             style: TextStyle(
//                               color: const Color.fromARGB(255, 45, 45, 45),
//                               fontSize: 10,
//                             ),
//                           ),
//                         ],
//                       ),
//                       SizedBox(height: 5),
//                       Row(
//                         children: [
//                           Text(
//                             "Email: ",
//                             style: TextStyle(
//                               color: Colors.black,
//                               fontSize: 12,
//                               fontWeight: FontWeight.bold,
//                             ),
//                           ),
//                           Text(
//                             widget.brokerData["email"],
//                             style: TextStyle(
//                               color: const Color.fromARGB(255, 45, 45, 45),
//                               fontSize: 10,
//                             ),
//                           ),
//                         ],
//                       ),
//                       SizedBox(height: 5),
//                       Row(
//                         children: [
//                           Text(
//                             "Rattings: ",
//                             style: TextStyle(
//                               color: Colors.black,
//                               fontSize: 12,
//                               fontWeight: FontWeight.bold,
//                             ),
//                           ),
//                           Text(
//                             widget.brokerData["rating"] ?? "4.5 (200 reviews)",
//                             style: TextStyle(
//                               color: const Color.fromARGB(255, 45, 45, 45),
//                               fontSize: 10,
//                             ),
//                           ),
//                         ],
//                       ),
//                       SizedBox(height: 5),
//                       Row(
//                         children: [
//                           Text(
//                             "Estimated Time: ",
//                             style: TextStyle(
//                               color: Colors.black,
//                               fontSize: 12,
//                               fontWeight: FontWeight.bold,
//                             ),
//                           ),
//                           Text(
//                             widget.brokerData["estimatedTime"] ?? "2 hours",
//                             style: TextStyle(
//                               color: const Color.fromARGB(255, 45, 45, 45),
//                               fontSize: 10,
//                             ),
//                           ),
//                         ],
//                       ),
//                     ],
//                   ),
//                 ),
//                 SizedBox(height: 20),

//                 // Container(
//                 //   child: Row(
//                 //     mainAxisAlignment: MainAxisAlignment.spaceBetween,
//                 //     children: [
//                 //       Text(
//                 //         "Fare Demanded: ",
//                 //         style: TextStyle(
//                 //           color: Colors.black,
//                 //           fontSize: 12,
//                 //           fontWeight: FontWeight.bold,
//                 //         ),
//                 //       ),
//                 //       Container(
//                 //         width: 150,
//                 //         padding: EdgeInsets.all(15),
//                 //         decoration: BoxDecoration(
//                 //           color: Colors.white,
//                 //           borderRadius: BorderRadius.circular(5),
//                 //         ),
//                 //         child: Center(
//                 //           child: Text(
//                 //             " Not Accepted yet",
//                 //             style: TextStyle(
//                 //               color: Colors.black,
//                 //               fontSize: 12,
//                 //               fontWeight: FontWeight.bold,
//                 //             ),
//                 //           ),
//                 //         ),
//                 //       ),
//                 //     ],
//                 //   ),
//                 // ),
//                 // SizedBox(height: 20),
//                 // Container(
//                 //   child: Row(
//                 //     mainAxisAlignment: MainAxisAlignment.spaceBetween,
//                 //     children: [
//                 //       Text(
//                 //         "Your Offer: ",
//                 //         style: TextStyle(
//                 //           color: Colors.black,
//                 //           fontSize: 12,
//                 //           fontWeight: FontWeight.bold,
//                 //         ),
//                 //       ),
//                 //       Container(
//                 //         width: 150,
//                 //         height: 50,

//                 //         decoration: BoxDecoration(
//                 //           color: Colors.white,

//                 //           borderRadius: BorderRadius.circular(5),
//                 //         ),
//                 //         child: TextField(
//                 //           textAlign: TextAlign.center,
//                 //           decoration: InputDecoration(
//                 //             hintText: "Enter your offer",
//                 //             hintStyle: TextStyle(
//                 //               color: Colors.grey,
//                 //               fontSize: 13,
//                 //             ),
//                 //             border: InputBorder.none,
//                 //           ),
//                 //         ),
//                 //       ),
//                 //     ],
//                 //   ),
//                 // ),
//                 SizedBox(height: 20),
//                 InkWell(
//                   onTap: () {
//                     Navigator.push(
//                       context,
//                       MaterialPageRoute(
//                         builder: (context) => BrokerChatPage(
//                           brokerId: widget.brokerData["uid"],
//                           brokerName: widget.brokerData["name"],
//                           chatId: "12345678",
//                         ),
//                       ),
//                     );
//                   },
//                   child: Container(
//                     decoration: BoxDecoration(
//                       color: const Color.fromARGB(255, 209, 190, 255),
//                       borderRadius: BorderRadius.circular(10),
//                     ),
//                     child: ListTile(
//                       leading: Container(
//                         width: 40,
//                         height: 40,
//                         decoration: BoxDecoration(
//                           color: Appcolors.secondaryPurple,
//                           shape: BoxShape.circle,
//                         ),
//                         child: Icon(Icons.chat, color: Colors.white, size: 20),
//                       ),
//                       title: Text(
//                         "Chat with Broker",
//                         style: TextStyle(
//                           color: Colors.black,
//                           fontSize: 14,
//                           fontWeight: FontWeight.bold,
//                         ),
//                       ),
//                       subtitle: Text(
//                         "Discuss your requirements and negotiate terms",
//                         style: TextStyle(
//                           color: const Color.fromARGB(255, 45, 45, 45),
//                           fontSize: 10,
//                         ),
//                       ),
//                       trailing: Icon(
//                         Icons.arrow_forward_ios,
//                         color: Appcolors.secondaryPurple,
//                         size: 20,
//                       ),
//                     ),
//                   ),
//                 ),
//                 SizedBox(height: 30),

//                 BlocBuilder<CreateReqCubit, CreateReqState>(
//                   builder: (context, state) {
//                     return ContinueButton(
//                       text: state is CreateReqLoadingState
//                           ? "Sending ..."
//                           : "Send Request",
//                       clr: Appcolors.primaryBlue,
//                       onTap: () {
//                         context.read<CreateReqCubit>().createRequestToBroker(
//                           widget.brokerData["uid"],
//                         );
//                         Navigator.pushReplacement(
//                           context,
//                           MaterialPageRoute(
//                             builder: (context) => ShipperBottomNavBar(),
//                           ),
//                         );
//                       },
//                     );
//                   },
//                 ),
//                 SizedBox(height: 20),
//                 Heading(text: "Reviews"),
//                 SizedBox(height: 10),
//                 Container(
//                   width: double.infinity,
//                   margin: EdgeInsets.only(bottom: 10),
//                   padding: EdgeInsets.all(15),
//                   decoration: BoxDecoration(
//                     color: Colors.white,
//                     borderRadius: BorderRadius.circular(10),
//                   ),
//                   child: Column(
//                     mainAxisAlignment: MainAxisAlignment.center,
//                     crossAxisAlignment: CrossAxisAlignment.start,
//                     children: [
//                       Row(
//                         children: [
//                           Text(
//                             "Jane Smith",
//                             style: TextStyle(
//                               color: Colors.black,
//                               fontSize: 12,
//                               fontWeight: FontWeight.bold,
//                             ),
//                           ),
//                           SizedBox(width: 10),
//                           Icon(Icons.star, color: Colors.amber, size: 15),
//                           SizedBox(width: 5),
//                           Text(
//                             "5/5",
//                             style: TextStyle(color: Colors.grey, fontSize: 10),
//                           ),
//                         ],
//                       ),
//                       SizedBox(height: 5),
//                       Text(
//                         "Great experience! The broker was responsive and helped me find the right truck for my shipment.",
//                         style: TextStyle(
//                           color: const Color.fromARGB(255, 45, 45, 45),
//                           fontSize: 10,
//                         ),
//                       ),
//                     ],
//                   ),
//                 ),
//                 Container(
//                   width: double.infinity,
//                   margin: EdgeInsets.only(bottom: 10),
//                   padding: EdgeInsets.all(15),
//                   decoration: BoxDecoration(
//                     color: Colors.white,
//                     borderRadius: BorderRadius.circular(10),
//                   ),
//                   child: Column(
//                     mainAxisAlignment: MainAxisAlignment.center,
//                     crossAxisAlignment: CrossAxisAlignment.start,
//                     children: [
//                       Row(
//                         children: [
//                           Text(
//                             "Jane Smith",
//                             style: TextStyle(
//                               color: Colors.black,
//                               fontSize: 12,
//                               fontWeight: FontWeight.bold,
//                             ),
//                           ),
//                           SizedBox(width: 10),
//                           Icon(Icons.star, color: Colors.amber, size: 15),
//                           SizedBox(width: 5),
//                           Text(
//                             "5/5",
//                             style: TextStyle(color: Colors.grey, fontSize: 10),
//                           ),
//                         ],
//                       ),
//                       SizedBox(height: 5),
//                       Text(
//                         "Great experience! The broker was responsive and helped me find the right truck for my shipment.",
//                         style: TextStyle(
//                           color: const Color.fromARGB(255, 45, 45, 45),
//                           fontSize: 10,
//                         ),
//                       ),
//                     ],
//                   ),
//                 ),
//                 Container(
//                   width: double.infinity,
//                   margin: EdgeInsets.only(bottom: 10),
//                   padding: EdgeInsets.all(15),
//                   decoration: BoxDecoration(
//                     color: Colors.white,
//                     borderRadius: BorderRadius.circular(10),
//                   ),
//                   child: Column(
//                     mainAxisAlignment: MainAxisAlignment.center,
//                     crossAxisAlignment: CrossAxisAlignment.start,
//                     children: [
//                       Row(
//                         children: [
//                           Text(
//                             "Jane Smith",
//                             style: TextStyle(
//                               color: Colors.black,
//                               fontSize: 12,
//                               fontWeight: FontWeight.bold,
//                             ),
//                           ),
//                           SizedBox(width: 10),
//                           Icon(Icons.star, color: Colors.amber, size: 15),
//                           SizedBox(width: 5),
//                           Text(
//                             "5/5",
//                             style: TextStyle(color: Colors.grey, fontSize: 10),
//                           ),
//                         ],
//                       ),
//                       SizedBox(height: 5),
//                       Text(
//                         "Great experience! The broker was responsive and helped me find the right truck for my shipment.",
//                         style: TextStyle(
//                           color: const Color.fromARGB(255, 45, 45, 45),
//                           fontSize: 10,
//                         ),
//                       ),
//                     ],
//                   ),
//                 ),
//               ],
//             ),
//           ),
//         ),
//       ),
//     );
//   }
// }
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/brokerchatpage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Widgets/shipperbottomnavbar.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/CreateReqBloc/createReqcubit.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/CreateReqBloc/createReqstate.dart';

class BrokerDetailPage extends StatefulWidget {
  const BrokerDetailPage({super.key, required this.brokerData});
  final Map<String, dynamic> brokerData;

  @override
  State<BrokerDetailPage> createState() => _BrokerDetailPageState();
}

class _BrokerDetailPageState extends State<BrokerDetailPage> {
  static final Map<String, String> _reviewerNameCache = {};
  late final String _brokerId;
  late final Stream<QuerySnapshot> _completedOrdersStream;

  @override
  void initState() {
    super.initState();
    _brokerId = (widget.brokerData["uid"] ??
            widget.brokerData["brokerId"] ??
            widget.brokerData["id"] ??
            '')
        .toString()
        .trim();
    _completedOrdersStream = _brokerId.isNotEmpty
        ? FirebaseFirestore.instance
            .collection("Orders")
            .where("broker_id", isEqualTo: _brokerId)
            .snapshots()
        : const Stream.empty();
  }

  static bool _isPlaceholderName(String raw, String uid) {
    final lower = raw.trim().toLowerCase();
    return lower.isEmpty ||
        lower == 'null' ||
        lower == 'verified shipper' ||
        lower == 'verified customer' ||
        lower == 'user' ||
        lower == 'shipper' ||
        (uid.isNotEmpty && raw.trim() == uid) ||
        raw.contains('@');
  }

  Future<String> _resolveReviewerName(
    String reviewerId,
    String rawName,
  ) async {
    if (!_isPlaceholderName(rawName, reviewerId)) {
      return rawName.trim();
    }
    if (reviewerId.isEmpty) {
      return 'Former Shipper';
    }
    if (_reviewerNameCache.containsKey(reviewerId)) {
      return _reviewerNameCache[reviewerId]!;
    }
    try {
      final snap = await FirebaseFirestore.instance
          .collection('User')
          .doc(reviewerId)
          .get();
      if (snap.exists && snap.data() != null) {
        final u = snap.data()!;
        for (final cand in [
          u['name'],
          u['full_name'],
          u['username'],
          u['userName'],
        ]) {
          final s = (cand ?? '').toString().trim();
          if (!_isPlaceholderName(s, reviewerId)) {
            _reviewerNameCache[reviewerId] = s;
            return s;
          }
        }
      }
    } catch (_) {}
    _reviewerNameCache[reviewerId] = 'Former Shipper';
    return 'Former Shipper';
  }

  int _resolveCompletedOrdersFromMap(Map<String, dynamic> data) {
    final List<int> candidates = [
      (data['completed_requests'] as num?)?.toInt() ?? 0,
      (data['total_orders_completed'] as num?)?.toInt() ?? 0,
      (data['completed_orders'] as num?)?.toInt() ?? 0,
      (data['completedOrders'] as num?)?.toInt() ?? 0,
      (data['completedOrdersCount'] as num?)?.toInt() ?? 0,
    ];
    return candidates.reduce((a, b) => a > b ? a : b);
  }

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    final String brokerId = _brokerId;
    final String currentUserId = FirebaseAuth.instance.currentUser?.uid ?? '';

    return StreamBuilder<DocumentSnapshot>(
      stream: brokerId.isNotEmpty
          ? FirebaseFirestore.instance
              .collection('Broker')
              .doc(brokerId)
              .snapshots()
          : const Stream.empty(),
      builder: (context, brokerSnap) {
        final liveBrokerData =
            brokerSnap.hasData && brokerSnap.data?.data() != null
                ? brokerSnap.data!.data() as Map<String, dynamic>
                : widget.brokerData;

        final String brokerName =
            (liveBrokerData['name'] ?? widget.brokerData['name'] ?? 'Broker')
                .toString();
        final String brokerPhone = (liveBrokerData['phone'] ??
                widget.brokerData['phone'] ??
                'Not specified')
            .toString();
        final String brokerEmail = (liveBrokerData['email'] ??
                widget.brokerData['email'] ??
                'Not specified')
            .toString();
        final String brokerLocation = (liveBrokerData['location'] ??
                widget.brokerData['location'] ??
                'Not specified')
            .toString();

        final double rating = (liveBrokerData['rating'] as num?)?.toDouble() ??
            (liveBrokerData['overall_rating'] as num?)?.toDouble() ??
            0.0;
        final int totalReviews =
            (liveBrokerData['total_reviews'] as num?)?.toInt() ??
                (liveBrokerData['reviews'] as num?)?.toInt() ??
                (liveBrokerData['review_count'] as num?)?.toInt() ??
                0;

        final String ratingDisplay = rating > 0
            ? '$rating (${totalReviews > 0 ? totalReviews : 1} ${totalReviews == 1 ? 'review' : 'reviews'})'
            : 'No reviews yet (0.0)';

        final int totalReqCount =
            (liveBrokerData['total_requests'] as num?)?.toInt() ?? 0;
        final int acceptedReqCount =
            (liveBrokerData['accepted_requests'] as num?)?.toInt() ?? 0;
        final double computedAccRate = totalReqCount > 0
            ? ((acceptedReqCount.clamp(0, totalReqCount) / totalReqCount) * 100.0)
                .clamp(0.0, 100.0)
            : ((liveBrokerData['acceptance_rate'] as num?)?.toDouble() ?? 0.0)
                .clamp(0.0, 100.0);
        final String acceptanceDisplay =
            '${computedAccRate.toStringAsFixed(1)}% ($acceptedReqCount/$totalReqCount)';

        final int docCompletedOrders =
            _resolveCompletedOrdersFromMap(liveBrokerData);

        final bool isOfflineBrokerContext =
            widget.brokerData['isOfflineContext'] == true ||
                liveBrokerData['is_online'] == false ||
                (liveBrokerData['availability_status'] ?? '')
                        .toString()
                        .toLowerCase()
                        .trim() ==
                    'offline' ||
                (liveBrokerData['status'] ?? '')
                        .toString()
                        .toLowerCase()
                        .trim() ==
                    'offline' ||
                liveBrokerData['hasMatchingOnRideDriver'] == true;

        final String initials = brokerName
            .trim()
            .split(RegExp(r'\s+'))
            .map((w) => w.isNotEmpty ? w[0] : '')
            .take(2)
            .join()
            .toUpperCase();

        return Scaffold(
          appBar: HciAppBar(title: 'Broker profile', subtitle: brokerName),
          body: HciModuleCanvas(
            child: Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                    child: HciResponsiveContainer(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          HciCard(
                            padding: const EdgeInsets.all(15),
                            child: Row(
                              children: [
                                Container(
                                  width: 48,
                                  height: 48,
                                  decoration: BoxDecoration(
                                    color: HciBrand.navy,
                                    borderRadius: BorderRadius.circular(13),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    initials.isNotEmpty ? initials : 'B',
                                    style: AppTextStyles.display(
                                      size: 16,
                                      weight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        brokerName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTextStyles.display(
                                          size: 15.5,
                                          weight: FontWeight.w800,
                                          color: p.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        brokerLocation,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTextStyles.body(
                                          size: 12,
                                          color: p.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                HciStatusBadge.fromStatus(
                                  isOfflineBrokerContext ? 'offline' : 'online',
                                  customLabel: isOfflineBrokerContext
                                      ? 'Offline'
                                      : 'Online',
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),

                          StreamBuilder<QuerySnapshot>(
                            stream: _completedOrdersStream,
                            builder: (context, orderSnap) {
                              int liveOrdersCount = 0;
                              if (orderSnap.hasData) {
                                final Set<String> seenIds = {};
                                for (final doc in orderSnap.data!.docs) {
                                  if (!seenIds.add(doc.id)) continue;
                                  final d = doc.data() as Map<String, dynamic>;
                                  final st = (d['status'] ?? '')
                                      .toString()
                                      .toLowerCase()
                                      .trim();
                                  if (st == 'completed' || st == 'delivered') {
                                    liveOrdersCount++;
                                  }
                                }
                              }
                              final int effectiveCompleted =
                                  liveOrdersCount > docCompletedOrders
                                      ? liveOrdersCount
                                      : docCompletedOrders;
                              final double compRate = (liveBrokerData['completion_rate'] as num?)?.toDouble() ?? 0.0;
                              final double cancRate = (liveBrokerData['cancellation_rate'] as num?)?.toDouble() ?? 0.0;

                              return Column(
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: HciKpiTile(
                                          tone: HciKpiTone.amber,
                                          label: 'Rating',
                                          value: rating > 0
                                              ? '${rating.toStringAsFixed(1)} ★'
                                              : 'New',
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: HciKpiTile(
                                          tone: HciKpiTone.mint,
                                          label: 'Completed Orders',
                                          value: '$effectiveCompleted',
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: HciKpiTile(
                                          tone: HciKpiTone.blue,
                                          label: 'Completion rate',
                                          value: compRate > 0
                                              ? '${compRate.toStringAsFixed(0)}%'
                                              : '${computedAccRate.toStringAsFixed(0)}%',
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: HciKpiTile(
                                          tone: HciKpiTone.indigo,
                                          label: 'Cancellation rate',
                                          value: '${cancRate.toStringAsFixed(1)}%',
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  HciCard(
                                    padding: const EdgeInsets.all(15),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        _DetailRow(
                                          icon: Icons.badge_outlined,
                                          label: 'Broker ID',
                                          value: brokerId,
                                        ),
                                        _DetailRow(
                                          icon: Icons.location_on_outlined,
                                          label: 'Location',
                                          value: brokerLocation,
                                        ),
                                        _DetailRow(
                                          icon: Icons.call_outlined,
                                          label: 'Contact No',
                                          value: brokerPhone,
                                        ),
                                        _DetailRow(
                                          icon: Icons.email_outlined,
                                          label: 'Email',
                                          value: brokerEmail,
                                        ),
                                        _DetailRow(
                                          icon: Icons.star_rounded,
                                          label: 'Ratings',
                                          value: ratingDisplay,
                                        ),
                                        _DetailRow(
                                          icon: Icons.verified_outlined,
                                          label: 'Acceptance Rate',
                                          value: acceptanceDisplay,
                                          isLast: true,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: 14),

                          if (isOfflineBrokerContext)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 14),
                              child: HciNestedCard(
                                padding: const EdgeInsets.all(12),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Icon(
                                      Icons.info_outline_rounded,
                                      size: 18,
                                      color: HciBrand.amber,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        'You can send a request to this broker. They will be able to review your request when they come online.',
                                        style: AppTextStyles.body(
                                          size: 12,
                                          color: p.textSecondary,
                                          height: 1.4,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),

                          const _SectionLabel('Customer Reviews'),
                          const SizedBox(height: 10),
                          StreamBuilder<QuerySnapshot>(
                            stream: brokerId.isNotEmpty
                                ? FirebaseFirestore.instance
                                    .collection('Broker')
                                    .doc(brokerId)
                                    .collection('Reviews')
                                    .orderBy('created_at', descending: true)
                                    .snapshots()
                                : const Stream.empty(),
                            builder: (context, reviewSnap) {
                              if (reviewSnap.connectionState ==
                                      ConnectionState.waiting &&
                                  !reviewSnap.hasData) {
                                return const Center(
                                  child: Padding(
                                    padding: EdgeInsets.all(20),
                                    child: CircularProgressIndicator(),
                                  ),
                                );
                              }
                              final docs = reviewSnap.data?.docs ?? [];
                              if (docs.isEmpty) {
                                return HciCard(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 22,
                                    horizontal: 16,
                                  ),
                                  child: Column(
                                    children: [
                                      Icon(
                                        Icons.rate_review_outlined,
                                        color: p.textMuted,
                                        size: 30,
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        'No customer reviews yet',
                                        style: AppTextStyles.display(
                                          size: 13.5,
                                          weight: FontWeight.w700,
                                          color: p.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Reviews will appear here once verified completed orders are rated.',
                                        textAlign: TextAlign.center,
                                        style: AppTextStyles.body(
                                          size: 12,
                                          color: p.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }
                              return ListView.separated(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: docs.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 10),
                                itemBuilder: (context, index) {
                                  final rData = docs[index].data()
                                      as Map<String, dynamic>;
                                  final String reviewerId =
                                      (rData['reviewer_id'] ??
                                              rData['reviewerId'] ??
                                              '')
                                          .toString()
                                          .trim();
                                  final String rawName =
                                      (rData['reviewer_name'] ?? '').toString();
                                  final rRating =
                                      (rData['rating'] as num?)?.toDouble() ??
                                          5.0;
                                  final rComment =
                                      (rData['comment'] ?? '').toString();

                                  if (!_isPlaceholderName(rawName, reviewerId)) {
                                    return _ReviewCard(
                                      name: rawName.trim(),
                                      rating:
                                          '${rRating.toStringAsFixed(1)}/5.0',
                                      review: rComment.isNotEmpty
                                          ? rComment
                                          : 'Great and reliable service.',
                                    );
                                  }
                                  return FutureBuilder<String>(
                                    future: _resolveReviewerName(
                                      reviewerId,
                                      rawName,
                                    ),
                                    initialData: _reviewerNameCache[reviewerId],
                                    builder: (context, nameSnap) {
                                      return _ReviewCard(
                                        name: nameSnap.data ?? 'Shipper',
                                        rating:
                                            '${rRating.toStringAsFixed(1)}/5.0',
                                        review: rComment.isNotEmpty
                                            ? rComment
                                            : 'Great and reliable service.',
                                      );
                                    },
                                  );
                                },
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                Container(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                  decoration: BoxDecoration(
                    color: p.surface,
                    border: Border(top: BorderSide(color: p.border)),
                  ),
                  child: SafeArea(
                    top: false,
                    child: HciResponsiveContainer(
                      child: Row(
                        children: [
                          Expanded(
                            child: HciSecondaryButton(
                              label: 'Message',
                              icon: Icons.chat_bubble_outline_rounded,
                              onPressed: () {
                                final String chatId = getDeterministicChatId(
                                  currentUserId,
                                  brokerId,
                                );
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => BrokerChatPage(
                                      chatId: chatId,
                                      brokerId: brokerId,
                                      brokerName: brokerName,
                                      receiverId: brokerId,
                                      receiverName: brokerName,
                                      receiverRole: 'Broker',
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: BlocConsumer<CreateReqCubit, CreateReqState>(
                              listener: (context, state) {
                                if (state is CreateReqSuccessState) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(state.successMessage),
                                      backgroundColor: HciBrand.mint,
                                      duration: const Duration(seconds: 3),
                                    ),
                                  );
                                  Navigator.pushAndRemoveUntil(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          const ShipperBottomNavBar(),
                                    ),
                                    (_) => false,
                                  );
                                } else if (state is CreateReqPendingSyncState) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(state.message),
                                      backgroundColor: HciBrand.amber,
                                      duration: const Duration(seconds: 7),
                                    ),
                                  );
                                  Navigator.pushAndRemoveUntil(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          const ShipperBottomNavBar(),
                                    ),
                                    (_) => false,
                                  );
                                } else if (state is CreateReqErrorState) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(state.errorMessage),
                                      backgroundColor: HciBrand.coral,
                                      duration: const Duration(seconds: 4),
                                    ),
                                  );
                                }
                              },
                              builder: (context, state) {
                                final bool loading =
                                    state is CreateReqLoadingState;
                                return HciPrimaryButton(
                                  label: loading
                                      ? 'Sending Request...'
                                      : 'Send Request',
                                  loading: loading,
                                  onPressed: loading
                                      ? null
                                      : () async {
                                          await context
                                              .read<CreateReqCubit>()
                                              .createRequestToBroker(brokerId);
                                        },
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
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

class _DetailRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final dynamic value;
  final bool isLast;

  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
    this.isLast = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: p.accentSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 16, color: p.accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: AppTextStyles.body(
                    size: 11,
                    weight: FontWeight.w600,
                    color: p.textMuted,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  "$value",
                  style: AppTextStyles.body(
                    size: 13.5,
                    weight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ReviewCard extends StatelessWidget {
  final String name;
  final String rating;
  final String review;

  const _ReviewCard({
    required this.name,
    required this.rating,
    required this.review,
  });

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    return HciCard(
      padding: const EdgeInsets.all(14),
      radius: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  name,
                  style: AppTextStyles.display(size: 13.5, weight: FontWeight.w700, color: p.textPrimary),
                ),
              ),
              const SizedBox(width: 10),
              const Icon(Icons.star_rounded, color: HciBrand.amber, size: 16),
              const SizedBox(width: 3),
              Text(
                rating,
                style: AppTextStyles.body(size: 11.5, weight: FontWeight.w600, color: p.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            review,
            style: AppTextStyles.body(size: 12.5, color: p.textSecondary, height: 1.45),
          ),
        ],
      ),
    );
  }
}
