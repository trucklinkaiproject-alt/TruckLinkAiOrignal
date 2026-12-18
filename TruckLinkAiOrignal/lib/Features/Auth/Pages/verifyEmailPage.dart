import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';
import 'package:trucklinkai_orignal/Features/Auth/AuthBloc/authCubit.dart';
import 'package:trucklinkai_orignal/Features/Auth/AuthBloc/authState.dart';
import 'package:trucklinkai_orignal/Features/Auth/Pages/logInPage.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/Pages/brokernavbar.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Pages/transporterHomePage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Widgets/shipperbottomnavbar.dart';

class VerifyEmailPage extends StatefulWidget {
  const VerifyEmailPage({super.key, required this.email});

  final String email;

  @override
  State<VerifyEmailPage> createState() => _VerifyEmailPageState();
}

class _VerifyEmailPageState extends State<VerifyEmailPage>
    with WidgetsBindingObserver {
  bool _hasTriggeredAutoCheck = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      final authCubit = context.read<AuthCubit>();
      if (authCubit.state is! AuthLoading &&
          FirebaseAuth.instance.currentUser != null &&
          !_hasTriggeredAutoCheck) {
        _hasTriggeredAutoCheck = true;
        authCubit.checkEmailVerified(role: authCubit.selectedRole);
        Future.delayed(const Duration(seconds: 3), () {
          _hasTriggeredAutoCheck = false;
        });
      }
    }
  }

  Widget _destinationForRole(String role) {
    if (role == 'Broker') return const BrokerBottomNavBar();
    if (role == 'Driver') return const TransporterHomePage();
    return const ShipperBottomNavBar();
  }

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    return BlocListener<AuthCubit, AuthState>(
      listener: (context, state) {
        if (state is AuthVerificationEmailSent) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Verification email resent. Please check your inbox.'),
            ),
          );
        }
        if (state is AuthSuccess) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Email verified! Continuing to your workspace...'),
              backgroundColor: HciBrand.mint,
            ),
          );
          Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute(
              builder: (_) => _destinationForRole(
                state.role ?? context.read<AuthCubit>().selectedRole,
              ),
            ),
            (_) => false,
          );
        }
        if (state is AuthEmailVerified) {
          Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute(builder: (_) => const LogInPage()),
            (_) => false,
          );
        }
        if (state is AuthEmailNotVerified) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Email verification is still pending. Please open the link in your inbox.',
              ),
            ),
          );
        }
        if (state is AuthFailure) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(state.error),
              action: FirebaseAuth.instance.currentUser == null
                  ? SnackBarAction(
                      label: 'Sign In',
                      onPressed: () {
                        Navigator.pushAndRemoveUntil(
                          context,
                          MaterialPageRoute(builder: (_) => const LogInPage()),
                          (_) => false,
                        );
                      },
                    )
                  : null,
            ),
          );
        }
      },
      child: Scaffold(
        appBar: const HciAppBar(title: 'Verify email'),
        body: HciModuleCanvas(
          maxContentWidth: 480,
          centerContent: true,
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    color: HciBrand.mintSoft,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: const Icon(
                    Icons.mark_email_read_outlined,
                    size: 30,
                    color: HciBrand.mintDark,
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  'Check your inbox',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.display(
                    size: 21,
                    weight: FontWeight.w800,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text.rich(
                  TextSpan(
                    style: AppTextStyles.body(
                      size: 13,
                      color: p.textSecondary,
                      height: 1.5,
                    ),
                    children: [
                      const TextSpan(text: 'We sent a verification link to '),
                      TextSpan(
                        text: widget.email,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      const TextSpan(text: '. Open it to activate your account.'),
                    ],
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 28),
                BlocBuilder<AuthCubit, AuthState>(
                  builder: (context, state) {
                    final isLoading = state is AuthLoading;
                    return Column(
                      children: [
                        HciPrimaryButton(
                          label: "I've verified my email",
                          loading: isLoading,
                          onPressed: isLoading
                              ? null
                              : () {
                                  context.read<AuthCubit>().checkEmailVerified(
                                        role: context
                                            .read<AuthCubit>()
                                            .selectedRole,
                                      );
                                },
                        ),
                        const SizedBox(height: 10),
                        HciSecondaryButton(
                          label: 'Resend link',
                          onPressed: isLoading
                              ? null
                              : () => context
                                  .read<AuthCubit>()
                                  .resendVerificationEmail(),
                        ),
                        const SizedBox(height: 10),
                        TextButton(
                          onPressed: isLoading
                              ? null
                              : () async {
                                  await context.read<AuthCubit>().cancelSignUp(
                                        email: widget.email,
                                        password: '',
                                      );
                                  if (context.mounted) {
                                    Navigator.pop(context);
                                  }
                                },
                          child: Text(
                            'Entered the wrong email? Go back',
                            style: AppTextStyles.body(
                              size: 12.5,
                              weight: FontWeight.w600,
                              color: HciBrand.coral,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
