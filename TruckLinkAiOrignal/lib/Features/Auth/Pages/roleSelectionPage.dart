import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';
import 'package:trucklinkai_orignal/Features/Auth/AuthBloc/authCubit.dart';
import 'package:trucklinkai_orignal/Features/Auth/AuthBloc/authState.dart';
import 'package:trucklinkai_orignal/Features/Auth/Pages/brokerAdvantagesPage.dart';
import 'package:trucklinkai_orignal/Features/Auth/Pages/logInPage.dart';
import 'package:trucklinkai_orignal/Features/Auth/Pages/shipperAdvantagesPage.dart';
import 'package:trucklinkai_orignal/Features/Auth/Pages/transporterAdvantagesPage.dart';
import 'package:trucklinkai_orignal/Features/Auth/Widgets/roleListTile.dart';

class RoleSelectionPage extends StatefulWidget {
  const RoleSelectionPage({super.key});

  @override
  State<RoleSelectionPage> createState() => _RoleSelectionPageState();
}

class _RoleSelectionPageState extends State<RoleSelectionPage> {
  String _selectedRole = 'User';

  void _continueWithRole(BuildContext context) {
    final authCubit = context.read<AuthCubit>();
    if (_selectedRole == 'User') {
      authCubit.getRoleName('User');
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const ShipperAdvantagesPage()),
      );
    } else if (_selectedRole == 'Broker') {
      authCubit.getRoleName('Broker');
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const BrokerAdvantagesPage()),
      );
    } else {
      authCubit.getRoleName('Driver');
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const TransporterAdvantagesPage()),
      );
    }
  }

  String get _roleDisplayLabel {
    switch (_selectedRole) {
      case 'Broker':
        return 'Broker';
      case 'Driver':
        return 'Driver';
      default:
        return 'Shipper';
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    return Scaffold(
      appBar: const HciAppBar(title: 'Choose your role', showBack: false),
      body: HciModuleCanvas(
        maxContentWidth: 560,
        child: BlocBuilder<AuthCubit, AuthState>(
          builder: (context, state) {
            final isLoading = state is AuthLoading;
            return Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 22,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'How will you use TruckLink AI?',
                          style: AppTextStyles.display(
                            size: 21,
                            weight: FontWeight.w800,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'You can switch accounts later in Settings.',
                          style: AppTextStyles.body(
                            size: 13,
                            color: p.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 20),
                        RoleListTile(
                          title: 'Shipper',
                          subtitle:
                              'Book freight, compare brokers, and track loads live.',
                          icon: Icons.inventory_2_outlined,
                          color: HciBrand.blue,
                          selected: _selectedRole == 'User',
                          isLoading: isLoading && _selectedRole == 'User',
                          onTap: isLoading
                              ? null
                              : () => setState(() => _selectedRole = 'User'),
                        ),
                        const SizedBox(height: 12),
                        RoleListTile(
                          title: 'Freight Broker',
                          subtitle:
                              'Quote shipments, manage drivers, and dispatch trucks.',
                          icon: Icons.work_outline_rounded,
                          color: HciBrand.indigo,
                          selected: _selectedRole == 'Broker',
                          isLoading: isLoading && _selectedRole == 'Broker',
                          onTap: isLoading
                              ? null
                              : () => setState(() => _selectedRole = 'Broker'),
                        ),
                        const SizedBox(height: 12),
                        RoleListTile(
                          title: 'Driver / Carrier',
                          subtitle:
                              'Receive trip offers, share GPS, and track earnings.',
                          icon: Icons.local_shipping_outlined,
                          color: HciBrand.mint,
                          selected: _selectedRole == 'Driver',
                          isLoading: isLoading && _selectedRole == 'Driver',
                          onTap: isLoading
                              ? null
                              : () => setState(() => _selectedRole = 'Driver'),
                        ),
                      ],
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
                  decoration: BoxDecoration(
                    color: p.surface,
                    border: Border(top: BorderSide(color: p.border)),
                  ),
                  child: SafeArea(
                    top: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        HciPrimaryButton(
                          label: 'Continue as $_roleDisplayLabel',
                          icon: Icons.arrow_forward_rounded,
                          loading: isLoading,
                          onPressed:
                              isLoading ? null : () => _continueWithRole(context),
                        ),
                        const SizedBox(height: 6),
                        TextButton(
                          onPressed: isLoading
                              ? null
                              : () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => const LogInPage(),
                                    ),
                                  ),
                          child: Text(
                            'Already have an account? Sign in',
                            style: AppTextStyles.body(
                              size: 12.5,
                              weight: FontWeight.w700,
                              color: p.accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
