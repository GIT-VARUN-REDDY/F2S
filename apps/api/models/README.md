# Local profile face presence model

`face_detection_yunet_2023mar.onnx` is OpenCV Zoo's YuNet detector, vendored
from revision `48b10fa505aeb51fbd127fc60a5c660040e823b7`. The model SHA-256
is `8f2383e4dd3cfbb4553ea8718107fc0423210dc964f9f4280604804ed2552fa4`
and its original MIT license accompanies it. No detector weights are fetched
during deployment or at run time.

Source: https://github.com/opencv/opencv_zoo/tree/48b10fa505aeb51fbd127fc60a5c660040e823b7/models/face_detection_yunet

The detector checks clear single-face presence only. It cannot verify
identity, ownership, liveness, or authenticity. It does not generate
identity embeddings, retain image buffers after the check, or call
Cloudinary moderation add-ons or a new third party.
