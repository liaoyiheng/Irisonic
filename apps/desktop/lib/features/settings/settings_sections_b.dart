import 'package:material_ui/material_ui.dart';

import '../../core/glass/liquid_buttons.dart';
import '../../core/theme/irisonic_assets.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_typography.dart';
import 'desktop_shortcuts.dart';
import 'settings_model.dart';
import 'settings_script_import_dialog.dart';
import 'settings_sections_a.dart';

/// Tab 5: Custom LX user API script management and QuickJS sandbox status.
class SourcesScriptsSettingsSection extends StatelessWidget {
  const SourcesScriptsSettingsSection({super.key, required this.controller, required this.callbacks});

  final SettingsController controller;
  final SettingsActionCallbacks callbacks;

  @override
  Widget build(BuildContext context) {
    final c = LiquidColors.of(context);
    final s = controller.settings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildSandboxBanner(c),
        const SizedBox(height: 14),
        Row(
          children: <Widget>[
            Expanded(child: Text('已安装自定义音源脚本 (${s.scripts.length})', style: LiquidTypography.caption.copyWith(color: c.labelSecondary))),
            const SizedBox(width: 8),
            SettingsSecondaryButton(
              label: '在线导入',
              icon: Icons.cloud_download_outlined,
              onPressed: switch (callbacks.onImportOnlineScript) {
                final onImport? => () => showDialog<void>(
                  context: context,
                  barrierDismissible: false,
                  builder: (_) => SettingsScriptImportDialog(onImport: onImport),
                ),
                null => null,
              },
            ),
            const SizedBox(width: 8),
            LiquidCapsuleButton(
              key: const ValueKey<String>('settings_import_script_button'),
              filledAccent: true,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              onPressed: callbacks.onImportScript,
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[Icon(Icons.add_rounded, size: 15), SizedBox(width: 4), Text('导入脚本 (.js)')],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SettingsGroupCard(
          children: s.scripts.isEmpty
              ? <Widget>[_buildEmptyState(c)]
              : <Widget>[for (final script in s.scripts) _buildScriptRow(script, s, c)],
        ),
      ],
    );
  }

  Widget _buildSandboxBanner(LiquidColors c) {
    const ok = Color(0xFF30D158);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: ok.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: ok.withValues(alpha: 0.35), width: 0.75),
      ),
      child: Row(
        children: <Widget>[
          const Icon(Icons.verified_user_outlined, size: 18, color: ok),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('QuickJS-NG 0.11.0 沙箱隔离已就绪', style: LiquidTypography.bodyMedium.copyWith(color: c.labelPrimary)),
                Text('禁用 std/os · 64 MiB 堆上限 · 独立无 Cookie 网络池', style: LiquidTypography.micro.copyWith(color: c.labelSecondary)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(LiquidColors c) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
    child: Column(
      children: <Widget>[
        Icon(Icons.extension_off_outlined, size: 28, color: c.labelTertiary),
        const SizedBox(height: 8),
        Text('尚未导入自定义音源脚本', style: LiquidTypography.bodyMedium.copyWith(color: c.labelSecondary)),
        const SizedBox(height: 4),
        Text('点击上方「导入脚本 (.js)」加载兼容 LX User API v2 的音源脚本', style: LiquidTypography.caption.copyWith(color: c.labelTertiary)),
      ],
    ),
  );

  Widget _buildScriptRow(InstalledScriptSummary script, DesktopSettings settings, LiquidColors c) {
    final selected = script.id == settings.activeScriptId;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        key: ValueKey<String>('settings_script_item_${script.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          controller.setActiveScriptId(script.id);
          callbacks.onSelectScript?.call(script.id);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: <Widget>[
              Container(
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: selected ? c.accent : c.labelTertiary, width: selected ? 4.5 : 1.5),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(script.name, style: LiquidTypography.bodyMedium.copyWith(color: c.labelPrimary)),
                    Text('v${script.version} · ${script.author}', style: LiquidTypography.caption.copyWith(color: c.labelSecondary)),
                  ],
                ),
              ),
              LiquidIconButton(
                key: ValueKey<String>('settings_delete_script_${script.id}'),
                icon: Icons.delete_outline_rounded,
                tooltip: '删除脚本',
                size: 28,
                iconSize: 16,
                onPressed: () {
                  if (callbacks.onDeleteScript != null) {
                    callbacks.onDeleteScript!(script.id);
                  } else {
                    controller.removeScript(script.id);
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tab 6: Download/cache directories, `.lxmc`/JSON backup, and LX Sync v4.
class DownloadsCacheSettingsSection extends StatelessWidget {
  const DownloadsCacheSettingsSection({super.key, required this.controller, required this.callbacks});

  final SettingsController controller;
  final SettingsActionCallbacks callbacks;

  Widget _actionRow(String title, String sub, String key, String label, IconData icon, VoidCallback? onTap, {bool destructive = false}) =>
      SettingsLabeledRow(
        title: title,
        subtitle: sub,
        trailing: SettingsSecondaryButton(
          key: ValueKey<String>(key),
          label: label,
          icon: icon,
          destructive: destructive,
          onPressed: onTap,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = controller.settings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SettingsGroupCard(
          title: '存储路径与缓存',
          children: <Widget>[
            _actionRow('下载目录', s.downloadDir, 'settings_pick_download_dir_button', '更改目录', Icons.folder_open_rounded, callbacks.onPickDownloadDir),
            _actionRow('缓存目录', s.cacheDir, 'settings_pick_cache_dir_button', '更改目录', Icons.folder_open_rounded, callbacks.onPickCacheDir),
            _actionRow(
              '当前音频与封面缓存',
              '已占用 ${formatByteSize(s.cacheSizeBytes)}',
              'settings_clear_cache_button',
              '清理缓存',
              Icons.cleaning_services_outlined,
              callbacks.onClearCache,
              destructive: true,
            ),
          ],
        ),
        const SizedBox(height: 16),
        SettingsGroupCard(
          title: '歌单与数据备份 (.lxmc / JSON)',
          children: <Widget>[
            SettingsLabeledRow(
              title: '备份与恢复',
              subtitle: '支持导入/导出 LX Music 兼容 .lxmc 压缩包与 JSON 备份',
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  SettingsSecondaryButton(
                    key: const ValueKey<String>('settings_import_backup_button'),
                    label: '导入备份',
                    icon: Icons.file_download_outlined,
                    onPressed: callbacks.onImportBackup,
                  ),
                  const SizedBox(width: 8),
                  SettingsSecondaryButton(
                    key: const ValueKey<String>('settings_export_backup_button'),
                    label: '导出备份',
                    icon: Icons.file_upload_outlined,
                    onPressed: callbacks.onExportBackup,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _LxSyncConnectionCard(controller: controller, callbacks: callbacks),
      ],
    );
  }
}

class _LxSyncConnectionCard extends StatefulWidget {
  const _LxSyncConnectionCard({required this.controller, required this.callbacks});

  final SettingsController controller;
  final SettingsActionCallbacks callbacks;

  @override
  State<_LxSyncConnectionCard> createState() => _LxSyncConnectionCardState();
}

class _LxSyncConnectionCardState extends State<_LxSyncConnectionCard> {
  late final TextEditingController _urlController = TextEditingController(text: widget.controller.settings.syncServerUrl);
  final TextEditingController _codeController = TextEditingController();

  @override
  void dispose() {
    _urlController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = LiquidColors.of(context);
    final s = widget.controller.settings;
    final dotColor = s.syncConnected ? const Color(0xFF30D158) : c.labelTertiary;
    return SettingsGroupCard(
      title: 'LX Sync v4 多端同步',
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(width: 8, height: 8, decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle)),
                  const SizedBox(width: 8),
                  Text(s.syncStatusText, style: LiquidTypography.bodyMedium.copyWith(color: c.labelPrimary)),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  Expanded(flex: 3, child: _field('settings_sync_url_field', _urlController, '同步服务地址，如 http://192.168.1.10:9527', c)),
                  const SizedBox(width: 8),
                  Expanded(flex: 2, child: _field('settings_sync_code_field', _codeController, '配对码', c)),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: <Widget>[
                  if (s.syncConnected)
                    SettingsSecondaryButton(
                      key: const ValueKey<String>('settings_sync_disconnect_button'),
                      label: '断开同步',
                      destructive: true,
                      onPressed: widget.callbacks.onDisconnectSync,
                    )
                  else
                    LiquidCapsuleButton(
                      key: const ValueKey<String>('settings_sync_connect_button'),
                      filledAccent: true,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      onPressed: widget.callbacks.onConnectSync != null ? _submitConnect : null,
                      child: const Text('连接同步'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _submitConnect() {
    final url = _urlController.text.trim();
    widget.controller.setSyncState(serverUrl: url);
    widget.callbacks.onConnectSync!(url, _codeController.text.trim());
  }

  Widget _field(String key, TextEditingController ctrl, String hint, LiquidColors c) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: c.separator, width: 0.75),
    );
    return TextField(
      key: ValueKey<String>(key),
      controller: ctrl,
      style: LiquidTypography.subhead.copyWith(color: c.labelPrimary),
      decoration: InputDecoration(
        isDense: true,
        hintText: hint,
        hintStyle: LiquidTypography.caption.copyWith(color: c.labelTertiary),
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        filled: true,
        fillColor: c.labelPrimary.withValues(alpha: 0.04),
        border: border,
        enabledBorder: border,
      ),
    );
  }
}

/// Tab 7: Clean 2-column keycap reference table for all 14 shortcuts (§5.2).
class ShortcutsOverviewSection extends StatelessWidget {
  const ShortcutsOverviewSection({super.key});

  @override
  Widget build(BuildContext context) {
    final c = LiquidColors.of(context);
    return SettingsGroupCard(
      title: '全局与窗口快捷键（输入框聚焦时自动放行 Space / M / Delete）',
      children: <Widget>[
        for (int i = 0; i < kDesktopShortcutEntries.length; i += 2)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(child: _cell(kDesktopShortcutEntries[i], c)),
                const SizedBox(width: 12),
                Expanded(
                  child: i + 1 < kDesktopShortcutEntries.length
                      ? _cell(kDesktopShortcutEntries[i + 1], c)
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _cell(DesktopShortcutEntry entry, LiquidColors c) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[
      Wrap(
        spacing: 4,
        runSpacing: 4,
        children: <Widget>[
          for (final cap in entry.keys)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: c.labelPrimary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: c.separator, width: 0.75),
              ),
              child: Text(cap, style: LiquidTypography.tabular(LiquidTypography.micro).copyWith(color: c.labelPrimary)),
            ),
        ],
      ),
      const SizedBox(height: 4),
      Text(entry.description, style: LiquidTypography.caption.copyWith(color: c.labelSecondary)),
    ],
  );
}

/// Tab 8: Irisonic Desktop branding, engine badges, and open-source credits.
class AboutSettingsSection extends StatelessWidget {
  const AboutSettingsSection({super.key});

  static const List<String> _badges = <String>['Flutter 3.50', 'libmpv WASAPI', 'QuickJS-NG 0.11.0', 'SQLite 3'];
  static const List<(String, String)> _credits = <(String, String)>[
    ('Flutter & Impeller', 'BSD-3-Clause · 桌面端 UI 渲染引擎'),
    ('media_kit / libmpv', 'MIT / LGPL-2.1 · 高保真解码与 WASAPI 输出'),
    ('QuickJS-NG', 'MIT · 隔离式 JS 脚本运行时'),
    ('sqlite3', 'Public Domain · 本地资料库与队列持久化'),
    ('LX Music Ecosystem', 'Apache-2.0 · 共享音源 SDK 与 LX Sync v4 协议'),
  ];

  @override
  Widget build(BuildContext context) {
    final c = LiquidColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SettingsGroupCard(
          children: <Widget>[
            _brandHeader(c),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final b in _badges)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: c.labelPrimary.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: c.separator, width: 0.75),
                      ),
                      child: Text(b, style: LiquidTypography.caption.copyWith(color: c.labelPrimary)),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        SettingsGroupCard(
          title: '开源组件致谢',
          children: <Widget>[
            for (final (name, detail) in _credits)
              SettingsLabeledRow(title: name, subtitle: detail, trailing: const SizedBox.shrink()),
          ],
        ),
      ],
    );
  }

  Widget _brandHeader(LiquidColors c) => Padding(
    padding: const EdgeInsets.all(16),
    child: Row(
      children: <Widget>[
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Image.asset(
            IrisonicAssets.brandIcon(isDark: c.isDark),
            width: 52,
            height: 52,
            errorBuilder: (_, _, _) => Container(
              width: 52,
              height: 52,
              color: c.accent.withValues(alpha: 0.16),
              alignment: Alignment.center,
              child: Icon(Icons.music_note_rounded, color: c.accent, size: 28),
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Text('Irisonic Desktop', style: LiquidTypography.sectionTitle.copyWith(color: c.labelPrimary)),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(color: c.accent.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(999)),
                    child: Text('0.1.0+1', style: LiquidTypography.tabular(LiquidTypography.micro).copyWith(color: c.accent)),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text('macOS 26 Tahoe Liquid Glass 高保真桌面音乐播放器', style: LiquidTypography.caption.copyWith(color: c.labelSecondary)),
            ],
          ),
        ),
      ],
    ),
  );
}
