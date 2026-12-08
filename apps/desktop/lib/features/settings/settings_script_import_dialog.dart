import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/glass/liquid_buttons.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_typography.dart';

class SettingsScriptImportDialog extends StatefulWidget {
  const SettingsScriptImportDialog({super.key, required this.onImport});

  final Future<void> Function(String url) onImport;

  @override
  State<SettingsScriptImportDialog> createState() =>
      _SettingsScriptImportDialogState();
}

class _SettingsScriptImportDialogState
    extends State<SettingsScriptImportDialog> {
  final _url = TextEditingController();
  bool _importing = false;
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_importing) return;
    setState(() {
      _importing = true;
      _error = null;
    });
    try {
      await widget.onImport(_url.text.trim());
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _importing = false;
        _error = switch (error) {
          FormatException(:final message) => message,
          TimeoutException() => '下载超时，请重试',
          _ => '导入失败：$error',
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    return PopScope(
      canPop: !_importing,
      child: AlertDialog(
        backgroundColor: colors.elevatedSurface,
        scrollable: true,
        title: Text(
          '在线导入音源脚本',
          style: LiquidTypography.sectionTitle.copyWith(
            color: colors.labelPrimary,
          ),
        ),
        content: SizedBox(
          width: 360,
          child: TextField(
            controller: _url,
            autofocus: true,
            enabled: !_importing,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.done,
            style: LiquidTypography.body.copyWith(color: colors.labelPrimary),
            decoration: InputDecoration(
              labelText: '脚本链接',
              hintText: 'https://…/source.js',
              errorText: _error,
              errorMaxLines: 3,
            ),
            onSubmitted: (_) => _submit(),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: _importing ? null : () => Navigator.of(context).pop(),
            child: Text('取消', style: TextStyle(color: colors.labelSecondary)),
          ),
          LiquidCapsuleButton(
            filledAccent: true,
            onPressed: _importing ? null : _submit,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (_importing) ...const <Widget>[
                  SizedBox.square(
                    dimension: 13,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  ),
                  SizedBox(width: 6),
                ],
                const Text('导入'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
