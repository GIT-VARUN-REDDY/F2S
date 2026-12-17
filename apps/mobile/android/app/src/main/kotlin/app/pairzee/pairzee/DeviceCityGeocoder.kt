package app.pairzee.pairzee

import android.content.Context
import android.location.Address
import android.location.Geocoder
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

internal object DeviceCityGeocoder {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    fun handle(context: Context, call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "lookup") {
            result.notImplemented()
            return
        }
        val lat = call.argument<Number>("lat")?.toDouble()
        val lng = call.argument<Number>("lng")?.toDouble()
        if (lat == null || lng == null || lat !in -90.0..90.0 ||
            lng !in -180.0..180.0 || !Geocoder.isPresent()) {
            result.success(null)
            return
        }
        val sent = AtomicBoolean(false)
        val timeout = Runnable { if (sent.compareAndSet(false, true)) result.success(null) }
        fun finish(value: String?) {
            main.post {
                if (sent.compareAndSet(false, true)) {
                    main.removeCallbacks(timeout)
                    result.success(value)
                }
            }
        }
        fun findCity(addresses: List<Address>): String? =
            addresses.firstNotNullOfOrNull { address ->
                // Never substitute a neighborhood, street, district, or state for a town.
                address.locality?.trim()?.takeIf { it.isNotEmpty() && it.length <= 80 }
            }
        main.postDelayed(timeout, 4500L)
        try {
            val geocoder = Geocoder(context.applicationContext, Locale.ENGLISH)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                geocoder.getFromLocation(lat, lng, 3, object : Geocoder.GeocodeListener {
                    override fun onGeocode(addresses: MutableList<Address>) {
                        finish(findCity(addresses))
                    }
                    override fun onError(errorMessage: String?) { finish(null) }
                })
            } else {
                worker.execute {
                    if (sent.get()) return@execute
                    try {
                        @Suppress("DEPRECATION")
                        val addresses = geocoder.getFromLocation(lat, lng, 3).orEmpty()
                        finish(findCity(addresses))
                    } catch (_: Exception) {
                        finish(null)
                    }
                }
            }
        } catch (_: Exception) {
            finish(null)
        }
    }
}
