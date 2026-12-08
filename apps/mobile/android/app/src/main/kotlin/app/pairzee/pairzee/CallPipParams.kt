package app.pairzee.pairzee

import android.annotation.TargetApi
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.os.Build
import android.util.Rational

@TargetApi(Build.VERSION_CODES.O)
internal object CallPipParams {
    @JvmStatic
    fun build(endCall: RemoteAction?): PictureInPictureParams {
        val params = PictureInPictureParams.Builder()
            .setAspectRatio(Rational(3, 4))
            .setActions(listOfNotNull(endCall))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            params.setAutoEnterEnabled(endCall != null)
        }
        return params.build()
    }
}
