import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_app/services/hls_proxy_service.dart';

/// 从本地代理地址里取出短 id，再映射回上游地址
String? upstreamOf(HlsProxyService proxy, String localUrl) {
  final id = Uri.parse(localUrl).queryParameters['id'];
  return id == null ? null : proxy.urlForTest(id);
}

void main() {
  final proxy = HlsProxyService.instance;

  group('HlsProxyService 播放列表改写', () {
    const base = 'https://use23.playlist.ttvnw.net/v1/playlist/abc.m3u8';
    const segmentA = 'https://6904fc1edbf8.j.cloudfront.hls.ttvnw.net/v1/segment/a.ts?dna=1';
    const segmentB = 'https://6904fc1edbf8.j.cloudfront.hls.ttvnw.net/v1/segment/b.ts?dna=2';

    test('分片地址改写为本地代理，Twitch 预取提示被消化', () {
      const playlist = '''#EXTM3U
#EXT-X-VERSION:3
#EXT-X-TARGETDURATION:2
#EXT-X-MEDIA-SEQUENCE:12
#EXT-X-TWITCH-ELAPSED-SECS:1780.430
#EXTINF:2.000,
$segmentA
#EXT-X-TWITCH-PREFETCH:$segmentB
#EXTINF:2.000,
$segmentB
''';

      final out = proxy.rewritePlaylistForTest(playlist, base);
      final segmentLines = out.split('\n').where((e) => e.startsWith('http://127.0.0.1:9/seg?id=')).toList();

      // 分片行全部指向本地代理，且能映射回原地址
      expect(segmentLines.length, 2);
      expect(upstreamOf(proxy, segmentLines.first), segmentA);
      expect(upstreamOf(proxy, segmentLines.last), segmentB);

      // 预取提示不交给 mpv，原始 CDN 地址不再出现在播放列表里
      expect(out.contains('TWITCH-PREFETCH'), isFalse);
      expect(out.contains('cloudfront.hls.ttvnw.net'), isFalse);

      // 其余标签原样保留
      expect(out.startsWith('#EXTM3U'), isTrue);
      expect(out.contains('#EXT-X-MEDIA-SEQUENCE:12'), isTrue);
      expect(out.contains('#EXT-X-TARGETDURATION:2'), isTrue);
      expect(out.contains('#EXTINF:2.000,'), isTrue);
    });

    test('EXT-X-KEY 的 URI 也改写，相对地址按播放列表解析', () {
      const playlist = '''#EXTM3U
#EXT-X-KEY:METHOD=AES-128,URI="key.bin"
#EXTINF:2.000,
seg-1.ts''';

      final out = proxy.rewritePlaylistForTest(playlist, base);
      final keyLine = out.split('\n').firstWhere((e) => e.startsWith('#EXT-X-KEY:'));
      final uri = RegExp('URI="([^"]+)"').firstMatch(keyLine)!.group(1)!;

      expect(uri.startsWith('http://127.0.0.1:9/seg?id='), isTrue);
      expect(upstreamOf(proxy, uri), 'https://use23.playlist.ttvnw.net/v1/playlist/key.bin');

      final segmentLine = out.split('\n').firstWhere((e) => e.startsWith('http://127.0.0.1:9/seg?id='));
      expect(upstreamOf(proxy, segmentLine), 'https://use23.playlist.ttvnw.net/v1/playlist/seg-1.ts');
    });

    test('同一分片重复出现时复用同一个 id', () {
      const playlist = '''#EXTM3U
#EXTINF:2.000,
$segmentA
#EXTINF:2.000,
$segmentA''';

      final out = proxy.rewritePlaylistForTest(playlist, base);
      final ids = out
          .split('\n')
          .where((e) => e.startsWith('http://127.0.0.1:9/seg?id='))
          .map((e) => Uri.parse(e).queryParameters['id'])
          .toSet();
      expect(ids.length, 1);
      expect(ids.first, isNotNull);
    });
  });
}
