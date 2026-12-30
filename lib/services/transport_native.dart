import 'package:http/http.dart' as http;

http.Client createTransport() => http.Client();
String? get browserOrigin => null;
String get browserFragment => '';
void openWebApp(Uri uri) {}
