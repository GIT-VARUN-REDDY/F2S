package app.pairzee.pairzee;

import java.util.HashMap;
import java.util.Map;

public final class IncomingCallSignalTest {
    public static void main(String[] args) {
        Map<String,String> data = new HashMap<>();
        data.put("type", "native_call_ring_v2");
        data.put("callId", "ee26b10e-6d74-4bc2-9a0e-5d2423258829");
        data.put("recipientId", "recipient");
        data.put("pairId", "pair");
        data.put("expiresAt", "45000");
        data.put("ringOrder", "100");
        data.put("mode", "video");
        if (!IncomingCallSignal.decode(data, "recipient", "pair", 10).get().video) throw new AssertionError();
        if (IncomingCallSignal.decode(data, "someone-else", "pair", 10).isPresent()) throw new AssertionError();
        if (IncomingCallSignal.decode(data, "recipient", "wrong-pair", 10).isPresent()) throw new AssertionError();
        if (IncomingCallSignal.decode(data, "recipient", "pair", 45_000).isPresent()) throw new AssertionError();
        data.remove("mode");
        if (IncomingCallSignal.decode(data, "recipient", "pair", 10).isPresent()) throw new AssertionError();
        data.put("type", "native_call_dismiss_v2");
        if (!IncomingCallSignal.decode(data, "recipient", "pair", 10).get().dismiss) throw new AssertionError();
        if (IncomingCallSignal.isDirectType("native_call_ring")) throw new AssertionError();
        if (IncomingCallSignal.isDirectType("chat")) throw new AssertionError();
        data.put("callId", "abcd");
        if (IncomingCallSignal.decode(data, "recipient", "pair", 10).isPresent()) throw new AssertionError();
        System.out.println("9 call intent assertions passed");
    }
}
