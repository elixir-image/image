#!/usr/bin/env bash
#
# Builds libvips from source with HEIC, JPEG XL and JPEG 2000 support,
# which the precompiled libvips that Vix downloads does not have, so the
# test suite can exercise those formats.
#
# The libvips release is pinned and its checksum verified, the formats
# the suite relies on are required at configure time (a missing codec
# fails the build rather than quietly dropping the format), and the
# result is checked by encoding and decoding each format with the
# libvips command line tool.
#
# Usage:
#
#   scripts/build_libvips.sh [--install-deps] [--force]
#   scripts/build_libvips.sh --print-apt-packages
#
#   --install-deps   install the build dependencies with Homebrew (macOS)
#                    or apt (Ubuntu) first.
#
#   --force          rebuild even when the prefix already holds this
#                    libvips release.
#
#   --print-apt-packages
#                    print the Ubuntu build dependencies and exit, for a
#                    CI job that installs them itself.
#
# The build is installed into _build/libvips/<version> unless
# VIX_LIBVIPS_PREFIX names another directory. The script writes an
# env.sh beside it that sets VIX_COMPILATION_MODE, VIX_LIBVIPS_PREFIX
# and the PKG_CONFIG_PATH that Vix needs to find libvips and the
# libraries it was built with. To compile Vix against it:
#
#   source _build/libvips/8.18.8/env.sh
#   mix deps.compile vix --force
#
# HEIC encoding uses x265, which is GPL licensed. The build is for
# testing and is never distributed.

set -euo pipefail

# The release vix ships precompiled, so this build differs from the
# precompiled one only in its codecs. 8.19.0 crashes in draw_mask
# (libvips/libvips#5386) and changes upscaling and animated
# thumbnails, which Image is not yet ready for.
VIPS_VERSION="8.18.8"
VIPS_SHA256="7871fc98498d90879d866b7de46cb52209dc859de7662dd6f596e7b0ff95014b"
VIPS_URL="https://github.com/libvips/libvips/releases/download/v${VIPS_VERSION}/vips-${VIPS_VERSION}.tar.xz"

# Ubuntu does not package libultrahdr, which libvips needs for UltraHDR
# gain maps, so it is built into the same prefix wherever pkg-config
# cannot find it. 1.4.0 is the release Homebrew ships; libvips' UltraHDR
# support is written against the 1.x API.
UHDR_VERSION="1.4.0"
UHDR_SHA256="e7e1252e2c44d8ed6b99ee0f67a3caf2d8a61c43834b13b1c3cd485574c03ab9"
UHDR_URL="https://github.com/google/libultrahdr/archive/refs/tags/v${UHDR_VERSION}.tar.gz"

BREW_PACKAGES=(
  meson ninja pkgconf glib expat jpeg-turbo libpng libspng webp libtiff
  cgif libexif little-cms2 libheif libde265 x265 aom jpeg-xl openjpeg
  librsvg libimagequant highway fftw orc pango fontconfig libarchive
  libultrahdr
)

APT_PACKAGES=(
  build-essential meson ninja-build cmake pkg-config curl xz-utils
  libglib2.0-dev libexpat1-dev zlib1g-dev libjpeg-turbo8-dev libpng-dev
  libspng-dev libwebp-dev libtiff-dev libcgif-dev libexif-dev liblcms2-dev
  libheif-dev libheif-plugin-libde265 libheif-plugin-x265
  libheif-plugin-aomenc libheif-plugin-dav1d libjxl-dev libopenjp2-7-dev
  librsvg2-dev libimagequant-dev libhwy-dev libfftw3-dev liborc-0.4-dev
  libpango1.0-dev libfontconfig-dev libarchive-dev
)

# Formats the build must both encode and decode.
REQUIRED_FORMATS=(heic avif jxl jp2 jpg png webp gif tif)

root="$(cd "$(dirname "$0")/.." && pwd)"
prefix="${VIX_LIBVIPS_PREFIX:-${root}/_build/libvips/${VIPS_VERSION}}"
install_deps=false
force=false

for argument in "$@"; do
  case "${argument}" in
    --install-deps) install_deps=true ;;
    --force) force=true ;;
    --print-apt-packages)
      echo "${APT_PACKAGES[*]}"
      exit 0
      ;;
    *)
      echo "Unknown argument: ${argument}" >&2
      exit 64
      ;;
  esac
done

run_as_root() {
  if [ "$(id -u)" -eq 0 ]; then
    "$@"
  else
    sudo "$@"
  fi
}

install_dependencies() {
  case "$(uname -s)" in
    Darwin)
      brew install "${BREW_PACKAGES[@]}"
      ;;
    Linux)
      run_as_root apt-get -o Acquire::Retries=5 -o Acquire::http::Timeout=60 update
      DEBIAN_FRONTEND=noninteractive run_as_root apt-get -y \
        -o Acquire::Retries=5 -o Acquire::http::Timeout=60 \
        install --no-install-recommends "${APT_PACKAGES[@]}"
      ;;
    *)
      echo "Installing dependencies is supported on macOS and Ubuntu only." >&2
      exit 1
      ;;
  esac
}

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d ' ' -f 1
  else
    shasum -a 256 "$1" | cut -d ' ' -f 1
  fi
}

# Downloads a tarball and stops unless its checksum matches.
download() {
  local url="$1" sha256="$2" output="$3"

  echo "Downloading ${url}"
  curl --fail --silent --show-error --location --retry 5 --output "${output}" "${url}"

  local actual
  actual="$(sha256_of "${output}")"
  if [ "${actual}" != "${sha256}" ]; then
    echo "Checksum mismatch for ${url}: expected ${sha256}, got ${actual}" >&2
    exit 1
  fi
}

build_ultrahdr() {
  local source="${work_dir}/libultrahdr"
  mkdir -p "${source}"
  download "${UHDR_URL}" "${UHDR_SHA256}" "${work_dir}/libultrahdr.tar.gz"
  tar -xzf "${work_dir}/libultrahdr.tar.gz" -C "${source}" --strip-components=1

  # 1.4.0's ultrahdrcommon.h uses uint8_t without including <cstdint>,
  # which gcc 15 rejects, so the header is included on the command line.
  cmake -S "${source}" -B "${source}/build" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_CXX_FLAGS="-include cstdint" \
    -DCMAKE_INSTALL_PREFIX="${prefix}" \
    -DCMAKE_INSTALL_LIBDIR=lib \
    -DUHDR_BUILD_EXAMPLES=OFF
  cmake --build "${source}/build"
  cmake --install "${source}/build"
}

# Encodes a small image in each required format and decodes it again,
# which proves the codec is present, not only that libvips was
# configured with it. libheif, for example, opens a HEIC header even
# when it has no HEVC decoder.
verify_build() {
  local vips="${prefix}/bin/vips"
  local work
  work="$(mktemp -d)"

  echo "Verifying ${prefix}"
  "${vips}" --version

  "${vips}" black "${work}/black.v" 16 16 --bands 3

  local failed=false
  for format in "${REQUIRED_FORMATS[@]}"; do
    if "${vips}" copy "${work}/black.v" "${work}/sample.${format}" &&
      "${vips}" copy "${work}/sample.${format}" "${work}/decoded.v" &&
      [ "$("${prefix}/bin/vipsheader" -f width "${work}/decoded.v")" = "16" ]; then
      echo "  ${format}: encodes and decodes"
    else
      echo "  ${format}: FAILED" >&2
      failed=true
    fi
  done

  # TIFF's codecs come from libtiff, not libvips. Homebrew's libtiff
  # has no WebP, so the suite's WebP-compressed TIFF test fails there.
  if ! "${vips}" copy "${work}/black.v" "${work}/sample.tif[compression=webp]" 2>/dev/null; then
    echo "  warning: libtiff cannot write WebP-compressed TIFF, so that test will fail" >&2
  fi

  rm -rf "${work}"

  if [ "${failed}" = true ]; then
    echo "libvips at ${prefix} cannot encode and decode every required format." >&2
    return 1
  fi
}

if [ "${install_deps}" = true ]; then
  install_dependencies
fi

export PKG_CONFIG_PATH="${prefix}/lib/pkgconfig${PKG_CONFIG_PATH:+:${PKG_CONFIG_PATH}}"

# Homebrew keeps some packages (libarchive, expat, zlib) out of its
# shared prefix, so pkg-config only finds them in their own directories.
# Vix needs the same path, so env.sh records it.
if [ "$(uname -s)" = Darwin ] && command -v brew >/dev/null 2>&1; then
  for package_prefix in $(brew --prefix "${BREW_PACKAGES[@]}" 2>/dev/null); do
    if [ -d "${package_prefix}/lib/pkgconfig" ]; then
      PKG_CONFIG_PATH="${PKG_CONFIG_PATH}:${package_prefix}/lib/pkgconfig"
    fi
  done
fi

# Everything installed into the prefix finds the rest of it through an
# rpath, as Vix's NIF will: libvips finds a libultrahdr built here, and
# the command line tool finds libvips. Verification sets no library
# path, so it loads libraries exactly as the NIF does.
export LDFLAGS="-Wl,-rpath,${prefix}/lib${LDFLAGS:+ ${LDFLAGS}}"

write_environment() {
  cat > "${prefix}/env.sh" <<ENV
# Written by scripts/build_libvips.sh. Source it before compiling Vix.
export VIX_COMPILATION_MODE=PLATFORM_PROVIDED_LIBVIPS
export VIX_LIBVIPS_PREFIX="${prefix}"
export PKG_CONFIG_PATH="${PKG_CONFIG_PATH}"
ENV

  echo
  echo "libvips ${VIPS_VERSION} is in ${prefix}. To compile Vix against it:"
  echo
  echo "  source ${prefix}/env.sh"
  echo "  mix deps.compile vix --force"
}

# The prefix records the checksum of the script that built it, so a
# change to this script (a new release, a changed option) rebuilds.
script_sha256="$(sha256_of "$0")"
stamp="${prefix}/build_libvips.sha256"

# A build restored from a cache is kept only while it still works: a
# codec library upgraded underneath it fails verification and is rebuilt.
if [ "${force}" = false ] && [ -f "${stamp}" ] &&
  [ "$(cat "${stamp}")" = "${script_sha256}" ]; then
  echo "libvips ${VIPS_VERSION} is already built in ${prefix} by this script"
  if verify_build; then
    write_environment
    exit 0
  fi
  echo "Rebuilding libvips ${VIPS_VERSION}"
fi

work_dir="$(mktemp -d)"
trap 'rm -rf "${work_dir}"' EXIT

source_dir="${work_dir}/vips"
mkdir -p "${source_dir}"
download "${VIPS_URL}" "${VIPS_SHA256}" "${work_dir}/vips.tar.xz"
tar -xJf "${work_dir}/vips.tar.xz" -C "${source_dir}" --strip-components=1

rm -rf "${prefix}"

if ! pkg-config --exists libuhdr; then
  build_ultrahdr
fi

# Codecs are built in rather than loaded as modules, so the library
# needs no module directory at run time. The libdir is fixed to lib
# because Vix looks for <prefix>/lib/pkgconfig. Loaders the precompiled
# libvips does not have either are disabled, so a library that happens
# to be installed (ImageMagick, Poppler and others from Homebrew) does
# not make one machine's build differ from another's.
meson setup "${source_dir}/build" "${source_dir}" \
  --prefix="${prefix}" \
  --libdir=lib \
  --buildtype=release \
  -Ddeprecated=false \
  -Dexamples=false \
  -Dintrospection=disabled \
  -Dmodules=disabled \
  -Dheif=enabled \
  -Djpeg-xl=enabled \
  -Dopenjpeg=enabled \
  -Djpeg=enabled \
  -Dpng=enabled \
  -Dspng=enabled \
  -Dwebp=enabled \
  -Dtiff=enabled \
  -Dcgif=enabled \
  -Dexif=enabled \
  -Dlcms=enabled \
  -Drsvg=enabled \
  -Dimagequant=enabled \
  -Dhighway=enabled \
  -Dpangocairo=enabled \
  -Dfontconfig=enabled \
  -Duhdr=enabled \
  -Darchive=enabled \
  -Dmagick=disabled \
  -Dpoppler=disabled \
  -Dpdfium=disabled \
  -Dopenslide=disabled \
  -Dopenexr=disabled \
  -Draw=disabled \
  -Dcfitsio=disabled \
  -Dmatio=disabled \
  -Dnifti=disabled

meson compile -C "${source_dir}/build"
meson install -C "${source_dir}/build"

verify_build || exit 1
echo "${script_sha256}" > "${stamp}"
write_environment
