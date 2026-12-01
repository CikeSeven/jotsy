import 'dart:ffi';
import 'dart:io';

/// 桌面端磁盘可用剩余空间查询（Linux / macOS 经 POSIX `df -Pk`，Windows 经
/// `kernel32.dll` 的 `GetDiskFreeSpaceExW` 原生 FFI 查询，零额外依赖）。
///
/// 职责边界：只查询指定目录所在卷对当前用户可用的剩余字节数；超时、无权限或
/// 平台不支持时静默返回 null，由写入阶段的 ENOSPC / ERROR_DISK_FULL 兜底。

/// 查询桌面目录所在卷的可用剩余空间（字节）；失败或不支持时返回 null。
Future<int?> defaultDesktopFreeSpaceBytes(String directoryPath) async {
  if (Platform.isWindows) {
    return _queryWindowsFreeSpaceBytes(directoryPath);
  }
  if (Platform.isLinux || Platform.isMacOS) {
    return _queryPosixFreeSpaceBytes(directoryPath);
  }
  return null;
}

Future<int?> _queryPosixFreeSpaceBytes(String directoryPath) async {
  try {
    final result = await Process.run('df', <String>[
      '-Pk',
      directoryPath,
    ]).timeout(const Duration(seconds: 3));
    if (result.exitCode != 0) return null;
    final lines = result.stdout
        .toString()
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList(growable: false);
    if (lines.length < 2) return null;
    // POSIX `df -Pk`: Filesystem 1024-blocks Used Available Capacity Mounted on
    final cols = lines.last.split(RegExp(r'\s+'));
    if (cols.length < 4) return null;
    final availableKiB = int.tryParse(cols[3]);
    if (availableKiB == null || availableKiB < 0) return null;
    return availableKiB * 1024;
  } on Object {
    return null;
  }
}

typedef _GetProcessHeapNative = Pointer<Void> Function();
typedef _GetProcessHeapDart = Pointer<Void> Function();

typedef _HeapAllocNative =
    Pointer<Void> Function(Pointer<Void>, Uint32, IntPtr);
typedef _HeapAllocDart = Pointer<Void> Function(Pointer<Void>, int, int);

typedef _HeapFreeNative = Int32 Function(Pointer<Void>, Uint32, Pointer<Void>);
typedef _HeapFreeDart = int Function(Pointer<Void>, int, Pointer<Void>);

typedef _GetDiskFreeSpaceExWNative =
    Int32 Function(
      Pointer<Uint16> lpDirectoryName,
      Pointer<Uint64> lpFreeBytesAvailableToCaller,
      Pointer<Uint64> lpTotalNumberOfBytes,
      Pointer<Uint64> lpTotalNumberOfFreeBytes,
    );
typedef _GetDiskFreeSpaceExWDart =
    int Function(
      Pointer<Uint16> lpDirectoryName,
      Pointer<Uint64> lpFreeBytesAvailableToCaller,
      Pointer<Uint64> lpTotalNumberOfBytes,
      Pointer<Uint64> lpTotalNumberOfFreeBytes,
    );

const int _heapZeroMemory = 0x00000008;

int? _queryWindowsFreeSpaceBytes(String directoryPath) {
  final trimmed = directoryPath.trim();
  if (trimmed.isEmpty) return null;
  try {
    final kernel32 = DynamicLibrary.open('kernel32.dll');
    final getProcessHeap = kernel32
        .lookupFunction<_GetProcessHeapNative, _GetProcessHeapDart>(
          'GetProcessHeap',
        );
    final heapAlloc = kernel32.lookupFunction<_HeapAllocNative, _HeapAllocDart>(
      'HeapAlloc',
    );
    final heapFree = kernel32.lookupFunction<_HeapFreeNative, _HeapFreeDart>(
      'HeapFree',
    );
    final getDiskFreeSpaceExW = kernel32
        .lookupFunction<_GetDiskFreeSpaceExWNative, _GetDiskFreeSpaceExWDart>(
          'GetDiskFreeSpaceExW',
        );

    final heap = getProcessHeap();
    if (heap == nullptr) return null;

    final units = trimmed.codeUnits;
    final pathRaw = heapAlloc(heap, _heapZeroMemory, (units.length + 1) * 2);
    if (pathRaw == nullptr) return null;
    final freeRaw = heapAlloc(heap, _heapZeroMemory, sizeOf<Uint64>());
    if (freeRaw == nullptr) {
      heapFree(heap, 0, pathRaw);
      return null;
    }

    try {
      final pathPtr = pathRaw.cast<Uint16>();
      final pathView = pathPtr.asTypedList(units.length + 1);
      for (var i = 0; i < units.length; i++) {
        pathView[i] = units[i];
      }
      pathView[units.length] = 0;

      final freePtr = freeRaw.cast<Uint64>();
      final ok = getDiskFreeSpaceExW(pathPtr, freePtr, nullptr, nullptr);
      if (ok == 0) return null;
      final available = freePtr.value;
      // Uint64 超过有符号 64 位上限（8 EiB）时封顶，避免出现负值。
      return available < 0 ? 0x7fffffffffffffff : available;
    } finally {
      heapFree(heap, 0, freeRaw);
      heapFree(heap, 0, pathRaw);
    }
  } on Object {
    return null;
  }
}
