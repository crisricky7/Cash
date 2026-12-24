import 'package:cash_app/chores.dart';
import 'package:cash_app/device_lock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// Half of the lock's test. tool/test_lock.sh gives the permission, opens other apps and looks at what is on the screen.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test('locks other apps while no minutes are being used', () async {
    // The script waits for these lines in the output of this test.
    void say(String phase) => debugPrint('CASH_LOCK_PHASE $phase');
    Future<void> endsAt(DateTime? time) =>
        DeviceLock.sync(ChildProfile(id: '1', name: 'Emma', timerEndsAt: time));

    await DeviceLock.setPin('2468');
    expect(await DeviceLock.checkPin('0000'), isNotNull);
    expect(await DeviceLock.checkPin('2468'), isNull);
    expect((await DeviceLock.apps()).length, greaterThan(1));
    await endsAt(null);
    say('waiting-permission');
    for (var i = 0; i < 60 && !(await DeviceLock.status()).hasPermission; i++) {
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    expect((await DeviceLock.status()).isActive, isTrue);

    say('no-minutes');
    await Future<void>.delayed(const Duration(seconds: 50));
    await endsAt(DateTime.now().add(const Duration(seconds: 40)));
    say('using-minutes');
    await Future<void>.delayed(const Duration(seconds: 70));
    await DeviceLock.turnOff();
    expect((await DeviceLock.status()).isActive, isFalse);
    say('off');
    await Future<void>.delayed(const Duration(seconds: 20));
  }, timeout: const Timeout(Duration(minutes: 6)));
}
