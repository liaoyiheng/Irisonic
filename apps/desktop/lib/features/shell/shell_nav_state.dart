import 'package:material_ui/material_ui.dart';

import '../common/content_route.dart';

/// Top-level navigation destinations in the desktop shell sidebar.
enum ShellDestination {
  search('搜索', Icons.search_rounded, '跨音源曲库检索与热搜'),
  home('主页', Icons.home_rounded, '欢迎回到 Irisonic 桌面工作台'),
  discover('新发现', Icons.explore_rounded, '精选歌单与实时排行榜'),
  pins('置顶', Icons.push_pin_rounded, '快速直达常用歌单与榜单'),
  recentlyAdded('最近添加', Icons.schedule_rounded, '最近收藏与导入的音轨'),
  artists('艺人', Icons.person_rounded, '按艺人聚合浏览资料库'),
  albums('专辑', Icons.album_rounded, '按专辑封面与唱片整理'),
  songs('歌曲', Icons.music_note_rounded, '完整曲库与快捷播放'),
  downloaded('已下载', Icons.download_done_rounded, '本地离线缓存与无损文件'),
  allPlaylists('全部歌单', Icons.queue_music_rounded, '自建与订阅歌单总览'),
  favorites('我喜欢的音乐', Icons.favorite_rounded, '红心标记的精选曲目');

  const ShellDestination(this.label, this.icon, this.subtitle);

  final String label;
  final IconData icon;
  final String subtitle;
}

/// Active tab inside the right-hand docked drawer.
enum DockedPanelTab { lyrics, queue }

/// Navigation history, sidebar visibility, drawer, and overlay state for [DesktopShell].
class ShellNavState extends ChangeNotifier {
  final List<ContentRoute> _history = <ContentRoute>[
    const DestinationRoute(ShellDestination.home),
  ];
  int _historyIndex = 0;
  bool _sidebarOpen = true;
  DockedPanelTab? _dockedTab;
  bool _immersivePlayerOpen = false;
  bool _audioFxOpen = false;

  /// Active route (either a top-level destination or a detail page).
  ContentRoute get currentRoute => _history[_historyIndex];

  /// Active or nearest-ancestor sidebar destination for sidebar highlight.
  ShellDestination get current {
    for (var i = _historyIndex; i >= 0; i--) {
      final entry = _history[i];
      if (entry is DestinationRoute) return entry.destination;
    }
    return ShellDestination.home;
  }

  /// Human-readable title shown in the center of the titlebar.
  String get titleLabel => switch (currentRoute) {
    DestinationRoute(:final destination) => destination.label,
    PlaylistDetailRoute(:final name) => name,
    AlbumDetailRoute(:final seed) => seed.name,
    ArtistDetailRoute(:final seed) => seed.name,
    LeaderboardDetailRoute(:final board) => board.name,
  };

  bool get canGoBack => _historyIndex > 0;
  bool get canGoForward => _historyIndex < _history.length - 1;
  bool get sidebarOpen => _sidebarOpen;
  DockedPanelTab? get dockedTab => _dockedTab;
  bool get immersivePlayerOpen => _immersivePlayerOpen;
  bool get audioFxOpen => _audioFxOpen;

  /// Navigates to a top-level sidebar [destination], pruning any forward history.
  void go(ShellDestination destination) =>
      pushRoute(DestinationRoute(destination));

  /// Pushes any [ContentRoute] onto navigation history, pruning forward entries.
  void pushRoute(ContentRoute route) {
    if (route == currentRoute) return;
    if (_historyIndex < _history.length - 1) {
      _history.removeRange(_historyIndex + 1, _history.length);
    }
    _history.add(route);
    _historyIndex = _history.length - 1;
    notifyListeners();
  }

  /// Steps backward in navigation history if available.
  void goBack() {
    if (!canGoBack) return;
    _historyIndex--;
    notifyListeners();
  }

  /// Steps forward in navigation history if available.
  void goForward() {
    if (!canGoForward) return;
    _historyIndex++;
    notifyListeners();
  }

  /// Toggles visibility of the left Liquid Glass sidebar.
  void toggleSidebar() {
    _sidebarOpen = !_sidebarOpen;
    notifyListeners();
  }

  /// Toggles [tab] in the docked drawer, or closes it if already active.
  void toggleDockedPanel(DockedPanelTab tab) {
    _dockedTab = (_dockedTab == tab) ? null : tab;
    notifyListeners();
  }

  /// Switches the docked drawer to [tab] without closing if already open.
  void selectDockedTab(DockedPanelTab tab) {
    if (_dockedTab == tab) return;
    _dockedTab = tab;
    notifyListeners();
  }

  /// Closes the docked right drawer if open.
  void closeDockedPanel() {
    if (_dockedTab == null) return;
    _dockedTab = null;
    notifyListeners();
  }

  /// Updates whether the immersive full-window player overlay is presented.
  void setImmersivePlayerOpen(bool open) {
    if (_immersivePlayerOpen == open) return;
    _immersivePlayerOpen = open;
    notifyListeners();
  }

  /// Toggles the floating EQ & audio effects panel.
  void toggleAudioFx() {
    _audioFxOpen = !_audioFxOpen;
    notifyListeners();
  }

  /// Closes the floating EQ & audio effects panel if open.
  void closeAudioFx() {
    if (!_audioFxOpen) return;
    _audioFxOpen = false;
    notifyListeners();
  }
}
