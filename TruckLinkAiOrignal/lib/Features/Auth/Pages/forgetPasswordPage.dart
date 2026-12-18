import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';
import 'package:trucklinkai_orignal/Features/Auth/AuthBloc/authCubit.dart';
import 'package:trucklinkai_orignal/Features/Auth/AuthBloc/authState.dart';
import 'package:trucklinkai_orignal/Features/Auth/Widgets/pillTextField.dart';

class ForgotPasswordPage extends StatefulWidget {
  const ForgotPasswordPage({super.key});

  @override
  State<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends State<ForgotPasswordPage> {
  final TextEditingController emailController = TextEditingController();
  bool _emailSent = false;

  @override
  void dispose() {
    emailController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    return BlocListener<AuthCubit, AuthState>(
      listener: (context, state) {
        if (state is AuthPasswordResetEmailSent) {
          setState(() => _emailSent = true);
        }
        if (state is AuthFailure) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(state.error)));
        }
      },
      child: Scaffold(
        appBar: const HciAppBar(title: 'Reset password'),
        body: HciModuleCanvas(
          maxContentWidth: 480,
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 30),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: _emailSent ? HciBrand.mintSoft : p.accentSoft,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(
                    _emailSent
                        ? Icons.mark_email_read_outlined
                        : Icons.vpn_key_outlined,
                    color: _emailSent ? HciBrand.mint : p.accent,
                    size: 26,
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  _emailSent ? 'Check your inbox' : 'Forgot your password?',
                  style: AppTextStyles.display(
                    size: 20,
                    weight: FontWeight.w800,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _emailSent
                      ? 'We sent a password reset link to ${emailController.text.trim()}.'
                      : "Enter the email linked to your account and we'll send a reset link.",
                  style: AppTextStyles.body(
                    size: 13,
                    color: p.textSecondary,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 22),
                if (!_emailSent) ...[
                  HciCard(
                    padding: const EdgeInsets.all(16),
                    child: HciLabeledField(
                      label: 'Email address',
                      child: PillTextField(
                        controller: emailController,
                        hintText: 'ali.raza@example.pk',
                        keyboardType: TextInputType.emailAddress,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  BlocBuilder<AuthCubit, AuthState>(
                    builder: (context, state) {
                      final isLoading = state is AuthLoading;
                      return HciPrimaryButton(
                        label: 'Send reset link',
                        loading: isLoading,
                        onPressed: isLoading
                            ? null
                            : () {
                                if (emailController.text.trim().isEmpty) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Please enter your email'),
                                    ),
                                  );
                                  return;
                                }
                                context
                                    .read<AuthCubit>()
                                    .sendPasswordResetEmail(
                                      email: emailController.text.trim(),
                                    );
                              },
                      );
                    },
                  ),
                ] else ...[
                  HciPrimaryButton(
                    label: 'Back to Sign In',
                    onPressed: () => Navigator.pop(context),
                  ),
                  const SizedBox(height: 10),
                  HciSecondaryButton(
                    label: 'Resend link',
                    onPressed: () =>
                        context.read<AuthCubit>().sendPasswordResetEmail(
                              email: emailController.text.trim(),
                            ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
