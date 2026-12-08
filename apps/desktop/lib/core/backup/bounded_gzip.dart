import 'dart:io';
import 'dart:typed_data';

bool hasGzipHeader(List<int> bytes) =>
    bytes.length >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b;

Uint8List decodeBoundedGzip(Uint8List bytes, int maxBytes) {
  if (!hasGzipHeader(bytes)) throw const FormatException('Missing gzip header');
  final output = _BoundedBytesSink(maxBytes);
  final decoder = gzip.decoder.startChunkedConversion(output);
  decoder.add(bytes);
  decoder.close();
  return output.bytes.takeBytes();
}

class _BoundedBytesSink implements Sink<List<int>> {
  _BoundedBytesSink(this.maxBytes);

  final int maxBytes;
  final bytes = BytesBuilder(copy: false);

  @override
  void add(List<int> chunk) {
    if (chunk.length > maxBytes - bytes.length) {
      throw FormatException('Gzip output exceeds $maxBytes bytes');
    }
    bytes.add(chunk);
  }

  @override
  void close() {}
}
