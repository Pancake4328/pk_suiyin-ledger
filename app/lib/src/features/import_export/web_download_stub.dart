/// 非 Web 平台占位实现：真实下载逻辑在 web_download.dart。
void webDownload(String filename, String content) {
  throw UnsupportedError('浏览器下载仅支持 Web 平台');
}