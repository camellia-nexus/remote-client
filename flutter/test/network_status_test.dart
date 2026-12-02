import 'package:camellia_remote_app/models/state_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reconnection and authorization states survive the native boundary', () {
    final retry = NetworkStatus.fromJson({
      'state': 'retrying',
      'reason': 'timeout',
      'retry_after_seconds': 3,
    });
    expect(retry.state, SvcStatus.retrying);
    expect(retry.retryAfter, 3);
    expect(retry.isReady, isFalse);
    final denied = NetworkStatus.fromJson({
      'state': 'action_required',
      'reason': 'needs_deployment',
    });
    expect(denied.state, SvcStatus.actionRequired);
    expect(denied.reason, 'needs_deployment');
    expect(
      NetworkStatus.fromJson({
        'state': 'ready',
        'reason': 'api_unavailable',
      }).isReady,
      isTrue,
    );
    expect(NetworkStatus.fromJson({'state': 'unavailable'}).isReady, isFalse);
  });
}
