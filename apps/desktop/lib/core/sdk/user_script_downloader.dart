import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

const _connectionTimeout = Duration(seconds: 10);
const _downloadTimeout = Duration(seconds: 20);
const _maxScriptBytes = 5 * 1024 * 1024;
const _minScriptLength = 20;
const _desktopUserAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';

/// Downloads an LX user script without executing it.
Future<({String raw, String fallbackName})> downloadUserScript(
  String url,
) async {
  final uri = Uri.tryParse(url.trim());
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.host.isEmpty) {
    throw const FormatException('请输入有效的 HTTP 或 HTTPS 链接');
  }

  final client = HttpClient()
    ..connectionTimeout = _connectionTimeout
    ..userAgent = _desktopUserAgent;
  try {
    final raw = await _readScript(client, uri).timeout(_downloadTimeout);
    final fileName = uri.pathSegments.lastOrNull?.trim();
    return (
      raw: raw,
      fallbackName: fileName == null || fileName.isEmpty ? '在线自定义源' : fileName,
    );
  } finally {
    client.close(force: true);
  }
}

Future<String> _readScript(HttpClient client, Uri uri) async {
  final request = await client.getUrl(uri);
  final response = await request.close();
  if (response.statusCode < 200 || response.statusCode >= 300) {
    throw FormatException('下载失败 (HTTP ${response.statusCode})');
  }
  if (response.contentLength > _maxScriptBytes) {
    throw const FormatException('脚本过大');
  }

  final bytes = BytesBuilder(copy: false);
  await for (final chunk in response) {
    if (bytes.length + chunk.length > _maxScriptBytes) {
      throw const FormatException('脚本过大');
    }
    bytes.add(chunk);
  }
  final raw = utf8.decode(bytes.takeBytes(), allowMalformed: true);
  if (raw.trim().length < _minScriptLength) {
    throw const FormatException('脚本内容过短或无效');
  }
  return raw;
}
