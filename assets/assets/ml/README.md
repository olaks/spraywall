The hold model goes here: `scripts/fetch_ml.sh` downloads MobileSAM's
encoder and decoder (ONNX) and checks their hashes. They aren't committed.
Without them the app traces holds by their edges alone.
