import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class AppUpdateRepository {
  AppUpdateRepository({
    http.Client? client,
    String currentBuildSha = const String.fromEnvironment(
      'VETPRO_BUILD_SHA',
      defaultValue: 'local',
    ),
  })  : _client = client ?? http.Client(),
        _currentBuildSha = currentBuildSha;

  final http.Client _client;
  final String _currentBuildSha;

  Future<bool> hasUpdate() async {
    if (_currentBuildSha.isEmpty || _currentBuildSha == 'local') return false;

    final versionUri = Uri.base.resolve('app_version.json').replace(
      queryParameters: {
        'check': DateTime.now().microsecondsSinceEpoch.toString(),
      },
    );
    final response = await _client
        .get(
          versionUri,
          headers: const {
            'Cache-Control': 'no-cache',
            'Pragma': 'no-cache',
          },
        )
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) {
      throw AppUpdateCheckException(
        'O servidor respondeu HTTP ${response.statusCode} ao verificar a versão.',
      );
    }

    final dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException catch (error) {
      throw AppUpdateCheckException(
        'A resposta de versão é inválida: ${error.message}',
      );
    }
    if (decoded is! Map<String, dynamic> ||
        decoded['sha'] is! String ||
        (decoded['sha']! as String).isEmpty) {
      throw const AppUpdateCheckException(
        'A resposta de versão não contém um identificador válido.',
      );
    }

    return decoded['sha'] != _currentBuildSha;
  }

  void dispose() => _client.close();
}

class AppUpdateCheckException implements Exception {
  const AppUpdateCheckException(this.message);

  final String message;

  @override
  String toString() => message;
}
