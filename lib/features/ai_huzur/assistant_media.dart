import 'package:flutter/services.dart';
import 'assistant_guide.dart';

class AssistantMedia {
  static const _native = MethodChannel('com.ilahi.tefekkur/native_bridge');

  /// ImageIO detects the input container, normalizes EXIF orientation and
  /// encodes one RGB image. Never guess a MIME type from a temporary file name.
  static Future<Uint8List> jpeg(Uint8List input) async {
    const maxBytes = 15 * 1024 * 1024;
    if (input.isEmpty || input.length > maxBytes) throw SourceProblem.image;
    try {
      final bytes = await _native
          .invokeMethod<Uint8List>('prepareAssistantImage', input)
          .timeout(const Duration(seconds: 15));
      if (bytes != null &&
          bytes.length >= 6 &&
          bytes.length <= maxBytes &&
          bytes[0] == 255 &&
          bytes[1] == 216 &&
          bytes[2] == 255 &&
          bytes[bytes.length - 2] == 255 &&
          bytes.last == 217) {
        return bytes;
      }
    } on Exception {
      throw SourceProblem.image;
    }
    throw SourceProblem.image;
  }

  static Future<bool> openRevision(String key) async {
    final m = RegExp(r'^wiki:(tr|ar|en):([1-9]\d{0,11}):([1-9]\d{0,11})$')
        .firstMatch(key);
    if (m == null) return false;
    return await _native.invokeMethod<bool>('openWikiRevision', {
          'lang': m[1],
          'page': int.parse(m[2]!),
          'revision': int.parse(m[3]!),
        }).timeout(const Duration(seconds: 8)) ??
        false;
  }
}
