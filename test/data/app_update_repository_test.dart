import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:veterinario/data/app_update_repository.dart';

void main() {
  test('shows an update only when the deployed build differs', () async {
    final client = MockClient((request) async {
      expect(request.url.path, endsWith('/app_version.json'));
      expect(request.headers['cache-control'], 'no-cache');
      return http.Response('{"sha":"new-build"}', 200);
    });
    final updates = AppUpdateRepository(
      client: client,
      currentBuildSha: 'old-build',
    );
    addTearDown(updates.dispose);

    expect(await updates.hasUpdate(), isTrue);
  });

  test('does not show an update when the deployed build matches', () async {
    final updates = AppUpdateRepository(
      client: MockClient((_) async => http.Response('{"sha":"same"}', 200)),
      currentBuildSha: 'same',
    );
    addTearDown(updates.dispose);

    expect(await updates.hasUpdate(), isFalse);
  });

  test('does not check a local development build', () async {
    var requested = false;
    final updates = AppUpdateRepository(
      client: MockClient((_) async {
        requested = true;
        return http.Response('{"sha":"remote"}', 200);
      }),
    );
    addTearDown(updates.dispose);

    expect(await updates.hasUpdate(), isFalse);
    expect(requested, isFalse);
  });

  test('reports an invalid deployed version response', () async {
    final updates = AppUpdateRepository(
      client: MockClient(
        (_) async => http.Response('{"version":"missing"}', 200),
      ),
      currentBuildSha: 'old-build',
    );
    addTearDown(updates.dispose);

    await expectLater(
      updates.hasUpdate(),
      throwsA(isA<AppUpdateCheckException>()),
    );
  });
}
