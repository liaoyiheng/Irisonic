import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/core/sdk/qjs_bindings.dart';
import 'package:path/path.dart' as p;

String? _findBuiltQjsDll() {
  final cwd = Directory.current.path;
  final candidates = <String>[
    p.join(cwd, 'build', 'windows', 'x64', 'runner', 'Debug', 'irisonic_qjs.dll'),
    p.join(cwd, 'build', 'windows', 'x64', 'runner', 'Release', 'irisonic_qjs.dll'),
    p.join(cwd, 'build', 'windows', 'x64', 'runner', 'Profile', 'irisonic_qjs.dll'),
  ];
  for (final path in candidates) {
    if (File(path).existsSync()) return path;
  }
  return null;
}

void main() {
  final dllPath = _findBuiltQjsDll();

  test(
    'QuickJS-NG VM evaluates ES2020, pumps microtasks, bridges host calls, and isolates sandbox',
    () {
      final lib = QjsLibrary.open(libraryPath: dllPath);
      final calls = <String>[];
      final vm = QjsVm(
        library: lib,
        timeoutMs: 250,
        onHostCall: (op, payload) {
          calls.add('$op|$payload');
          return jsonEncode(<String, Object?>{'echo': payload, 'ok': true});
        },
      );
      addTearDown(vm.dispose);

      expect(vm.version, isNotEmpty);

      // Sandbox check: no QuickJS std/os globals exposed.
      expect(vm.eval('typeof std'), 'undefined');
      expect(vm.eval('typeof os'), 'undefined');

      // Microtask queue pumping.
      vm.eval('globalThis.out = ""; Promise.resolve("hi").then(v => { globalThis.out = v + "!"; });');
      expect(vm.pump(maxJobs: 8), isFalse);
      expect(vm.eval('globalThis.out'), 'hi!');

      // Global function call with JSON array arguments + host callback bridge.
      vm.eval('''
        globalThis.addAndEcho = function(a, b, tag) {
          const raw = __ir_host_call("echo", tag + ":" + (a + b));
          return JSON.parse(raw);
        };
      ''');
      final result = vm.callGlobal('addAndEcho', argsJson: '[19, 23, "sum"]');
      final parsed = jsonDecode(result) as Map<String, Object?>;
      expect(parsed['echo'], 'sum:42');
      expect(parsed['ok'], isTrue);
      expect(calls, <String>['echo|sum:42']);
    },
    skip: dllPath == null ? 'Build windows debug/release first to produce irisonic_qjs.dll' : false,
  );

  test(
    'QuickJS-NG VM interrupts infinite loops within configured timeout',
    () {
      final lib = QjsLibrary.open(libraryPath: dllPath);
      final vm = QjsVm(library: lib, timeoutMs: 80);
      addTearDown(vm.dispose);

      expect(
        () => vm.eval('while (true) {}'),
        throwsA(
          isA<QjsException>().having((e) => e.isTimeout, 'isTimeout', isTrue),
        ),
      );
    },
    skip: dllPath == null ? 'Build windows debug/release first to produce irisonic_qjs.dll' : false,
  );
}
