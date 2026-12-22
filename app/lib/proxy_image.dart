import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'proxy_settings.dart';

const _imageTimeout = Duration(seconds: 20);
const _maxImageBytes = 16 * 1024 * 1024;

class ProxyImage extends StatefulWidget {
  const ProxyImage({
    super.key,
    required this.url,
    required this.settings,
    this.fit,
    this.alignment = Alignment.center,
    this.cacheWidth,
    this.excludeFromSemantics = false,
    this.placeholder,
    this.errorBuilder,
  });

  final Uri url;
  final ProxySettings settings;
  final BoxFit? fit;
  final AlignmentGeometry alignment;
  final int? cacheWidth;
  final bool excludeFromSemantics;
  final Widget? placeholder;
  final Widget Function(BuildContext, Object, StackTrace?)? errorBuilder;

  @override
  State<ProxyImage> createState() => _ProxyImageState();
}

class _ProxyImageState extends State<ProxyImage> {
  Future<Uint8List>? _image;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void didUpdateWidget(covariant ProxyImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        !_sameSettings(oldWidget.settings, widget.settings)) {
      _refresh();
    }
  }

  void _refresh() {
    _image = widget.settings.mode == ProxyMode.system
        ? null
        : fetchProxyImage(widget.url, widget.settings);
  }

  @override
  Widget build(BuildContext context) {
    if (_image == null) {
      return Image.network(
        widget.url.toString(),
        fit: widget.fit,
        alignment: widget.alignment,
        cacheWidth: widget.cacheWidth,
        excludeFromSemantics: widget.excludeFromSemantics,
        errorBuilder: widget.errorBuilder,
      );
    }
    return FutureBuilder<Uint8List>(
      future: _image,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return widget.errorBuilder?.call(
                context,
                snapshot.error!,
                snapshot.stackTrace,
              ) ??
              _failure;
        }
        if (!snapshot.hasData) return widget.placeholder ?? _loading;
        return Image.memory(
          snapshot.requireData,
          fit: widget.fit,
          alignment: widget.alignment,
          cacheWidth: widget.cacheWidth,
          excludeFromSemantics: widget.excludeFromSemantics,
          gaplessPlayback: true,
          errorBuilder: widget.errorBuilder,
        );
      },
    );
  }

  Widget get _loading => const ColoredBox(
    color: Color(0xff322723),
    child: Center(child: Icon(Icons.movie_outlined)),
  );

  Widget get _failure => const ColoredBox(
    color: Color(0xff322723),
    child: Center(child: Icon(Icons.broken_image_outlined)),
  );
}

Future<Uint8List> fetchProxyImage(Uri url, ProxySettings settings) async {
  if (url.scheme != 'http' && url.scheme != 'https') {
    throw const ProxyImageException('封面地址无效');
  }

  final client = HttpClient()..autoUncompress = false;
  applyProxy(client, settings);
  try {
    final request = await client.getUrl(url).timeout(_imageTimeout);
    request.headers.set(
      HttpHeaders.acceptHeader,
      'image/avif,image/webp,image/*',
    );
    request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    final response = await request.close().timeout(_imageTimeout);
    if (response.statusCode < HttpStatus.ok ||
        response.statusCode >= HttpStatus.multipleChoices) {
      throw const ProxyImageException('封面请求失败');
    }

    final bytes = BytesBuilder(copy: false);
    var length = 0;
    await for (final chunk in response.timeout(_imageTimeout)) {
      length += chunk.length;
      if (length > _maxImageBytes) {
        throw const ProxyImageException('封面文件过大');
      }
      bytes.add(chunk);
    }
    if (length == 0) throw const ProxyImageException('封面内容为空');
    return bytes.takeBytes();
  } on ProxyImageException {
    rethrow;
  } catch (_) {
    throw const ProxyImageException('封面请求失败，请检查代理或网络');
  } finally {
    client.close(force: true);
  }
}

bool _sameSettings(ProxySettings a, ProxySettings b) =>
    a.mode == b.mode &&
    a.host == b.host &&
    a.port == b.port &&
    a.username == b.username &&
    a.password == b.password;

class ProxyImageException implements Exception {
  const ProxyImageException(this.message);

  final String message;

  @override
  String toString() => message;
}
