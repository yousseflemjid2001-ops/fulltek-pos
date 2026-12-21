import 'dart:typed_data';

bool platformDownloadTextFile(String filename, String content,
        {String mimeType = 'text/csv;charset=utf-8'}) =>
    false;

bool platformDownloadBinaryFile(String filename, Uint8List bytes,
        {String mimeType = 'image/png'}) =>
    false;

bool platformPrintReportA4Html(String title, String bodyHtml) => false;

bool platformOpenExternalUrl(String url) => false;

Future<String?> platformRequestCurrentGpsMapsUrl() async => null;

Future<String?> platformPickTextFile({String accept = '.csv,.txt'}) async => null;
