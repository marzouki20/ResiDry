import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:ttttttteee/features/auth/data/auth_session_store.dart';

void main() {
  setUpAll(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('remembered email is maintained in the auth-session store', () async {
    final store = AuthSessionStore();
    expect(await store.getRememberedEmail(), isNull);
    await store.rememberEmail('resident@example.com');
    expect(await store.getRememberedEmail(), 'resident@example.com');
    await store.forgetEmail();
    expect(await store.getRememberedEmail(), isNull);
  });
}
