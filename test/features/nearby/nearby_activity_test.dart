import 'package:flutter_test/flutter_test.dart';
import 'package:mitzone/features/nearby/data/add_friends_repository.dart';
import 'package:mitzone/features/nearby/data/nearby_activity.dart';
import 'package:mitzone/features/notifications/domain/local_notification.dart';

void main() {
  test('badge hides zero, counts to nine, and caps double digits', () {
    expect(nearbyBadgeLabel(0), isNull);
    for (var count = 1; count <= 9; count++) {
      expect(nearbyBadgeLabel(count), '$count');
    }
    expect(nearbyBadgeLabel(10), '9+');
    expect(nearbyBadgeLabel(15), '9+');
  });

  test('encounters and new requests open different Nearby sections', () {
    LocalNotification notification(LocalNotificationType type) =>
        LocalNotification(
          id: 'fixture',
          type: type,
          userId: 'fixture',
          timestamp: DateTime.utc(2026),
          entityId: 'fixture',
          destination: '',
        );
    expect(
      notification(LocalNotificationType.encounter).nearbySection,
      'moments',
    );
    expect(
      notification(LocalNotificationType.connectionRequest).nearbySection,
      'requests',
    );
  });

  test('scan accepts only an opaque Mitzone profile token', () {
    const token = '01111111-2222-4333-8444-555555555555';
    expect(parseProfileLink(profileLink(token)), token);
    expect(
      parseProfileLink(Uri.parse('https://venkoi.com/mitzone/profile/$token')),
      token,
    );
    expect(parseProfileLink(Uri.parse('mitzone://profile/$token')), token);
    for (final invalid in [
      'https://profile/$token',
      'http://venkoi.com/mitzone/profile/$token',
      'https://venkoi.com.example.test/mitzone/profile/$token',
      'https://venkoi.com/mitzone/reports',
      'https://venkoi.com/mitzone/profile/$token/extra',
      'https://venkoi.com/mitzone/profile/$token?redirect=1',
      'https://someone@venkoi.com/mitzone/profile/$token',
      'mitzone://auth/$token',
      'mitzone://other/$token',
      'mitzone://profile/$token/extra',
      'mitzone://profile/$token?redirect=1',
      'mitzone://profile/$token#fragment',
      'mitzone://profile:80/$token',
      'mitzone://person@profile/$token',
      'mitzone://profile/name',
    ]) {
      expect(parseProfileLink(Uri.tryParse(invalid)), isNull, reason: invalid);
    }
  });
}
