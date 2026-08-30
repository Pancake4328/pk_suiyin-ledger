// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:convert';
import 'dart:html';
import 'dart:typed_data';

/// Web 端触发浏览器下载（仅 Web 编译可用）。
void webDownload(String filename, String content) {
  final bytes = Uint8List.fromList(utf8.encode(content)) as dynamic;
  final blob = Blob([bytes]);
  final url = Url.createObjectUrlFromBlob(blob);
  final anchor = AnchorElement(href: url)..download = filename;
  anchor.click();
  Url.revokeObjectUrl(url);
}