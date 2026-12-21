# Pairzee Watch mini-player preview

The floating thumbnail is a single 16:9 frame. Tap anywhere on it to show the
dimmed controls: ten seconds back, Play, ten seconds forward, and a timeline
with Maximize beside it. Controls fade after three idle seconds. Drag the
thumbnail from the picture, or move past either side to tuck away 80%.
Tap its exposed edge to bring it back. Drag to bottom center to dismiss.

The thumbnail is not background video. A live YouTube embed uses its own
controls, since YouTube requires an unobstructed player of at least 200 by
200 viewport pixels. Play uses the same floating dock at an unobstructed
16:9 size when the device is wide enough; it does not open fullscreen. The live
dock has no Pairzee footer. Press and hold the live video to drag, so normal
taps and scrubbing remain available to YouTube. A dock tucked behind an edge
is a thumbnail, not a hidden playing embed. On screens too narrow for the
minimum 16:9 floating viewport, use Maximize or Watch instead.

General and Profile settings no longer render through a blank fade. The section
selector still animates, and switching tabs doesn't clear a profile draft.

Before a public release, verify native YouTube playback, controls, fullscreen
return, and repositioning on a real Android phone. Flutter widget tests use a
fake video surface and do not prove that a YouTube video plays on hardware.

### Matching Watch and fullscreen

- Mini, Watch, and fullscreen use the same tap-to-show controls whenever Pairzee displays the artwork preview. A live YouTube iframe still draws its own controls; no Pairzee overlay covers the iframe.
- Watch's room actions sit above the video. Fullscreen centers the 16:9 frame with the close and rotation actions outside it. Exit returns to Watch if opened there, or to the original screen and mini-player otherwise.
- Fullscreen requests landscape on entry. Auto-rotate releases the lock and follows the device setting; exit, interruption, and teardown release the orientation request. Android may ignore locks on large screens or in multi-window.
- Android orientation calls and simulated portrait/landscape sizing, in-app return paths, and the 80% left/right mini-player tuck are covered by widget tests. Embedded player behavior, physical rotation, and touch latency still need a real handset.

### Matching playing and idle mini sizes

On phone layouts where a live YouTube 16:9 viewport fits, both artwork and the
live view share one 356 × 200.25 dp rounded frame, with no extra strip. The
thumbnail is the fallback in layouts too small for an unobscured YouTube player.
After leaving Watch, a selected video remains available when paused or idle.

Touch and hold to drag either state. The artwork also supports direct swipes.
Both can park 80% past either wall or be dragged down to dismiss. Parking uses
artwork and stops local playback rather than playing a covered YouTube embed.
Tapping the visible fifth restores the same size and the prior live mode if it
still fits; YouTube's own controls remain available in the live mode. A paused
video does not resume just from dragging.

Widget checks cover equal bounds, drag and park in both directions, restoring
the live viewport, and returning to the original screen from fullscreen. Real
Android WebView gestures and playback still require a handset test.

### Tap to expand (approved follow-up)

One 16:9 viewport stays mounted while the card expands to show Play/Pause,
10-second skip, seek, and fullscreen controls immediately below or above it.
Only the control panel is added; it never overlays native YouTube controls or
starts a second video. If there is no room for an adjacent panel, use the
native controls or the Watch screen rather than layering over the iframe.
The panel closes after three seconds of idle time and a pointer held on the
controls keeps the panel open. Only the collapsed card is draggable. The
expanded panel follows the dragged position.

Dragging an actively playing live viewport toward a wall keeps it visible
and settles it into a corner. A paused card can tuck 80% behind either
side and opens from the visible fifth. A thumbnail can still stand in for
the video where the available live viewport is too small or temporarily
tucked while paused. These are in-app controls; YouTube's native controls
retain their own display timing.

## 1.0.19: only the video, direct dragging

- No added controls, strip, or handle around the live video. A pan that
  starts on the picture moves it; taps and drags starting in the bottom
  64dp (the YouTube seek area) are left to the Android WebView.
- A thumbnail takes direct drags on the artwork. Its tap controls stay within
  the rounded 16:9 frame and disappear after three idle seconds.
- Drag a playing or paused tile past an edge to tuck it 80%. Tucking pauses
  locally and leaves only a thumbnail; Watch Together does not pause for the
  other person. Tap or pull it back out to resume if it was playing before and
  the room still wants play, after the video frame is fully visible again.
