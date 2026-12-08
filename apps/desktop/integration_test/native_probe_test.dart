import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:irisonic_desktop/core/native/native_probe.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('NativeProbe verifies QuickJS-NG, libmpv/WASAPI/DSP, SQLite, and SMTC', (
    tester,
  ) async {
    final report = await NativeProbe.run();
    debugPrint('NATIVE_PROBE_REPORT=${jsonEncode(report.toJson())}');

    expect(report.quickJsVersion, isNotEmpty);
    expect(report.quickJsSandboxOk, isTrue);
    expect(report.quickJsTimeoutOk, isTrue);
    expect(report.mpvVersion, isNotEmpty);
    expect(
      report.supportedCodecs,
      containsAll(const <String>['flac', 'alac', 'mp3', 'aac']),
    );
    expect(report.eqFilterGraphOk, isTrue);
    expect(report.crossfeedFilterOk, isTrue);
    expect(report.sqliteVersion, isNotEmpty);
    expect(report.sqliteRoundTripOk, isTrue);
    expect(report.smtcInitializedOk, isTrue);
  });
}
