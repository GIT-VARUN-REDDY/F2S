`yunet-public-domain-astronaut.jpg` is a close portrait crop of scikit-image's
public-domain NASA Eileen Collins photograph (`astronaut.png`; scikit-image
version 0.22.0). It is not customer data. The automated tests derive a
two-face control by duplicating the crop and a blank-image negative.
The fixture keeps the full face and ample space around it while excluding
most of the spacesuit; the transformed-fixture test covers several sizes
and JPEG compression qualities with the unchanged detection thresholds.
https://scikit-image.org/docs/0.22.x/api/skimage.data.html#skimage.data.astronaut
