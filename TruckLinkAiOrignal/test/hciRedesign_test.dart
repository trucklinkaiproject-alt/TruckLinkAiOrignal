import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trucklinkai_orignal/Core/Theme/appTheme.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';
import 'package:trucklinkai_orignal/Features/Auth/AuthBloc/authCubit.dart';
import 'package:trucklinkai_orignal/Features/Auth/AuthBloc/authState.dart';
import 'package:trucklinkai_orignal/Features/Auth/Pages/logInPage.dart';
import 'package:trucklinkai_orignal/Features/Auth/Pages/signUpPage.dart';

class _StubAuthCubit extends Cubit<AuthState> implements AuthCubit {
  _StubAuthCubit() : super(AuthInitial());

  @override
  String selectedRole = 'User';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('HCI Redesign Design Tokens & Theme Isolation', () {
    test('Distinct dark surface hierarchy across Shipper, Broker, Driver', () {
      final palettes = [
        HciModulePalette.shipperDark(),
        HciModulePalette.brokerDark(),
        HciModulePalette.driverDark(),
      ];

      for (final p in palettes) {
        expect(p.isDark, isTrue);
        expect(p.canvasBase, isNot(equals(p.surface)));
        expect(p.surface, isNot(equals(p.nestedSurface)));
        expect(p.surface, isNot(equals(p.inputSurface)));
        expect(p.textPrimary, isNot(equals(p.surface)));
        expect(p.textSecondary, isNot(equals(p.surface)));
      }
    });

    test('Module palettes preserve separate primary brand identities', () {
      final auth = HciModulePalette.auth();
      final shipperLight = HciModulePalette.shipperLight();
      final brokerLight = HciModulePalette.brokerLight();
      final driverLight = HciModulePalette.driverLight();

      expect(auth.isDark, isFalse);
      expect(shipperLight.module, TruckLinkModule.shipper);
      expect(brokerLight.module, TruckLinkModule.broker);
      expect(driverLight.module, TruckLinkModule.driver);

      expect(shipperLight.accent, isNot(equals(brokerLight.accent)));
      expect(brokerLight.accent, isNot(equals(driverLight.accent)));
    });

    testWidgets(
      'AppTheme isolates Shipper, Broker, Driver light & dark extensions',
      (tester) async {
        late HciModulePalette shipperCaptured;
        late HciModulePalette brokerCaptured;
        late HciModulePalette driverCaptured;
        late HciModulePalette authCaptured;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.authTheme,
            home: Builder(
              builder: (authCtx) {
                authCaptured = HciModulePalette.of(authCtx);
                return Column(
                  children: [
                    Theme(
                      data: AppTheme.shipperDarkTheme,
                      child: Builder(
                        builder: (ctx) {
                          shipperCaptured = HciModulePalette.of(ctx);
                          return const SizedBox.shrink();
                        },
                      ),
                    ),
                    Theme(
                      data: AppTheme.brokerLightTheme,
                      child: Builder(
                        builder: (ctx) {
                          brokerCaptured = HciModulePalette.of(ctx);
                          return const SizedBox.shrink();
                        },
                      ),
                    ),
                    Theme(
                      data: AppTheme.driverDarkTheme,
                      child: Builder(
                        builder: (ctx) {
                          driverCaptured = HciModulePalette.of(ctx);
                          return const SizedBox.shrink();
                        },
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );

        expect(authCaptured.module, TruckLinkModule.auth);
        expect(authCaptured.isDark, isFalse);
        expect(shipperCaptured.module, TruckLinkModule.shipper);
        expect(shipperCaptured.isDark, isTrue);
        expect(brokerCaptured.module, TruckLinkModule.broker);
        expect(brokerCaptured.isDark, isFalse);
        expect(driverCaptured.module, TruckLinkModule.driver);
        expect(driverCaptured.isDark, isTrue);
      },
    );
  });

  group('HCI Core Components Responsive Smoke Tests', () {
    final viewports = <String, Size>{
      'mobile': const Size(360, 780),
      'tablet': const Size(768, 1024),
      'desktop': const Size(1280, 800),
    };

    final themes = <String, ThemeData>{
      'shipperLight': AppTheme.shipperLightTheme,
      'shipperDark': AppTheme.shipperDarkTheme,
      'brokerLight': AppTheme.brokerLightTheme,
      'brokerDark': AppTheme.brokerDarkTheme,
      'driverLight': AppTheme.driverLightTheme,
      'driverDark': AppTheme.driverDarkTheme,
    };

    for (final vp in viewports.entries) {
      for (final themeEntry in themes.entries) {
        testWidgets(
          'renders HCI shell cleanly at ${vp.key} (${themeEntry.key})',
          (tester) async {
            tester.view.physicalSize = vp.value;
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);

            await tester.pumpWidget(
              MaterialApp(
                theme: themeEntry.value,
                home: Scaffold(
                  appBar: const HciAppBar(
                    title: 'TruckLink AI',
                    subtitle: 'Freight Dispatch Hub',
                  ),
                  body: HciModuleCanvas(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: HciResponsiveContainer(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: const [
                            HciHeroCard(
                              child: Text(
                                'Active Dispatch',
                                style: TextStyle(color: Colors.white),
                              ),
                            ),
                            SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: HciKpiTile(
                                    tone: HciKpiTone.blue,
                                    label: 'Orders',
                                    value: '14',
                                    icon: Icons.inventory_2_outlined,
                                  ),
                                ),
                                SizedBox(width: 8),
                                Expanded(
                                  child: HciKpiTile(
                                    tone: HciKpiTone.mint,
                                    label: 'Completed',
                                    value: '9',
                                    icon: Icons.verified_outlined,
                                  ),
                                ),
                              ],
                            ),
                            SizedBox(height: 12),
                            HciCard(
                              child: HciNestedCard(
                                child: Text('Route Summary'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  bottomNavigationBar: HciBottomNavBar(
                    currentIndex: 0,
                    onTap: (_) {},
                    items: const [
                      HciNavItem(
                        icon: Icons.home_outlined,
                        activeIcon: Icons.home_rounded,
                        label: 'Home',
                      ),
                      HciNavItem(
                        icon: Icons.list_alt_outlined,
                        activeIcon: Icons.list_alt_rounded,
                        label: 'Orders',
                        badgeCount: 2,
                      ),
                      HciNavItem(
                        icon: Icons.person_outline,
                        activeIcon: Icons.person_rounded,
                        label: 'Profile',
                      ),
                    ],
                  ),
                ),
              ),
            );

            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          },
        );
      }
    }

    testWidgets(
      'LogInPage & SignUpPage render cleanly without overflow on narrow screens and large text scale',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final authCubit = _StubAuthCubit();

        for (final page in <Widget>[const LogInPage(), const SignUpPage()]) {
          await tester.pumpWidget(
            BlocProvider<AuthCubit>.value(
              value: authCubit,
              child: MaterialApp(
                theme: AppTheme.authTheme,
                home: MediaQuery(
                  data: const MediaQueryData(
                    size: Size(360, 780),
                    textScaler: TextScaler.linear(1.3),
                  ),
                  child: page,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}
