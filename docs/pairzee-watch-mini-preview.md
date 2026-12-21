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
