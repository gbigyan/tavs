class LocalHost {
  static bool get supported => false;
  static bool get running => false;

  static Future<String> start({int port = 8080}) =>
      throw UnsupportedError('Hosting is not available in the browser');

  static Future<void> stop() async {}
}
