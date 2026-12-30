import 'package:http/browser_client.dart';
import 'package:http/http.dart' as http;
import 'package:web/web.dart' as web;

http.Client createTransport() => BrowserClient()..withCredentials = true;
String? get browserOrigin => web.window.location.origin;
String get browserFragment => web.window.location.hash;
void openWebApp(Uri uri) => web.window.location.replace(uri.toString());
