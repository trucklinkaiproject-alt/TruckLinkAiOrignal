import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Core/Widgets/backArrowButton.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/bloc/brokerBloc/brokerCubit.dart';

class BrokerPersonalInfoPage extends StatefulWidget {
  const BrokerPersonalInfoPage({super.key});

  @override
  State<BrokerPersonalInfoPage> createState() => _BrokerPersonalInfoPageState();
}

class _BrokerPersonalInfoPageState extends State<BrokerPersonalInfoPage> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _emailCtrl = TextEditingController();
  final TextEditingController _brokerIdCtrl = TextEditingController();
  final TextEditingController _uidCtrl = TextEditingController();

  bool _loading = true;
  bool _saving = false;

  String get _uid => FirebaseAuth.instance.currentUser?.uid ?? '';

  @override
  void initState() {
    super.initState();
    _loadBrokerProfile();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _brokerIdCtrl.dispose();
    _uidCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadBrokerProfile() async {
    if (_uid.isEmpty) {
      setState(() => _loading = false);
      return;
    }

    try {
      final doc = await FirebaseFirestore.instance.collection('Broker').doc(_uid).get();
      final data = doc.data() ?? {};
      final authUser = FirebaseAuth.instance.currentUser;

      _nameCtrl.text = (data['name'] ?? data['broker_name'] ?? authUser?.displayName ?? '').toString();
      _phoneCtrl.text = (data['phone'] ?? data['phone_number'] ?? authUser?.phoneNumber ?? '').toString();
      _emailCtrl.text = (data['email'] ?? authUser?.email ?? '').toString();
      _brokerIdCtrl.text = (data['broker_id'] ?? data['brokerId'] ?? _uid).toString();
      _uidCtrl.text = (data['uid'] ?? _uid).toString();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load broker profile: $e'), backgroundColor: Colors.redAccent),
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

      await FirebaseFirestore.instance.collection('Broker').doc(_uid).set({
        'name': newName,
        'broker_name': newName,
        'phone': newPhone,
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (!mounted) return;
      await context.read<BrokerCubit>().fetchUserData();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Broker personal information saved.'),
            backgroundColor: Appcolors.tertiaryGreen,
          ),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to update broker profile: $e'),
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
            ? const Center(child: CircularProgressIndicator(color: Appcolors.secondaryPurple))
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
                              labelText: 'Firebase Auth Email (Read-only)',
                              prefixIcon: const Icon(Icons.email_outlined),
                              suffixIcon: Icon(Icons.lock_outline, size: 18, color: muted),
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _brokerIdCtrl,
                            readOnly: true,
                            enabled: false,
                            decoration: InputDecoration(
                              labelText: 'Broker ID (Read-only)',
                              prefixIcon: const Icon(Icons.badge_outlined),
                              suffixIcon: Icon(Icons.lock_outline, size: 18, color: muted),
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _uidCtrl,
                            readOnly: true,
                            enabled: false,
                            decoration: InputDecoration(
                              labelText: 'Broker UID (Read-only)',
                              prefixIcon: const Icon(Icons.fingerprint),
                              suffixIcon: Icon(Icons.lock_outline, size: 18, color: muted),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Authentication email, Broker ID, and UID are protected.',
                            style: TextStyle(fontSize: 11.5, color: muted),
                          ),
                          const SizedBox(height: 26),
                          SizedBox(
                            width: double.infinity,
                            height: 52,
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Appcolors.secondaryPurple,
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

