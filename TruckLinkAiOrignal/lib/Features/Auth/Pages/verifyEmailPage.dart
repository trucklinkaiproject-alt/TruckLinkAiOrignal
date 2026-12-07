
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Features/Auth/AuthBloc/authCubit.dart';
import 'package:trucklinkai_orignal/Features/Auth/AuthBloc/authState.dart';
import 'package:trucklinkai_orignal/Features/Auth/Pages/logInPage.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/Pages/brokernavbar.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Pages/transporterHomePage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Widgets/shipperbottomnavbar.dart';

class VerifyEmailPage extends StatefulWidget {
  const VerifyEmailPage({
    super.key,
    required this.email,
  });

  final String email;

  @override
  State<VerifyEmailPage> createState() => _VerifyEmailPageState();
}

class _VerifyEmailPageState extends State<VerifyEmailPage> with WidgetsBindingObserver {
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
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return BlocListener<AuthCubit, AuthState>(
      listener: (context, state) {
        if (state is AuthVerificationEmailSent) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("Verification email resent. Please check your inbox.")),
          );
        }

        if (state is AuthSuccess) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text("Email verified! Continuing to your workspace..."),
              backgroundColor: Appcolors.tertiaryGreen,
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
              content: Text("Email verification is still pending. Please open the link in your inbox."),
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
        backgroundColor: theme.scaffoldBackgroundColor,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final height = constraints.maxHeight;

              final bool isMobile = width < 600;

              final double horizontalPadding = isMobile ? 24 : width * 0.14;

              final double badgeSize = (width * 0.22).clamp(84.0, 110.0);

              return SingleChildScrollView(
                child: Container(
                  width: double.infinity,
                  constraints: BoxConstraints(minHeight: height),
                  padding: EdgeInsets.symmetric(
                    horizontal: horizontalPadding,
                    vertical: 20,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 460),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: badgeSize,
                            height: badgeSize,
                            decoration: BoxDecoration(
                              color: Appcolors.primaryBlue.withValues(alpha: 0.12),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.mark_email_unread_outlined,
                              size: badgeSize * 0.45,
                              color: Appcolors.primaryBlue,
                            ),
                          ),

                          const SizedBox(height: 26),

                          Text(
                            "Please verify your email",
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: theme.colorScheme.onSurface,
                            ),
                          ),

                          const SizedBox(height: 10),

                          Text.rich(
                            TextSpan(
                              style: TextStyle(
                                fontSize: 14.5,
                                color: isDark ? Colors.grey[400] : Colors.grey[600],
                                height: 1.45,
                              ),
                              children: [
                                const TextSpan(
                                  text: "We've sent a verification link to ",
                                ),
                                TextSpan(
                                  text: widget.email,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: theme.colorScheme.onSurface,
                                  ),
                                ),
                              ],
                            ),
                            textAlign: TextAlign.center,
                          ),

                          const SizedBox(height: 34),

                          BlocBuilder<AuthCubit, AuthState>(
                            builder: (context, state) {
                              final isLoading = state is AuthLoading;
                              return Column(
                                children: [
                                  SizedBox(
                                    width: double.infinity,
                                    height: 54,
                                    child: ElevatedButton(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Appcolors.primaryBlue,
                                        disabledBackgroundColor: Appcolors
                                            .primaryBlue
                                            .withValues(alpha: 0.6),
                                        elevation: 0,
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(28),
                                        ),
                                      ),
                                      onPressed: isLoading
                                          ? null
                                          : () {
                                              context
                                                  .read<AuthCubit>()
                                                  .checkEmailVerified(
                                                    role: context
                                                        .read<AuthCubit>()
                                                        .selectedRole,
                                                  );
                                            },
                                      child: isLoading
                                          ? const SizedBox(
                                              width: 22,
                                              height: 22,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2.4,
                                                valueColor:
                                                    AlwaysStoppedAnimation<
                                                        Color>(Colors.white),
                                              ),
                                            )
                                          : const Text(
                                              "I Have Verified",
                                              style: TextStyle(
                                                fontSize: 16,
                                                fontWeight: FontWeight.w700,
                                                color: Colors.white,
                                              ),
                                            ),
                                    ),
                                  ),

                                  const SizedBox(height: 16),

                                  TextButton(
                                    style: TextButton.styleFrom(
                                      overlayColor: Colors.transparent,
                                    ),
                                    onPressed: isLoading
                                        ? null
                                        : () {
                                            context
                                                .read<AuthCubit>()
                                                .resendVerificationEmail();
                                          },
                                    child: Text(
                                      "Resend email",
                                      style: TextStyle(
                                        color: Appcolors.primaryBlue,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 14.5,
                                      ),
                                    ),
                                  ),

                                  TextButton(
                                    style: TextButton.styleFrom(
                                      overlayColor: Colors.transparent,
                                    ),
                                    onPressed: isLoading
                                        ? null
                                        : () async {
                                            await context
                                                .read<AuthCubit>()
                                                .cancelSignUp(
                                                  email: widget.email,
                                                  password: '',
                                                );
                                            if (context.mounted) {
                                              Navigator.pop(
                                                context,
                                              );
                                            }
                                          },
                                    child: const Text(
                                      "Entered the wrong email? Go back",
                                      style: TextStyle(
                                        color: Colors.redAccent,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 13.5,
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
            },
          ),
        ),
      ),
    );
  }
}