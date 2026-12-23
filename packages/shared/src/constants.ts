export const GENDERS = ['man', 'woman', 'nonbinary', 'other'] as const;
export type Gender = (typeof GENDERS)[number];
export const GENDER_LABEL: Record<Gender, string> = {
  man: 'Man',
  woman: 'Woman',
  nonbinary: 'Non-binary',
  other: 'Other',
};

export const MIN_AGE = 18;
export const MAX_AGE = 80;
export const MIN_PHOTOS = 1;
export const MAX_PHOTOS = 6;
export const MIN_INTERESTS = 3;
export const MAX_INTERESTS = 10;
export const BIO_MAX = 300;
export const NAME_MIN = 2;
export const NAME_MAX = 40;
export const MESSAGE_MAX = 1000;
export const REQUEST_NOTE_MAX = 140;

export interface InterestDef {
  id: string;
  label: string;
  emoji: string;
}

export const INTERESTS: readonly InterestDef[] = [
  { id: 'gaming', label: 'Gaming', emoji: '🎮' },
  { id: 'anime', label: 'Anime', emoji: '🍥' },
  { id: 'movies', label: 'Movies', emoji: '🎬' },
  { id: 'music', label: 'Music', emoji: '🎧' },
  { id: 'concerts', label: 'Live shows', emoji: '🎤' },
  { id: 'podcasts', label: 'Podcasts', emoji: '🎙️' },
  { id: 'travel', label: 'Travel', emoji: '✈️' },
  { id: 'roadtrips', label: 'Road trips', emoji: '🚗' },
  { id: 'hiking', label: 'Hiking', emoji: '🥾' },
  { id: 'camping', label: 'Camping', emoji: '⛺' },
  { id: 'fitness', label: 'Fitness', emoji: '💪' },
  { id: 'yoga', label: 'Yoga', emoji: '🧘' },
  { id: 'running', label: 'Running', emoji: '🏃' },
  { id: 'cycling', label: 'Cycling', emoji: '🚴' },
  { id: 'football', label: 'Football', emoji: '⚽' },
  { id: 'cricket', label: 'Cricket', emoji: '🏏' },
  { id: 'basketball', label: 'Basketball', emoji: '🏀' },
  { id: 'tennis', label: 'Tennis', emoji: '🎾' },
  { id: 'swimming', label: 'Swimming', emoji: '🏊' },
  { id: 'cooking', label: 'Cooking', emoji: '🍳' },
  { id: 'baking', label: 'Baking', emoji: '🧁' },
  { id: 'coffee', label: 'Coffee', emoji: '☕' },
  { id: 'foodie', label: 'Foodie', emoji: '🍜' },
  { id: 'reading', label: 'Reading', emoji: '📚' },
  { id: 'writing', label: 'Writing', emoji: '✍️' },
  { id: 'photography', label: 'Photography', emoji: '📷' },
  { id: 'art', label: 'Art', emoji: '🎨' },
  { id: 'design', label: 'Design', emoji: '✏️' },
  { id: 'coding', label: 'Coding', emoji: '💻' },
  { id: 'startups', label: 'Startups', emoji: '🚀' },
  { id: 'science', label: 'Science', emoji: '🔬' },
  { id: 'space', label: 'Space', emoji: '🌌' },
  { id: 'fashion', label: 'Fashion', emoji: '👗' },
  { id: 'pets', label: 'Pets', emoji: '🐶' },
  { id: 'plants', label: 'Plants', emoji: '🪴' },
  { id: 'boardgames', label: 'Board games', emoji: '🎲' },
  { id: 'chess', label: 'Chess', emoji: '♞' },
  { id: 'dancing', label: 'Dancing', emoji: '💃' },
  { id: 'theatre', label: 'Theatre', emoji: '🎭' },
  { id: 'comedy', label: 'Comedy', emoji: '😂' },
  { id: 'memes', label: 'Memes', emoji: '🐸' },
  { id: 'volunteering', label: 'Volunteering', emoji: '🤝' },
  { id: 'meditation', label: 'Meditation', emoji: '🌿' },
] as const;

export const INTEREST_IDS = INTERESTS.map((i) => i.id) as [string, ...string[]];
export const INTEREST_BY_ID: Record<string, InterestDef> = Object.fromEntries(
  INTERESTS.map((i) => [i.id, i]),
);

export const MOODS = [
  { id: 'chilling', label: 'Chilling', emoji: '🎧' },
  { id: 'play', label: 'Want to play', emoji: '🎮' },
  { id: 'chat', label: 'Up for a chat', emoji: '💬' },
  { id: 'watch', label: 'Watch something', emoji: '🍿' },
  { id: 'adventure', label: 'Feeling adventurous', emoji: '🧭' },
  { id: 'focus', label: 'Busy', emoji: '🎯' },
  { id: 'sleepy', label: 'Sleepy', emoji: '😴' },
] as const;
// Keep accepting the original IDs for older apps and previously stored moods.
export const EMOTIONAL_MOODS = [
  { id: 'happy', label: 'Happy', emoji: '😊' },
  { id: 'sad', label: 'Sad', emoji: '😔' },
  { id: 'calm', label: 'Calm', emoji: '😌' },
  { id: 'excited', label: 'Excited', emoji: '🤩' },
  { id: 'affectionate', label: 'Affectionate', emoji: '🥰' },
  { id: 'worried', label: 'Worried', emoji: '😟' },
  { id: 'tired', label: 'Tired', emoji: '😴' },
] as const;
const ALL_MOODS = [...MOODS, ...EMOTIONAL_MOODS] as const;
export type MoodId = (typeof ALL_MOODS)[number]['id'];
export const MOOD_IDS = ALL_MOODS.map((m) => m.id) as [MoodId, ...MoodId[]];
export const MOOD_BY_ID: Record<string, (typeof ALL_MOODS)[number]> = Object.fromEntries(
  ALL_MOODS.map((m) => [m.id, m]),
);

export const ICEBREAKERS = [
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
] as const;

export const EMOJI_BURSTS = ['❤️', '😂', '🔥', '👏', '😮', '🎉'] as const;

export const REPORT_REASONS = [
  { id: 'fake_profile', label: 'Fake or misleading profile' },
  { id: 'harassment', label: 'Harassment or abuse' },
  { id: 'inappropriate_photos', label: 'Inappropriate photos' },
  { id: 'spam', label: 'Spam or scam' },
  { id: 'underage', label: 'Appears to be under 18' },
  { id: 'other', label: 'Something else' },
] as const;
export type ReportReason = (typeof REPORT_REASONS)[number]['id'];
export const REPORT_REASON_IDS = REPORT_REASONS.map((r) => r.id) as [ReportReason, ...ReportReason[]];

export const GAME_TYPES = [
  'tictactoe',
  'connect4',
  'chess',
  'pong',
  'reversi',
  'checkers',
  'dots',
  'mancala',
  'battleship',
] as const;
export type GameType = (typeof GAME_TYPES)[number];
export const GAME_META: Record<GameType, { label: string; emoji: string; blurb: string; accent: string }> = {
  tictactoe: { label: 'Tic-Tac-Toe', emoji: '⭕', blurb: 'Three in a row. Quick and classic.', accent: 'a' },
  connect4: { label: 'Connect 4', emoji: '🔴', blurb: 'Drop discs, line up four.', accent: 'b' },
  chess: { label: 'Chess', emoji: '♞', blurb: 'Full rules, shared board.', accent: 'a' },
  pong: { label: 'Pong', emoji: '🏓', blurb: 'Real-time rally to 7.', accent: 'b' },
  reversi: { label: 'Reversi', emoji: '🌗', blurb: 'Flank and flip the board.', accent: 'a' },
  checkers: { label: 'Checkers', emoji: '⛀', blurb: 'Diagonal jumps & multi-captures.', accent: 'b' },
  dots: { label: 'Dots & Boxes', emoji: '🟦', blurb: 'Close boxes, steal turns.', accent: 'a' },
  mancala: { label: 'Mancala', emoji: '🪨', blurb: 'Sow stones, capture the pot.', accent: 'b' },
  battleship: { label: 'Battleship', emoji: '⚓', blurb: 'Hunt the hidden 7×7 fleet.', accent: 'a' },
};

export const NOTIFICATION_TYPES = [
  'pair_request',
  'pair_accepted',
  'game_invite',
  'free_together',
  'reaction',
  'invite_joined',
  'unpaired',
  'system',
] as const;
export type NotificationType = (typeof NOTIFICATION_TYPES)[number];

export const MESSAGE_KINDS = ['text', 'image', 'voice', 'sticker', 'gif', 'system', 'game_invite'] as const;
export type MessageKind = (typeof MESSAGE_KINDS)[number];

export const REACTION_KINDS = ['wave', 'heart'] as const;
export type ReactionKind = (typeof REACTION_KINDS)[number];

export const VERIFICATION_STATES = ['none', 'pending', 'verified', 'rejected'] as const;
export type VerificationStatus = (typeof VERIFICATION_STATES)[number];

export const UPLOAD_KINDS = ['profile', 'selfie', 'chat_image', 'chat_voice'] as const;
export type UploadKind = (typeof UPLOAD_KINDS)[number];

export const BROWSER_VIEWPORT = { width: 1280, height: 720 } as const;
