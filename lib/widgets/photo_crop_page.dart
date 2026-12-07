import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'header_background.dart';
import '../utils/friendly_error.dart';

/// Lets the user move and zoom a photo inside a circle, then asks for
/// confirmation. Returns the cropped square photo (PNG bytes), or null when
/// the user cancels.
///
/// Drag to move. Pinch, or use the mouse wheel / slider, to zoom.
class PhotoCropPage extends StatefulWidget {
  const PhotoCropPage({super.key, required this.bytes, this.title});

  final Uint8List bytes;
  final String? title;

  @override
  State<PhotoCropPage> createState() => _PhotoCropPageState();
}

class _PhotoCropPageState extends State<PhotoCropPage> {
  final _boundaryKey = GlobalKey();
  final _controller = TransformationController();
  double _zoom = 1;
  bool _working = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      final scale = _controller.value.getMaxScaleOnAxis();
      if ((scale - _zoom).abs() > 0.01 && mounted) {
        setState(() => _zoom = scale);
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Zooms around the center of the crop area.
  void _setZoom(double value, double side) {
    final current = _controller.value.getMaxScaleOnAxis();
    if (current == 0) return;
    final factor = value / current;
    final c = side / 2;
    final zoom = Matrix4.translationValues(c, c, 0)
      ..multiply(Matrix4.diagonal3Values(factor, factor, 1))
      ..multiply(Matrix4.translationValues(-c, -c, 0))
      ..multiply(_controller.value);
    _controller.value = zoom;
  }

  Future<Uint8List?> _capture(double side) async {
    final boundary =
        _boundaryKey.currentContext?.findRenderObject()
            as RenderRepaintBoundary?;
    if (boundary == null) return null;
    // About 640 px wide, enough for a profile photo.
    final image = await boundary.toImage(pixelRatio: 640 / side);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data?.buffer.asUint8List();
  }

  Future<void> _confirm(double side) async {
    if (_working) return;
    setState(() => _working = true);
    try {
      final cropped = await _capture(side);
      if (!mounted) return;
      if (cropped == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not crop the photo. Try again.')),
        );
        return;
      }
      final ok = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Use this photo?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(radius: 64, backgroundImage: MemoryImage(cropped)),
              const SizedBox(height: 12),
              const Text(
                'This is how your photo will look. Press Save changes on '
                'the profile page to keep it.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Adjust again'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Use photo'),
            ),
          ],
        ),
      );
      if (ok == true && mounted) Navigator.pop(context, cropped);
    } catch (error) {
      debugPrint('Crop failed: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not crop the photo: ${friendlyError(error)}'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: HeaderAppBar(title: Text(widget.title ?? 'Adjust photo')),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final side =
                (constraints.maxWidth < constraints.maxHeight - 170
                        ? constraints.maxWidth
                        : constraints.maxHeight - 170)
                    .clamp(160.0, 520.0)
                    .toDouble();
            return Column(
              children: [
                const SizedBox(height: 16),
                const Text(
                  'Drag to move. Pinch or scroll to zoom.',
                  style: TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: Center(
                    child: SizedBox(
                      width: side,
                      height: side,
                      child: Stack(
                        children: [
                          RepaintBoundary(
                            key: _boundaryKey,
                            child: ClipRect(
                              child: InteractiveViewer(
                                transformationController: _controller,
                                minScale: 1,
                                maxScale: 5,
                                child: SizedBox(
                                  width: side,
                                  height: side,
                                  child: Image.memory(
                                    widget.bytes,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => const Center(
                                      child: Text(
                                        'This photo cannot be opened.',
                                        style: TextStyle(color: Colors.white),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          // Circle guide (not part of the saved photo).
                          IgnorePointer(
                            child: CustomPaint(
                              size: Size(side, side),
                              painter: _CircleGuidePainter(),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Row(
                    children: [
                      const Icon(Icons.zoom_out, color: Colors.white70),
                      Expanded(
                        child: Slider(
                          value: _zoom.clamp(1.0, 5.0),
                          min: 1,
                          max: 5,
                          onChanged: (value) => _setZoom(value, side),
                        ),
                      ),
                      const Icon(Icons.zoom_in, color: Colors.white70),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Colors.white54),
                          ),
                          onPressed: _working
                              ? null
                              : () => Navigator.pop(context),
                          child: const Text('Cancel'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _working ? null : () => _confirm(side),
                          icon: _working
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.check),
                          label: const Text('Done'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _CircleGuidePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final circle = Path()..addOval(rect.deflate(2));
    final outside = Path.combine(
      PathOperation.difference,
      Path()..addRect(rect),
      circle,
    );
    canvas.drawPath(outside, Paint()..color = Colors.black54);
    canvas.drawPath(
      circle,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
