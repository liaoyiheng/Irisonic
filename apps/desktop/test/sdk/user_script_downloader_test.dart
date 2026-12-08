import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/app/desktop_settings_bridge.dart';
import 'package:irisonic_desktop/app/desktop_sync_adapters.dart';
import 'package:irisonic_desktop/core/sdk/desktop_sdk_wiring.dart';
import 'package:irisonic_desktop/core/sdk/qjs_bindings.dart';
import 'package:irisonic_desktop/core/sdk/user_script_downloader.dart';
import 'package:irisonic_desktop/core/storage/app_database.dart';
import 'package:irisonic_desktop/core/storage/library_repository.dart';
import 'package:irisonic_desktop/features/library/library_controller.dart';
import 'package:irisonic_desktop/features/settings/settings_model.dart';
import 'package:irisonic_desktop/features/settings/settings_sections_b.dart';
import 'package:material_ui/material_ui.dart';

const _script = 'const sourceName = "测试音源";';

void main() {
  group('online script download', () {
    late HttpOverrides? previousOverrides;
    setUp(() {
      previousOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
    });
    tearDown(() => HttpOverrides.global = previousOverrides);

    test(
      'follows redirects with a desktop User-Agent and keeps the URL name',
      () async {
        String? userAgent;
        final base = await _serve((request) async {
          if (request.uri.path == '/source.js') {
            await request.response.redirect(Uri.parse('/redirected'));
            return;
          }
          userAgent = request.headers.value(HttpHeaders.userAgentHeader);
          request.response.add(utf8.encode(_script));
          await request.response.close();
        });

        final download = await downloadUserScript('$base/source.js?rev=2');

        expect(userAgent, contains('Windows NT'));
        expect(download, (raw: _script, fallbackName: 'source.js'));
      },
    );

    test(
      'decodes malformed UTF-8 and uses a default name at the root',
      () async {
        final base = await _serve((request) async {
          request.response.add(<int>[...utf8.encode(_script), 0xff]);
          await request.response.close();
        });

        expect(await downloadUserScript('$base/'), (
          raw: '$_script�',
          fallbackName: '在线自定义源',
        ));
      },
    );

    test('rejects an unsupported scheme or missing host', () async {
      for (final url in <String>[
        '',
        'ftp://127.0.0.1/source.js',
        'https:///source.js',
      ]) {
        await expectLater(downloadUserScript(url), throwsFormatException);
      }
    });

    test('rejects an HTTP error even if it has a script body', () async {
      final base = await _serve((request) async {
        request.response.statusCode = HttpStatus.notFound;
        request.response.add(utf8.encode(_script));
        await request.response.close();
      });

      await expectLater(
        downloadUserScript('$base/source.js'),
        _scriptError('HTTP 404'),
      );
    });

    test(
      'rejects scripts whose trimmed content is shorter than 20 characters',
      () async {
        final base = await _serve((request) async {
          request.response.write(
            '                     short                      ',
          );
          await request.response.close();
        });

        await expectLater(
          downloadUserScript('$base/source.js'),
          _scriptError('脚本内容过短或无效'),
        );
      },
    );

    test(
      'rejects streamed bodies larger than 5 MiB without Content-Length',
      () async {
        final base = await _serve((request) async {
          final chunk = Uint8List(1024 * 1024);
          for (var i = 0; i < 5; i++) {
            request.response.add(chunk);
            await request.response.flush();
          }
          request.response.add(const <int>[0]);
          await request.response.close();
        });

        await expectLater(
          downloadUserScript('$base/source.js'),
          _scriptError('脚本过大'),
        );
      },
    );
    final qjsPath = <String>[
      for (final configuration in ['Debug', 'Release', 'Profile'])
        File('build/windows/x64/runner/$configuration/irisonic_qjs.dll')
            .absolute
            .path,
    ].where((path) => File(path).existsSync()).firstOrNull;
    test(
      'an activation failure preserves the previously imported active script',
      () async {
        final db = AppDatabase.open(':memory:');
        addTearDown(db.dispose);
        final repo = LibraryRepository(db);
        final controller = SettingsController();
        addTearDown(controller.dispose);
        final library = LibraryController();
        addTearDown(library.dispose);
        final runtime = DesktopSdkRuntime(
          qjsLibrary: QjsLibrary.open(libraryPath: qjsPath),
          userPreloadSource: File('assets/sdk/user-api-preload.js')
              .readAsStringSync(),
        );
        addTearDown(runtime.dispose);
        final callbacks = DesktopSettingsBridge.buildCallbacks(
          repo: repo,
          sdkRuntime: runtime,
          syncLibrary: SqliteSyncLibraryAdapter(db, repo),
          syncClient: null,
          settingsController: controller,
          libraryController: library,
          cacheDir: Directory.systemTemp,
        );
        final base = await _serve((request) async {
          request.response.write(
            request.uri.path == '/working.js'
                ? "lx.send(lx.EVENT_NAMES.inited, { sources: {} });"
                : "throw new Error('fixture script refused to start');",
          );
          await request.response.close();
        });

        final importScript = callbacks.onImportOnlineScript!;
        await importScript('$base/working.js?revision=2');
        final saved = repo.listUserScripts().single;
        expect(saved.metadata['name'], 'working.js');
        expect(controller.settings.scripts.single.enabled, isTrue);
        expect(repo.activeScriptId, saved.id);
        expect(runtime.userApi.status.value.initialized, isTrue);

        await expectLater(
          importScript('$base/broken.js'),
          _scriptError('fixture script refused to start'),
        );

        expect(repo.listUserScripts().single.id, saved.id);
        expect(repo.activeScriptId, saved.id);
        expect(controller.settings.activeScriptId, saved.id);
        expect(runtime.userApi.status.value.activeScriptId, saved.id);
        expect(runtime.userApi.status.value.initialized, isTrue);
      },
      skip: qjsPath == null
          ? 'Build Windows first to produce irisonic_qjs.dll'
          : false,
    );
  });

  testWidgets(
    'shows import progress, keeps errors inline, and closes after retry',
    (tester) async {
      final controller = SettingsController();
      addTearDown(controller.dispose);
      final firstAttempt = Completer<void>();
      final submittedUrls = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SourcesScriptsSettingsSection(
              controller: controller,
              callbacks: SettingsActionCallbacks(
                onImportOnlineScript: (url) {
                  submittedUrls.add(url);
                  if (submittedUrls.length == 1) return firstAttempt.future;
                  return Future<void>.value();
                },
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('在线导入'));
      await tester.pumpAndSettle();
      final field = find.byType(TextField);
      const url = 'https://example.test/source.js';
      await tester.enterText(field, url);
      final submit = find.text('导入');
      await tester.tap(submit);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(submittedUrls, <String>[url]);

      firstAttempt.completeError(const FormatException('脚本初始化失败'));
      await tester.pumpAndSettle();
      expect(find.text('脚本初始化失败'), findsOneWidget);
      expect(field, findsOneWidget);

      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(field, findsNothing);
      expect(submittedUrls, <String>[url, url]);
    },
  );
}

Future<String> _serve(Future<void> Function(HttpRequest) handler) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  server.listen(handler);
  return 'http://${server.address.address}:${server.port}';
}

Matcher _scriptError(String message) => throwsA(
  isA<FormatException>().having((e) => e.message, 'message', contains(message)),
);
