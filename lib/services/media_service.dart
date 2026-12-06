import 'dart:convert';
import 'dart:ui' as ui;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:image/image.dart' as img;

/// Uploads photos and documents.
///
/// Firebase Storage only works on the Blaze plan. When Storage refuses the
/// upload (free Spark plan), small files are saved in Firestore instead, in
/// the `media` collection, and the returned link starts with `media:`.
/// [appImageProvider] shows both kinds of links.
class MediaService {
  MediaService._();

  /// Firestore documents can hold at most 1 MiB, and base64 adds a third.
  static const int maxFirestoreBytes = 700 * 1024;

  static bool isImageExtension(String ext) =>
      const {'jpg', 'jpeg', 'png', 'webp', 'gif'}.contains(ext.toLowerCase());

  /// Shrinks large photos to at most [maxSide] px and JPEG quality 70-75.
  /// Other files are returned unchanged.
  static Future<(Uint8List, String)> compress(
    Uint8List bytes,
    String extension, {
    int maxSide = 1280,
  }) async {
    if (!isImageExtension(extension) || bytes.length <= 300 * 1024) {
      return (bytes, extension);
    }
    // Fast path: the platform decoder (browser/Android) resizes while
    // decoding, so only the small image is encoded in Dart.
    try {
      final result = await _shrinkFast(bytes, maxSide);
      if (result != null && result.length < bytes.length) {
        return (result, 'jpg');
      }
    } catch (error) {
      debugPrint('Fast photo resize failed: $error');
    }
    try {
      final result = await compute(_shrink, bytes);
      if (result != null && result.length < bytes.length) {
        return (result, 'jpg');
      }
    } catch (_) {
      // Keep the original if the image cannot be decoded.
    }
    return (bytes, extension);
  }

  static Future<Uint8List?> _shrinkFast(Uint8List bytes, int maxSide) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    final w = descriptor.width, h = descriptor.height;
    if (w <= 0 || h <= 0) return null;
    final scale = (w > h ? w : h) > maxSide ? maxSide / (w > h ? w : h) : 1.0;
    final codec = await descriptor.instantiateCodec(
      targetWidth: (w * scale).round(),
      targetHeight: (h * scale).round(),
    );
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final width = image.width, height = image.height;
    image.dispose();
    codec.dispose();
    descriptor.dispose();
    buffer.dispose();
    if (rgba == null) return null;
    final small = img.Image.fromBytes(
      width: width,
      height: height,
      bytes: rgba.buffer,
      numChannels: 4,
    );
    return Uint8List.fromList(img.encodeJpg(small, quality: 75));
  }

  /// Firebase Storage needs the Blaze plan. On the free Spark plan every
  /// upload first waited for Storage to fail, which made saving slow and
  /// sometimes lost registration documents when people closed the app.
  /// Set this to true only after upgrading the project to Blaze.
  static const bool useFirebaseStorage = false;

  /// After the first refusal the app stops trying Storage.
  static bool _storageUnavailable = !useFirebaseStorage;

  static Uint8List? _shrink(Uint8List bytes) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return null;
    final resized = decoded.width > 1280 || decoded.height > 1280
        ? img.copyResize(
            decoded,
            width: decoded.width >= decoded.height ? 1280 : null,
            height: decoded.height > decoded.width ? 1280 : null,
          )
        : decoded;
    return Uint8List.fromList(img.encodeJpg(resized, quality: 70));
  }

  static String contentTypeFor(String ext) => switch (ext.toLowerCase()) {
    'jpg' || 'jpeg' => 'image/jpeg',
    'png' => 'image/png',
    'gif' => 'image/gif',
    'webp' => 'image/webp',
    'pdf' => 'application/pdf',
    'doc' => 'application/msword',
    'docx' =>
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    _ => 'application/octet-stream',
  };

  /// Uploads [bytes] and returns a link for it.
  ///
  /// [mediaId] must be unique for this file (it is reused on retries so a
  /// file is never stored twice). [private] files (ID documents) can only
  /// be read by the owner and the admin.
  static Future<String> upload({
    required String storagePath,
    required String mediaId,
    required Uint8List bytes,
    required String extension,
    bool private = false,
    int maxSide = 1280,
  }) async {
    final (data, ext) = await compress(bytes, extension, maxSide: maxSide);
    final contentType = contentTypeFor(ext);
    if (!_storageUnavailable) {
      try {
        final storage = FirebaseStorage.instance;
        // The SDK retries for up to 10 minutes by default; that made the
        // Save button spin for a long time on the free Spark plan.
        storage.setMaxUploadRetryTime(const Duration(seconds: 5));
        storage.setMaxOperationRetryTime(const Duration(seconds: 5));
        final ref = storage.ref(storagePath);
        await ref
            .putData(data, SettableMetadata(contentType: contentType))
            .timeout(const Duration(seconds: 10));
        return await ref.getDownloadURL().timeout(const Duration(seconds: 5));
      } catch (storageError) {
        _storageUnavailable = true;
        debugPrint('Storage upload failed, using Firestore: $storageError');
      }
    }
    if (data.length > maxFirestoreBytes) {
      throw MediaTooLargeException(data.length);
    }
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      throw StateError('Please log in again before uploading.');
    }
    final safeId = mediaId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    await FirebaseFirestore.instance.collection('media').doc(safeId).set({
      'ownerUid': uid,
      'private': private,
      'contentType': contentType,
      'size': data.length,
      'data': base64Encode(data),
      'createdAt': FieldValue.serverTimestamp(),
    });
    return 'media:$safeId';
  }

  static final Map<String, Uint8List> _cache = {};

  /// Reads the bytes of a `media:` link. Use [appImageProvider] to show it.
  static Future<Uint8List> loadBytes(String link) async {
    final id = link.substring('media:'.length);
    final cached = _cache[id];
    if (cached != null) return cached;
    final doc = await FirebaseFirestore.instance
        .collection('media')
        .doc(id)
        .get();
    final data = doc.data()?['data'];
    if (data is! String) throw StateError('This file is no longer available.');
    final bytes = base64Decode(data);
    _cache[id] = bytes;
    return bytes;
  }
}

class MediaTooLargeException implements Exception {
  MediaTooLargeException(this.bytes);
  final int bytes;

  @override
  String toString() =>
      'This file is too large (${(bytes / 1024).round()} KB). Without the '
      'Firebase Blaze plan, files must be under '
      '${MediaService.maxFirestoreBytes ~/ 1024} KB. Use a photo (JPG/PNG) '
      'instead of a PDF or Word file.';
}

/// Image provider that understands both normal URLs and `media:` links.
ImageProvider appImageProvider(String url) {
  if (url.startsWith('media:')) return MediaImageProvider(url);
  return NetworkImage(url);
}

class MediaImageProvider extends ImageProvider<MediaImageProvider> {
  const MediaImageProvider(this.link);
  final String link;

  @override
  Future<MediaImageProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<MediaImageProvider>(this);

  @override
  ImageStreamCompleter loadImage(
    MediaImageProvider key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _load(decode),
      scale: 1,
      debugLabel: link,
    );
  }

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final bytes = await MediaService.loadBytes(link);
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    return decode(buffer);
  }

  @override
  bool operator ==(Object other) =>
      other is MediaImageProvider && other.link == link;

  @override
  int get hashCode => link.hashCode;
}
