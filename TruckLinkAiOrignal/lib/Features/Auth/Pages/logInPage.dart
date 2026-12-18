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
import 'package:trucklinkai_orignal/Features/Auth/Widgets/roleCard.dart';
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

  bool userChecked = false;
  bool brokerChecked = false;
  bool driverChecked = false;
  bool rememberMe = false;
  bool obscurePassword = true;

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
                HciCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Select account role',
                        style: AppTextStyles.body(
                          size: 12,
                          weight: FontWeight.w600,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: RoleCard(
                              icon: Icons.person_outline_rounded,
                              title: 'Shipper',
                              subtitle: 'Send goods',
                              color: HciBrand.blue,
                              selected: userChecked,
                              onTap: () => setState(() {
                                userChecked = true;
                                brokerChecked = false;
                                driverChecked = false;
                              }),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: RoleCard(
                              icon: Icons.handshake_outlined,
                              title: 'Broker',
                              subtitle: 'Manage deals',
                              color: HciBrand.indigo,
                              selected: brokerChecked,
                              onTap: () => setState(() {
                                brokerChecked = true;
                                userChecked = false;
                                driverChecked = false;
                              }),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: RoleCard(
                              icon: Icons.local_shipping_outlined,
                              title: 'Driver',
                              subtitle: 'Deliver loads',
                              color: HciBrand.mint,
                              selected: driverChecked,
                              onTap: () => setState(() {
                                driverChecked = true;
                                userChecked = false;
                                brokerChecked = false;
                              }),
                            ),
                          ),
                        ],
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
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          SizedBox(
                            width: 22,
                            height: 22,
                            child: Checkbox(
                              value: rememberMe,
                              activeColor: p.primaryAction,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(5),
                              ),
                              onChanged: (v) =>
                                  setState(() => rememberMe = v ?? false),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Remember me',
                            style: AppTextStyles.body(
                              size: 13,
                              weight: FontWeight.w500,
                              color: p.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ],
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
                                    role: userChecked
                                        ? 'User'
                                        : brokerChecked
                                            ? 'Broker'
                                            : driverChecked
                                                ? 'Driver'
                                                : '',
                                  );
                            },
                    );
                  },
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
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
