#!/usr/bin/env bash
#
# STARTING POINT for building FFmpeg from source for iOS. Review before running:
# toolchain paths and flags change between Xcode and FFmpeg releases.
#
# The app links FFmpeg through a small wrapper protocol
# (mkv2mp4/App/Services/FFmpegExecuting.swift). Two supported routes:
#
#   1. RECOMMENDED: FFmpegKitNext (the continuation of the retired ffmpeg-kit)
#      provides a ready-made `FFmpegKit` module for iOS. Build it from source
#      following its own README, copy the resulting xcframework into Vendor/,
#      uncomment the `framework:` line under the app target in project.yml,
#      and run `xcodegen generate`. No Swift changes are needed.
#   2. Build raw FFmpeg libraries yourself with a script like the one below,
#      package them as an xcframework, and write your own FFmpegExecuting
#      conformer (see FFmpegExecuting.swift for the interface).
#
# Tested shape: Xcode 16, FFmpeg 7.x, arm64. x264/libass need to be built
# separately and pointed to with --extra-cflags/--extra-ldflags if you want
# H.264 re-encoding and subtitle burn-in.

set -euo pipefail

FFMPEG_VERSION="${FFMPEG_VERSION:-7.1}"
SRC="$PWD/.ffmpeg-src"
BUILD="$PWD/.ffmpeg-build"
PLATFORM="${PLATFORM:-iPhoneOS}"   # or iPhoneSimulator
ARCH="${ARCH:-arm64}"
MIN_IOS="17.0"

SDK_PATH="$(xcrun --sdk "$PLATFORM" --show-sdk-path)"

mkdir -p "$SRC" "$BUILD"

if [ ! -d "$SRC/ffmpeg-$FFMPEG_VERSION" ]; then
  curl -LO "https://ffmpeg.org/releases/ffmpeg-$FFMPEG_VERSION.tar.xz"
  tar -xf "ffmpeg-$FFMPEG_VERSION.tar.xz" -C "$SRC"
fi
cd "$SRC/ffmpeg-$FFMPEG_VERSION"

make distclean 2>/dev/null || true

./configure \
  --prefix="$BUILD/$PLATFORM-$ARCH" \
  --enable-cross-compile \
  --cc="xcrun --sdk $PLATFORM clang" \
  --arch="$ARCH" \
  --target-os=darwin \
  --sysroot="$SDK_PATH" \
  --extra-cflags="-arch $ARCH -isysroot $SDK_PATH -mios-version-min=$MIN_IOS" \
  --extra-ldflags="-arch $ARCH -isysroot $SDK_PATH -mios-version-min=$MIN_IOS" \
  --disable-everything \
  --enable-avcodec --enable-avformat --enable-avutil \
  --enable-swresample --enable-swscale \
  --enable-demuxer=matroska --enable-muxer=mp4 \
  --enable-protocol=file \
  --enable-filter=overlay --enable-filter=subtitles \
  --enable-parser \
  --disable-programs --disable-doc --disable-debug \
  --enable-static --disable-shared

make -j"$(sysctl -n hw.ncpu)"
make install

echo "Built FFmpeg for $PLATFORM/$ARCH into $BUILD/$PLATFORM-$ARCH"
echo "Next steps:"
echo "  1. Repeat with PLATFORM=iPhoneSimulator"
echo "  2. Combine both builds with xcodebuild -create-xcframework"
echo "  3. Write an FFmpegExecuting conformer, or use route 1 (FFmpegKitNext) instead"
