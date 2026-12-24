import 'dart:io';

import 'proxy_settings.dart';
import 'update_manifest.dart';

typedef UpdateBytesFetcher = Future<List<int>> Function(Uri uri);

class UpdateDownloadError implements Exception {
  const UpdateDownloadError(this.message);

  final String message;

  @override
  String toString() => message;
}

class UpdateIntegrityError extends UpdateDownloadError {
  const UpdateIntegrityError(this.expected, this.actual) : super('更新文件摘要不匹配');

  final String expected;
  final String actual;
}

class UpdatePackageStore {
  UpdatePackageStore({
    UpdateBytesFetcher? fetch,
    this.proxySettings = const ProxySettings(),
  }) : _fetch = fetch ?? ((uri) => _fetchHttp(uri, proxySettings));

  final UpdateBytesFetcher _fetch;
  final ProxySettings proxySettings;

  Future<File> install(UpdateManifest manifest, File target) async {
    if (manifest.url.scheme != 'https') {
      throw const FormatException('更新地址必须使用 HTTPS');
    }
    if (manifest.sha256.isEmpty) {
      throw const FormatException('更新清单缺少文件摘要');
    }
    final bytes = await _fetch(manifest.url);
    final actual = sha256Hex(bytes);
    final expected = manifest.sha256.toLowerCase();
    if (actual != expected) throw UpdateIntegrityError(expected, actual);

    await target.parent.create(recursive: true);
    final temp = File(
      '${target.path}.tmp-${DateTime.now().microsecondsSinceEpoch}',
    );
    final backup = File('${target.path}.backup');
    try {
      await temp.writeAsBytes(bytes, flush: true);
      if (await backup.exists()) await backup.delete();
      if (await target.exists()) await target.rename(backup.path);
      try {
        final installed = await temp.rename(target.path);
        if (await backup.exists()) await backup.delete();
        return installed;
      } catch (_) {
        if (await target.exists()) await target.delete();
        if (await backup.exists()) await backup.rename(target.path);
        rethrow;
      }
    } finally {
      if (await temp.exists()) await temp.delete();
      if (await backup.exists() && await target.exists()) await backup.delete();
    }
  }

  static Future<List<int>> _fetchHttp(
    Uri uri,
    ProxySettings proxySettings,
  ) async {
    if (uri.scheme != 'https') {
      throw const FormatException('更新地址必须使用 HTTPS');
    }
    final client = HttpClient();
    applyProxy(client, proxySettings);
    try {
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      final response = await request.close().timeout(
        const Duration(seconds: 30),
      );
      if (response.statusCode != HttpStatus.ok) {
        throw UpdateDownloadError('更新下载失败（HTTP ${response.statusCode}）');
      }
      return await response.fold<List<int>>(
        <int>[],
        (bytes, chunk) => bytes..addAll(chunk),
      );
    } finally {
      client.close(force: true);
    }
  }
}

String sha256Hex(List<int> input) {
  final bytes = <int>[...input, 0x80];
  while (bytes.length % 64 != 56) {
    bytes.add(0);
  }
  final bitLength = input.length * 8;
  for (var shift = 56; shift >= 0; shift -= 8) {
    bytes.add((bitLength >> shift) & 0xff);
  }
  var h0 = 0x6a09e667;
  var h1 = 0xbb67ae85;
  var h2 = 0x3c6ef372;
  var h3 = 0xa54ff53a;
  var h4 = 0x510e527f;
  var h5 = 0x9b05688c;
  var h6 = 0x1f83d9ab;
  var h7 = 0x5be0cd19;
  const k = [
    0x428a2f98,
    0x71374491,
    0xb5c0fbcf,
    0xe9b5dba5,
    0x3956c25b,
    0x59f111f1,
    0x923f82a4,
    0xab1c5ed5,
    0xd807aa98,
    0x12835b01,
    0x243185be,
    0x550c7dc3,
    0x72be5d74,
    0x80deb1fe,
    0x9bdc06a7,
    0xc19bf174,
    0xe49b69c1,
    0xefbe4786,
    0x0fc19dc6,
    0x240ca1cc,
    0x2de92c6f,
    0x4a7484aa,
    0x5cb0a9dc,
    0x76f988da,
    0x983e5152,
    0xa831c66d,
    0xb00327c8,
    0xbf597fc7,
    0xc6e00bf3,
    0xd5a79147,
    0x06ca6351,
    0x14292967,
    0x27b70a85,
    0x2e1b2138,
    0x4d2c6dfc,
    0x53380d13,
    0x650a7354,
    0x766a0abb,
    0x81c2c92e,
    0x92722c85,
    0xa2bfe8a1,
    0xa81a664b,
    0xc24b8b70,
    0xc76c51a3,
    0xd192e819,
    0xd6990624,
    0xf40e3585,
    0x106aa070,
    0x19a4c116,
    0x1e376c08,
    0x2748774c,
    0x34b0bcb5,
    0x391c0cb3,
    0x4ed8aa4a,
    0x5b9cca4f,
    0x682e6ff3,
    0x748f82ee,
    0x78a5636f,
    0x84c87814,
    0x8cc70208,
    0x90befffa,
    0xa4506ceb,
    0xbef9a3f7,
    0xc67178f2,
  ];
  int rotr(int value, int bits) =>
      ((value >>> bits) | (value << (32 - bits))) & 0xffffffff;
  int add(int a, int b) => (a + b) & 0xffffffff;
  for (var offset = 0; offset < bytes.length; offset += 64) {
    final w = List<int>.filled(64, 0);
    for (var i = 0; i < 16; i++) {
      final p = offset + i * 4;
      w[i] =
          (bytes[p] << 24) |
          (bytes[p + 1] << 16) |
          (bytes[p + 2] << 8) |
          bytes[p + 3];
    }
    for (var i = 16; i < 64; i++) {
      final s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
      final s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
      w[i] = add(add(add(w[i - 16], s0), w[i - 7]), s1);
    }
    var a = h0, b = h1, c = h2, d = h3, e = h4, f = h5, g = h6, h = h7;
    for (var i = 0; i < 64; i++) {
      final s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
      final ch = (e & f) ^ ((~e) & g);
      final temp1 = add(add(add(add(h, s1), ch), k[i]), w[i]);
      final s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final temp2 = add(s0, maj);
      h = g;
      g = f;
      f = e;
      e = add(d, temp1);
      d = c;
      c = b;
      b = a;
      a = add(temp1, temp2);
    }
    h0 = add(h0, a);
    h1 = add(h1, b);
    h2 = add(h2, c);
    h3 = add(h3, d);
    h4 = add(h4, e);
    h5 = add(h5, f);
    h6 = add(h6, g);
    h7 = add(h7, h);
  }
  return [
    h0,
    h1,
    h2,
    h3,
    h4,
    h5,
    h6,
    h7,
  ].map((value) => value.toRadixString(16).padLeft(8, '0')).join();
}
