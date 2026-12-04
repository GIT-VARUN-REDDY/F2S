import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/features/profile/primary_profile_photo.dart';

PhotoDto image(String id) => PhotoDto(
      publicId: id,
      url: 'https://example.test/$id',
      thumb: 'https://example.test/$id/thumb',
      width: 800,
      height: 600,
    );

UserMe account(List<String> ids, {String id = 'owner', String? mood}) =>
    UserMe.fromJson({
      'id': id,
      'name': 'Saved name',
      'bio': 'Saved bio',
      'city': 'Saved city',
      'dob': '2000-04-19',
      'gender': 'other',
      'lookingFor': ['male'],
      'interests': ['walking', 'coffee', 'cooking'],
      'photos': ids
          .map((id) => {...image(id).toInput(), 'thumb': image(id).thumb})
          .toList(),
      'mood': mood,
      'location': {'lat': 12.5, 'lng': 77.5},
    });

void main() {
  test(
      'at six photos, swap only index zero and update from the confirmed image',
      () async {
    final original = ['one', 'two', 'three', 'four', 'five', 'six'];
    final expected = ['replacement', ...original.skip(1)];
    var me = account(original);
    final steps = <String>[];

    final result = await pickAndReplacePrimaryPhoto(
      accountId: me.id,
      currentUser: () => me,
      pickPath: () async {
        steps.add('pick');
        return 'gallery-file';
      },
      upload: (path) async {
        expect(path, 'gallery-file');
        expect(me.photos.first.publicId, 'one');
        steps.add('upload');
        return image('replacement');
      },
      save: (payload) async {
        steps.add('save');
        expect(me.photos.first.publicId, 'one');
        expect(payload['name'], 'Saved name');
        expect(payload['bio'], 'Saved bio');
        expect(payload.containsKey('location'), isFalse);
        expect(payload.containsKey('discoverable'), isFalse);
        final ids = (payload['photos'] as List<Map<String, dynamic>>)
            .map((p) => p['publicId'])
            .toList();
        expect(ids, expected);
        me = me.withMood('happy').withPairId('newer-pair');
        return account(expected);
      },
    );
    expect(steps, ['pick', 'upload', 'save']);
    expect(result!.photos.map((p) => p.publicId), expected);
    expect(result.photos.first.thumb, 'https://example.test/replacement/thumb');
    expect(result.mood, 'happy');
    expect(result.pairId, 'newer-pair');
    expect(result.lat, 12.5);
  });

  test('empty gallery adds the first photo as primary', () async {
    final me = account([]);
    final result = await pickAndReplacePrimaryPhoto(
      accountId: me.id,
      currentUser: () => me,
      pickPath: () async => 'gallery-file',
      upload: (_) async => image('first'),
      save: (payload) async {
        expect(payload['photos'], [image('first').toInput()]);
        return account(['first']);
      },
    );
    expect(result?.photos.single.publicId, 'first');
  });

  test('cancel never uploads or saves', () async {
    final me = account(['original']);
    final result = await pickAndReplacePrimaryPhoto(
      accountId: me.id,
      currentUser: () => me,
      pickPath: () async => null,
      upload: (_) async => throw StateError('Unexpected upload'),
      save: (_) async => throw StateError('Unexpected save'),
    );
    expect(result, isNull);
    expect(me.photos.single.publicId, 'original');
  });

  test('upload or save failure does not mutate the current avatar', () async {
    final me = account(['original', 'secondary']);
    for (final uploadFails in [true, false]) {
      int saves = 0;
      await expectLater(
          pickAndReplacePrimaryPhoto(
            accountId: me.id,
            currentUser: () => me,
            pickPath: () async => 'gallery-file',
            upload: (_) async {
              if (uploadFails) throw StateError('upload failed');
              return image('replacement');
            },
            save: (_) async {
              saves++;
              throw StateError('save failed');
            },
          ),
          throwsStateError);
      expect(saves, uploadFails ? 0 : 1);
      expect(me.photos.map((p) => p.publicId), ['original', 'secondary']);
    }
  });

  test('if the account changes while uploading, do not write the replacement',
      () async {
    var me = account(['original']);
    final result = await pickAndReplacePrimaryPhoto(
      accountId: me.id,
      currentUser: () => me,
      pickPath: () async => 'gallery-file',
      upload: (_) async {
        me = account(['other-original'], id: 'other');
        return image('replacement');
      },
      save: (_) async => throw StateError('Unexpected save'),
    );
    expect(result, isNull);
    expect(me.photos.single.publicId, 'other-original');
  });
}
