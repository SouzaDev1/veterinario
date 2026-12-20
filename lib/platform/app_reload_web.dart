import 'package:web/web.dart' as web;

void reloadForUpdate() {
  final currentUri = Uri.base;
  final query = Map<String, String>.from(currentUri.queryParameters)
    ..['vetpro_refresh'] = DateTime.now().microsecondsSinceEpoch.toString();
  final updateUri = currentUri.replace(queryParameters: query);
  web.window.location.replace(updateUri.toString());
}
