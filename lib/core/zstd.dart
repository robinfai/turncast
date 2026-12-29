import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';
import 'package:ffi/ffi.dart';

// ZSTD_inBuffer and ZSTD_outBuffer share the same three fields.
final class _Buffer extends Struct {
  external Pointer<Uint8> bytes;
  @Size()
  external int size;
  @Size()
  external int pos;
}

DynamicLibrary _open() {
  final app = File(Platform.resolvedExecutable).parent.parent.path;
  final options = [
    '$app/Frameworks/libzstd.1.dylib',
    if (!app.endsWith('.app/Contents')) ...[
      '/opt/homebrew/opt/zstd/lib/libzstd.1.dylib',
      '/usr/local/opt/zstd/lib/libzstd.1.dylib',
    ],
  ];
  for (final p in options) {
    if (File(p).existsSync()) return DynamicLibrary.open(p);
  }
  throw const FormatException('当前版本未包含 Zstandard，无法打开压缩会话。');
}

Stream<List<int>> decompress(File file) async* {
  final lib = _open();
  final create = lib
      .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
        'ZSTD_createDStream',
      );
  final init = lib
      .lookupFunction<
        Size Function(Pointer<Void>),
        int Function(Pointer<Void>)
      >('ZSTD_initDStream');
  final release = lib
      .lookupFunction<
        Size Function(Pointer<Void>),
        int Function(Pointer<Void>)
      >('ZSTD_freeDStream');
  final error = lib.lookupFunction<Uint32 Function(Size), int Function(int)>(
    'ZSTD_isError',
  );
  final step = lib
      .lookupFunction<
        Size Function(Pointer<Void>, Pointer<_Buffer>, Pointer<_Buffer>),
        int Function(Pointer<Void>, Pointer<_Buffer>, Pointer<_Buffer>)
      >('ZSTD_decompressStream');
  final stream = create();
  if (stream == nullptr) throw const FormatException('无法创建解压流');
  final input = calloc<_Buffer>(), output = calloc<_Buffer>();
  const cap = 131072;
  input.ref.bytes = calloc<Uint8>(cap);
  output.ref.bytes = calloc<Uint8>(cap);
  output.ref.size = cap;
  try {
    int remaining = init(stream);
    if (error(remaining) != 0) throw const FormatException('无法解压缩');
    await for (final chunk in file.openRead()) {
      if (chunk.length > cap) throw const FormatException('压缩数据块过大');
      input.ref.bytes.asTypedList(chunk.length).setAll(0, chunk);
      input.ref.size = chunk.length;
      input.ref.pos = 0;
      while (input.ref.pos < input.ref.size ||
          (remaining > 0 && output.ref.pos == cap)) {
        output.ref.pos = 0;
        remaining = step(stream, output, input);
        if (error(remaining) != 0) {
          throw const FormatException('Zstandard 会话文件损坏');
        }
        if (output.ref.pos > 0) {
          yield Uint8List.fromList(
            output.ref.bytes.asTypedList(output.ref.pos),
          );
        }
      }
    }
    if (remaining != 0) throw const FormatException('压缩会话尚未写完');
  } finally {
    release(stream);
    calloc.free(input.ref.bytes);
    calloc.free(output.ref.bytes);
    calloc.free(input);
    calloc.free(output);
  }
}
