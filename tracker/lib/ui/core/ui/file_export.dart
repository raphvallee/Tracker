import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Whether this platform has a system share sheet that takes files
/// (AirDrop and Messages on Apple, Quick Share and chats on Android).
/// Windows and Linux save the file instead.
bool get canShareFiles =>
    Platform.isAndroid || Platform.isIOS || Platform.isMacOS;

/// Hands a file to the system share sheet, or on a computer without one,
/// asks where to save it. False when the person backed out.
Future<bool> shareOrSaveFile(
  BuildContext context, {
  required String name,
  required Uint8List bytes,
  required String mimeType,
  String? title,
}) async {
  if (!canShareFiles) {
    return saveFile(name: name, bytes: bytes, mimeType: mimeType);
  }
  final origin = shareOriginOf(context);
  final folder = Directory('${(await getTemporaryDirectory()).path}/shared');
  await folder.create(recursive: true);
  final file = File('${folder.path}/$name');
  await file.writeAsBytes(bytes, flush: true);
  final result = await SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path, mimeType: mimeType, name: name)],
      title: title,
      sharePositionOrigin: origin,
    ),
  );
  return result.status != ShareResultStatus.dismissed;
}

/// Asks where to save a file and writes it there: the Files app on iPhone,
/// a folder on Android, a save dialog on a computer. False when cancelled.
Future<bool> saveFile({
  required String name,
  required Uint8List bytes,
  required String mimeType,
}) async {
  final saved = await FilePicker.saveFile(
    fileName: name,
    bytes: bytes,
    mimeType: mimeType,
  );
  return saved != null;
}

/// Lets the person pick one file and reads it; null when they backed out.
/// Reading stops soon after [maxBytes]: the picker offers every file, and a
/// video would take all the memory.
Future<Uint8List?> pickFileBytes({int? maxBytes}) async {
  final file = await FilePicker.pickFile();
  if (file == null) return null;
  if (maxBytes == null) return file.xFile.readAsBytes();
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in file.readAsByteStream()) {
    bytes.add(chunk);
    if (bytes.length > maxBytes) break;
  }
  return bytes.takeBytes();
}

/// Where the share sheet points from on an iPad: the widget that opened it.
Rect? shareOriginOf(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return null;
  final origin = box.localToGlobal(Offset.zero) & box.size;
  return origin.isEmpty ? null : origin;
}

/// [name] made safe as a file name on every platform.
String fileNameOf(String name, {String fallback = 'Split'}) {
  final cleaned = name
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '')
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ');
  // Whole characters only: half an emoji is a name no file can have on an
  // iPhone, and the split could not be sent.
  var end = 0;
  for (final character in cleaned.characters) {
    if (end + character.length > 60) break;
    end += character.length;
  }
  final short = cleaned.substring(0, end).trim();
  return short.isEmpty ? fallback : short;
}
