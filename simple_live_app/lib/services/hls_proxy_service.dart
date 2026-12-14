import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:simple_live_app/app/log.dart';

/// 本地 HLS 代理：复用到上游 CDN 的连接，并按预取提示提前下载分片。
///
/// 背景：mpv 用自定义 IO 打开 HLS 流时，ffmpeg 会打印
/// `hls: Disabling http_persistent/http_multiple due to custom io_open`，
/// 于是「重取播放列表 + 下载分片」每次都要新建连接；跨境线路下单次往返
/// 接近分片时长，取流速度低于播放速度时解复用缓存永远填不满，
/// 表现就是每个分片都卡一次（调大缓冲也没用）。
///
/// 这里让 mpv 只连 127.0.0.1，由本进程负责上游连接复用、预取与重试。
/// 上游地址用短 id 映射到内存表，避免把 2KB+ 的签名串塞进 URL。
class HlsProxyService {
  HlsProxyService._();

  static final HlsProxyService instance = HlsProxyService._();

  /// 内存缓冲上限（分片约 0.2~2MB）
  static const int _cacheLimitBytes = 64 * 1024 * 1024;

  /// 每次播放列表刷新时预取的分片数量
  static const int _prefetchCount = 4;

  /// 预取并发数（并行连接通常能超过单连接吞吐）
  static const int _prefetchConcurrency = 3;

  /// 地址映射表上限，超出后整体重建
  static const int _urlMapLimit = 8192;

  static const String _prefetchTag = '#EXT-X-TWITCH-PREFETCH:';

  HttpServer? _server;
  String? _baseUrl;

  final HttpClient _client = HttpClient()
    ..maxConnectionsPerHost = 8
    ..idleTimeout = const Duration(seconds: 30)
    ..connectionTimeout = const Duration(seconds: 10);

  /// 上游请求头（UA / referer / accept-language），由调用方传入
  Map<String, String> _upstreamHeaders = const {};

  /// 上游地址 <-> 短 id
  final Map<String, String> _urlById = {};
  final Map<String, String> _idByUrl = {};
  int _urlSeq = 0;

  /// 分片缓存（按插入顺序淘汰）
  final LinkedHashMap<String, Uint8List> _cache = LinkedHashMap();
  int _cacheBytes = 0;

  /// 同一 URL 的并发下载合并，避免预取与播放重复拉取
  final Map<String, Future<Uint8List>> _inflight = {};

  bool get isRunning => _server != null;

  /// 把远端播放地址映射成本地代理地址；启动失败时回退原地址，不影响播放
  Future<String> proxy(String url, {Map<String, String>? headers}) async {
    if (headers != null && headers.isNotEmpty) {
      _upstreamHeaders = headers;
    }
    try {
      await _ensureServer();
      return '$_baseUrl/hls?id=${_idFor(url)}';
    } catch (e) {
      Log.d('HLS 代理不可用，回退直连：$e');
      return url;
    }
  }

  Future<List<String>> proxyAll(List<String> urls, {Map<String, String>? headers}) async {
    final result = <String>[];
    for (final url in urls) {
      result.add(await proxy(url, headers: headers));
    }
    return result;
  }

  /// 关闭服务与连接池（退出应用时调用）
  Future<void> dispose() async {
    await _server?.close(force: true);
    _server = null;
    _baseUrl = null;
    _cache.clear();
    _cacheBytes = 0;
    _urlById.clear();
    _idByUrl.clear();
    _client.close(force: true);
  }

  // ---------------------------------------------------------------- 服务端

  Future<void> _ensureServer() async {
    if (_server != null) return;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    _baseUrl = 'http://127.0.0.1:${server.port}';
    Log.d('HLS 代理已启动：$_baseUrl');
    server.listen(
      _handle,
      onError: (Object e) => Log.d('HLS 代理监听错误：$e'),
    );
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    try {
      final id = request.uri.queryParameters['id'];
      final url = id == null ? null : _urlById[id];
      if (url == null) {
        response.statusCode = HttpStatus.badRequest;
        return;
      }

      if (request.uri.path == '/hls') {
        // 步骤1：重取播放列表并改写成本地地址
        final playlist = await _loadPlaylist(url);
        response.headers.contentType = ContentType('application', 'vnd.apple.mpegurl', charset: 'utf-8');
        response.write(playlist);
      } else if (request.uri.path == '/seg') {
        // 步骤2：分片命中缓存直接返回，否则按需拉取
        final bytes = await _loadBytes(url);
        if (_isPlaylist(bytes)) {
          // 兜底：上游给的其实是播放列表（例如变体 m3u8），按播放列表改写
          final playlist = _rewritePlaylist(utf8.decode(bytes, allowMalformed: true), Uri.parse(url), _baseUrl!);
          response.headers.contentType = ContentType('application', 'vnd.apple.mpegurl', charset: 'utf-8');
          response.write(playlist);
        } else {
          response.headers.contentType = ContentType('video', 'mp2t');
          response.headers.contentLength = bytes.length;
          response.add(bytes);
        }
      } else {
        response.statusCode = HttpStatus.notFound;
      }
    } catch (e) {
      Log.d('HLS 代理请求失败 ${request.uri.path}：$e');
      response.statusCode = HttpStatus.badGateway;
    } finally {
      await response.close();
    }
  }

  /// 上游响应是否为播放列表
  bool _isPlaylist(Uint8List bytes) {
    const head = '#EXTM3U';
    if (bytes.length < head.length) return false;
    for (var i = 0; i < head.length; i++) {
      if (bytes[i] != head.codeUnitAt(i)) return false;
    }
    return true;
  }

  Future<String> _loadPlaylist(String url) async {
    final body = await _loadText(url);
    return _rewritePlaylist(body, Uri.parse(url), _baseUrl!);
  }

  Future<String> _loadText(String url) async {
    Object? lastError;
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final request = await _client.getUrl(Uri.parse(url));
        _applyHeaders(request);
        final response = await request.close();
        if (response.statusCode != HttpStatus.ok) {
          await response.drain<void>();
          throw HttpException('播放列表 HTTP ${response.statusCode}', uri: Uri.parse(url));
        }
        return await response.transform(utf8.decoder).join();
      } catch (e) {
        lastError = e;
        await Future<void>.delayed(Duration(milliseconds: 200 * (attempt + 1)));
      }
    }
    throw lastError ?? const HttpException('播放列表请求失败');
  }

  // ---------------------------------------------------------------- 播放列表改写

  String _rewritePlaylist(String playlist, Uri base, String proxyBase, {bool prefetch = true}) {
    final lines = <String>[];
    final prefetchUrls = <String>[];

    for (final raw in const LineSplitter().convert(playlist)) {
      final line = raw.trim();
      if (line.startsWith(_prefetchTag)) {
        // Twitch 的预取提示由代理消费，ffmpeg 本来也会 Skip 掉
        final url = line.substring(_prefetchTag.length).trim();
        if (url.startsWith('http')) prefetchUrls.add(url);
        continue;
      }
      if (line.isEmpty) {
        lines.add('');
      } else if (line.startsWith('#')) {
        lines.add(_rewriteTag(line, base, proxyBase));
      } else {
        lines.add(_segmentUrl(proxyBase, base.resolve(line).toString()));
      }
    }

    if (prefetch) {
      _prefetchAhead(prefetchUrls);
    }
    return lines.join('\n');
  }

  /// `#EXT-X-KEY` / `#EXT-X-MAP` / `#EXT-X-MEDIA` 里的 URI 也要走代理
  String _rewriteTag(String line, Uri base, String proxyBase) {
    final needsRewrite =
        line.startsWith('#EXT-X-KEY:') || line.startsWith('#EXT-X-MAP:') || line.startsWith('#EXT-X-MEDIA:');
    if (!needsRewrite) return line;
    return line.replaceAllMapped(RegExp('URI="([^"]+)"'), (match) {
      final url = base.resolve(match.group(1)!).toString();
      return 'URI="${_segmentUrl(proxyBase, url)}"';
    });
  }

  String _segmentUrl(String proxyBase, String url) => '$proxyBase/seg?id=${_idFor(url)}';

  /// 仅供单测：改写播放列表且不触发预取下载
  @visibleForTesting
  String rewritePlaylistForTest(String playlist, String baseUrl) {
    _urlById.clear();
    _idByUrl.clear();
    _urlSeq = 0;
    return _rewritePlaylist(playlist, Uri.parse(baseUrl), 'http://127.0.0.1:9', prefetch: false);
  }

  /// 仅供单测：按 id 取回上游地址
  @visibleForTesting
  String? urlForTest(String id) => _urlById[id];

  // ---------------------------------------------------------------- 地址映射

  String _idFor(String url) {
    final existing = _idByUrl[url];
    if (existing != null) return existing;

    if (_urlById.length >= _urlMapLimit) {
      // 长时间播放后整体重建，避免无界增长
      _urlById.clear();
      _idByUrl.clear();
      _urlSeq = 0;
    }

    final id = '${_urlSeq++}';
    _idByUrl[url] = id;
    _urlById[id] = url;
    return id;
  }

  // ---------------------------------------------------------------- 分片

  Future<Uint8List> _loadBytes(String url) {
    final cached = _cache.remove(url);
    if (cached != null) {
      // LRU：命中后移到队尾
      _cache[url] = cached;
      return Future.value(cached);
    }
    return _inflight[url] ??= _download(url).whenComplete(() => _inflight.remove(url));
  }

  Future<Uint8List> _download(String url) async {
    Object? lastError;
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final request = await _client.getUrl(Uri.parse(url));
        _applyHeaders(request);
        final response = await request.close();
        if (response.statusCode != HttpStatus.ok) {
          await response.drain<void>();
          throw HttpException('分片 HTTP ${response.statusCode}', uri: Uri.parse(url));
        }
        final bytes = await consolidateHttpClientResponseBytes(response);
        _store(url, bytes);
        return bytes;
      } catch (e) {
        lastError = e;
        await Future<void>.delayed(Duration(milliseconds: 200 * (attempt + 1)));
      }
    }
    throw lastError ?? const HttpException('分片请求失败');
  }

  /// 预取后续分片：失败静默忽略，播放时仍会按需拉取
  void _prefetchAhead(List<String> urls) {
    final pending = Queue<String>.of(
      urls.where((u) => !_cache.containsKey(u) && !_inflight.containsKey(u)).take(_prefetchCount),
    );
    if (pending.isEmpty) return;

    var running = 0;
    void pump() {
      while (running < _prefetchConcurrency && pending.isNotEmpty) {
        final url = pending.removeFirst();
        running++;
        _loadBytes(url).catchError((Object _) => Uint8List(0)).whenComplete(() {
          running--;
          pump();
        });
      }
    }

    pump();
  }

  void _store(String url, Uint8List bytes) {
    // 单个过大（例如 init 段或异常响应）不入缓存
    if (bytes.length > _cacheLimitBytes ~/ 4) return;
    _cache.remove(url);
    _cache[url] = bytes;
    _cacheBytes += bytes.length;
    while (_cacheBytes > _cacheLimitBytes && _cache.isNotEmpty) {
      final oldest = _cache.keys.first;
      _cacheBytes -= _cache.remove(oldest)!.length;
    }
  }

  void _applyHeaders(HttpClientRequest request) {
    _upstreamHeaders.forEach((key, value) {
      request.headers.set(key, value);
    });
  }
}
