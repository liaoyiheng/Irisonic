import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:irisonic_desktop/core/model/music_info.dart';
import 'package:irisonic_desktop/core/sdk/catalog/online_catalog_client.dart';
import 'package:irisonic_desktop/core/sdk/catalog_port.dart';
import 'package:irisonic_desktop/core/theme/irisonic_theme.dart';
import 'package:irisonic_desktop/features/common/content_route.dart';
import 'package:irisonic_desktop/features/common/content_services.dart';
import 'package:material_ui/material_ui.dart';

class RejectingHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _RejectingHttpClient();
}

class _RejectingHttpClient implements HttpClient {
  @override
  bool autoUncompress = true;
  @override
  Duration? connectionTimeout;
  @override
  Duration idleTimeout = const Duration(seconds: 15);
  @override
  int? maxConnectionsPerHost;
  @override
  String? userAgent;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _RejectingRequest(url);

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _RejectingRequest(url);

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RejectingRequest implements HttpClientRequest {
  _RejectingRequest(this.uri);

  @override
  final Uri uri;
  @override
  final HttpHeaders headers = _FakeHttpHeaders();

  @override
  Future<HttpClientResponse> close() async => _RejectingResponse();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _RejectingResponse extends Stream<List<int>> implements HttpClientResponse {
  @override
  int get statusCode => 400;
  @override
  int get contentLength => 0;
  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) =>
      const Stream<List<int>>.empty().listen(
        onData,
        onError: onError,
        onDone: onDone,
        cancelOnError: cancelOnError,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeHttpHeaders implements HttpHeaders {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

typedef SdkHandler = Future<JsonObject> Function(String action, JsonObject params);

class FakeCatalogPort implements CatalogPort {
  FakeCatalogPort(this.handler);

  final SdkHandler handler;
  final List<(String, JsonObject)> calls = <(String, JsonObject)>[];

  @override
  Future<JsonObject> dispatch(
    String action, [
    JsonObject params = const <String, Object?>{},
  ]) {
    calls.add((action, Map<String, Object?>.of(params)));
    return handler(action, params);
  }

  @override
  Future<void> dispose() async {}
}

MusicInfo makeTestTrack(
  String id,
  String name, {
  String singer = 'Test Singer',
  String source = MusicSources.wy,
  String albumName = 'Test Album',
  String interval = '03:45',
  String? picUrl = 'https://example.com/cover.jpg',
}) {
  return MusicInfo(
    id: id,
    name: name,
    singer: singer,
    source: source,
    interval: interval,
    meta: MusicMeta(
      songId: id,
      albumName: albumName,
      picUrl: picUrl,
      qualitys: const <QualityItem>[QualityItem(type: 'flac', size: '30M')],
    ),
  );
}

OnlineCatalogClient buildFakeCatalog({CatalogHttpFetcher? customFetch}) {
  return OnlineCatalogClient(
    fetch: customFetch ?? _defaultCatalogFetch,
  );
}

Future<String?> _defaultCatalogFetch(
  CatalogHttpRequest req, {
  Object? cancelToken,
}) async {
  if (req.url.contains('/api/v1/album/')) {
    return jsonEncode(<String, Object?>{
      'code': 200,
      'album': <String, Object?>{
        'id': 88,
        'name': 'Midnight Glass',
        'publishTime': 1704067200000,
        'company': 'Irisonic Records',
        'picUrl': 'https://example.com/album88.jpg',
        'artist': <String, Object?>{'id': 9, 'name': 'Aurora'},
      },
      'songs': <Object?>[
        <String, Object?>{
          'id': 1001,
          'name': 'First Light',
          'dt': 210000,
          'ar': <Object?>[<String, Object?>{'name': 'Aurora'}],
          'al': <String, Object?>{
            'id': 88,
            'name': 'Midnight Glass',
            'picUrl': 'https://example.com/album88.jpg',
          },
        },
        <String, Object?>{
          'id': 1002,
          'name': 'Second Echo',
          'dt': 185000,
          'ar': <Object?>[<String, Object?>{'name': 'Aurora'}],
          'al': <String, Object?>{
            'id': 88,
            'name': 'Midnight Glass',
            'picUrl': 'https://example.com/album88.jpg',
          },
        },
      ],
    });
  }
  if (req.url.contains('/api/artist/albums/')) {
    return jsonEncode(<String, Object?>{
      'code': 200,
      'hotAlbums': <Object?>[
        <String, Object?>{
          'id': 88,
          'name': 'Midnight Glass',
          'size': 10,
          'picUrl': 'https://example.com/album88.jpg',
        },
      ],
    });
  }
  if (req.url.contains('/api/v1/artist/')) {
    return jsonEncode(<String, Object?>{
      'code': 200,
      'artist': <String, Object?>{
        'id': 9,
        'name': 'Aurora',
        'briefDesc': 'Synth-pop artist',
        'albumSize': 5,
        'musicSize': 40,
      },
      'hotSongs': <Object?>[
        <String, Object?>{
          'id': 1001,
          'name': 'First Light',
          'dt': 210000,
          'ar': <Object?>[<String, Object?>{'name': 'Aurora'}],
        },
      ],
    });
  }
  if (req.url.contains('/api/cloudsearch/pc')) {
    return jsonEncode(<String, Object?>{
      'code': 200,
      'result': <String, Object?>{
        'albumCount': 1,
        'albums': <Object?>[
          <String, Object?>{
            'id': 88,
            'name': 'Midnight Glass',
            'artist': <String, Object?>{'id': 9, 'name': 'Aurora'},
          },
        ],
        'artistCount': 1,
        'artists': <Object?>[<String, Object?>{'id': 9, 'name': 'Aurora'}],
      },
    });
  }
  return null;
}

Widget wrapWithContentScope({
  required Widget child,
  required ContentServices services,
  ValueChanged<ContentRoute>? onNavigate,
}) {
  return MaterialApp(
    theme: IrisonicTheme.dark(),
    home: Scaffold(
      body: ContentScope(
        services: services,
        onNavigate: onNavigate ?? (_) {},
        child: child,
      ),
    ),
  );
}

Widget stubCoverBuilder(
  BuildContext context,
  String url, {
  double? width,
  double? height,
  BoxFit fit = BoxFit.cover,
}) =>
    SizedBox(width: width, height: height);
