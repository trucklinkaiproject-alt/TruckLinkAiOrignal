import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Core/Widgets/backArrowButton.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/bloc/driverBloc/driverCubit.dart';

class DriverPersonalInfoPage extends StatefulWidget {
  const DriverPersonalInfoPage({super.key});

  @override
  State<DriverPersonalInfoPage> createState() => _DriverPersonalInfoPageState();
}

class _DriverPersonalInfoPageState extends State<DriverPersonalInfoPage> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _emailCtrl = TextEditingController();
  final TextEditingController _uidCtrl = TextEditingController();

  bool _loading = true;
  bool _saving = false;
  String? _brokerId;

  String get _uid => FirebaseAuth.instance.currentUser?.uid ?? '';

  @override
  void initState() {
    super.initState();
    _loadDriverProfile();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _uidCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadDriverProfile() async {
    if (_uid.isEmpty) {
      setState(() => _loading = false);
      return;
    }

    try {
      final doc = await FirebaseFirestore.instance.collection('Driver').doc(_uid).get();
      final data = doc.data() ?? {};
      final authUser = FirebaseAuth.instance.currentUser;

      _nameCtrl.text = (data['name'] ?? data['driver_name'] ?? authUser?.displayName ?? '').toString();
      _phoneCtrl.text = (data['phone'] ?? data['driver_phone'] ?? authUser?.phoneNumber ?? '').toString();
      _emailCtrl.text = (data['email'] ?? authUser?.email ?? '').toString();
      _uidCtrl.text = (data['driver_id'] ?? _uid).toString();
      _brokerId = (data['broker_id'] ?? data['brokerId'])?.toString();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load profile: $e'), backgroundColor: Colors.redAccent),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveChanges() async {
    if (!_formKey.currentState!.validate() || _uid.isEmpty) return;

    setState(() => _saving = true);
    try {
      final newName = _nameCtrl.text.trim();
      final newPhone = _phoneCtrl.text.trim();

      final payload = {
        'name': newName,
        'driver_name': newName,
        'phone': newPhone,
        'driver_phone': newPhone,
        'updated_at': FieldValue.serverTimestamp(),
      };

      await FirebaseFirestore.instance
          .collection('Driver')
          .doc(_uid)
          .set(payload, SetOptions(merge: true));

      if (_brokerId != null && _brokerId!.trim().isNotEmpty) {
        try {
          await FirebaseFirestore.instance
              .collection('Broker')
              .doc(_brokerId)
              .collection('DriverNetwork')
              .doc(_uid)
              .set(payload, SetOptions(merge: true));
        } catch (_) {}
      }

      if (!mounted) return;
      await context.read<DriverCubit>().fetchDriverData();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Driver profile updated successfully.'),
            backgroundColor: Appcolors.tertiaryGreen,
          ),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to update profile: $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;
    final muted = theme.colorScheme.onSurfaceVariant;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator(color: Appcolors.tertiaryGreen))
            : LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  final bool isMobile = width < 600;
                  final double horizontalPadding = isMobile ? 20 : width * 0.14;

                  return SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(horizontalPadding, 15, horizontalPadding, 28),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              BackArrowButton(onTap: () => Navigator.pop(context)),
                              const SizedBox(width: 14),
                              Text(
                                'Personal Information',
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  color: onSurface,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 24),
                          TextFormField(
                            controller: _nameCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Full Name',
                              prefixIcon: Icon(Icons.person_outline),
                            ),
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) return 'Full name is required';
                              if (v.trim().length < 2) return 'Enter a valid full name';
                              return null;
                            },
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _phoneCtrl,
                            keyboardType: TextInputType.phone,
                            decoration: const InputDecoration(
                              labelText: 'Phone Number',
                              prefixIcon: Icon(Icons.phone_outlined),
                            ),
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) return 'Phone number is required';
                              if (v.trim().length < 7) return 'Enter a valid phone number';
                              return null;
                            },
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _emailCtrl,
                            readOnly: true,
                            enabled: false,
                            decoration: InputDecoration(
                              labelText: 'Email Address (Read-only)',
                              prefixIcon: const Icon(Icons.email_outlined),
                              suffixIcon: Icon(Icons.lock_outline, size: 18, color: muted),
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _uidCtrl,
                            readOnly: true,
                            enabled: false,
                            decoration: InputDecoration(
                              labelText: 'Driver ID / UID (Read-only)',
                              prefixIcon: const Icon(Icons.badge_outlined),
                              suffixIcon: Icon(Icons.lock_outline, size: 18, color: muted),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Authentication email and Driver ID cannot be changed.',
                            style: TextStyle(fontSize: 11.5, color: muted),
                          ),
                          const SizedBox(height: 26),
                          SizedBox(
                            width: double.infinity,
                            height: 52,
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Appcolors.tertiaryGreen,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              ),
                              onPressed: _saving ? null : _saveChanges,
                              child: _saving
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                                    )
                                  : const Text(
                                      'Save Changes',
                                      style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}

