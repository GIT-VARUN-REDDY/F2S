package app.pairzee.pairzee;

import java.util.Map;
import java.util.Optional;
import java.util.UUID;

/** Decodes a transport hint, never an authorization to join a call. */
final class IncomingCallSignal {
    final UUID id;
    final boolean dismiss;
    final boolean video;
    final long expiresAt;
    final long ringOrder;

    private IncomingCallSignal(UUID id, boolean dismiss, boolean video, long expiresAt, long ringOrder) {
        this.id = id;
        this.dismiss = dismiss;
        this.video = video;
        this.expiresAt = expiresAt;
        this.ringOrder = ringOrder;
    }

    static boolean isDirectType(String type) {
        return "native_call_ring_v2".equals(type) || "native_call_dismiss_v2".equals(type);
    }

    static Optional<IncomingCallSignal> decode(Map<String, String> data, String accountId,
                                              String pairId, long now) {
        if (data == null || accountId == null || accountId.isEmpty() || pairId == null || pairId.isEmpty()
            || !accountId.equals(data.get("recipientId")) || !pairId.equals(data.get("pairId"))) {
            return Optional.empty();
        }
        String type = data.get("type");
        boolean dismiss = "native_call_dismiss_v2".equals(type);
        if (!dismiss && !"native_call_ring_v2".equals(type)) return Optional.empty();
        String id = data.get("callId");
        String deadline = data.get("expiresAt");
        String order = data.get("ringOrder");
        if (id == null || id.length() != 36 || deadline == null || deadline.length() > 16 || order == null || order.length() > 16) {
            return Optional.empty();
        }
        try {
            UUID uuid = UUID.fromString(id);
            if (!uuid.toString().equalsIgnoreCase(id)) return Optional.empty();
            long expiresAt = Long.parseLong(deadline);
            if (now < 0L || expiresAt <= now || expiresAt - now > 60_000L) return Optional.empty();
            long ringOrder = Long.parseLong(order);
            if (ringOrder <= 0L || ringOrder > expiresAt || expiresAt - ringOrder > 60_000L) return Optional.empty();
            String mode = data.get("mode");
            if (!dismiss && !"audio".equals(mode) && !"video".equals(mode)) return Optional.empty();
            return Optional.of(new IncomingCallSignal(uuid, dismiss, "video".equals(mode), expiresAt, ringOrder));
        } catch (IllegalArgumentException invalid) {
            return Optional.empty();
        }
    }
}
