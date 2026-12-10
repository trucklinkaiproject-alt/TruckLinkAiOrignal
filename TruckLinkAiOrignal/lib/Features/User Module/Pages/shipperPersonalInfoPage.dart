import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Core/Widgets/backArrowButton.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/userBloc/usercubit.dart';

class ShipperPersonalInfoPage extends StatefulWidget {
  const ShipperPersonalInfoPage({super.key});

  @override
  State<ShipperPersonalInfoPage> createState() => _ShipperPersonalInfoPageState();
}

class _ShipperPersonalInfoPageState extends State<ShipperPersonalInfoPage> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _emailCtrl = TextEditingController();
  final TextEditingController _usernameCtrl = TextEditingController();

  bool _loading = true;
  bool _saving = false;
  bool _uploadingPhoto = false;
  String? _profileImageUrl;
  Uint8List? _previewBytes;

  String get _uid => FirebaseAuth.instance.currentUser?.uid ?? '';

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _usernameCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    if (_uid.isEmpty) {
      setState(() => _loading = false);
      return;
    }

    try {
      final doc = await FirebaseFirestore.instance.collection('User').doc(_uid).get();
      final data = doc.data() ?? {};
      final authUser = FirebaseAuth.instance.currentUser;

      _nameCtrl.text = (data['name'] ?? data['fullName'] ?? authUser?.displayName ?? '').toString();
      _phoneCtrl.text = (data['phone'] ?? data['phoneNumber'] ?? authUser?.phoneNumber ?? '').toString();
      _emailCtrl.text = (data['email'] ?? authUser?.email ?? '').toString();
      _usernameCtrl.text = (data['username'] ?? data['user_name'] ?? '').toString();
      _profileImageUrl = (data['profile_image_url'] ?? data['profileImage'] ?? data['photoUrl'] ?? '').toString().trim();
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

  Future<void> _pickAndUploadPhoto() async {
    if (_uid.isEmpty || _uploadingPhoto) return;

    try {
      final picker = ImagePicker();
      final XFile? picked = await picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 80,
        maxWidth: 1024,
      );

      if (picked == null) return; // User cancelled gracefully

      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      setState(() {
        _previewBytes = bytes;
        _uploadingPhoto = true;
      });

      final ref = FirebaseStorage.instance
          .ref()
          .child('profile_pictures')
          .child('users')
          .child(_uid)
          .child('avatar.jpg');

      await ref.putData(bytes, SettableMetadata(contentType: 'image/jpeg'));
      final downloadUrl = await ref.getDownloadURL();

      await FirebaseFirestore.instance.collection('User').doc(_uid).set({
        'profile_image_url': downloadUrl,
        'profileImage': downloadUrl,
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (!mounted) return;
      setState(() {
        _profileImageUrl = downloadUrl;
        _previewBytes = null;
      });

      await context.read<UserCubit>().fetchUserData(forceRefresh: true);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Profile picture updated successfully.'),
            backgroundColor: Appcolors.tertiaryGreen,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _previewBytes = null);
        // Firebase Storage needs the Blaze plan (audit APP-10). On the free
        // plan the bucket is missing/unauthorised: explain instead of dumping
        // the raw exception. Other profile fields save normally.
        const storageUnavailableCodes = {
          'bucket-not-found',
          'project-not-found',
          'unauthorized',
          'unauthenticated',
          'quota-exceeded',
          'object-not-found',
        };
        final bool storageUnavailable =
            e is FirebaseException && storageUnavailableCodes.contains(e.code);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(storageUnavailable
                ? 'Photo upload is not available right now. Your other profile details are saved normally.'
                : 'Could not upload profile picture. Please check your connection and try again.'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _uploadingPhoto = false);
    }
  }

  Future<void> _saveChanges() async {
    if (!_formKey.currentState!.validate() || _uid.isEmpty) return;

    setState(() => _saving = true);
    try {
      await FirebaseFirestore.instance.collection('User').doc(_uid).set({
        'name': _nameCtrl.text.trim(),
        'phone': _phoneCtrl.text.trim(),
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (!mounted) return;
      await context.read<UserCubit>().fetchUserData(forceRefresh: true);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Personal information saved.'),
            backgroundColor: Appcolors.tertiaryGreen,
          ),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save profile: $e'),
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

    ImageProvider? avatarProvider;
    if (_previewBytes != null) {
      avatarProvider = MemoryImage(_previewBytes!);
    } else if (_profileImageUrl != null && _profileImageUrl!.isNotEmpty) {
      avatarProvider = NetworkImage(_profileImageUrl!);
    }

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator(color: Appcolors.primaryBlue))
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

                          // Avatar Upload
                          Center(
                            child: Column(
                              children: [
                                Stack(
                                  children: [
                                    CircleAvatar(
                                      radius: 52,
                                      backgroundColor: Appcolors.primaryBlue.withValues(alpha: 0.12),
                                      backgroundImage: avatarProvider,
                                      child: avatarProvider == null
                                          ? const Icon(Icons.person, size: 52, color: Appcolors.primaryBlue)
                                          : null,
                                    ),
                                    if (_uploadingPhoto)
                                      Positioned.fill(
                                        child: Container(
                                          decoration: const BoxDecoration(
                                            color: Colors.black45,
                                            shape: BoxShape.circle,
                                          ),
                                          child: const Center(
                                            child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
                                          ),
                                        ),
                                      ),
                                    Positioned(
                                      right: 0,
                                      bottom: 0,
                                      child: InkWell(
                                        onTap: _uploadingPhoto ? null : _pickAndUploadPhoto,
                                        borderRadius: BorderRadius.circular(20),
                                        child: Container(
                                          padding: const EdgeInsets.all(8),
                                          decoration: BoxDecoration(
                                            color: Appcolors.primaryBlue,
                                            shape: BoxShape.circle,
                                            border: Border.all(color: theme.scaffoldBackgroundColor, width: 2.5),
                                          ),
                                          child: const Icon(Icons.camera_alt_rounded, color: Colors.white, size: 18),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                TextButton.icon(
                                  onPressed: _uploadingPhoto ? null : _pickAndUploadPhoto,
                                  icon: const Icon(Icons.photo_library_outlined, size: 18),
                                  label: Text(_uploadingPhoto ? 'Uploading...' : 'Change Profile Picture'),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),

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
                          if (_usernameCtrl.text.trim().isNotEmpty) ...[
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _usernameCtrl,
                              readOnly: true,
                              enabled: false,
                              decoration: InputDecoration(
                                labelText: 'Username (Read-only)',
                                prefixIcon: const Icon(Icons.alternate_email),
                                suffixIcon: Icon(Icons.lock_outline, size: 18, color: muted),
                              ),
                            ),
                          ],
                          const SizedBox(height: 8),
                          Text(
                            'Email and account identity fields cannot be modified here for security.',
                            style: TextStyle(fontSize: 11.5, color: muted),
                          ),
                          const SizedBox(height: 26),

                          SizedBox(
                            width: double.infinity,
                            height: 52,
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Appcolors.primaryBlue,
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

