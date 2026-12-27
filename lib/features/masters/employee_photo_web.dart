import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

class CompressedEmployeePhoto {
  const CompressedEmployeePhoto({
    required this.bytes,
    required this.mimeType,
    required this.extension,
  });

  final Uint8List bytes;
  final String mimeType;
  final String extension;
}

bool isValidEmployeePhotoBytes(Uint8List bytes) {
  if (bytes.length < 12 || bytes.length > 153600) return false;
  final isJpeg = bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF;
  final isWebp = bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50;
  return isJpeg || isWebp;
}

Uint8List? _decodeDataUrl(String dataUrl) {
  final idx = dataUrl.indexOf(',');
  if (idx < 0) return null;
  try {
    return base64Decode(dataUrl.substring(idx + 1));
  } catch (_) {
    return null;
  }
}

/// Center-crops any HTML drawable source to 400×400 px and compresses to
/// WebP (preferred) or JPEG (fallback), staying strictly <= 150 KB.
CompressedEmployeePhoto? _cropAndCompressFromCanvas(
  web.HTMLCanvasElement canvas,
) {
  const maxBytes = 153600;
  for (final mime in ['image/webp', 'image/jpeg']) {
    final ext = mime == 'image/webp' ? 'webp' : 'jpg';
    for (final q in [0.82, 0.72, 0.62, 0.50, 0.38]) {
      final url = canvas.toDataURL(mime, q.toJS);
      // Confirm browser actually encoded requested mime (Safari falls back to PNG).
      if (!url.startsWith('data:$mime;base64,')) break;
      final bytes = _decodeDataUrl(url);
      if (bytes != null && bytes.length <= maxBytes && isValidEmployeePhotoBytes(bytes)) {
        return CompressedEmployeePhoto(
          bytes: bytes,
          mimeType: mime,
          extension: ext,
        );
      }
    }
  }
  return null;
}

/// Compresses uploaded image bytes to 400×400 square WebP/JPEG (<= 150 KB),
/// stripping all original EXIF/metadata via Canvas re-encoding.
Future<CompressedEmployeePhoto?> compressEmployeePhotoBytes(Uint8List raw) async {
  if (raw.isEmpty) return null;
  final blobParts = <JSAny>[raw.toJS].toJS;
  final blob = web.Blob(blobParts);
  final objUrl = web.URL.createObjectURL(blob);
  final img = web.HTMLImageElement();
  final completer = Completer<bool>();

  img.onload = ((web.Event _) {
    if (!completer.isCompleted) completer.complete(true);
  }).toJS;
  img.onerror = ((web.Event _) {
    if (!completer.isCompleted) completer.complete(false);
  }).toJS;
  img.src = objUrl;

  final ok = await completer.future.timeout(
    const Duration(seconds: 8),
    onTimeout: () => false,
  );
  web.URL.revokeObjectURL(objUrl);
  if (!ok || img.naturalWidth <= 0 || img.naturalHeight <= 0) return null;

  final w = img.naturalWidth;
  final h = img.naturalHeight;
  final side = w < h ? w : h;
  final sx = (w - side) / 2;
  final sy = (h - side) / 2;

  final canvas = web.HTMLCanvasElement()
    ..width = 400
    ..height = 400;
  final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D?;
  if (ctx == null) return null;
  ctx.drawImage(img, sx, sy, side, side, 0, 0, 400, 400);

  return _cropAndCompressFromCanvas(canvas);
}

/// Opens a clean camera overlay modal via WebRTC `getUserMedia`, supports
/// front/rear switching, square preview, Capture / Retake / Cancel, and
/// IMMEDIATELY stops all camera tracks on close/capture.
Future<CompressedEmployeePhoto?> captureEmployeePhotoFromCamera({
  bool useFrontCamera = true,
}) async {
  final doc = web.document;
  final completer = Completer<CompressedEmployeePhoto?>();
  web.MediaStream? activeStream;
  var facingFront = useFrontCamera;

  void stopStream() {
    if (activeStream == null) return;
    final tracks = activeStream!.getTracks().toDart;
    for (final t in tracks) {
      t.stop();
    }
    activeStream = null;
  }

  final overlay = doc.createElement('div') as web.HTMLDivElement
    ..style.cssText =
        'position:fixed;inset:0;z-index:99999;background:rgba(15,23,42,0.82);'
        'display:flex;align-items:center;justify-content:center;padding:16px;';

  final card = doc.createElement('div') as web.HTMLDivElement
    ..style.cssText =
        'background:#ffffff;border-radius:18px;padding:18px;width:100%;max-width:420px;'
        'box-shadow:0 24px 48px rgba(0,0,0,0.35);font-family:system-ui,sans-serif;text-align:center;';

  final title = doc.createElement('div') as web.HTMLDivElement
    ..textContent = 'Capture Employee Photo'
    ..style.cssText = 'font-size:17px;font-weight:700;color:#0f172a;margin-bottom:10px;';

  final previewWrap = doc.createElement('div') as web.HTMLDivElement
    ..style.cssText =
        'position:relative;width:280px;height:280px;margin:0 auto 14px;border-radius:14px;'
        'overflow:hidden;background:#0f172a;border:2px solid #1d63ed;';

  final video = doc.createElement('video') as web.HTMLVideoElement
    ..autoplay = true
    ..muted = true
    ..style.cssText = 'width:100%;height:100%;object-fit:cover;';
  video.setAttribute('playsinline', 'true');
  previewWrap.appendChild(video);

  final statusMsg = doc.createElement('div') as web.HTMLDivElement
    ..style.cssText = 'font-size:12.5px;color:#475569;margin-bottom:12px;'
    ..textContent = 'Center the employee face inside the square frame.';

  final btnRow = doc.createElement('div') as web.HTMLDivElement
    ..style.cssText = 'display:flex;gap:8px;justify-content:center;flex-wrap:wrap;';

  web.HTMLButtonElement makeBtn(String label, String bg, String fg) {
    final b = doc.createElement('button') as web.HTMLButtonElement
      ..textContent = label
      ..style.cssText =
          'padding:9px 15px;border-radius:10px;border:none;font-weight:700;font-size:13px;'
          'cursor:pointer;background:$bg;color:$fg;';
    return b;
  }

  final switchBtn = makeBtn('Switch Camera', '#e2e8f0', '#0f172a');
  final captureBtn = makeBtn('Capture', '#1d63ed', '#ffffff');
  final cancelBtn = makeBtn('Cancel', '#fee2e2', '#b91c1c');

  btnRow.appendChild(switchBtn);
  btnRow.appendChild(captureBtn);
  btnRow.appendChild(cancelBtn);

  card.appendChild(title);
  card.appendChild(previewWrap);
  card.appendChild(statusMsg);
  card.appendChild(btnRow);
  overlay.appendChild(card);
  doc.body?.appendChild(overlay);

  void cleanup(CompressedEmployeePhoto? result) {
    stopStream();
    overlay.remove();
    if (!completer.isCompleted) completer.complete(result);
  }

  Future<void> startCamera() async {
    stopStream();
    try {
      final constraints = <String, Object>{
        'audio': false,
        'video': {
          'facingMode': facingFront ? 'user' : 'environment',
          'width': {'ideal': 640},
          'height': {'ideal': 640},
        },
      }.jsify()! as web.MediaStreamConstraints;
      activeStream = await web.window.navigator.mediaDevices
          .getUserMedia(constraints)
          .toDart;
      video.srcObject = activeStream;
      statusMsg.textContent = 'Camera ready. Tap Capture.';
    } catch (_) {
      statusMsg.textContent = 'Camera permission denied or unavailable. Use Upload Photo instead.';
      captureBtn.disabled = true;
    }
  }

  switchBtn.onclick = ((web.Event _) {
    facingFront = !facingFront;
    startCamera();
  }).toJS;

  cancelBtn.onclick = ((web.Event _) {
    cleanup(null);
  }).toJS;

  captureBtn.onclick = ((web.Event _) {
    final vw = video.videoWidth;
    final vh = video.videoHeight;
    if (vw <= 0 || vh <= 0) {
      statusMsg.textContent = 'Camera not ready yet.';
      return;
    }
    final side = vw < vh ? vw : vh;
    final sx = (vw - side) / 2;
    final sy = (vh - side) / 2;
    final canvas = web.HTMLCanvasElement()
      ..width = 400
      ..height = 400;
    final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D?;
    if (ctx == null) {
      cleanup(null);
      return;
    }
    ctx.drawImage(video, sx, sy, side, side, 0, 0, 400, 400);
    cleanup(_cropAndCompressFromCanvas(canvas));
  }).toJS;

  await startCamera();
  return completer.future;
}
