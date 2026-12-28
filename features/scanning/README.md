# Scanning

`QrScannerWidget` owns the ZXing camera session and uses `image_picker` for the gallery because the Bull scanner supplies its own controls rather than using a ZXing template. Both sources feed the same capture callback; the value returned by `readImage` must not be delivered again.

ZXing's [4.2.0 build hook](https://pub.dev/packages/flutter_zxing/versions/4.2.0/changelog) compiles the bundled C++ engine, including when widget tests run on Linux. Put a recent `clang` with C++20 ranges support (verified with Clang 19), `llvm-ar` and `ld.lld` on `PATH`, and install the host C++ standard-library development files. The Android build uses the NDK toolchain selected by Flutter.
