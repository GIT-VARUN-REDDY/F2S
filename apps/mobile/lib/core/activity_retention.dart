/// Pairzee's rolling history window for chat and inbox data.
/// The server remains the source of truth for deletion.
const pairzeeActivityRetention = Duration(hours: 24);

bool isExpiredPairzeeActivity(String timestamp, {DateTime? now}) {
  final createdAt = DateTime.tryParse(timestamp);
  return createdAt != null &&
      !createdAt
          .isAfter((now ?? DateTime.now()).subtract(pairzeeActivityRetention));
}
