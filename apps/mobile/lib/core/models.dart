class GameMeta {
  const GameMeta({required this.id, required this.label, required this.emoji, required this.blurb});
  final String id;
  final String label;
  final String emoji;
  final String blurb;

  String get coverAsset => 'assets/art/game-$id.webp';
}

GameMeta? pairzeeGameMeta(Object? gameId) {
  for (final game in kGames) {
    if (game.id == gameId) return game;
  }
  return null;
}

class InterestDef {
  const InterestDef({required this.id, required this.label, required this.emoji});
  final String id;
  final String label;
  final String emoji;
}

class MoodDef {
  const MoodDef({required this.id, required this.label, required this.emoji});
  final String id;
  final String emoji;
  final String label;
}

const kGenders = [
  ('man', 'Man'),
  ('woman', 'Woman'),
  ('nonbinary', 'Non-binary'),
  ('other', 'Other'),
];

const kInterests = <InterestDef>[
  InterestDef(id: 'gaming', label: 'Gaming', emoji: '🎮'),
  InterestDef(id: 'anime', label: 'Anime', emoji: '🍥'),
  InterestDef(id: 'movies', label: 'Movies', emoji: '🎬'),
  InterestDef(id: 'music', label: 'Music', emoji: '🎧'),
  InterestDef(id: 'concerts', label: 'Live shows', emoji: '🎤'),
  InterestDef(id: 'podcasts', label: 'Podcasts', emoji: '🎙️'),
  InterestDef(id: 'travel', label: 'Travel', emoji: '✈️'),
  InterestDef(id: 'roadtrips', label: 'Road trips', emoji: '🚗'),
  InterestDef(id: 'hiking', label: 'Hiking', emoji: '🥾'),
  InterestDef(id: 'camping', label: 'Camping', emoji: '⛺'),
  InterestDef(id: 'fitness', label: 'Fitness', emoji: '💪'),
  InterestDef(id: 'yoga', label: 'Yoga', emoji: '🧘'),
  InterestDef(id: 'running', label: 'Running', emoji: '🏃'),
  InterestDef(id: 'cycling', label: 'Cycling', emoji: '🚴'),
  InterestDef(id: 'football', label: 'Football', emoji: '⚽'),
  InterestDef(id: 'cricket', label: 'Cricket', emoji: '🏏'),
  InterestDef(id: 'basketball', label: 'Basketball', emoji: '🏀'),
  InterestDef(id: 'tennis', label: 'Tennis', emoji: '🎾'),
  InterestDef(id: 'swimming', label: 'Swimming', emoji: '🏊'),
  InterestDef(id: 'cooking', label: 'Cooking', emoji: '🍳'),
  InterestDef(id: 'baking', label: 'Baking', emoji: '🧁'),
  InterestDef(id: 'coffee', label: 'Coffee', emoji: '☕'),
  InterestDef(id: 'foodie', label: 'Foodie', emoji: '🍜'),
  InterestDef(id: 'reading', label: 'Reading', emoji: '📚'),
  InterestDef(id: 'writing', label: 'Writing', emoji: '✍️'),
  InterestDef(id: 'photography', label: 'Photography', emoji: '📷'),
  InterestDef(id: 'art', label: 'Art', emoji: '🎨'),
  InterestDef(id: 'design', label: 'Design', emoji: '✏️'),
  InterestDef(id: 'coding', label: 'Coding', emoji: '💻'),
  InterestDef(id: 'startups', label: 'Startups', emoji: '🚀'),
  InterestDef(id: 'science', label: 'Science', emoji: '🔬'),
  InterestDef(id: 'space', label: 'Space', emoji: '🌌'),
  InterestDef(id: 'fashion', label: 'Fashion', emoji: '👗'),
  InterestDef(id: 'pets', label: 'Pets', emoji: '🐶'),
  InterestDef(id: 'plants', label: 'Plants', emoji: '🪴'),
  InterestDef(id: 'boardgames', label: 'Board games', emoji: '🎲'),
  InterestDef(id: 'chess', label: 'Chess', emoji: '♞'),
  InterestDef(id: 'dancing', label: 'Dancing', emoji: '💃'),
  InterestDef(id: 'theatre', label: 'Theatre', emoji: '🎭'),
  InterestDef(id: 'comedy', label: 'Comedy', emoji: '😂'),
  InterestDef(id: 'memes', label: 'Memes', emoji: '🐸'),
  InterestDef(id: 'volunteering', label: 'Volunteering', emoji: '🤝'),
  InterestDef(id: 'meditation', label: 'Meditation', emoji: '🌿'),
];

const kMoods = <MoodDef>[
  MoodDef(id: 'happy', label: 'Happy', emoji: '😊'),
  MoodDef(id: 'sad', label: 'Sad', emoji: '😔'),
  MoodDef(id: 'calm', label: 'Calm', emoji: '😌'),
  MoodDef(id: 'excited', label: 'Excited', emoji: '🤩'),
  MoodDef(id: 'affectionate', label: 'Affectionate', emoji: '🥰'),
  MoodDef(id: 'worried', label: 'Worried', emoji: '😟'),
  MoodDef(id: 'tired', label: 'Tired', emoji: '😴'),
];

MoodDef? moodForId(String? id) {
  for (final mood in kMoods) {
    if (mood.id == id) return mood;
  }
  for (final mood in _legacyMoods) {
    if (mood.id == id) return mood;
  }
  return null;
}

const _legacyMoods = <MoodDef>[
  MoodDef(id: 'chilling', label: 'Chilling', emoji: '🎧'),
  MoodDef(id: 'play', label: 'Want to play', emoji: '🎮'),
  MoodDef(id: 'chat', label: 'Up for a chat', emoji: '💬'),
  MoodDef(id: 'watch', label: 'Watch something', emoji: '🍿'),
  MoodDef(id: 'adventure', label: 'Feeling adventurous', emoji: '🧭'),
  MoodDef(id: 'focus', label: 'Busy', emoji: '🎯'),
  MoodDef(id: 'sleepy', label: 'Sleepy', emoji: '😴'),
];

const kIcebreakers = [
  'Two truths and a lie?',
  "What's your comfort movie?",
  'Which game should we play first?',
  'Coffee or tea?',
  "What's a song you can't stop replaying?",
  'Dream trip: mountains or beach?',
  "What's your most useless talent?",
  'Pineapple on pizza: yes or no?',
  "What's the best thing that happened this week?",
  'Sunrise person or midnight person?',
];

const kEmojiBursts = ['❤️', '😂', '🔥', '👏', '😮', '🎉'];

const kReportReasons = [
  ('fake_profile', 'Fake or misleading profile'),
  ('harassment', 'Harassment or abuse'),
  ('inappropriate_photos', 'Inappropriate photos'),
  ('spam', 'Spam or scam'),
  ('underage', 'Appears to be under 18'),
  ('other', 'Something else'),
];

const kGames = <GameMeta>[
  GameMeta(id: 'tictactoe', label: 'Tic-Tac-Toe', emoji: '⭕', blurb: 'Get three in a row.'),
  GameMeta(id: 'connect4', label: 'Connect Four', emoji: '🔴', blurb: 'Drop discs and line up four.'),
  GameMeta(id: 'chess', label: 'Chess', emoji: '♞', blurb: 'Outthink your pair and checkmate.'),
  GameMeta(id: 'pong', label: 'Paddle Rally', emoji: '🏓', blurb: 'Keep the ball in play. First to seven.'),
  GameMeta(id: 'reversi', label: 'Reversi', emoji: '🌗', blurb: 'Trap and flip your opponent’s discs.'),
  GameMeta(id: 'checkers', label: 'Checkers', emoji: '⛀', blurb: 'Jump pieces and crown your kings.'),
  GameMeta(id: 'dots', label: 'Dots and Boxes', emoji: '🟦', blurb: 'Join the dots and claim the most boxes.'),
  GameMeta(id: 'mancala', label: 'Mancala', emoji: '🪨', blurb: 'Move stones and fill your store.'),
  GameMeta(id: 'battleship', label: 'Fleet Hunt', emoji: '⚓', blurb: 'Find and sink the hidden fleet.'),
];

class PhotoDto {
  const PhotoDto({
    required this.publicId,
    required this.url,
    required this.thumb,
    this.width = 0,
    this.height = 0,
  });

  final String publicId;
  final String url;
  final String thumb;
  final int width;
  final int height;

  factory PhotoDto.fromJson(Map<String, dynamic> j) => PhotoDto(
        publicId: (j['publicId'] as String?) ?? '',
        url: (j['url'] as String?) ?? '',
        thumb: (j['thumb'] as String?) ?? (j['url'] as String?) ?? '',
        width: (j['width'] as num?)?.toInt() ?? 0,
        height: (j['height'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toInput() => {'publicId': publicId, 'width': width > 0 ? width : 800, 'height': height > 0 ? height : 1000};
}

class UserMe {
  const UserMe({
    required this.id,
    required this.email,
    required this.name,
    required this.role,
    required this.onboarded,
    required this.discoverable,
    required this.dnd,
    required this.hasPassword,
    required this.inviteCode,
    required this.verificationStatus,
    this.profilePhotoRequired = false,
    this.liveSelfieEnabled = false,
    this.photoVerified = false,
    this.dob,
    this.gender,
    this.lookingFor = const [],
    this.interests = const [],
    this.bio = '',
    this.city = '',
    this.photos = const [],
    this.mood,
    this.pairId,
    this.lat,
    this.lng,
  });

  final String id;
  final String email;
  final String name;
  final String role;
  final bool onboarded;
  final bool discoverable;
  final bool dnd;
  final bool hasPassword;
  final String inviteCode;
  final String verificationStatus;
  final bool profilePhotoRequired;
  final bool liveSelfieEnabled;
  final bool photoVerified;
  final String? dob;
  final String? gender;
  final List<String> lookingFor;
  final List<String> interests;
  final String bio;
  final String city;
  final List<PhotoDto> photos;
  final String? mood;
  final String? pairId;
  final double? lat;
  final double? lng;

  factory UserMe.fromJson(Map<String, dynamic> j) {
    final loc = j['location'] as Map<String, dynamic>?;
    final ver = j['verification'] as Map<String, dynamic>?;
    final settings = j['settings'] as Map<String, dynamic>?;
    return UserMe(
      id: (j['id'] as String?) ?? '',
      email: (j['email'] as String?) ?? '',
      name: (j['name'] as String?) ?? '',
      role: (j['role'] as String?) ?? 'user',
      onboarded: j['onboarded'] == true,
      discoverable: j['discoverable'] != false,
      dnd: settings?['dnd'] == true,
      hasPassword: j['hasPassword'] != false,
      inviteCode: (j['inviteCode'] as String?) ?? '',
      verificationStatus: (ver?['status'] as String?) ?? 'none',
      profilePhotoRequired: j['profilePhotoRequired'] == true,
      liveSelfieEnabled: j['liveSelfieEnabled'] == true,
      photoVerified: j['photoVerified'] == true,
      dob: j['dob'] as String?,
      gender: j['gender'] as String?,
      lookingFor: (j['lookingFor'] as List?)?.map((e) => '$e').toList() ?? const [],
      interests: (j['interests'] as List?)?.map((e) => '$e').toList() ?? const [],
      bio: (j['bio'] as String?) ?? '',
      city: (j['city'] as String?) ?? '',
      photos: (j['photos'] as List?)?.whereType<Map<String, dynamic>>().map(PhotoDto.fromJson).toList() ?? const [],
      mood: j['mood'] as String?,
      pairId: j['pairId'] as String?,
      lat: (loc?['lat'] as num?)?.toDouble(),
      lng: (loc?['lng'] as num?)?.toDouble(),
    );
  }

  UserMe withMood(String? nextMood) => UserMe(
        id: id,
        email: email,
        name: name,
        role: role,
        onboarded: onboarded,
        discoverable: discoverable,
        dnd: dnd,
        hasPassword: hasPassword,
        inviteCode: inviteCode,
        verificationStatus: verificationStatus,
        profilePhotoRequired: profilePhotoRequired,
        liveSelfieEnabled: liveSelfieEnabled,
        photoVerified: photoVerified,
        dob: dob,
        gender: gender,
        lookingFor: lookingFor,
        interests: interests,
        bio: bio,
        city: city,
        photos: photos,
        mood: nextMood,
        pairId: pairId,
        lat: lat,
        lng: lng,
      );

  UserMe withPairId(String? nextPairId) => UserMe(
        id: id,
        email: email,
        name: name,
        role: role,
        onboarded: onboarded,
        discoverable: discoverable,
        dnd: dnd,
        hasPassword: hasPassword,
        inviteCode: inviteCode,
        verificationStatus: verificationStatus,
        profilePhotoRequired: profilePhotoRequired,
        liveSelfieEnabled: liveSelfieEnabled,
        photoVerified: photoVerified,
        dob: dob,
        gender: gender,
        lookingFor: lookingFor,
        interests: interests,
        bio: bio,
        city: city,
        photos: photos,
        mood: mood,
        pairId: nextPairId,
        lat: lat,
        lng: lng,
      );

  UserMe withPhotoVerdict(bool verified) => UserMe(
        id: id,
        email: email,
        name: name,
        role: role,
        onboarded: onboarded,
        discoverable: discoverable,
        dnd: dnd,
        hasPassword: hasPassword,
        inviteCode: inviteCode,
        verificationStatus: verificationStatus,
        profilePhotoRequired: profilePhotoRequired,
        liveSelfieEnabled: liveSelfieEnabled,
        photoVerified: verified,
        dob: dob,
        gender: gender,
        lookingFor: lookingFor,
        interests: interests,
        bio: bio,
        city: city,
        photos: photos,
        mood: mood,
        pairId: pairId,
        lat: lat,
        lng: lng,
      );

  Map<String, dynamic> toCacheJson() => {
        'id': id,
        'email': email,
        'name': name,
        'role': role,
        'onboarded': onboarded,
        'discoverable': discoverable,
        'settings': {'dnd': dnd},
        'hasPassword': hasPassword,
        'inviteCode': inviteCode,
        'verification': {'status': verificationStatus},
        'profilePhotoRequired': profilePhotoRequired,
        'liveSelfieEnabled': liveSelfieEnabled,
        'photoVerified': photoVerified,
        'dob': dob,
        'gender': gender,
        'lookingFor': lookingFor,
        'interests': interests,
        'bio': bio,
        'city': city,
        'photos': photos.map((p) => {'publicId': p.publicId, 'url': p.url, 'thumb': p.thumb, 'width': p.width, 'height': p.height}).toList(),
        'mood': mood,
        'pairId': pairId,
        if (lat != null && lng != null) 'location': {'lat': lat, 'lng': lng},
      };
}

class ProfileDto {
  const ProfileDto({
    required this.id,
    required this.name,
    this.age,
    this.gender,
    this.bio = '',
    this.city = '',
    this.interests = const [],
    this.sharedInterests = const [],
    this.photos = const [],
    this.verified = false,
    this.photoVerified = false,
    this.isOnline = false,
    this.distanceKm,
    this.compat = 0,
    this.mood,
    this.reaction,
    this.relation = 'none',
  });

  final String id;
  final String name;
  final int? age;
  final String? gender;
  final String bio;
  final String city;
  final List<String> interests;
  final List<String> sharedInterests;
  final List<PhotoDto> photos;
  final bool verified;
  final bool photoVerified;
  final bool isOnline;
  final num? distanceKm;
  final int compat;
  final String? mood;
  final String? reaction; // 'wave' | 'heart' | null
  final String relation; // 'none' | 'sent' | 'received'

  ProfileDto copyWith({String? reaction, String? relation, String? mood, bool clearMood = false, bool? isOnline}) => ProfileDto(
        id: id,
        name: name,
        age: age,
        gender: gender,
        bio: bio,
        city: city,
        interests: interests,
        sharedInterests: sharedInterests,
        photos: photos,
        verified: verified,
        photoVerified: photoVerified,
        isOnline: isOnline ?? this.isOnline,
        distanceKm: distanceKm,
        compat: compat,
        mood: clearMood ? null : mood ?? this.mood,
        reaction: reaction ?? this.reaction,
        relation: relation ?? this.relation,
      );

  factory ProfileDto.fromJson(Map<String, dynamic> j) => ProfileDto(
        id: (j['id'] as String?) ?? '',
        name: (j['name'] as String?) ?? '',
        age: (j['age'] as num?)?.toInt(),
        gender: j['gender'] as String?,
        bio: (j['bio'] as String?) ?? '',
        city: (j['city'] as String?) ?? '',
        interests: (j['interests'] as List?)?.map((e) => '$e').toList() ?? const [],
        sharedInterests: (j['sharedInterests'] as List?)?.map((e) => '$e').toList() ?? const [],
        photos: (j['photos'] as List?)?.whereType<Map<String, dynamic>>().map(PhotoDto.fromJson).toList() ?? const [],
        verified: j['verified'] == true,
        photoVerified: j['photoVerified'] == true,
        isOnline: j['isOnline'] == true,
        distanceKm: j['distanceKm'] as num?,
        compat: (j['compat'] as num?)?.toInt() ?? 0,
        mood: j['mood'] as String?,
        reaction: j['reaction'] as String?,
        relation: (j['relation'] as String?) ?? 'none',
      );
}

class PairStatsDto {
  const PairStatsDto({this.games = 0, this.myWins = 0, this.partnerWins = 0, this.streakCount = 0, this.streakHolder});
  final int games;
  final int myWins;
  final int partnerWins;
  final int streakCount;
  final String? streakHolder;

  factory PairStatsDto.fromJson(Map<String, dynamic> j, String meId, String partnerId) {
    final wins = (j['wins'] as Map<String, dynamic>?) ?? {};
    final streak = (j['streak'] as Map<String, dynamic>?) ?? {};
    return PairStatsDto(
      games: (j['games'] as num?)?.toInt() ?? 0,
      myWins: ((j['myWins'] ?? wins[meId]) as num?)?.toInt() ?? 0,
      partnerWins: ((j['partnerWins'] ?? wins[partnerId]) as num?)?.toInt() ?? 0,
      streakCount: (streak['count'] as num?)?.toInt() ?? 0,
      streakHolder: switch (streak['holder']) {
        'me' => meId,
        'partner' => partnerId,
        _ => streak['userId'] as String?,
      },
    );
  }
}

class PairDto {
  const PairDto({
    required this.id,
    required this.partner,
    required this.createdAt,
    required this.stats,
  });

  final String id;
  final ProfileDto partner;
  final String createdAt;
  final PairStatsDto stats;

  PairDto copyWith({ProfileDto? partner, PairStatsDto? stats}) => PairDto(
        id: id,
        partner: partner ?? this.partner,
        createdAt: createdAt,
        stats: stats ?? this.stats,
      );

  factory PairDto.fromJson(Map<String, dynamic> j, String meId) {
    final partnerJson = (j['partner'] as Map<String, dynamic>?) ?? {};
    final partner = ProfileDto.fromJson({
      ...partnerJson,
      if (partnerJson['photo'] case final Map<String, dynamic> photo)
        'photos': [photo],
      'isOnline': partnerJson['online'] ?? partnerJson['isOnline'],
    });
    return PairDto(
      id: (j['id'] as String?) ?? '',
      partner: partner,
      createdAt: (j['createdAt'] as String?) ?? '',
      stats: PairStatsDto.fromJson((j['stats'] as Map<String, dynamic>?) ?? {}, meId, partner.id),
    );
  }
}

class NotificationDto {
  const NotificationDto({
    required this.id,
    required this.type,
    required this.readAt,
    required this.createdAt,
    this.actor,
    this.data = const {},
  });

  final String id;
  final String type;
  final String? readAt;
  final String createdAt;
  final Map<String, dynamic>? actor;
  final Map<String, dynamic> data;

  bool get isUnread => readAt == null;

  factory NotificationDto.fromJson(Map<String, dynamic> j) => NotificationDto(
        id: (j['id'] as String?) ?? '',
        type: (j['type'] as String?) ?? 'system',
        readAt: j['readAt'] as String?,
        createdAt: (j['createdAt'] as String?) ?? '',
        actor: j['actor'] as Map<String, dynamic>?,
        data: (j['data'] as Map<String, dynamic>?) ?? const {},
      );
}

class ChatMessageDto {
  const ChatMessageDto({
    required this.id,
    required this.pairId,
    required this.senderId,
    required this.kind,
    required this.text,
    required this.createdAt,
    this.clientId,
    this.readAt,
    this.editedAt,
    this.media,
    this.game,
    this.reactions = const {},
    this.replyTo,
    this.replyToId,
  });

  final String id;
  final String pairId;
  final String? senderId;
  final String kind;
  final String text;
  final String createdAt;
  final String? clientId;
  final String? readAt;
  final String? editedAt;
  final Map<String, dynamic>? media;
  final Map<String, dynamic>? game;
  final Map<String, String> reactions;
  final Map<String, dynamic>? replyTo;
  final String? replyToId;

  ChatMessageDto copyWithReactions(Map<String, String> next) => ChatMessageDto(
        id: id,
        pairId: pairId,
        senderId: senderId,
        kind: kind,
        text: text,
        createdAt: createdAt,
        clientId: clientId,
        readAt: readAt,
        editedAt: editedAt,
        media: media,
        game: game,
        reactions: next,
        replyTo: replyTo,
        replyToId: replyToId,
      );

  String? get quotedMessageId {
    final id = replyToId ?? replyTo?['id'];
    return id is String && id.isNotEmpty ? id : null;
  }

  factory ChatMessageDto.fromJson(Map<String, dynamic> j) {
    final rawReact = j['reactions'];
    final reactions = <String, String>{};
    if (rawReact is Map) {
      for (final entry in rawReact.entries) {
        final key = entry.key;
        final value = entry.value;
        if (key is! String || key.isEmpty) continue;
        if (value is List) {
          // Shared DTO stores emoji -> reacting user IDs.
          for (final userId in value.whereType<String>()) {
            if (userId.isNotEmpty) reactions[userId] = key;
          }
        } else if (value is String && value.isNotEmpty) {
          // Legacy Android/session shape: reacting user ID -> emoji.
          reactions[key] = value;
        }
      }
    }
    return ChatMessageDto(
      id: (j['id'] as String?) ?? '',
      pairId: (j['pairId'] as String?) ?? '',
      senderId: j['senderId'] as String?,
      kind: (j['kind'] as String?) ?? 'text',
      text: (j['text'] as String?) ?? '',
      createdAt: (j['createdAt'] as String?) ?? '',
      clientId: j['clientId'] as String?,
      readAt: j['readAt'] as String?,
      editedAt: j['editedAt'] as String?,
      media: j['media'] as Map<String, dynamic>?,
      game: j['game'] as Map<String, dynamic>?,
      reactions: reactions,
      replyTo: j['replyTo'] as Map<String, dynamic>?,
      replyToId: j['replyToId'] is String ? j['replyToId'] as String : null,
    );
  }
}

