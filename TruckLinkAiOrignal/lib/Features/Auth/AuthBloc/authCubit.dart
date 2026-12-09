

import 'dart:async' show unawaited;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:trucklinkai_orignal/Core/Services/appLogger.dart';
import 'package:trucklinkai_orignal/Core/Services/fcmTokenService.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/bloc/brokerBloc/brokerCubit.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/bloc/brokerDriverNetworkBloc/brokerDriverNetworkCubit.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/bloc/brokerDriverRequestsBloc/brokerDriverRequestsCubit.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Services/driverLocationService.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/bloc/driverBloc/driverCubit.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/bloc/driverLocationBloc/driverLocationCubit.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/bloc/driverOffersBloc/driverOffersCubit.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/getBrokerBloc/getBrokerCubit.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/userBloc/usercubit.dart';
import 'authState.dart';

class AuthCubit extends Cubit<AuthState> {
  AuthCubit() : super(AuthInitial());

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore firebaseFirestore = FirebaseFirestore.instance;
  bool _isCheckingVerification = false;
  String selectedRole = '';

  Future<void> getRoleName(String roleName) async {
    selectedRole = roleName;
    emit(AuthRoleName(roleName));
  }

  Future<void> sendPasswordResetEmail({required String email}) async {
  try {
    emit(AuthLoading());
    await _auth.sendPasswordResetEmail(email: email);
    emit(AuthPasswordResetEmailSent());
  } on FirebaseAuthException catch (e) {
    emit(AuthFailure(e.message ?? "Failed to send reset email"));
  } catch (e) {
    emit(AuthFailure("Failed to send reset email"));
  }
}

  Future<void> signUp({
    required String email,
    required String name,
    required String phone,
    required String password,
  }) async {
    try {
      emit(AuthLoading());

      // 1.12: Validate role is one of User, Broker, Driver
      if (!['User', 'Broker', 'Driver'].contains(selectedRole)) {
        emit(AuthFailure("Invalid role selected. Must be User, Broker, or Driver."));
        return;
      }

      // 1.8: Password policy - minimum 8 characters
      if (password.length < 8) {
        emit(AuthFailure("Password must be at least 8 characters long."));
        return;
      }

      // 1.8: Email format validation
      final emailRegex = RegExp(r'^[\w\.-]+@[\w\.-]+\.\w{2,}$');
      if (!emailRegex.hasMatch(email.trim())) {
        emit(AuthFailure("Please enter a valid email address."));
        return;
      }

      // 1.8: Phone validation (at least 10 digits)
      final phoneDigits = phone.replaceAll(RegExp(r'\D'), '');
      if (phoneDigits.length < 10) {
        emit(AuthFailure("Please enter a valid phone number (at least 10 digits)."));
        return;
      }

      UserCredential userCredential = await _auth
          .createUserWithEmailAndPassword(email: email.trim(), password: password);

      await userCredential.user?.sendEmailVerification();

     
      Map<String, dynamic> userData = {
        'name': name,
        'email': email,
        'phone': phone,
        'role': selectedRole,
        'uid': userCredential.user!.uid,
      };

      if (selectedRole == 'Driver') {
        userData.addAll({
          'driver_id': userCredential.user!.uid,
          'broker_id': null,
          'driver_latitude': null,
          'driver_longitude': null,
          'vehicle_type': null,
          'vehicle_available': false,
          'availability_status': 'offline',
          'manual_offline': false,
          'is_online': false,
          'email_verified': false,
          'verification_status': 'Waiting for Verification',
          'network_status': 'unassigned',
          'status': 'unverified',
          'driver_rating': 0.0,
          'total_trips': 0,
          'completed_trips': 0,
          'cancelled_trips': 0,
        });
      }

      if (selectedRole == 'Broker') {
        // Initialize all AI training feature fields for new Broker accounts.
        // These are maintained automatically by the system — never manually edited.
        userData.addAll({
          'broker_id': userCredential.user!.uid,
          'email_verified': false,
          'verification_status': 'Waiting for Email Verification',
          'status': 'unverified',
          'broker_rating': 0.0,
          'acceptance_rate': 0.0,
          'completion_rate': 0.0,
          'cancellation_rate': 0.0,
          'total_requests': 0,
          'accepted_requests': 0,
          'completed_requests': 0,
          'cancelled_requests': 0,
        });
      }

      await firebaseFirestore
          .collection(selectedRole)
          .doc(userCredential.user!.uid)
          .set(userData);

      // Keep the newly created user authenticated so "I Have Verified" and
      // "Resend email" can reload the live Firebase Auth session without "Session Expired".
      emit(AuthEmailNotVerified(email.trim()));
    } on FirebaseAuthException catch (e) {
      emit(AuthFailure(e.message ?? "Auth error"));
    } catch (e) {
      emit(AuthFailure(e.toString()));
    }
  }

  Future<void> logIn({
    required String email,
    required String password,
    required String role,
  }) async {
    try {
      emit(AuthLoading());

      if (role.isEmpty) {
        emit(AuthFailure("Please select a role"));
        return;
      }

      // 1.7: Sign in FIRST, then verify role — never query Firestore before auth.
      final userCredential = await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );

      final user = userCredential.user;
      if (user == null) {
        emit(AuthFailure("Authentication failed. Please try again."));
        return;
      }

      // Refresh to get current emailVerified status
      await user.reload();
      final refreshedUser = _auth.currentUser;
      if (refreshedUser != null && !refreshedUser.emailVerified) {
        selectedRole = role;
        if (role == 'Broker') {
          emit(AuthFailure(
            "Your email is not verified yet. Please verify your email to access your Broker account.",
          ));
        }
        // Keep session active so the user can verify & tap "I Have Verified" without Session Expired.
        emit(AuthEmailNotVerified(email.trim()));
        return;
      }

      // Verify role doc exists for this UID
      final roleDoc = await firebaseFirestore
          .collection(role)
          .doc(user.uid)
          .get();

      if (!roleDoc.exists) {
        await _auth.signOut();
        emit(AuthFailure("No account found for this role. Please check your selection."));
        return;
      }

      // 1.6: Check blocked status
      final roleData = roleDoc.data() ?? {};
      final status = (roleData['status'] ?? '').toString().toLowerCase();
      if (status == 'blocked' || status == 'suspended') {
        await _auth.signOut();
        emit(AuthFailure("Your account has been suspended. Please contact support."));
        return;
      }

      // Sync genuine Firebase Auth emailVerified status to Broker or Driver profile
      if (refreshedUser != null && refreshedUser.emailVerified) {
        await _syncVerifiedProfileToFirestore(
          refreshedUser: refreshedUser,
          role: role,
          existingRoleData: roleData,
        );
      }

      selectedRole = role;

      // Register device FCM token upon successful login
      try {
        await FcmTokenService().registerToken(uid: user.uid, role: role);
      } catch (_) {}

      if (role == 'Driver') {
        unawaited(DriverLocationService().restoreIfPersistedAndEligible(
          driverId: user.uid,
          brokerId: (roleData['broker_id'] ?? roleData['brokerId'])?.toString(),
          manualOffline: roleData['manual_offline'] == true,
          firestoreTrackingEnabled: roleData['tracking_enabled'] == true,
          availabilityStatus:
              (roleData['availability_status'] ?? 'offline').toString().toLowerCase(),
        ));
      }

      emit(AuthSuccess(role: role));
    } on FirebaseAuthException catch (e) {
      // Use a generic message to avoid leaking whether the email exists
      emit(AuthFailure(e.code == 'user-not-found' || e.code == 'wrong-password'
          ? "Invalid email or password."
          : (e.message ?? "An unknown error occurred")));
    } catch (e) {
      emit(AuthFailure("An unknown error occurred"));
    }
  }

  /// Resends the email verification link using the already signed-in user.
  /// No password needed — the user was just signed up and is still authenticated.
  Future<void> resendVerificationEmail() async {
    try {
      emit(AuthLoading());
      final user = _auth.currentUser;
      if (user == null) {
        emit(AuthFailure("Session expired. Please sign up again."));
        return;
      }
      await user.sendEmailVerification();
      emit(AuthVerificationEmailSent());
    } on FirebaseAuthException catch (e) {
      emit(AuthFailure(e.message ?? "Failed to resend verification email"));
    } catch (e) {
      emit(AuthFailure("Failed to resend verification email"));
    }
  }

  /// Syncs verified status to Firestore for Broker, Driver, or User profiles.
  Future<void> _syncVerifiedProfileToFirestore({
    required User refreshedUser,
    required String role,
    Map<String, dynamic>? existingRoleData,
  }) async {
    Map<String, dynamic> roleData = existingRoleData ?? {};
    if (roleData.isEmpty && role.isNotEmpty) {
      try {
        final doc = await firebaseFirestore.collection(role).doc(refreshedUser.uid).get();
        roleData = doc.data() ?? {};
      } catch (_) {}
    }

    final status = (roleData['status'] ?? '').toString().toLowerCase();

    if (role == 'Broker') {
      final bool needsSync = roleData['email_verified'] != true ||
          status == 'unverified' ||
          status == 'waiting_for_email_verification' ||
          status.isEmpty;
      if (needsSync) {
        final Map<String, dynamic> syncData = {
          'email_verified': true,
          'verification_status': 'Email Verified',
          'updated_at': FieldValue.serverTimestamp(),
        };
        if (status == 'unverified' ||
            status == 'waiting_for_email_verification' ||
            status.isEmpty) {
          syncData['status'] = 'active';
        }
        await firebaseFirestore
            .collection('Broker')
            .doc(refreshedUser.uid)
            .set(syncData, SetOptions(merge: true));
      }
    } else if (role == 'Driver') {
      final String netStatus =
          (roleData['network_status'] ?? '').toString().toLowerCase();
      final String brokerId =
          (roleData['broker_id'] ?? roleData['brokerId'] ?? '').toString();
      final bool needsSync = roleData['email_verified'] != true ||
          status == 'unverified' ||
          status == 'waiting_for_email_verification' ||
          netStatus == 'pending_verification';

      if (needsSync) {
        final Map<String, dynamic> syncData = {
          'email_verified': true,
          'verification_status': 'Verified',
          'updated_at': FieldValue.serverTimestamp(),
        };
        if (status == 'unverified' ||
            status == 'waiting_for_email_verification' ||
            status.isEmpty) {
          syncData['status'] = 'active';
        }
        if (netStatus == 'pending_verification' && brokerId.isNotEmpty) {
          syncData['network_status'] = 'active';
        }
        await firebaseFirestore
            .collection('Driver')
            .doc(refreshedUser.uid)
            .set(syncData, SetOptions(merge: true));

        if (brokerId.isNotEmpty) {
          try {
            await firebaseFirestore
                .collection('Broker')
                .doc(brokerId)
                .collection('DriverNetwork')
                .doc(refreshedUser.uid)
                .set(syncData, SetOptions(merge: true));
          } catch (_) {}
        }
      }
    } else if (role == 'User') {
      if (roleData['email_verified'] != true) {
        await firebaseFirestore.collection('User').doc(refreshedUser.uid).set({
          'email_verified': true,
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }
    }
  }

  /// Resolves the user's role from memory or Firestore collections.
  Future<String> _resolveUserRole(String uid, String preferredRole) async {
    if (['User', 'Broker', 'Driver'].contains(preferredRole)) {
      return preferredRole;
    }
    if (['User', 'Broker', 'Driver'].contains(selectedRole)) {
      return selectedRole;
    }
    final results = await Future.wait([
      firebaseFirestore.collection('Driver').doc(uid).get(),
      firebaseFirestore.collection('Broker').doc(uid).get(),
      firebaseFirestore.collection('User').doc(uid).get(),
    ]);
    if (results[0].exists) return 'Driver';
    if (results[1].exists) return 'Broker';
    if (results[2].exists) return 'User';
    return 'User';
  }

  /// Checks email verification status using the already signed-in user.
  /// Keeps the authenticated session intact and transitions straight into onboarding/home.
  Future<void> checkEmailVerified({
    required String role,
  }) async {
    if (_isCheckingVerification) return;
    _isCheckingVerification = true;
    try {
      emit(AuthLoading());

      User? user = _auth.currentUser;
      user ??= await _auth
          .authStateChanges()
          .first
          .timeout(
            const Duration(seconds: 2),
            onTimeout: () => _auth.currentUser,
          );

      if (user == null) {
        emit(AuthFailure(
          "Your verification session is no longer active. Please sign in with your email and password to continue.",
        ));
        return;
      }

      await user.reload().timeout(const Duration(seconds: 12));
      final refreshedUser = _auth.currentUser;

      if (refreshedUser != null && refreshedUser.emailVerified) {
        // Refresh the ID token so Firestore rules immediately see email_verified == true.
        await refreshedUser.getIdToken(true);

        final resolvedRole = await _resolveUserRole(refreshedUser.uid, role);
        selectedRole = resolvedRole;

        await _syncVerifiedProfileToFirestore(
          refreshedUser: refreshedUser,
          role: resolvedRole,
        );

        try {
          await FcmTokenService().registerToken(
            uid: refreshedUser.uid,
            role: resolvedRole,
          );
        } catch (_) {}

        emit(AuthSuccess(role: resolvedRole));
      } else {
        emit(AuthEmailNotVerified(refreshedUser?.email ?? user.email ?? ''));
      }
    } on FirebaseAuthException catch (e) {
      if (e.code == 'network-request-failed') {
        emit(AuthFailure(
          "Temporary network error while checking verification. Please check your internet connection and try again.",
        ));
      } else if (e.code == 'user-token-expired' || e.code == 'user-disabled') {
        emit(AuthFailure(
          "Your verification session has expired. Please sign in with your email and password to continue.",
        ));
      } else {
        emit(AuthFailure(e.message ?? "Unable to check verification status."));
      }
    } catch (e) {
      final msg = e.toString().toLowerCase();
      if (msg.contains('timeout') || msg.contains('network') || msg.contains('socket')) {
        emit(AuthFailure(
          "Temporary network error while checking verification. Please check your connection and try again.",
        ));
      } else {
        emit(AuthFailure("Unable to verify email status right now. Please try again."));
      }
    } finally {
      _isCheckingVerification = false;
    }
  }

Future<void> cancelSignUp({
  required String email,
  required String password,
}) async {
  try {
    User? currentUser = _auth.currentUser;
    if (currentUser == null && password.isNotEmpty) {
      final userCredential = await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      currentUser = userCredential.user;
    }

    final uid = currentUser?.uid;

    if (uid != null && selectedRole.isNotEmpty) {
      await firebaseFirestore.collection(selectedRole).doc(uid).delete();
    }

    await currentUser?.delete();

    emit(AuthInitial());
  } on FirebaseAuthException catch (e) {
    emit(AuthFailure(e.message ?? "Failed to cancel signup"));
  } catch (e) {
    emit(AuthFailure("Failed to cancel signup"));
  }
}
  Future<void> logOut(BuildContext context) async {
    try {
      emit(AuthLoading());

      // 1. Capture cubit references synchronously before any async gap
      final userCubit = context.read<UserCubit>();
      final driverCubit = context.read<DriverCubit>();
      final driverLocationCubit = context.read<DriverLocationCubit>();
      final brokerCubit = context.read<BrokerCubit>();
      final driverOffersCubit = context.read<DriverOffersCubit>();
      final getBrokerCubit = context.read<GetBrokerCubit>();
      final brokerDriverRequestsCubit = context.read<BrokerDriverRequestsCubit>();
      final brokerDriverNetworkCubit = context.read<BrokerDriverNetworkCubit>();

      // Cancel subscriptions and reset state across eager cubits (Phase 3.3)
      try {
        await userCubit.stopListening();
      } catch (e) {
        AppLogger.warn("Failed to stop UserCubit: $e", "AuthCubit");
      }

      try {
        final bool isDriverSession =
            selectedRole == 'Driver' ||
            (_auth.currentUser?.uid != null &&
                DriverLocationService().activeDriverId ==
                    _auth.currentUser?.uid);
        driverCubit.stopListening();
        if (isDriverSession) {
          await driverLocationCubit.stopTracking();
        }
      } catch (e) {
        AppLogger.warn("Failed to stop DriverCubit: $e", "AuthCubit");
      }

      try {
        await brokerCubit.stopListening();
      } catch (e) {
        AppLogger.warn("Failed to stop BrokerCubit: $e", "AuthCubit");
      }

      try {
        driverOffersCubit.stopListening();
      } catch (e) {
        AppLogger.warn("Failed to stop DriverOffersCubit: $e", "AuthCubit");
      }

      try {
        getBrokerCubit.stopListening();
      } catch (e) {
        AppLogger.warn("Failed to stop GetBrokerCubit: $e", "AuthCubit");
      }

      try {
        brokerDriverRequestsCubit.stopListening();
      } catch (e) {
        AppLogger.warn("Failed to stop BrokerDriverRequestsCubit: $e", "AuthCubit");
      }

      try {
        brokerDriverNetworkCubit.stopListening();
      } catch (e) {
        AppLogger.warn("Failed to stop BrokerDriverNetworkCubit: $e", "AuthCubit");
      }

      try {
        if (selectedRole == 'Driver' ||
            (_auth.currentUser?.uid != null &&
                DriverLocationService().activeDriverId ==
                    _auth.currentUser?.uid)) {
          await DriverLocationService().stopTracking(
            writeOfflineToFirestore: true,
          );
        }
      } catch (e) {
        AppLogger.warn("Failed to stop DriverLocationService tracking: $e", "AuthCubit");
      }

      // 2. Clean up current device FCM token
      final currentUid = _auth.currentUser?.uid;
      final roleToClean = selectedRole;
      if (currentUid != null && currentUid.isNotEmpty && roleToClean.isNotEmpty) {
        try {
          await FcmTokenService().removeCurrentDeviceToken(uid: currentUid, role: roleToClean);
        } catch (e) {
          AppLogger.warn("Failed to remove FCM token: $e", "AuthCubit");
        }
      } else if (currentUid != null && currentUid.isNotEmpty) {
        for (final r in ['User', 'Broker', 'Driver']) {
          try {
            await FcmTokenService().removeCurrentDeviceToken(uid: currentUid, role: r);
          } catch (e) {
            AppLogger.warn("Failed to remove FCM token for $r: $e", "AuthCubit");
          }
        }
      }

      selectedRole = '';
      await _auth.signOut();
      emit(AuthInitial());
    } catch (e, stack) {
      AppLogger.error("Logout failed", e, stack, "AuthCubit");
      emit(AuthFailure("An unknown error occurred"));
    }
  }
}
