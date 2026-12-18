import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';
import 'package:trucklinkai_orignal/Features/Auth/AuthBloc/authCubit.dart';
import 'package:trucklinkai_orignal/Features/Auth/AuthBloc/authState.dart';
import 'package:trucklinkai_orignal/Features/Auth/Pages/forgetPasswordPage.dart';
import 'package:trucklinkai_orignal/Features/Auth/Pages/roleSelectionPage.dart';
import 'package:trucklinkai_orignal/Features/Auth/Pages/verifyEmailPage.dart';
import 'package:trucklinkai_orignal/Features/Auth/Widgets/pillTextField.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/Pages/brokernavbar.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Pages/transporterHomePage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Widgets/shipperbottomnavbar.dart';

class LogInPage extends StatefulWidget {
  const LogInPage({super.key});

  @override
  State<LogInPage> createState() => _LogInPageState();
}

class _LogInPageState extends State<LogInPage> {
  final TextEditingController emailController = TextEditingController();
  final TextEditingController passwordController = TextEditingController();

  late String _selectedRole;
  bool rememberMe = false;
  bool obscurePassword = true;

  @override
  void initState() {
    super.initState();
    final cubitRole = context.read<AuthCubit>().selectedRole;
    _selectedRole =
        ['User', 'Broker', 'Driver'].contains(cubitRole) ? cubitRole : 'User';
  }

  @override
  void dispose() {
    emailController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    return BlocListener<AuthCubit, AuthState>(
      listener: (context, state) {
        if (state is AuthSuccess) {
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (context) {
                if (state.role == 'User') {
                  return const ShipperBottomNavBar();
                } else if (state.role == 'Broker') {
                  return const BrokerBottomNavBar();
                } else if (state.role == 'Driver') {
                  return const TransporterHomePage();
                } else {
                  return const ShipperBottomNavBar();
                }
              },
            ),
          );
        }

        if (state is AuthEmailNotVerified) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Please verify your email before logging in.'),
              backgroundColor: HciBrand.amber,
            ),
          );
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => VerifyEmailPage(email: state.email),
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
        appBar: HciAppBar(
          title: 'Sign in',
          showBack: Navigator.of(context).canPop(),
        ),
        body: HciModuleCanvas(
          maxContentWidth: 500,
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: p.border),
                      ),
                      child: Image.asset(
                        'assets/Images/TruckLink AI.png',
                        fit: BoxFit.contain,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Welcome back',
                            style: AppTextStyles.display(
                              size: 20,
                              weight: FontWeight.w800,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Sign in to manage your shipments',
                            style: AppTextStyles.body(
                              size: 12.5,
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                HciSegmentedTabs(
                  tabs: const ['Shipper', 'Broker', 'Driver'],
                  selectedIndex: _selectedRole == 'Broker'
                      ? 1
                      : _selectedRole == 'Driver'
                          ? 2
                          : 0,
                  onChanged: (idx) => setState(() {
                    _selectedRole = idx == 1
                        ? 'Broker'
                        : idx == 2
                            ? 'Driver'
                            : 'User';
                  }),
                ),
                const SizedBox(height: 18),
                HciLabeledField(
                  label: 'Email address',
                  child: PillTextField(
                    controller: emailController,
                    hintText: 'ali.raza@example.pk',
                    keyboardType: TextInputType.emailAddress,
                  ),
                ),
                const SizedBox(height: 14),
                HciLabeledField(
                  label: 'Password',
                  labelTrailing: GestureDetector(
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const ForgotPasswordPage(),
                      ),
                    ),
                    child: Text(
                      'Forgot password?',
                      style: AppTextStyles.body(
                        size: 12,
                        weight: FontWeight.w700,
                        color: p.accent,
                      ),
                    ),
                  ),
                  child: PillTextField(
                    controller: passwordController,
                    hintText: '••••••••••',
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
                const SizedBox(height: 18),
                BlocBuilder<AuthCubit, AuthState>(
                  builder: (context, state) {
                    final loading = state is AuthLoading;
                    return HciPrimaryButton(
                      label: 'Sign in',
                      loading: loading,
                      onPressed: loading
                          ? null
                          : () {
                              context.read<AuthCubit>().logIn(
                                    email: emailController.text,
                                    password: passwordController.text,
                                    role: _selectedRole,
                                  );
                            },
                    );
                  },
                ),
                const SizedBox(height: 18),
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'New to TruckLink AI? ',
                      style: AppTextStyles.body(
                        size: 13,
                        color: p.textSecondary,
                      ),
                    ),
                    GestureDetector(
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const RoleSelectionPage(),
                        ),
                      ),
                      child: Text(
                        'Create account',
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
