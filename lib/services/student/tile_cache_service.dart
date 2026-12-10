import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// 自研瓦片缓存服务，替代 flutter_map_tile_caching。
///
/// 支持多瓦片源、本地文件缓存、过期清理、LRU 容量控制。
class TileCacheService {
  static final TileCacheService _instance = TileCacheService._internal();
  factory TileCacheService() => _instance;
  TileCacheService._internal();

  Directory? _cacheDir;
  final _maxCacheBytes = 200 * 1024 * 1024; // 200MB
  final _maxAge = const Duration(days: 30);
  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;
    final dir = await getTemporaryDirectory();
    _cacheDir = Directory('${dir.path}/map_tiles');
    if (!await _cacheDir!.exists()) {
      await _cacheDir!.create(recursive: true);
    }
    _initialized = true;
    unawaited(_cleanup());
  }

  String _cacheKey(String url) {
    final uri = Uri.parse(url);
    final ext = uri.path.split('.').last;
    final safeExt = (ext.length <= 4 && ext.isNotEmpty) ? ext : 'png';
    return '${url.hashCode}.$safeExt';
  }

  String _cachePath(String url) => '${_cacheDir!.path}/${_cacheKey(url)}';

  /// 获取瓦片图片，优先本地缓存。
  Future<Uint8List?> getTile(String url) async {
    await initialize();
    final path = _cachePath(url);
    final file = File(path);
    if (await file.exists()) {
      final stat = await file.stat();
      if (DateTime.now().difference(stat.modified) < _maxAge) {
        return await file.readAsBytes();
      }
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
    return null;
  }

  /// 保存瓦片到本地缓存。
  Future<void> saveTile(String url, Uint8List bytes) async {
    await initialize();
    final path = _cachePath(url);
    final file = File(path);
    await file.writeAsBytes(bytes, flush: true);
  }

  /// 统计当前缓存占用（字节）。
  Future<int> getCacheSizeBytes() async {
    await initialize();
    if (_cacheDir == null || !await _cacheDir!.exists()) return 0;
    int total = 0;
    await for (final e in _cacheDir!.list()) {
      if (e is File) {
        try {
          total += await e.length();
        } catch (_) {}
      }
    }
    return total;
  }

  /// 清空全部瓦片缓存。
  Future<void> clearCache() async {
    await initialize();
    if (_cacheDir == null || !await _cacheDir!.exists()) return;
    await for (final e in _cacheDir!.list()) {
      try {
        await e.delete(recursive: true);
      } catch (_) {}
    }
    PaintingBinding.instance.imageCache.clear();
  }

  /// 异步清理过期与超容缓存。
  Future<void> _cleanup() async {
    if (_cacheDir == null) return;
    final entries = await _cacheDir!.list().toList();
    int totalBytes = 0;
    final List<_CacheEntry> validEntries = [];
    for (final f in entries) {
      if (f is! File) continue;
      final stat = await f.stat();
      if (DateTime.now().difference(stat.modified) > _maxAge) {
        try {
          if (await f.exists()) await f.delete();
        } catch (_) {}
      } else {
        totalBytes += stat.size;
        validEntries.add(_CacheEntry(file: f, stat: stat));
      }
    }

    // 超出容量时按访问时间 LRU 删除
    if (totalBytes > _maxCacheBytes) {
      validEntries.sort((a, b) => a.stat.accessed.compareTo(b.stat.accessed));
      for (final entry in validEntries) {
        if (totalBytes <= _maxCacheBytes) break;
        try {
          if (await entry.file.exists()) {
            await entry.file.delete();
            totalBytes -= entry.stat.size;
          }
        } catch (_) {}
      }
    }
  }
}

class _CacheEntry {
  final File file;
  final FileStat stat;
  _CacheEntry({required this.file, required this.stat});
}

/// 自定义带缓存的 TileProvider，基于 flutter_map 官方 TileProvider 扩展。
class CachedNetworkTileProvider extends TileProvider {
  final String urlTemplate;
  final List<String> subdomains;
  final String userAgentPackageName;

  CachedNetworkTileProvider({
    required this.urlTemplate,
    this.subdomains = const ['1', '2', '3', '4'],
    this.userAgentPackageName = 'com.smartrun.mobile',
  });

  String _tileUrl(int x, int y, int z) {
    final subdomain = subdomains[(x + y + z) % subdomains.length];
    return urlTemplate
        .replaceAll('{s}', subdomain)
        .replaceAll('{x}', x.toString())
        .replaceAll('{y}', y.toString())
        .replaceAll('{z}', z.toString());
  }

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    final url = _tileUrl(coordinates.x, coordinates.y, coordinates.z);
    return _CachedTileImageProvider(url, userAgentPackageName);
  }
}

class _CachedTileImageProvider extends ImageProvider<_CachedTileImageProvider> {
  final String url;
  final String userAgentPackageName;

  const _CachedTileImageProvider(this.url, this.userAgentPackageName);

  @override
  Future<_CachedTileImageProvider> obtainKey(ImageConfiguration configuration) async => this;

  @override
  ImageStreamCompleter loadImage(_CachedTileImageProvider key, ImageDecoderCallback decode) {
    final chunkEvents = StreamController<ImageChunkEvent>();
    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(key, decode, chunkEvents),
      chunkEvents: chunkEvents.stream,
      scale: 1.0,
      debugLabel: url,
      informationCollector: () => [DiagnosticsProperty('URL', url)],
    );
  }

  Future<Codec> _loadAsync(
    _CachedTileImageProvider key,
    ImageDecoderCallback decode,
    StreamController<ImageChunkEvent> chunkEvents,
  ) async {
    try {
      Uint8List? bytes = await TileCacheService().getTile(url);
      if (bytes == null) {
        final response = await http.get(Uri.parse(url), headers: {
          'User-Agent': userAgentPackageName,
        });
        if (response.statusCode == 200) {
          bytes = response.bodyBytes;
          await TileCacheService().saveTile(url, bytes);
        }
      }
      if (bytes == null || bytes.isEmpty) {
        throw Exception('Failed to load tile: $url');
      }
      return await decode(await ImmutableBuffer.fromUint8List(bytes));
    } catch (e) {
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      rethrow;
    } finally {
      chunkEvents.close();
    }
  }

  @override
  bool operator ==(Object other) {
    if (other.runtimeType != runtimeType) return false;
    return other is _CachedTileImageProvider && other.url == url;
  }

  @override
  int get hashCode => url.hashCode;
}