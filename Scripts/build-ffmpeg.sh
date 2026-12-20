#!/usr/bin/env bash
#
# OPTIONAL raw-FFmpeg source-build template. Normal app and CI builds resolve
# the pinned FFmpegKit Swift package in project.yml; this script is not used.
#
# Use it only to build raw FFmpeg libraries yourself, package them as an
# xcframework, and write your own FFmpegExecuting conformer. Review toolchain
# paths and flags before running; they change between Xcode and FFmpeg releases.
# The defaults below target FFmpeg 9.0.3 and iOS 18. The normal app uses
# VideoToolbox, so x264/libx265 are not required for that integration.

set -euo pipefail

FFMPEG_VERSION="${FFMPEG_VERSION:-9.0.3}"
SRC="$PWD/.ffmpeg-src"
BUILD="$PWD/.ffmpeg-build"
PLATFORM="${PLATFORM:-iPhoneOS}"   # or iPhoneSimulator
ARCH="${ARCH:-arm64}"
MIN_IOS="18.0"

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
echo "  3. Write an FFmpegExecuting conformer; normal builds use the remote FFmpegKit package"
