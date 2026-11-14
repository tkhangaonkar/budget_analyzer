// Layout of the two changed screens of the SBI SMS flag: the More switch and the "missing payment" banner.
// Phone sizes, both themes, text x1.5, the real Roboto font. Renders are written when SMS_SHOTS=/abs/dir is set:
// `SMS_SHOTS=/abs/dir flutter test --update-goldens test/sms_screens_test.dart`.
import 'dart:io';

import 'package:budget_analyzer/data/app_state.dart';
import 'package:budget_analyzer/data/sms_host.dart';
import 'package:budget_analyzer/logic/missing_money.dart';
import 'package:budget_analyzer/ui/data_banners.dart';
import 'package:budget_analyzer/ui/sms_section.dart';
import 'package:budget_analyzer/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

final _shotsDir = Platform.environment['SMS_SHOTS'];

Future<void> _loadFonts() async {
  final dir =
      '${Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter-sdk/flutter'}/bin/cache/artifacts/material_fonts';
  final roboto = FontLoader('Roboto');
  for (final f in ['Roboto-Light.ttf', 'Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf']) {
    roboto.addFont(Future.value(ByteData.sublistView(File('$dir/$f').readAsBytesSync())));
  }
  await roboto.load();
  final icons = FontLoader('MaterialIcons');
  icons.addFont(Future.value(ByteData.sublistView(File('$dir/MaterialIcons-Regular.otf').readAsBytesSync())));
  await icons.load();
}

class _Host implements SmsHost {
  final SmsStatus s;
  _Host(this.s);
  @override
  Future<SmsStatus?> status() async => s;
  @override
  Future<void> setEnabled(bool value) async {}
  @override
  Future<void> openAppSettings() async {}
  @override
  Future<List<RawSms>> drain() async => [];
  @override
  Future<void> notifyFlag({required String flagKey, required String title, required String text}) async {}
  @override
  Future<void> cancelFlag(String flagKey) async {}
  @override
  Future<String?> takeFlagRequest() async => null;
  @override
  set onArrived(void Function()? f) {}
  @override
  set onFlagTapped(void Function()? f) {}
}

SmsRecord _rec({required bool equalsSms}) => SmsRecord(
  key: equalsSms ? 'k1' : 'k2',
  at: DateTime(2026, 11, 13, 14),
  isDebit: true,
  amount: equalsSms ? 1250 : 100,
  balance: 123456.78,
  account: 'SBI ••1234',
  flag: SmsFlag(gap: equalsSms ? -1250 : -3400.5, equalsSmsAmount: equalsSms),
);

void main() {
  tearDown(() => smsHost = ChannelSmsHost());
  testWidgets('needs-permission state explains Allow restricted settings; tile says no alert while closed', (
    tester,
  ) async {
    smsHost = _Host(const SmsStatus(enabled: true, permissionGranted: false, postAllowed: true));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: const Scaffold(
          body: SingleChildScrollView(child: SmsSection(gap: SizedBox(height: 8))),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Allow restricted settings'), findsWidgets);
    expect(find.textContaining('three-dot menu'), findsWidgets);
    expect(find.textContaining('No alert is shown while the app is closed'), findsOneWidget);
  });
  for (final dark in [true, false]) {
    for (final size in const [Size(360, 640), Size(412, 915)]) {
      testWidgets('fits ${size.width.toInt()}x${size.height.toInt()} text x1.5 dark=$dark', (tester) async {
        await tester.runAsync(_loadFonts);
        smsHost = _Host(const SmsStatus(enabled: true, permissionGranted: false, postAllowed: true));
        final s = AppState()
          ..smsLog.addAll([_rec(equalsSms: true), _rec(equalsSms: false)])
          ..txns.clear();
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        const gap = SizedBox(height: AppTokens.s3);
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: s,
            child: MediaQuery(
              data: MediaQueryData(size: size, textScaler: const TextScaler.linear(1.5)),
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: buildTheme(dark ? Brightness.dark : Brightness.light),
                home: Scaffold(
                  body: RepaintBoundary(
                    key: const ValueKey('shot'),
                    child: GlowBackground(
                      child: ListView(
                        padding: const EdgeInsets.all(AppTokens.s4),
                        children: [
                          ...dataBanners(s, gap: gap),
                          const SmsSection(gap: gap),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.textContaining('Possible missing payment of Rs 1,250'), findsOneWidget);
        expect(find.text('Possible missing payment of Rs 3,400.50'), findsOneWidget);
        final dir = _shotsDir;
        if (dir != null) {
          final name = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
          await expectLater(find.byKey(const ValueKey('shot')), matchesGoldenFile(Uri.file('$dir/sms_$name.png')));
        }
      });
    }
  }
}
