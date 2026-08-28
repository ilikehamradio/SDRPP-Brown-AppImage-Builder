#!/usr/bin/env bash
set -e

SECONDS=0

IMAGE_NAME="sdrpp-brown-full-appimage"
OUTPUT_DIR="$(pwd)/output"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
UPSTREAM_REF="${UPSTREAM_REF:-master}"
UPDATE_INFO="${UPDATE_INFO:-}"

mkdir -p "$OUTPUT_DIR"

echo "[+] Building Docker image..."
echo "[+] Upstream ref: ${UPSTREAM_REF}"
if [[ -n "${UPDATE_INFO}" ]]; then
  echo "[+] AppImage update info: ${UPDATE_INFO}"
fi

docker build -t $IMAGE_NAME \
  --build-arg "UPSTREAM_REF=${UPSTREAM_REF}" \
  --build-arg "UPDATE_INFO=${UPDATE_INFO}" \
  -f - "$SCRIPT_DIR" <<'EOF'
# syntax=docker/dockerfile:1.4
FROM debian:stable

ARG UPSTREAM_REF=master
ARG UPDATE_INFO=

ENV DEBIAN_FRONTEND=noninteractive
WORKDIR /build
COPY apprun.sh /build/apprun.sh

# -------------------------
# Dependencies (kitchen sink++)
# -------------------------
RUN apt-get update && apt-get install -y \
    build-essential \
    cmake \
    git \
    wget \
    patchelf \
    file \
    pkg-config \
    patch \
    unzip \
    libfftw3-dev \
    libglfw3-dev \
    libvolk-dev \
    liborc-0.4-dev \
    libusb-1.0-0-dev \
    librtlsdr-dev \
    libairspy-dev \
    libairspyhf-dev \
    libiio-dev \
    libad9361-dev \
    hackrf \
    libhackrf-dev \
    soapysdr-tools \
    libsoapysdr-dev \
    soapysdr-module-all \
    libasound2-dev \
    libpulse-dev \
    librtaudio-dev \
    portaudio19-dev \
    libudev-dev \
    libgomp1 \
    libopenblas-dev \
    libbladerf-dev \
    liblimesuite-dev \
    libuhd-dev \
    libcodec2-dev \
    qtbase5-dev \
    qtbase5-dev-tools \
    libqt5svg5-dev \
    libqt5opengl5-dev \
    libqt5x11extras5-dev \
    libx11-dev \
    libxext-dev \
    libxrender-dev \
    libzstd-dev \
    libxcb1-dev \
    libxkbcommon-x11-0 \
    libgl1-mesa-dev \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# -------------------------
# AppImage tools
# -------------------------
RUN wget -q https://github.com/linuxdeploy/linuxdeploy/releases/download/continuous/linuxdeploy-x86_64.AppImage \
    && chmod +x linuxdeploy-x86_64.AppImage

RUN wget -q https://github.com/linuxdeploy/linuxdeploy-plugin-qt/releases/download/continuous/linuxdeploy-plugin-qt-x86_64.AppImage \
    && chmod +x linuxdeploy-plugin-qt-x86_64.AppImage

RUN wget -q https://github.com/AppImage/AppImageKit/releases/download/continuous/appimagetool-x86_64.AppImage \
    && chmod +x appimagetool-x86_64.AppImage

# -------------------------
# Clone SDR++ Brown
# -------------------------
RUN git clone https://github.com/sannysanoff/SDRPlusPlusBrown.git && \
    cd SDRPlusPlusBrown && git checkout "$UPSTREAM_REF"

# VOLK >= 3.1: rotator2 expects const lv_32fc_t* phase_inc, not by-value (Debian stable volk)
RUN sed -i 's/rotator2_32fc((lv_32fc_t\*)_in->readBuf, (lv_32fc_t\*)_in->readBuf, phaseDelta,/rotator2_32fc((lv_32fc_t*)_in->readBuf, (lv_32fc_t*)_in->readBuf, \&phaseDelta,/' \
    /build/SDRPlusPlusBrown/decoder_modules/dab_decoder/src/dab_dsp.h

# -------------------------
# Build
# -------------------------
WORKDIR /build/SDRPlusPlusBrown
RUN mkdir build
WORKDIR /build/SDRPlusPlusBrown/build

RUN cmake -DCMAKE_BUILD_TYPE=Release \
    -DOPT_BUILD_SOAPY_SOURCE=ON \
    -DOPT_BUILD_M17_DECODER=ON \
    -DOPT_BUILD_DAB_DECODER=ON \
    -DOPT_BUILD_LIMESDR_SOURCE=ON \
    -DOPT_BUILD_BLADERF_SOURCE=ON \
    -DOPT_BUILD_USRP_SOURCE=ON \
    ..
RUN make -j$(nproc)

# -------------------------
# Install into AppDir
# -------------------------
RUN make DESTDIR=AppDir install

# -------------------------
# Bundle SDR++ plugins
# -------------------------
RUN mkdir -p AppDir/usr/lib/sdrpp && \
    cp -r ../plugins AppDir/usr/lib/sdrpp/ || true

# -------------------------
# Bundle Soapy modules (Debian may ship modules0.8, modules0.9, etc.)
# -------------------------
RUN src="$(ls -d /usr/lib/x86_64-linux-gnu/SoapySDR/modules* 2>/dev/null | head -1)" && \
    [ -n "$src" ] && mkdir -p "AppDir/usr${src#/usr}" && cp -r "$src"/* "AppDir/usr${src#/usr}/" || true

# -------------------------
# FORCE bundle SDR / codec / math libs (plugins use dlopen; linuxdeploy only sees the main binary)
# -------------------------
RUN mkdir -p AppDir/usr/lib AppDir/usr/lib/x86_64-linux-gnu && \
    for g in \
        libSoapySDR.so* \
        librtlsdr.so* \
        libairspy.so* \
        libairspyhf.so* \
        libhackrf.so* \
        libiio.so* \
        libad9361.so* \
        libbladeRF.so* \
        libLimeSuite.so* \
        libuhd.so* \
        libusb-1.0.so* \
        libvolk.so* \
        libfftw3.so* \
        libfftw3f.so* \
        libcodec2.so* \
        libzstd.so* \
        libopenblas.so* \
        libgomp.so* \
        librtaudio.so* \
        libportaudio.so* \
        libpulse.so* \
        libpulse-simple.so* \
        libasound.so* \
        libglfw.so* \
        libpng16.so* \
        libjpeg.so* \
        libz.so* \
        libxml2.so* \
        liborc-0.4.so* \
        libudev.so* \
        libssl.so* \
        libcrypto.so* \
    ; do \
        cp -v /usr/lib/x86_64-linux-gnu/$g AppDir/usr/lib/ 2>/dev/null || true; \
    done

# UHD FPGA / module assets (path varies slightly by distro)
RUN mkdir -p AppDir/usr/lib/x86_64-linux-gnu && \
    ( [ -d /usr/lib/x86_64-linux-gnu/uhd ] && cp -a /usr/lib/x86_64-linux-gnu/uhd AppDir/usr/lib/x86_64-linux-gnu/ ) || \
    ( [ -d /usr/lib/uhd ] && mkdir -p AppDir/usr/lib && cp -a /usr/lib/uhd AppDir/usr/lib/ ) || true

# -------------------------
# Desktop entry
# -------------------------
RUN mkdir -p AppDir/usr/share/applications && \
    echo "[Desktop Entry]" > AppDir/usr/share/applications/sdrpp.desktop && \
    echo "Name=SDR++ Brown" >> AppDir/usr/share/applications/sdrpp.desktop && \
    echo "Exec=sdrpp" >> AppDir/usr/share/applications/sdrpp.desktop && \
    echo "Icon=sdrpp" >> AppDir/usr/share/applications/sdrpp.desktop && \
    echo "Type=Application" >> AppDir/usr/share/applications/sdrpp.desktop && \
    echo "Categories=Utility;" >> AppDir/usr/share/applications/sdrpp.desktop

# -------------------------
# Icon from SDR++ Brown (same tree as the build)
# -------------------------
RUN mkdir -p AppDir/usr/share/icons/hicolor/256x256/apps && \
    cp ../root/res/icons/sdrpp.png AppDir/usr/share/icons/hicolor/256x256/apps/sdrpp.png

# -------------------------
# Build AppImage (pass every plugin .so so linuxdeploy pulls in dlopen-only deps)
# -------------------------
ENV APPIMAGE_EXTRACT_AND_RUN=1
# linuxdeploy-plugin-qt often misses Qt under usr/lib/<triplet>/; force modules SDR++ uses (Qt5)
ENV EXTRA_QT_MODULES="core;gui;widgets;svg;network;opengl;x11extras;xcbqpa"
RUN cd /build/SDRPlusPlusBrown/build && bash -c '\
    set -euo pipefail; \
    root="$(pwd)"; \
    export QMAKE="${QMAKE:-/usr/bin/qmake}"; \
    export LD_LIBRARY_PATH="${root}/AppDir/usr/lib/x86_64-linux-gnu:${root}/AppDir/usr/lib:${LD_LIBRARY_PATH:-}"; \
    deploy=(../../linuxdeploy-x86_64.AppImage --appdir AppDir); \
    while IFS= read -r -d "" core; do deploy+=(-l "$core"); done < <(find AppDir -name "libsdrpp_core.so*" -print0 2>/dev/null || true); \
    while IFS= read -r -d "" plug; do deploy+=(-l "$plug"); done < <(find AppDir/usr/lib/sdrpp/plugins -name "*.so" -print0 2>/dev/null || true); \
    deploy+=(-e AppDir/usr/bin/sdrpp \
        -d AppDir/usr/share/applications/sdrpp.desktop \
        -i AppDir/usr/share/icons/hicolor/256x256/apps/sdrpp.png); \
    "${deploy[@]}" --plugin qt'

# linuxdeploy leaves AppRun as a short hook + AppRun.wrapped -> sdrpp. Replace with apprun.sh, patch all
# .desktop copies, then pack in the SAME RUN so Docker cannot reuse a stale appimagetool layer from before
# the wrapper existed (that bug produced an AppImage with no config patch and Exec=sdrpp everywhere).
RUN cd /build/SDRPlusPlusBrown/build && \
    rm -f AppDir/AppRun && \
    cp /build/apprun.sh AppDir/AppRun && \
    chmod +x AppDir/AppRun && \
    cp AppDir/AppRun AppDir/usr/bin/sdrpp-appimage-launch && \
    chmod +x AppDir/usr/bin/sdrpp-appimage-launch && \
    for d in AppDir/usr/share/applications/sdrpp.desktop AppDir/sdrpp.desktop; do \
        if [ -f "$d" ]; then \
            sed -i -E 's/^Exec=sdrpp(\s|$)/Exec=sdrpp-appimage-launch\1/' "$d"; \
        fi; \
    done && \
    test "$(stat -c%s AppDir/AppRun)" -gt 500 && \
    if [ -n "$UPDATE_INFO" ]; then \
        ARCH=x86_64 APPIMAGE_EXTRACT_AND_RUN=1 ../../appimagetool-x86_64.AppImage -u "$UPDATE_INFO" AppDir; \
    else \
        ARCH=x86_64 APPIMAGE_EXTRACT_AND_RUN=1 ../../appimagetool-x86_64.AppImage AppDir; \
    fi

EOF

echo "[+] Extracting AppImage..."

docker run --rm -v "$OUTPUT_DIR:/output" $IMAGE_NAME \
    bash -c 'shopt -s nullglob; \
      files=(/build/SDRPlusPlusBrown/build/*.AppImage /build/SDRPlusPlusBrown/build/*.zsync); \
      if [ ${#files[@]} -eq 0 ]; then echo "No AppImage artifacts found" >&2; exit 1; fi; \
      cp -a "${files[@]}" /output/'

echo "[+] Done!"
echo "AppImage is in: $OUTPUT_DIR"

elapsed=$SECONDS
printf '[+] Total wall time: %dm %02ds (%s seconds)\n' \
    "$((elapsed / 60))" "$((elapsed % 60))" "$elapsed"
