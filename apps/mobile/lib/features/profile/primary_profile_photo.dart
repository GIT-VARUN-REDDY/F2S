import '../../core/models.dart';

/// Saves only the chosen primary photo alongside existing committed profile
/// fields, leaving any unsaved form draft and the server's location alone.
Future<UserMe?> pickAndReplacePrimaryPhoto({
  required String accountId,
  required UserMe? Function() currentUser,
  required Future<String?> Function() pickPath,
  required Future<PhotoDto> Function(String) upload,
  required Future<UserMe> Function(Map<String, dynamic>) save,
}) async {
  if (currentUser()?.id != accountId) return null;
  final path = await pickPath();
  if (path == null || currentUser()?.id != accountId) return null;

  final photo = await upload(path);
  final account = currentUser();
  if (account == null || account.id != accountId) return null;
  if (account.photos.length > 6) {
    throw StateError('Your profile has too many photos.');
  }
  final photos = [photo, ...account.photos.skip(1)];

  // The profile API verifies the new upload and saves the new list before it
  // removes assets no longer referenced. Never delete the previous photo here.
  final saved = await save({
    'name': account.name,
    'dob': account.dob,
    'gender': account.gender,
    'lookingFor': account.lookingFor,
    'interests': account.interests,
    'bio': account.bio,
    'city': account.city,
    'photos': photos.map((p) => p.toInput()).toList(),
  });
  final latest = currentUser();
  if (latest == null || latest.id != accountId || saved.id != accountId) {
    return null;
  }

  // Do not replace a mood, pairing, or other state that changed while saving.
  return UserMe.fromJson({
    ...latest.toCacheJson(),
    'photos': saved.toCacheJson()['photos'],
  });
}
