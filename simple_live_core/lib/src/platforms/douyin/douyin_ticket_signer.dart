// 抖音弹幕发送签名器（纯 Dart NIST P-256 ECDH + HKDF-SHA256 + bd-ticket-guard）
// 协议参考来源：GPL-3.0 同源开源项目 Fy1ng/Fy1Sync（server/douyin/ticketSigner.ts、signingMaterial.ts）

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// 抖音服务端内置 P-256 未压缩公钥（65 字节 04 || X || Y）
const String kDouyinPeerPublicKeyHex =
    '0484da59433e57dcf11abee49e475e183879d1633e7085dd46bb241a2213f7e83f'
    'd9bb2f910b21cbf10a01316910876d0f240822bf02b678157fea0a86d90244e8';

/// 抖音 Web 登录提取的发送签名凭证材料
class DouyinSigningMaterial {
  final String ticket;
  final String tsSign;
  final String clientCert;
  final String privateKeyPem;
  final String? userAgent;
  final String? publicKeyPem;

  const DouyinSigningMaterial({
    required this.ticket,
    required this.tsSign,
    this.clientCert = '',
    required this.privateKeyPem,
    this.userAgent,
    this.publicKeyPem,
  });

  static final RegExp _controlChars = RegExp(r'[\x00-\x1f\x7f]');

  /// 从属性映射解析并校验签名材料（私钥合法且与 clientCert 一致）
  static DouyinSigningMaterial? fromMap(Map<String, dynamic> map) {
    final ticket = (map['ticket'] as String?)?.trim() ?? '';
    final tsSign =
        (map['tsSign'] as String? ?? map['ts_sign'] as String?)?.trim() ?? '';
    final clientCert = (map['clientCert'] as String? ??
            map['clientCertificate'] as String? ??
            map['client_cert'] as String?)
        ?.trim() ??
        '';
    final privateKeyPem = (map['privateKeyPem'] as String? ??
            map['private_key'] as String?)
        ?.trim() ??
        '';
    final userAgent = (map['userAgent'] as String?)?.trim();
    final publicKeyPem = (map['publicKeyPem'] as String?)?.trim();

    // 基础字段格式校验
    if (ticket.isEmpty ||
        ticket.length > 4096 ||
        _controlChars.hasMatch(ticket)) {
      return null;
    }
    if (tsSign.isEmpty ||
        tsSign.length > 8192 ||
        _controlChars.hasMatch(tsSign) ||
        !(tsSign.startsWith('ts.1') || tsSign.startsWith('ts.2'))) {
      return null;
    }
    if (privateKeyPem.isEmpty || privateKeyPem.length > 8192) {
      return null;
    }
    if (clientCert.isNotEmpty &&
        (clientCert.length > 8192 || _controlChars.hasMatch(clientCert))) {
      return null;
    }

    // 解析私钥并派生未压缩公钥，校验与 clientCert 绑定关系
    try {
      final privateKeyD = DouyinTicketSigner.parseEcPrivateKeyPem(privateKeyPem);
      final rawPublicKeyB64 = base64Encode(
        DouyinTicketSigner.derivePublicKeyUncompressed(privateKeyD),
      );
      if (clientCert.isNotEmpty && clientCert != 'pub.$rawPublicKeyB64') {
        return null;
      }

      return DouyinSigningMaterial(
        ticket: ticket,
        tsSign: tsSign,
        clientCert: clientCert.isNotEmpty ? clientCert : 'pub.$rawPublicKeyB64',
        privateKeyPem: privateKeyPem,
        userAgent: (userAgent != null && userAgent.isNotEmpty) ? userAgent : null,
        publicKeyPem:
            (publicKeyPem != null && publicKeyPem.isNotEmpty) ? publicKeyPem : null,
      );
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'ticket': ticket,
        'tsSign': tsSign,
        'clientCert': clientCert,
        'privateKeyPem': privateKeyPem,
        if (userAgent != null && userAgent!.isNotEmpty) 'userAgent': userAgent,
        if (publicKeyPem != null && publicKeyPem!.isNotEmpty)
          'publicKeyPem': publicKeyPem,
      };
}

/// Jacobian 坐标下的椭圆曲线点，用于避免标量乘循环中重复求模逆
class _JacobianPoint {
  final BigInt x;
  final BigInt y;
  final BigInt z;
  final bool isInfinity;

  const _JacobianPoint(this.x, this.y, this.z) : isInfinity = false;

  const _JacobianPoint._withFlags(this.x, this.y, this.z, this.isInfinity);

  static final _JacobianPoint infinity =
      _JacobianPoint._withFlags(BigInt.zero, BigInt.zero, BigInt.zero, true);
}

/// ASN.1 DER 单节点解析结果
class _DerElement {
  final int tag;
  final Uint8List content;
  final int nextOffset;

  const _DerElement(this.tag, this.content, this.nextOffset);
}

/// 抖音纯 Dart NIST P-256 (prime256v1) ECDH + HKDF-SHA256 + bd-ticket-guard 签名器
class DouyinTicketSigner {
  DouyinTicketSigner._();

  // NIST P-256 (secp256r1 / prime256v1) 曲线标准参数
  static final BigInt _p = BigInt.parse(
    'ffffffff00000001000000000000000000000000ffffffffffffffffffffffff',
    radix: 16,
  );
  static final BigInt _a = _p - BigInt.from(3);
  static final BigInt _b = BigInt.parse(
    '5ac635d8aa3a93e7b3ebbd55769886bc651d06b0cc53b0f63bce3c3e27d2604b',
    radix: 16,
  );
  static final BigInt _n = BigInt.parse(
    'ffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551',
    radix: 16,
  );
  static final BigInt _gx = BigInt.parse(
    '6b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296',
    radix: 16,
  );
  static final BigInt _gy = BigInt.parse(
    '4fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5',
    radix: 16,
  );

  // ASN.1 OID 字节序列：id-ecPublicKey (1.2.840.10045.2.1) 与 prime256v1 (1.2.840.10045.3.1.7)
  static const List<int> _oidEcPublicKey = [0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01];
  static const List<int> _oidPrime256v1 = [0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07];

  // 有效秒级时间戳边界（2020-01-01 ~ 2100-01-01，防止误传毫秒值）
  static const int _minTimestampSec = 1577836800;
  static const int _maxTimestampSec = 4102444800;

  static final Uint8List _defaultPeerPublicKey = hexToBytes(kDouyinPeerPublicKeyHex);

  /// 十六进制字符串转字节数组
  static Uint8List hexToBytes(String hex) {
    final cleaned = hex.trim();
    if (cleaned.length.isOdd) {
      throw const FormatException('十六进制字符串长度必须为偶数');
    }
    final out = Uint8List(cleaned.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = int.parse(cleaned.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }

  /// 字节数组转小写十六进制字符串
  static String bytesToHex(List<int> bytes) {
    final buffer = StringBuffer();
    for (final b in bytes) {
      buffer.write((b & 0xff).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  /// 由私钥标量 d 派生 P-256 未压缩公钥（65 字节：04 || X(32) || Y(32)）
  static Uint8List derivePublicKeyUncompressed(BigInt privateKeyD) {
    _validatePrivateKey(privateKeyD);
    final basePoint = _JacobianPoint(_gx, _gy, BigInt.one);
    final pub = _scalarMultiply(privateKeyD, basePoint);
    final affine = _toAffine(pub);

    final out = Uint8List(65);
    out[0] = 0x04;
    out.setAll(1, _bigIntToBytes32(affine.$1));
    out.setAll(33, _bigIntToBytes32(affine.$2));
    return out;
  }

  /// 计算 NIST P-256 ECDH 共享密钥（32 字节大端 X 坐标）
  static Uint8List computeEcdhSharedSecret(
    BigInt privateKeyD,
    Uint8List peerUncompressed65,
  ) {
    _validatePrivateKey(privateKeyD);
    if (peerUncompressed65.length != 65 || peerUncompressed65[0] != 0x04) {
      throw ArgumentError('对端公钥必须为 65 字节未压缩格式（0x04 开头）');
    }

    // 提取并校验对端公钥点位于 P-256 曲线上
    final px = _bytesToBigInt(peerUncompressed65.sublist(1, 33));
    final py = _bytesToBigInt(peerUncompressed65.sublist(33, 65));
    if (!_isOnCurve(px, py)) {
      throw ArgumentError('对端公钥点不在 NIST P-256 曲线上');
    }

    final shared = _scalarMultiply(privateKeyD, _JacobianPoint(px, py, BigInt.one));
    final affine = _toAffine(shared);
    return _bigIntToBytes32(affine.$1);
  }

  /// 解析 PKCS#8（BEGIN PRIVATE KEY）或 SEC1（BEGIN EC PRIVATE KEY）格式的 P-256 私钥 PEM
  static BigInt parseEcPrivateKeyPem(String pem) {
    final trimmed = pem.trim();
    final isPkcs8 = trimmed.contains('-----BEGIN PRIVATE KEY-----') &&
        trimmed.contains('-----END PRIVATE KEY-----');
    final isSec1 = trimmed.contains('-----BEGIN EC PRIVATE KEY-----') &&
        trimmed.contains('-----END EC PRIVATE KEY-----');
    if (!isPkcs8 && !isSec1) {
      throw const FormatException('不支持的 EC 私钥 PEM 格式');
    }

    // 去除 PEM 头尾与空白后做 Base64 解码
    final base64Body = trimmed
        .replaceAll(RegExp(r'-----BEGIN [A-Z0-9 ]+-----'), '')
        .replaceAll(RegExp(r'-----END [A-Z0-9 ]+-----'), '')
        .replaceAll(RegExp(r'\s+'), '');
    final der = base64Decode(base64Body);

    final BigInt d;
    if (isPkcs8) {
      d = _parsePkcs8EcPrivateKey(der);
    } else {
      d = _parseSec1EcPrivateKey(der);
    }

    _validatePrivateKey(d);
    return d;
  }

  /// RFC 5869 HKDF-SHA256 密钥派生（salt 为空时使用 32 字节全 0）
  static Uint8List hkdfSha256(
    Uint8List ikm, {
    Uint8List? salt,
    Uint8List? info,
    int length = 32,
  }) {
    if (length <= 0 || length > 255 * 32) {
      throw ArgumentError('HKDF 输出长度超出合法范围: $length');
    }

    // 步骤 1：Extract 阶段，计算 PRK = HMAC-SHA256(salt, ikm)
    final effectiveSalt =
        (salt == null || salt.isEmpty) ? Uint8List(32) : salt;
    final prk = Hmac(sha256, effectiveSalt).convert(ikm).bytes;

    // 步骤 2：Expand 阶段，按块迭代计算 T(i) = HMAC-SHA256(PRK, T(i-1) || info || counter)
    final effectiveInfo = info ?? Uint8List(0);
    final okm = Uint8List(length);
    var previous = const <int>[];
    var written = 0;
    var counter = 1;

    while (written < length) {
      final input = Uint8List(previous.length + effectiveInfo.length + 1);
      input.setAll(0, previous);
      input.setAll(previous.length, effectiveInfo);
      input[input.length - 1] = counter;

      previous = Hmac(sha256, prk).convert(input).bytes;
      final copyLen =
          (length - written) < previous.length ? (length - written) : previous.length;
      okm.setRange(written, written + copyLen, previous);
      written += copyLen;
      counter++;
    }

    return okm;
  }

  /// 生成抖音请求保护头（bd-ticket-guard-*）
  static Map<String, String> signTicketHeaders({
    required DouyinSigningMaterial material,
    required String urlPath,
    required int timestampSec,
    Uint8List? peerPublicKey,
  }) {
    _validateTimestamp(timestampSec);

    // 派生本地公钥、ECDH 共享密钥与 HKDF 对称密钥
    final privateKeyD = parseEcPrivateKeyPem(material.privateKeyPem);
    final rawPublicKeyB64 = base64Encode(derivePublicKeyUncompressed(privateKeyD));
    final hkdfKey = _deriveHmacKey(privateKeyD, peerPublicKey);

    // 构造规范待签字符串并计算 HMAC-SHA256
    final raw = 'ticket=${material.ticket}&path=$urlPath&timestamp=$timestampSec';
    final reqSign = base64Encode(Hmac(sha256, hkdfKey).convert(utf8.encode(raw)).bytes);

    final payload = <String, dynamic>{
      'ts_sign': material.tsSign,
      'req_content': 'ticket,path,timestamp',
      'req_sign': reqSign,
      'timestamp': timestampSec,
      't_trust': 1,
    };

    return <String, String>{
      'bd-ticket-guard-ree-public-key': rawPublicKeyB64,
      'bd-ticket-guard-web-version': material.tsSign.startsWith('ts.1') ? '1' : '2',
      'bd-ticket-guard-web-sign-type': '1',
      'bd-ticket-guard-version': '2',
      'bd-ticket-guard-client-data': base64Encode(utf8.encode(jsonEncode(payload))),
    };
  }

  /// 生成抖音 PageGuard Cookie 对（bd-web-sign-page-guard=...）
  static String signPageGuardCookie({
    required DouyinSigningMaterial material,
    required int timestampSec,
    String domain = 'live.douyin.com',
    Uint8List? peerPublicKey,
  }) {
    _validateTimestamp(timestampSec);

    final privateKeyD = parseEcPrivateKeyPem(material.privateKeyPem);
    final rawPublicKeyB64 = base64Encode(derivePublicKeyUncompressed(privateKeyD));
    final hkdfKey = _deriveHmacKey(privateKeyD, peerPublicKey);

    // 计算基于 domain 的 PageGuard 签名
    final raw = 'ticket=${material.ticket}&domain=$domain&timestamp=$timestampSec';
    final reqSign = base64Encode(Hmac(sha256, hkdfKey).convert(utf8.encode(raw)).bytes);

    final payload = <String, dynamic>{
      'ts_sign': material.tsSign,
      'web_version': material.tsSign.startsWith('ts.1') ? '1' : '2',
      'ree_public_key': rawPublicKeyB64,
      'web_sign_type': '1',
      'req_content': 'ticket,domain,timestamp',
      'req_sign': reqSign,
      'timestamp': timestampSec,
      't_trust': 1,
    };
    final encoded = base64Encode(utf8.encode(jsonEncode(payload)));
    return 'bd-web-sign-page-guard=${Uri.encodeComponent(encoded)}';
  }

  /// 组合 ECDH 与 HKDF-SHA256 派生 32 字节 HMAC 密钥
  static Uint8List _deriveHmacKey(BigInt privateKeyD, Uint8List? peerPublicKey) {
    final peer = peerPublicKey ?? _defaultPeerPublicKey;
    final shared = computeEcdhSharedSecret(privateKeyD, peer);
    return hkdfSha256(shared);
  }

  static void _validatePrivateKey(BigInt d) {
    if (d <= BigInt.zero || d >= _n) {
      throw ArgumentError('EC 私钥标量不在合法区间 [1, n-1]');
    }
  }

  static void _validateTimestamp(int timestampSec) {
    if (timestampSec < _minTimestampSec || timestampSec >= _maxTimestampSec) {
      throw ArgumentError('签名时间戳必须为合法秒级 Unix 时间戳: $timestampSec');
    }
  }

  // ==================== NIST P-256 椭圆曲线算术 ====================

  static bool _isOnCurve(BigInt x, BigInt y) {
    if (x < BigInt.zero || x >= _p || y < BigInt.zero || y >= _p) {
      return false;
    }
    final lhs = (y * y) % _p;
    final rhs = (x * x * x + _a * x + _b) % _p;
    return lhs == rhs;
  }

  /// Jacobian 坐标倍点运算（针对 a = -3 mod p 优化）
  static _JacobianPoint _double(_JacobianPoint point) {
    if (point.isInfinity || point.y == BigInt.zero) {
      return _JacobianPoint.infinity;
    }

    final x1 = point.x;
    final y1 = point.y;
    final z1 = point.z;

    final delta = (z1 * z1) % _p;
    final gamma = (y1 * y1) % _p;
    final beta = (x1 * gamma) % _p;
    final alpha = (BigInt.from(3) * (x1 - delta) * (x1 + delta)) % _p;

    final x3 = (alpha * alpha - BigInt.from(8) * beta) % _p;
    final z3 = (BigInt.two * y1 * z1) % _p;
    final y3 = (alpha * (BigInt.from(4) * beta - x3) -
            BigInt.from(8) * ((gamma * gamma) % _p)) %
        _p;

    return _JacobianPoint(x3, y3, z3);
  }

  /// Jacobian 坐标点加运算
  static _JacobianPoint _add(_JacobianPoint p, _JacobianPoint q) {
    if (p.isInfinity) return q;
    if (q.isInfinity) return p;

    final z1z1 = (p.z * p.z) % _p;
    final z2z2 = (q.z * q.z) % _p;
    final u1 = (p.x * z2z2) % _p;
    final u2 = (q.x * z1z1) % _p;
    final s1 = (p.y * q.z * z2z2) % _p;
    final s2 = (q.y * p.z * z1z1) % _p;

    if (u1 == u2) {
      if (s1 != s2) {
        return _JacobianPoint.infinity;
      }
      return _double(p);
    }

    final h = (u2 - u1) % _p;
    final r = (s2 - s1) % _p;
    final hh = (h * h) % _p;
    final hhh = (h * hh) % _p;
    final v = (u1 * hh) % _p;

    final x3 = (r * r - hhh - BigInt.two * v) % _p;
    final y3 = (r * (v - x3) - s1 * hhh) % _p;
    final z3 = (p.z * q.z * h) % _p;

    return _JacobianPoint(x3, y3, z3);
  }

  /// 标量乘 k * P（二进制展开法）
  static _JacobianPoint _scalarMultiply(BigInt k, _JacobianPoint point) {
    var result = _JacobianPoint.infinity;
    var addend = point;
    var scalar = k;

    while (scalar > BigInt.zero) {
      if (scalar.isOdd) {
        result = _add(result, addend);
      }
      addend = _double(addend);
      scalar >>= 1;
    }

    return result;
  }

  /// Jacobian 坐标转仿射坐标 (x, y)
  static (BigInt, BigInt) _toAffine(_JacobianPoint point) {
    if (point.isInfinity || point.z == BigInt.zero) {
      throw StateError('椭圆曲线运算结果为无穷远点');
    }
    final zInv = point.z.modInverse(_p);
    final zInv2 = (zInv * zInv) % _p;
    final zInv3 = (zInv2 * zInv) % _p;
    return ((point.x * zInv2) % _p, (point.y * zInv3) % _p);
  }

  static Uint8List _bigIntToBytes32(BigInt value) {
    final out = Uint8List(32);
    var temp = value;
    for (var i = 31; i >= 0; i--) {
      out[i] = (temp & BigInt.from(0xff)).toInt();
      temp >>= 8;
    }
    return out;
  }

  static BigInt _bytesToBigInt(List<int> bytes) {
    var result = BigInt.zero;
    for (final b in bytes) {
      result = (result << 8) | BigInt.from(b & 0xff);
    }
    return result;
  }

  // ==================== ASN.1 DER 私钥解析 ====================

  /// 解析 PKCS#8 PrivateKeyInfo，校验算法 OID 后解包内层 SEC1 ECPrivateKey
  static BigInt _parsePkcs8EcPrivateKey(Uint8List der) {
    final seq = _readDer(der, 0, der.length);
    if (seq.tag != 0x30) {
      throw const FormatException('PKCS#8 顶层非 SEQUENCE');
    }

    // 1. version INTEGER (0)
    final ver = _readDer(seq.content, 0, seq.content.length);
    if (ver.tag != 0x02 || ver.content.length != 1 || ver.content[0] != 0) {
      throw const FormatException('PKCS#8 版本号非法');
    }

    // 2. AlgorithmIdentifier SEQUENCE { id-ecPublicKey, prime256v1 }
    final alg = _readDer(seq.content, ver.nextOffset, seq.content.length);
    if (alg.tag != 0x30) {
      throw const FormatException('PKCS#8 算法标识非 SEQUENCE');
    }
    final oidAlg = _readDer(alg.content, 0, alg.content.length);
    final oidCurve = _readDer(alg.content, oidAlg.nextOffset, alg.content.length);
    if (oidAlg.tag != 0x06 ||
        !_bytesEqual(oidAlg.content, _oidEcPublicKey) ||
        oidCurve.tag != 0x06 ||
        !_bytesEqual(oidCurve.content, _oidPrime256v1)) {
      throw const FormatException('仅支持 prime256v1 (NIST P-256) EC 私钥');
    }

    // 3. privateKey OCTET STRING（内部为 SEC1 ECPrivateKey）
    final inner = _readDer(seq.content, alg.nextOffset, seq.content.length);
    if (inner.tag != 0x04) {
      throw const FormatException('PKCS#8 私钥容器非 OCTET STRING');
    }
    return _parseSec1EcPrivateKey(inner.content);
  }

  /// 解析 SEC1 ECPrivateKey SEQUENCE
  static BigInt _parseSec1EcPrivateKey(Uint8List der) {
    final seq = _readDer(der, 0, der.length);
    if (seq.tag != 0x30) {
      throw const FormatException('SEC1 顶层非 SEQUENCE');
    }

    // 1. version INTEGER (1)
    final ver = _readDer(seq.content, 0, seq.content.length);
    if (ver.tag != 0x02 || ver.content.length != 1 || ver.content[0] != 1) {
      throw const FormatException('SEC1 ECPrivateKey 版本号非法');
    }

    // 2. privateKey OCTET STRING（1..32 字节大端标量）
    final keyOctet = _readDer(seq.content, ver.nextOffset, seq.content.length);
    if (keyOctet.tag != 0x04 ||
        keyOctet.content.isEmpty ||
        keyOctet.content.length > 32) {
      throw const FormatException('SEC1 私钥字节长度非法');
    }

    // 3. 若携带可选 [0] ECParameters，校验其为 prime256v1
    var pos = keyOctet.nextOffset;
    while (pos < seq.content.length) {
      final elem = _readDer(seq.content, pos, seq.content.length);
      if (elem.tag == 0xa0) {
        final curveOid = _readDer(elem.content, 0, elem.content.length);
        if (curveOid.tag != 0x06 || !_bytesEqual(curveOid.content, _oidPrime256v1)) {
          throw const FormatException('SEC1 曲线参数非 prime256v1');
        }
      }
      pos = elem.nextOffset;
    }

    return _bytesToBigInt(keyOctet.content);
  }

  static _DerElement _readDer(Uint8List data, int offset, int end) {
    if (offset + 2 > end) {
      throw const FormatException('ASN.1 DER 数据截断');
    }
    final tag = data[offset++];
    final firstLen = data[offset++];
    final int length;
    if (firstLen < 0x80) {
      length = firstLen;
    } else {
      final numBytes = firstLen & 0x7f;
      if (numBytes == 0 || numBytes > 4 || offset + numBytes > end) {
        throw const FormatException('ASN.1 DER 长度字段非法');
      }
      var acc = 0;
      for (var i = 0; i < numBytes; i++) {
        acc = (acc << 8) | data[offset++];
      }
      length = acc;
    }
    if (offset + length > end) {
      throw const FormatException('ASN.1 DER 内容超出边界');
    }
    return _DerElement(
      tag,
      Uint8List.sublistView(data, offset, offset + length),
      offset + length,
    );
  }

  static bool _bytesEqual(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
