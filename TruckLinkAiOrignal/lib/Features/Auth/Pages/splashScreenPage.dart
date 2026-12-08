import 'dart:async' show unawaited;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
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
      backgroundColor: Appcolors.background,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [

            Image.asset(
              "assets/Images/TruckLink AI.png",
              width: 120,
            ),

            const SizedBox(height: 20),

            const Text(
              "TruckLink AI",
              style: TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 20),

            const CircularProgressIndicator(color: Appcolors.primaryBlue,),
          ],
        ),
      ),
    );
  }
}