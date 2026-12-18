import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';
import 'package:trucklinkai_orignal/Features/Auth/AuthBloc/authCubit.dart';
import 'package:trucklinkai_orignal/Features/Auth/AuthBloc/authState.dart';
import 'package:trucklinkai_orignal/Features/Auth/Pages/logInPage.dart';
import 'package:trucklinkai_orignal/Features/Auth/Pages/verifyEmailPage.dart';
import 'package:trucklinkai_orignal/Features/Auth/Widgets/pillTextField.dart';

class SignUpPage extends StatefulWidget {
  const SignUpPage({super.key});

  @override
  State<SignUpPage> createState() => _SignUpPageState();
}

class _SignUpPageState extends State<SignUpPage> {
  final TextEditingController emailController = TextEditingController();
  final TextEditingController nameController = TextEditingController();
  final TextEditingController phoneController = TextEditingController();
  final TextEditingController passwordController = TextEditingController();
  final TextEditingController confirmPasswordController =
      TextEditingController();

  bool obscurePassword = true;
  bool obscureConfirmPassword = true;

  @override
  void dispose() {
    emailController.dispose();
    nameController.dispose();
    phoneController.dispose();
    passwordController.dispose();
    confirmPasswordController.dispose();
    super.dispose();
  }

  void _submitSignUp(BuildContext context) {
    final name = nameController.text;
    final email = emailController.text;
    final phone = phoneController.text;
    final password = passwordController.text;
    final confirm = confirmPasswordController.text;

    if (email.isEmpty ||
        password.isEmpty ||
        name.isEmpty ||
        phone.isEmpty ||
        confirm.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Please fill in all fields')));
      return;
    }
    if (password != confirm) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Passwords do not match')));
      return;
    }
    if (password.length < 8) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Password must be at least 8 characters long'),
        ),
      );
      return;
    }
    if (!RegExp(r'^[\w\.-]+@[\w\.-]+\.\w{2,}$').hasMatch(email.trim())) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a valid email address')),
      );
      return;
    }
    if (!RegExp(r'^03[0-9]{9}$').hasMatch(phone)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a valid 11-digit phone number starting with 03'),
        ),
      );
      return;
    }
    context.read<AuthCubit>().signUp(
      name: name,
      email: email,
      phone: phone,
      password: password,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    final selectedRole = context.watch<AuthCubit>().selectedRole;
    final roleBadge = selectedRole.isEmpty ? 'User' : selectedRole;

    return BlocListener<AuthCubit, AuthState>(
      listener: (context, state) {
        if (state is AuthSuccess) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('Signup Successful')));
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(builder: (_) => const LogInPage()),
          );
        }
        if (state is AuthEmailNotVerified) {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => VerifyEmailPage(
                email: state.email.isNotEmpty
                    ? state.email
                    : emailController.text.trim(),
              ),
            ),
          );
        }
        if (state is AuthFailure) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(state.error)));
        }
      },
      child: Scaffold(
        appBar: const HciAppBar(title: 'Create account'),
        body: HciModuleCanvas(
          maxContentWidth: 520,
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                HciNestedCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Account type',
                        style: AppTextStyles.body(
                          size: 12.5,
                          color: p.textSecondary,
                        ),
                      ),
                      HciStatusBadge(
                        label: roleBadge,
                        tone: roleBadge == 'Broker'
                            ? HciBadgeTone.indigo
                            : roleBadge == 'Driver'
                                ? HciBadgeTone.ok
                                : HciBadgeTone.info,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                HciCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      HciLabeledField(
                        label: 'Full name',
                        child: PillTextField(
                          controller: nameController,
                          hintText: 'e.g., Hassan Tariq',
                        ),
                      ),
                      const SizedBox(height: 14),
                      HciLabeledField(
                        label: 'Email address',
                        child: PillTextField(
                          controller: emailController,
                          hintText: 'example@gmail.com',
                          keyboardType: TextInputType.emailAddress,
                        ),
                      ),
                      const SizedBox(height: 14),
                      HciLabeledField(
                        label: 'Phone number',
                        child: PillTextField(
                          controller: phoneController,
                          hintText: '03XXXXXXXXX',
                          keyboardType: TextInputType.phone,
                        ),
                      ),
                      const SizedBox(height: 14),
                      HciLabeledField(
                        label: 'Password',
                        helperText:
                            'At least 8 characters with letters and numbers.',
                        child: PillTextField(
                          controller: passwordController,
                          hintText: '••••••••',
                          obscureText: obscurePassword,
                          suffixIcon: IconButton(
                            icon: Icon(
                              obscurePassword
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              color: p.textMuted,
                              size: 19,
                            ),
                            onPressed: () => setState(
                              () => obscurePassword = !obscurePassword,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      HciLabeledField(
                        label: 'Confirm password',
                        child: PillTextField(
                          controller: confirmPasswordController,
                          hintText: '••••••••',
                          obscureText: obscureConfirmPassword,
                          suffixIcon: IconButton(
                            icon: Icon(
                              obscureConfirmPassword
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              color: p.textMuted,
                              size: 19,
                            ),
                            onPressed: () => setState(
                              () => obscureConfirmPassword =
                                  !obscureConfirmPassword,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                BlocBuilder<AuthCubit, AuthState>(
                  builder: (context, state) {
                    final loading = state is AuthLoading;
                    return HciPrimaryButton(
                      label: 'Create account',
                      loading: loading,
                      onPressed: loading ? null : () => _submitSignUp(context),
                    );
                  },
                ),
                const SizedBox(height: 12),
                Text(
                  'By continuing, you agree to our Terms of Service and Privacy Policy.',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.body(
                    size: 11,
                    color: p.textMuted,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      'Already have an account? ',
                      style: AppTextStyles.body(
                        size: 13,
                        color: p.textSecondary,
                      ),
                    ),
                    GestureDetector(
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const LogInPage()),
                      ),
                      child: Text(
                        'Sign in',
                        style: AppTextStyles.body(
                          size: 13,
                          weight: FontWeight.w700,
                          color: p.accent,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
