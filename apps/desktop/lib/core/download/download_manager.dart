import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;

import '../storage/library_repository.dart';

/// Writes and closes [destination] before resolving with an optional validator.
typedef HttpDownloader = Future<String?> Function(
  Uri source,
  File destination,
  CancelToken cancelToken,
);
typedef ExplorerProcessRunner = Future<void> Function(
  String executable,
  List<String> arguments,
);

/// Manages a library's transfers. Run startup recovery before submitting jobs.
final class DownloadManager {
  DownloadManager(
    this._repository, {
    HttpDownloader? downloader,
    ExplorerProcessRunner? processRunner,
    Duration timeout = const Duration(minutes: 10),
  }) : _downloadFile = downloader ?? _createDioDownloader(),
       _runProcess = processRunner ?? _startProcess,
       _timeout = timeout {
    if (timeout <= Duration.zero) {
      throw ArgumentError('Download timeout must be positive');
    }
  }

  /// Opens the service after clearing interrupted transfers from its download root.
  static Future<DownloadManager> start(
    LibraryRepository repository,
    Directory root, {
    HttpDownloader? downloader,
    ExplorerProcessRunner? processRunner,
    Duration timeout = const Duration(minutes: 10),
  }) async {
    final manager = DownloadManager(
      repository,
      downloader: downloader,
      processRunner: processRunner,
      timeout: timeout,
    );
    await manager.cleanupOrphanPartFiles(root);
    return manager;
  }

  final LibraryRepository _repository;
  final HttpDownloader _downloadFile;
  final ExplorerProcessRunner _runProcess;
  final Duration _timeout;
  final _active = <String, CancelToken>{};
  final _activeFiles = <String>{};
  bool _recovering = false;

  DownloadJobRecord enqueue(DownloadJobRecord job) {
    if (_active.containsKey(job.id) ||
        _repository.getDownloadJob(job.id)?.state ==
            DownloadState.downloading) {
      throw StateError('Download is already active');
    }
    return _save(job, DownloadState.queued);
  }

  bool cancel(String id) {
    final token = _active[id];
    if (token == null || token.isCancelled) return false;
    token.cancel('Download cancelled');
    return true;
  }

  Future<DownloadJobRecord> download(
    DownloadJobRecord job,
    Uri source,
    String targetPath,
  ) async {
    if (_recovering) throw StateError('Startup recovery is in progress');
    if (!const {'http', 'https'}.contains(source.scheme) ||
        source.host.isEmpty) {
      throw ArgumentError('An HTTP(S) download URL is required');
    }
    final target = File(_absolutePath(targetPath));
    if (p.extension(target.path).toLowerCase() == '.part') {
      throw ArgumentError(
        'Final download paths cannot use the .part extension',
      );
    }
    final part = File('${target.path}.part');
    final key = p.canonicalize(target.path);
    if (_active.containsKey(job.id) || _activeFiles.contains(key)) {
      throw StateError('Download ID or destination is already active');
    }
    final token = CancelToken();
    _active[job.id] = token;
    _activeFiles.add(key);
    final deadline = Timer(
      _timeout,
      () => token.cancel(TimeoutException('Download timed out', _timeout)),
    );
    try {
      _verifyUnusedPath(target);
      _verifyUnusedPath(part);
      _save(job, DownloadState.downloading, localPath: target.path);
      return await _transfer(job, source, target, part, token);
    } finally {
      deadline.cancel();
      _active.remove(job.id);
      _activeFiles.remove(key);
    }
  }

  Future<DownloadJobRecord> _transfer(
    DownloadJobRecord job,
    Uri source,
    File target,
    File part,
    CancelToken token,
  ) async {
    try {
      await target.parent.create(recursive: true);
      _throwIfCancelled(token);
      final validator = await _downloadFile(source, part, token);
      _throwIfCancelled(token);
      final stat = part.statSync();
      if (stat.type != FileSystemEntityType.file || stat.size <= 0) {
        throw const FileSystemException(
          'The download did not produce an audio file',
        );
      }
      _verifyUnusedPath(target);
      // Keep promotion and the SQLite commit in the same synchronous turn.
      part.renameSync(target.path);
      try {
        return _save(
          job,
          DownloadState.complete,
          localPath: target.path,
          bytes: stat.size,
          validator: validator,
        );
      } catch (_) {
        target.renameSync(part.path);
        rethrow;
      }
    } catch (_) {
      try {
        if (part.existsSync()) part.deleteSync();
      } finally {
        _save(job, DownloadState.failed);
      }
      rethrow;
    }
  }

  /// The directory must be the dedicated download root. Symlinks are skipped.
  Future<void> cleanupOrphanPartFiles(Directory dir) async {
    if (_recovering || _active.isNotEmpty) {
      throw StateError('Downloads or recovery are already active');
    }
    _recovering = true;
    try {
      _repository.failInterruptedDownloads();
      if (await dir.exists()) await _removeParts(dir);
    } finally {
      _recovering = false;
    }
  }

  Future<void> revealInExplorer(String filePath) async {
    if (!Platform.isWindows) {
      throw UnsupportedError('Explorer requires Windows');
    }
    final path = _absolutePath(filePath);
    if (!await File(path).exists()) {
      throw FileSystemException('Download file does not exist', path);
    }
    await _runProcess('explorer.exe', ['/select,$path']);
  }

  DownloadJobRecord _save(
    DownloadJobRecord job,
    DownloadState state, {
    String? localPath,
    int bytes = 0,
    String? validator,
  }) => _repository.upsertDownloadJob(
    DownloadJobRecord(
      id: job.id,
      track: job.track,
      quality: job.quality,
      state: state,
      bytes: bytes,
      totalBytes: bytes,
      localPath: localPath,
      validator: validator,
    ),
  );
}

Future<void> _removeParts(Directory dir) async {
  await for (final entry in dir.list(recursive: true, followLinks: false)) {
    if (entry is File && p.extension(entry.path).toLowerCase() == '.part') {
      await entry.delete();
    }
  }
}

String _absolutePath(String path) {
  if (path.trim().isEmpty || path.contains('\u0000') || path.contains('"')) {
    throw ArgumentError('A valid file path is required');
  }
  return p.normalize(p.absolute(path));
}

void _verifyUnusedPath(File file) {
  if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
      FileSystemEntityType.notFound) {
    throw FileSystemException('Download path already exists', file.path);
  }
}

void _throwIfCancelled(CancelToken token) {
  final error = token.cancelError;
  if (error != null) {
    throw error.error is TimeoutException ? error.error! : error;
  }
}

HttpDownloader _createDioDownloader() {
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );
  return (source, destination, token) async {
    final response = await dio.getUri<ResponseBody>(
      source,
      options: Options(responseType: ResponseType.stream),
      cancelToken: token,
    );
    // Own the file handle so cancellation waits for close before cleanup.
    final stream = response.data!.stream;
    final handle = await destination.open(mode: FileMode.write);
    try {
      await for (final chunk in stream) {
        _throwIfCancelled(token);
        await handle.writeFrom(chunk);
      }
      await handle.flush();
    } finally {
      await handle.close();
    }
    return response.headers.value('etag') ??
        response.headers.value('last-modified');
  };
}

Future<void> _startProcess(String executable, List<String> arguments) async {
  await Process.start(
    executable,
    arguments,
    mode: ProcessStartMode.detached,
    runInShell: false,
  );
}
