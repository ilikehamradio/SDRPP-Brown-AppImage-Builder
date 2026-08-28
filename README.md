# SDR++ Brown AppImage builder

Reproducible **x86_64** [AppImage](https://appimage.org/) builds of **[SDR++ Brown](https://github.com/sannysanoff/SDRPlusPlusBrown)** inside **Docker**. The image uses **Debian stable** as the build environment, then bundles Qt, SoapySDR modules, and a wide set of SDR-related libraries so the result is more likely to run on minimal or unconventional desktop setups (e.g. rolling or non-systemd distros) without relying on the host package manager.

This repository contains **`build.sh`**, **`apprun.sh`** (the AppImage **AppRun** wrapper, copied into the bundle during the Docker build), **`.dockerignore`** (keeps the build context small by excluding `output/` and `.git/`), and this README. It does not vendor the SDR++ Brown source; the container clones upstream at build time.

## Requirements

- **Docker** with **BuildKit** enabled (default on current Docker Desktop / Engine). **`build.sh`** pipes the Dockerfile on **stdin** (`docker build -f -`) and uses the **repository directory as the build context** so **`COPY apprun.sh`** works — run the script from the repo root (or any cwd; the script resolves its own directory for context).
- **Network** access during `docker build` (clone, apt, GitHub downloads)
- Enough **disk** for a full C++/Qt/SDR toolchain plus build trees (plan on **several GB** free)

## Quick start

```bash
chmod +x build.sh   # if needed
./build.sh
```

When the build finishes, the AppImage is copied to:

```text
./output/
```

## What gets built

The script builds **SDR++ Brown** from:

`https://github.com/sannysanoff/SDRPlusPlusBrown`

CMake is invoked with a **broad hardware/decoder profile**, including among others:

- SoapySDR source module (matches bundled Soapy modules from Debian)
- LimeSDR, BladeRF, USRP (UHD), Pluto (libiio / AD9361), RTL-SDR, Airspy, Airspy HF+, HackRF
- M17 and DAB decoders (codec2)
- Release build (`CMAKE_BUILD_TYPE=Release`)

Bundling uses **linuxdeploy**, **linuxdeploy-plugin-qt**, and **appimagetool**, plus extra steps to:

- Copy **SoapySDR** vendor modules from the Debian multiarch path
- Pre-copy many **shared libraries** used by plugins (often loaded with `dlopen`, so a naive deploy of only the main binary is not enough)
- Pass **every installed plugin `.so`** into linuxdeploy so transitive dependencies are pulled in
- Copy **UHD** support files where applicable and set **`UHD_MODULE_PATH`** in `AppRun` (`apprun.sh`)
- **Replace linuxdeploy’s `AppRun`** (a short hook that runs **`AppRun.wrapped` → `usr/bin/sdrpp`**) with **`apprun.sh`**, install **`usr/bin/sdrpp-appimage-launch`**, patch **both** desktop files (`Exec=sdrpp-appimage-launch`), **verify** the wrapper is non-trivial, and run **appimagetool** in the **same `RUN`** so layer cache cannot repack an AppDir that never received the wrapper

## Runtime notes (running the AppImage)

- **Config paths**: SDR++ Brown reads `resourcesDirectory` and `modulesDirectory` from `~/.config/sdrpp-brown/config.json`. The stock defaults assume a **system install** under `/usr/share/sdrpp` and `/usr/lib/.../plugins`, which do not exist when you only use the AppImage. The **AppRun** script (`apprun.sh`) sets those two keys on every launch to the **current** AppImage mount (using **python3** or **jq** to merge into an existing config). It resolves the mount using **`APPDIR`** (when valid) and **`BASH_SOURCE`**, because many runtimes set **`argv0`** to the `.AppImage` path instead of `AppRun`. That keeps the bundle self-contained but overrides any custom paths you may have set for those keys. For a **new** install with neither tool available, it writes a minimal `config.json` with only those keys; the app fills in the rest. If you already have a config file and lack python3/jq, set the two paths manually as printed by the wrapper.
- **FUSE / libfuse**: Many AppImages expect a working FUSE setup, or you can run with extraction (see [AppImage documentation](https://docs.appimage.org/)).
- **Graphics / Qt**: An X11 or Wayland session with working OpenGL drivers is typical for the GUI.
- **USB / udev**: SDR hardware still needs appropriate **udev rules** on the host; the AppImage does not install them for you.

## Compatibility and glibc

The AppImage is linked against **glibc from Debian stable** at the time you build. It should run on typical **desktop Linux** systems whose glibc is **the same or newer** than that build.

Very **old** distributions with an **older** glibc than the build environment may not be able to start the binary. If you need maximum backward compatibility across ancient LTS releases, build from an **older** base image on purpose (at the cost of a longer dependency story).

## Docker artifacts

After a successful run:

- The Docker **image** tagged `sdrpp-brown-full-appimage` remains on the machine until you remove it.
- The **`docker run`** step uses `--rm`, so no stopped container is left from the copy-out phase.

Example cleanup:

```bash
docker rmi sdrpp-brown-full-appimage
docker image prune -f    # optional: remove dangling layers
```

## Customizing

Edit **`build.sh`** (Dockerfile heredoc) for image and CMake options, and **`apprun.sh`** for AppImage launch behavior (paths, env, config patching):

- **`FROM debian:stable`** — pin a release (e.g. `debian:bookworm`) if you want builds that do not move when Debian stable advances.
- **`cmake -DOPT_BUILD_*`** — enable or disable modules to match the hardware you care about (fewer modules can shorten build time and shrink the AppImage).
- **Upstream URL** — point `git clone` at your own fork or a specific branch/tag if you maintain a patch set.

## Troubleshooting

- **“Resource directory doesn’t exist”** after changing the wrapper: the squashfs must contain a **large** root **`AppRun`** (your `apprun.sh`), not linuxdeploy’s tiny hook. If an old **Docker layer** cached **`appimagetool`** against a pre-wrapper `AppDir`, rebuild without cache, e.g. run **`docker builder prune`** / **`docker build --no-cache`** for this image, then **`./build.sh`** again.
- **Inspect the bundle**: `./Your.AppImage --appimage-extract` and check **`squashfs-root/AppRun`** (first lines should match `apprun.sh`) and **`Exec=`** in **`squashfs-root/sdrpp.desktop`** / **`usr/share/applications/sdrpp.desktop`**.

## Automated builds (GitHub Actions)

This repo includes [`.github/workflows/build-appimage.yml`](.github/workflows/build-appimage.yml), modeled after [MeshCore-Open-AppImage-Builder](https://github.com/ilikehamradio/MeshCore-Open-AppImage-Builder):

- **Weekly schedule**: Mondays at 06:00 UTC
- **Manual runs**: Actions → **Build SDR++ Brown AppImage** → **Run workflow**
- **Upstream tracking**: reads the latest commit on `sannysanoff/SDRPlusPlusBrown` `master`
- **Skip if unchanged**: publishes a release only when that commit has not been built yet (`upstream-abc1234` tag)
- **Release assets**: `SDRPP-Brown-x86_64.AppImage` plus `.zsync` for Gear Lever auto-updates

Optional environment variables for local or CI builds:

| Variable | Purpose |
|----------|---------|
| `UPSTREAM_REF` | Git ref to build (branch, tag, or commit SHA). Default: `master` |
| `UPDATE_INFO` | AppImage update URL embedded by `appimagetool -u` (see workflow for the Gear Lever pattern) |

## Credits and license

- **SDR++ Brown** is a community fork of [SDR++](https://github.com/AlexandreRouma/SDRPlusPlus); see the upstream repository for authorship, features, and **license** (GPL-3.0).
- **linuxdeploy** and **linuxdeploy-plugin-qt** are third-party tools fetched from their GitHub releases during the image build.

This builder script is provided as-is for packaging convenience; it is not affiliated with the SDR++ or SDR++ Brown projects.
