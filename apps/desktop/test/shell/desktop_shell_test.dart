import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/app/bootstrap.dart';
import 'package:irisonic_desktop/app/primary_app.dart';
import 'package:irisonic_desktop/core/window/window_roles.dart';
import 'package:irisonic_desktop/features/shell/docked_side_panel.dart';
import 'package:irisonic_desktop/features/shell/floating_playback_bar.dart';

void main() {
  Future<AppBootstrap> pumpPrimaryShell(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final bootstrap = await AppBootstrap.start(WindowRole.primary);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await bootstrap.dispose();
    });

    await tester.pumpWidget(PrimaryApp(bootstrap: bootstrap));
    await tester.pumpAndSettle();
    return bootstrap;
  }

  testWidgets('renders sidebar items and floating playback bar', (
    tester,
  ) async {
    await pumpPrimaryShell(tester);

    expect(find.text('主页'), findsAtLeastNWidgets(1));
    expect(find.text('新发现'), findsOneWidget);
    expect(find.text('搜索'), findsOneWidget);
    expect(find.text('我喜欢的音乐'), findsOneWidget);
    expect(find.byType(FloatingPlaybackBar), findsOneWidget);
  });

  testWidgets('clicking sidebar item navigates and enables back button', (
    tester,
  ) async {
    await pumpPrimaryShell(tester);

    await tester.tap(find.text('新发现'));
    await tester.pumpAndSettle();

    expect(find.text('精选歌单与实时排行榜'), findsOneWidget);

    await tester.tap(find.byTooltip('后退'));
    await tester.pumpAndSettle();

    expect(find.text('欢迎回到 Irisonic 桌面工作台'), findsOneWidget);
  });

  testWidgets('toggling docked lyrics and queue drawer opens and closes panel', (
    tester,
  ) async {
    await pumpPrimaryShell(tester);

    expect(find.byType(DockedSidePanel), findsNothing);

    await tester.tap(find.byTooltip('歌词面板'));
    await tester.pumpAndSettle();
    expect(find.byType(DockedSidePanel), findsOneWidget);

    await tester.tap(find.byTooltip('播放队列'));
    await tester.pumpAndSettle();
    expect(find.byType(DockedSidePanel), findsOneWidget);
    expect(find.text('播放队列为空'), findsOneWidget);

    await tester.tap(find.byTooltip('播放队列'));
    await tester.pumpAndSettle();
    expect(find.byType(DockedSidePanel), findsNothing);
  });

  testWidgets('clicking play/pause dispatches command and updates snapshot', (
    tester,
  ) async {
    final bootstrap = await pumpPrimaryShell(tester);
    final playback = bootstrap.primaryPorts!.playback;

    expect(playback.snapshot.value.isPlaying, isFalse);
    expect(playback.snapshot.value.revision, 0);

    await tester.tap(find.byTooltip('播放'));
    await tester.pumpAndSettle();

    expect(playback.snapshot.value.isPlaying, isTrue);
    expect(playback.snapshot.value.revision, 1);
    expect(find.byTooltip('暂停'), findsOneWidget);
  });
}
