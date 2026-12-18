import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';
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
            backgroundColor: HciBrand.mint,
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
    final p = HciModulePalette.of(context);

    return Scaffold(
      appBar: const HciAppBar(title: 'Personal Information'),
      body: HciModuleCanvas(
        child: _loading
            ? Center(child: CircularProgressIndicator(color: p.accent))
            : SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      HciCard(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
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
                                suffixIcon: Icon(Icons.lock_outline, size: 18, color: p.textMuted),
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
                                suffixIcon: Icon(Icons.lock_outline, size: 18, color: p.textMuted),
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
                                suffixIcon: Icon(Icons.lock_outline, size: 18, color: p.textMuted),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Authentication email, Broker ID, and UID are protected.',
                              style: AppTextStyles.body(size: 11.5, color: p.textMuted),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      HciPrimaryButton(
                        label: 'Save Changes',
                        loading: _saving,
                        onPressed: _saving ? null : _saveChanges,
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}

