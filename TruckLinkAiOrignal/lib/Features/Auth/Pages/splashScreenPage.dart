import 'dart:async' show unawaited;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Services/fcmTokenService.dart';
import 'package:trucklinkai_orignal/Core/Services/notificationNavigationService.dart';
import 'package:trucklinkai_orignal/Features/Auth/Pages/roleSelectionPage.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/Pages/brokernavbar.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Pages/transporterHomePage.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Services/driverLocationService.dart';

import '../../Auth/Pages/logInPage.dart';
import '../../User Module/Widgets/shipperbottomnavbar.dart';

class SplashPage extends StatefulWidget {
  const SplashPage({super.key});

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> {
  @override
  void initState() {
    super.initState();
    checkUser();
  }

  /// Shows a snackbar with a blocking message and signs out the user.
  Future<void> _signOutBlocked(String message) async {
    await FirebaseAuth.instance.signOut();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.red.shade700,
        duration: const Duration(seconds: 4),
      ),
    );
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const LogInPage()),
    );
  }

  Future<void> checkUser() async {
    try {
      final splashDelay = Future.delayed(const Duration(milliseconds: 1500));

      // 1. Retrieve existing authenticated user from Firebase Auth persistence
      User? user = FirebaseAuth.instance.currentUser;
      user ??= await FirebaseAuth.instance
          .authStateChanges()
          .first
          .timeout(
            const Duration(seconds: 2),
            onTimeout: () => FirebaseAuth.instance.currentUser,
          );

      await splashDelay;
      if (!mounted) return;

      if (user == null) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => const RoleSelectionPage(),
          ),
        );
        return;
      }

      // Check email verification
      await user.reload();
      final refreshedUser = FirebaseAuth.instance.currentUser;
      if (refreshedUser != null && !refreshedUser.emailVerified) {
        await FirebaseAuth.instance.signOut();
        if (mounted) {
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(builder: (_) => const LogInPage()),
          );
        }
        return;
      }

      final uid = user.uid;

      // 2. Query Firestore role collections in parallel to quickly determine role
      final results = await Future.wait([
        FirebaseFirestore.instance.collection("User").doc(uid).get(),
        FirebaseFirestore.instance.collection("Broker").doc(uid).get(),
        FirebaseFirestore.instance.collection("Driver").doc(uid).get(),
      ]);

      final userDoc = results[0];
      final brokerDoc = results[1];
      final driverDoc = results[2];

      if (!mounted) return;

      // 1.6 – Check blocked status on app start before routing
      DocumentSnapshot? foundDoc;
      String foundRole = '';

      if (userDoc.exists) {
        foundDoc = userDoc;
        foundRole = 'User';
      } else if (brokerDoc.exists) {
        foundDoc = brokerDoc;
        foundRole = 'Broker';
      } else if (driverDoc.exists) {
        foundDoc = driverDoc;
        foundRole = 'Driver';
      }

      if (foundDoc != null) {
        final docData = foundDoc.data() as Map<String, dynamic>?;
        final status = (docData?['status'] ?? '').toString().toLowerCase();
        if (status == 'blocked') {
          await _signOutBlocked(
            'Your account has been suspended. Please contact support.',
          );
          return;
        }
      }

      if (foundRole == 'User') {
        FcmTokenService().registerToken(uid: uid, role: 'User');
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const ShipperBottomNavBar()),
        ).then((_) {
          NotificationNavigationService().processPendingNotification();
        });
        return;
      }

      if (foundRole == 'Broker') {
        FcmTokenService().registerToken(uid: uid, role: 'Broker');
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const BrokerBottomNavBar()),
        ).then((_) {
          NotificationNavigationService().processPendingNotification();
        });
        return;
      }

      if (foundRole == 'Driver') {
        if (refreshedUser != null && refreshedUser.emailVerified && foundDoc != null) {
          final dData = foundDoc.data() as Map<String, dynamic>? ?? {};
          final dStatus = (dData['status'] ?? '').toString().toLowerCase();
          final netStatus = (dData['network_status'] ?? '').toString().toLowerCase();
          final brokerId = (dData['broker_id'] ?? dData['brokerId'] ?? '').toString();
          if (dData['email_verified'] != true ||
              dStatus == 'unverified' ||
              netStatus == 'pending_verification') {
            try {
              await refreshedUser.getIdToken(true);
              final Map<String, dynamic> syncData = {
                'email_verified': true,
                'verification_status': 'Verified',
                'updated_at': FieldValue.serverTimestamp(),
              };
              if (dStatus == 'unverified' || dStatus.isEmpty) {
                syncData['status'] = 'active';
              }
              if (netStatus == 'pending_verification' && brokerId.isNotEmpty) {
                syncData['network_status'] = 'active';
              }
              await FirebaseFirestore.instance
                  .collection('Driver')
                  .doc(uid)
                  .set(syncData, SetOptions(merge: true));
              if (brokerId.isNotEmpty) {
                await FirebaseFirestore.instance
                    .collection('Broker')
                    .doc(brokerId)
                    .collection('DriverNetwork')
                    .doc(uid)
                    .set(syncData, SetOptions(merge: true));
              }
            } catch (_) {}
          }
        }
        FcmTokenService().registerToken(uid: uid, role: 'Driver');
        final dMap = foundDoc?.data() as Map<String, dynamic>? ?? {};
        unawaited(DriverLocationService().restoreIfPersistedAndEligible(
          driverId: uid,
          brokerId: (dMap['broker_id'] ?? dMap['brokerId'])?.toString(),
          manualOffline: dMap['manual_offline'] == true,
          firestoreTrackingEnabled: dMap['tracking_enabled'] == true,
          availabilityStatus:
              (dMap['availability_status'] ?? 'offline').toString().toLowerCase(),
        ));
        if (!mounted) return;
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const TransporterHomePage()),
        ).then((_) {
          NotificationNavigationService().processPendingNotification();
        });
        return;
      }

      // If auth account has no associated role document, sign out
      await FirebaseAuth.instance.signOut();
      if (!mounted) return;

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const RoleSelectionPage()),
      );
    } catch (e) {
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const RoleSelectionPage()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF0D2342),
              Color(0xFF153A6E),
              Color(0xFF1D4E89),
            ],
            stops: [0.0, 0.58, 1.0],
          ),
        ),
        child: Stack(
          children: [
            Positioned(
              top: -40,
              right: -40,
              child: Container(
                width: 240,
                height: 240,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [Color(0x4738BDF8), Color(0x0038BDF8)],
                  ),
                ),
              ),
            ),
            Positioned(
              bottom: -40,
              left: -40,
              child: Container(
                width: 220,
                height: 220,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [Color(0x3D14B8A6), Color(0x0014B8A6)],
                  ),
                ),
              ),
            ),
            SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 96,
                        height: 96,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(24),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x33000000),
                              blurRadius: 24,
                              offset: Offset(0, 10),
                            ),
                          ],
                        ),
                        child: Image.asset(
                          'assets/Images/TruckLink AI.png',
                          fit: BoxFit.contain,
                        ),
                      ),
                      const SizedBox(height: 22),
                      Text(
                        'TruckLink AI',
                        style: AppTextStyles.display(
                          size: 26,
                          weight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 260),
                        child: Text(
                          'Reliable freight matching for shippers, brokers, and carriers across Pakistan.',
                          textAlign: TextAlign.center,
                          style: AppTextStyles.body(
                            size: 12.5,
                            color: const Color(0xFFCBD5E1),
                            height: 1.5,
                          ),
                        ),
                      ),
                      const SizedBox(height: 36),
                      SizedBox(
                        width: 124,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: const LinearProgressIndicator(
                            minHeight: 4,
                            backgroundColor: Color(0x26FFFFFF),
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Color(0xFF3B82F6),
                            ),
                          ),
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
  }
}