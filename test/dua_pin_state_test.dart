import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/features/world/dua_pin_panel.dart';

void main() {
  test('Only server-issued well-formed pin state is accepted', () {
    final data = {
      'id': List.filled(48, 'a').join(),
      'ads': 1,
      'waiting': false,
      'slots': 3,
      'server_ms': 1,
      'remaining': 2,
      'expires_at': 100,
      'resets_at': 200,
      'pinned_until': null,
    };
    expect(DuaPinState.parse(data).ads, 1);
    expect(() => DuaPinState.parse({...data, 'pinned_until': 500}),
        throwsFormatException);
    expect(() => DuaPinState.parse({...data, 'ads': 3}), throwsFormatException);
    expect(
        () => DuaPinState.parse({...data, 'id': 'bad'}), throwsFormatException);
  });
}
