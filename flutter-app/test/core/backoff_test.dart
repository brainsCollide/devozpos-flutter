import 'package:flutter_test/flutter_test.dart';

import 'package:devoz_pos/core/sync/backoff.dart';
import 'package:devoz_pos/core/sync/canonical_json.dart';

void main() {
  group('BackoffPolicy', () {
    const policy = BackoffPolicy(baseDelay: Duration(seconds: 5), maxDelay: Duration(minutes: 10));

    test('doubles from the base delay', () {
      expect(policy.delayForAttempt(0), Duration.zero);
      expect(policy.delayForAttempt(1), const Duration(seconds: 5));
      expect(policy.delayForAttempt(2), const Duration(seconds: 10));
      expect(policy.delayForAttempt(3), const Duration(seconds: 20));
      expect(policy.delayForAttempt(4), const Duration(seconds: 40));
      expect(policy.delayForAttempt(5), const Duration(seconds: 80));
    });

    test('never exceeds the cap', () {
      expect(policy.delayForAttempt(7), const Duration(seconds: 320));
      expect(policy.delayForAttempt(8), const Duration(minutes: 10));
      expect(policy.delayForAttempt(40), const Duration(minutes: 10));
      expect(policy.delayForAttempt(500), const Duration(minutes: 10));
    });
  });

  group('canonicalJson', () {
    test('sorts object keys recursively', () {
      expect(
        canonicalJson({
          'b': 1,
          'a': {'z': true, 'y': [3, 1, 2]},
        }),
        '{"a":{"y":[3,1,2],"z":true},"b":1}',
      );
    });

    test('matches JS serialisation for whole doubles and nulls', () {
      expect(canonicalJson(500.0), '500');
      expect(canonicalJson(null), 'null');
      expect(canonicalJson('kopi "susu"'), '"kopi \\"susu\\""');
    });

    test('depends only on content, not insertion order', () {
      final first = canonicalJson({'id': 'x', 'type': 'order.create', 'data': {'qty': 2, 'price': 20000}});
      final second = canonicalJson({'data': {'price': 20000, 'qty': 2}, 'type': 'order.create', 'id': 'x'});
      expect(first, second);
    });
  });
}
