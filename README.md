# Image

`Image` is a fast, memory-efficient image processing library for Elixir. It is a high-level wrapper around [Vix](https://hex.pm/packages/vix), the Elixir bindings for the [libvips](https://www.libvips.org) C library, and provides an idiomatic functional API for image manipulation, drawing, text rendering, EXIF/XMP metadata, video frame extraction (via Xav/FFmpeg), blurhash, perceptual hashing, and many other image-related operations.

Machine-learning features (object detection, image classification, image segmentation, face detection, image captioning, background removal, and zero-shot classification) live in the companion [`image_vision`](https://hex.pm/packages/image_vision) library, which depends on `:image` and pulls in [Nx](https://hex.pm/packages/nx), [EXLA](https://hex.pm/packages/exla), and optionally [Ortex](https://hex.pm/packages/ortex) and [Bumblebee](https://hex.pm/packages/bumblebee).

In a simple resize benchmark, `Image` is approximately 2 to 3 times faster than [Mogrify](https://hex.pm/packages/mogrify) and uses about 5 times less memory.

Documentation can be found at [hexdocs.pm/image](https://hexdocs.pm/image).

## Features

* **Image processing** — open, write (including `.ico` icons), resize, thumbnail, crop, embed, rotate, flip, flatten, trim, replace colour, chroma key, warp perspective, distort, blur (Gaussian, box, bilateral), sharpen, modulate, vibrance, tone map, local contrast, equalize, blend, composite, mask, dilate / erode, edge detect.

* **Drawing** — `Image.Draw` provides points, rectangles, circles, lines, masks, flood fill, image overlay, smudge.

* **Text rendering** — `Image.Text` produces antialiased text overlays with full Pango markup support, font selection, alignment, background fills, stroke, and per-character control. Text can be fitted to a box from a list of font sizes and a line limit, shortened at a word or a sentence, and `Image.Text.text_with_fit/2` reports the size and text chosen.

* **Colour management** — colour arguments accept atoms, hex strings, CSS named colours, hex shorthand, `#RRGGBBAA`, `Color.*` structs, CSS Color 4 / 5 functions (`rgb()`, `hsl()`, `lab()`, `oklch()`, `color-mix()`, relative colour syntax via `from`, `none` keyword, `calc()`), and are converted to the **target image's interpretation** via `Image.Pixel.to_pixel/3`. The same colour string draws correctly on sRGB, Lab, scRGB, CMYK, 16-bit, and greyscale images.

* **Colour spaces** — `Image.colorspace/1`, `Image.to_colorspace/2`, and conversion between every libvips colour space: sRGB, scRGB, 16-bit RGB, Lab, LCh, OKLab, OKLCh, CMYK, HSV, XYZ, Yxy, CMC, LabQ and greyscale.

* **UltraHDR** — the gain map of an UltraHDR JPEG stays aligned through resize, crop, rotate, flip and embed and is written back on save; `Image.GainMap` inspects, removes or applies it. See [the HDR and gain maps guide](https://hexdocs.pm/image/hdr_and_gain_maps.html).

* **Dominant colour and palette extraction** — `Image.dominant_color/2` with two methods: a fast 3D-histogram (default) and an imagequant-backed perceptual quantiser. See [the performance guide](https://hexdocs.pm/image/performance.html) for benchmarks.

* **K-means clustering** — `Image.k_means/2` clusters the colours of an image in Oklab, `Image.reduce_colors/2` recolours an image with them, and `Image.Palette.extract/2` picks a small representative palette.

* **Histogram operations** — `Image.histogram/1`, `Image.equalize/2`, per-band statistics, percentile, mean, median.

* **Metadata** — `Image.exif/1`, `Image.iptc/1` and `Image.xmp/1` read EXIF, IPTC and XMP, `Image.has_metadata?/1` says whether an image carries any, and `Image.remove_metadata/2` and `Image.minimize_metadata/1` remove it.

* **Privacy scan** — `Image.Privacy.scan/1` finds identifying and tracking data in an image, such as Facebook's `FBMD` identifier, camera serial numbers, GPS coordinates and hidden thumbnails.

* **ICC colour profiles** — `Image.ICCProfile` for libvips' built-in profiles (`:srgb`, `:cmyk`, `:p3`), Adobe RGB (1998) and Apple Generic RGB compatible profiles (`:adobe_rgb`, `:apple_rgb`), arbitrary `.icc` files and the profile embedded in an image, such as Display P3 in a phone's photo.

* **Image streaming** — open and write directly from `File.Stream`s, `Plug.Conn`s, in-memory binaries, and S3 sources.

* **Optional integrations** — each is compiled only when its optional dependency is present:

  * `Image.Video` (frame extraction, seek, webcam) via [Xav](https://hex.pm/packages/xav), an Elixir wrapper around FFmpeg. Requires FFmpeg 6, 7 or 8 on the system.

  * QR code encoding and decoding via the sibling [`image_qrcode`](https://hex.pm/packages/image_qrcode) package (Nayuki QR-Code-generator + quirc; no `:evision` dependency).

  * `Image.to_nx/2` / `Image.from_nx/1` via [Nx](https://hex.pm/packages/nx).

  * **Object detection, image classification, image segmentation, face detection, image captioning, background removal, and zero-shot classification** live in the separate [`:image_vision`](https://hex.pm/packages/image_vision) package. Add it alongside `:image` in your `mix.exs` to get `Image.Detection`, `Image.Classification`, `Image.Segmentation`, `Image.FaceDetection`, `Image.Captioning`, `Image.Background`, and `Image.ZeroShot`.

* **Hashing** — perceptual difference hash (`Image.dhash/2`), blurhash encode/decode (`Image.Blurhash`), Hamming distance.

* **YUV interop** — `Image.YUV` for raw YUV file/binary I/O in C420/C422/C444 chroma subsampling and BT.601/BT.709 colour spaces.

* **Kino integration** — `Image.Kino` renders images in [Livebook](https://livebook.dev) without manual conversion.

* **Social media presets** — `Image.Social` with the standard image sizes for X, Facebook, Instagram, LinkedIn, Pinterest, YouTube, Snapchat, and TikTok.

* **Bundled fonts** — ships Anton, an openly licensed font in the style of Impact, so `Image.meme/3` renders the same everywhere.

* **Structured errors** — every fallible function returns `{:ok, value}` or `{:error, %Image.Error{}}`. The error struct carries an atom `:reason` (or the message string when the error comes from libvips), `:operation`, `:path`, `:value`, and a derived `:message`. Bang variants raise the same struct.

## Supported Elixir and OTP versions

`Image` supports **Elixir 1.17** and later on **OTP 26** and later, and is tested on every Elixir release from 1.17 to 1.20 with each OTP release it supports.

On OTP 26, also add the [json_polyfill](https://hex.pm/packages/json_polyfill) package, `{:json_polyfill, "~> 0.2 or ~> 1.0"}`: it provides the OTP 27 `:json` module that the `color` dependency uses. OTP 27 and later need no extra dependency.

## Installation

Add `:image` to your dependencies:

```elixir
def deps do
  [
    {:image, "~> 1.3"}
  ]
end
```

`libvips` is bundled by default via `:vix`, so you don't need to install it system-wide. See the "Installing Libvips" section below if you want to bring your own libvips for additional format support.

## Quick start

### Open, transform, write

```elixir
{:ok, image} = Image.open("photo.jpg")
{:ok, thumb} = Image.thumbnail(image, 256)
{:ok, _written} = Image.write(thumb, "thumb.jpg", quality: 85)
```

### Resize, crop, rotate

```elixir
image
|> Image.resize!(0.5)
|> Image.crop!(0, 0, 400, 400)
|> Image.rotate!(15)
|> Image.write!("derived.png")
```

### Compose and draw

```elixir
{:ok, base} = Image.new(800, 600, color: :white)
{:ok, with_circle} = Image.Draw.circle(base, 400, 300, 100, color: "#ff0000")
{:ok, with_text} = Image.Text.text("Hello world", font_size: 64)
{:ok, composed} = Image.compose(with_circle, with_text, x: :center, y: :middle)
```

### Colour-aware operations

Colour arguments work in any colour space:

```elixir
# Draws actual Lab red, not [255, 0, 0] reinterpreted as Lab
{:ok, lab_image} = Image.to_colorspace(image, :lab)
{:ok, _} = Image.Draw.rect(lab_image, 0, 0, 100, 100, color: :red)

# CSS Color 5 syntax everywhere
{:ok, _} = Image.Draw.rect(image, 0, 0, 100, 100,
  color: "color-mix(in oklch, red 40%, blue)")

# Relative colour syntax
{:ok, _} = Image.Draw.circle(image, 50, 50, 25,
  color: "oklch(from teal calc(l + 0.1) c h)")
```

### Dominant colour

```elixir
{:ok, [r, g, b]} = Image.dominant_color(image)

{:ok, palette} = Image.dominant_color(image, method: :imagequant, top_n: 8)
# => [{124, 30, 4}, {200, 88, 12}, ...]
```

### EXIF metadata

```elixir
{:ok, image} = Image.open("photo.jpg")
{:ok, exif} = Image.exif(image)
exif[:make]
# => "FUJIFILM"
```

### Privacy scan

```elixir
{:ok, findings} = Image.Privacy.scan("photo.jpg")
Enum.map(findings, &{&1.kind, &1.field})
# => [person: :artist, device_id: :body_serial_number, location: :gps, hidden_data: :thumbnail]
```

### Streaming

```elixir
"photo.jpg"
|> File.stream!(64_000)
|> Image.open!()
|> Image.thumbnail!(256)
|> Image.write!(File.stream!("thumb.jpg"))
```

### QR codes

QR encoding and decoding live in the sibling [`image_qrcode`](https://hex.pm/packages/image_qrcode) package — add it to your deps and call `Image.QRCode.encode/2` / `Image.QRCode.decode/1`. The earlier in-tree `Image.QRcode` module (which depended on `:evision`) was removed in 0.67.0; `image_qrcode` replaces it, built on Nayuki's QR-Code-generator and `quirc`, with no `:evision` requirement. It is not a drop-in: the module is `Image.QRCode` (capital "C"), `decode/1` returns `{:ok, [%{payload: payload, version: version, ecc_level: level, data_type: type, corners: corners}]}` rather than a string, errors are `%Image.Error{}`, and an `Evision.Mat` is not accepted.

### Pattern-matching errors

```elixir
case Image.open(path) do
  {:ok, image} -> use_image(image)
  {:error, %Image.Error{reason: :enoent}} -> not_found(path)
  {:error, %Image.Error{reason: :invalid_option, value: value}} -> bad_option(value)
  {:error, %Image.Error{} = error} -> raise error
end
```

## Installing Libvips

Starting from `Vix` v0.16.0, `libvips` can be either bundled (default) or platform-provided. The default uses precompiled NIF binaries built from the [sharp-libvips](https://github.com/lovell/sharp-libvips/) project — no system dependencies required, ideal for Livebook and Heroku-style deploys.

For additional format support (HEIC, JPEG XL, JPEG 2000, HEIF compression options, specialised codecs) you can use the platform's libvips:

```bash
# macOS
brew install libvips

# Debian / Ubuntu
apt install libvips-dev

# Fedora / RHEL
dnf install vips-devel
```

Then set `VIX_COMPILATION_MODE=PLATFORM_PROVIDED_LIBVIPS` at compile time and at runtime. See the [Vix documentation](https://hexdocs.pm/vix) for the full list.

The bundled libvips decodes AVIF but not HEIC, JPEG XL or JPEG 2000: a HEIC file opens, but its pixels fail to decode without an HEVC decoder such as libde265. [`Image.decodes?/1`](https://hexdocs.pm/image/Image.html#decodes?/1) and [`Image.encodes?/1`](https://hexdocs.pm/image/Image.html#encodes?/1) report what the libvips in use can do. Writing JPEG XL and JPEG 2000 with `Image.write/3` likewise needs a libvips built with libjxl and OpenJPEG.

## Installing FFmpeg (for `Image.Video`)

`Image.Video` is powered by [Xav](https://hex.pm/packages/xav), which wraps the FFmpeg C libraries as a NIF. FFmpeg itself is not bundled — you need to install the FFmpeg development packages (version 6, 7 or 8; Xav 0.12 does not compile against FFmpeg 9) on the system where `:image` is compiled *and* where it runs.

`Image.Video` and the `:xav` optional dependency only compile when these libraries are present. Projects that don't use video don't need to install anything here.

```bash
# macOS (Apple Silicon)
brew install pkg-config ffmpeg@8
export PKG_CONFIG_PATH="$(brew --prefix ffmpeg@8)/lib/pkgconfig"

# macOS (Intel)
brew install ffmpeg@8
export CPATH="$(brew --prefix ffmpeg@8)/include"
export LIBRARY_PATH="$(brew --prefix ffmpeg@8)/lib"

# Debian / Ubuntu
apt install libavcodec-dev libavformat-dev libavutil-dev \
            libswscale-dev libavdevice-dev

# Fedora / RHEL
dnf install pkg-config ffmpeg-devel ffmpeg-libs
```

On macOS, Homebrew's `ffmpeg` is now version 9, so install `ffmpeg@8` and set the variables above in the shell that compiles Xav. If Xav has already failed to compile, run `mix deps.compile xav --force` there.

Note: Fedora's default repositories don't ship FFmpeg. Enable [RPM Fusion](https://rpmfusion.org/) first with `dnf install https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-$(rpm -E %fedora).noarch.rpm` before installing `ffmpeg-devel`.

Windows is not currently supported by Xav. See the [Xav installation guide](https://github.com/elixir-webrtc/xav/blob/main/INSTALL.md) for the upstream source of these commands and any updates.

## Optional dependencies

`Image` is small and self-contained at its core. The following optional dependencies enable specific features:

| Dependency | Enables |
|---|---|
| `:nx` | `Image.to_nx/2`, `Image.from_nx/1`, tensor interop |
| `:xav` | `Image.Video` (FFmpeg-backed frame extraction) |
| `:evision` | `Image.to_evision/2`, `Image.from_evision/1` (Mat ↔ Vimage interop) |
| `:image_vision` | `Image.Detection`, `Image.Classification`, `Image.Segmentation`, `Image.FaceDetection`, `Image.Captioning`, `Image.Background`, and `Image.ZeroShot` (has dependencies to Nx, EXLA, and optionally Bumblebee and Ortex) |
| `:image_qrcode` | QR code encoding and decoding (sibling package — replaces the removed `Image.QRcode`) |
| `:image_lens_correction` | Correct camera-lens distortion, vignetting, or chromatic aberration |
| `:image_ocr` | Run OCR over image content |
| `:plug` | streaming via `Plug.Conn` |
| `:req` | streaming over HTTP |
| `:kino` | `Image.Kino` (Livebook integration) |

Each is detected at compile time; the corresponding `Image` module is conditionally compiled. Add only the deps you actually use.

## Supervision

Image starts one supervised process, `Image.TaskSupervisor`, under which `Image.from_req_stream/2` runs each HTTP request so that a failing request returns an error instead of exiting the caller. The `:image` application starts it by default. To own the supervision yourself, set the dependency to `runtime: false` and add `Image.Supervisor` to your own supervision tree:

```elixir
# mix.exs
{:image, "~> 1.3", runtime: false}

# application.ex
children = [
  Image.Supervisor
]
```

With `runtime: false` Mix starts neither `:image` nor the applications it depends on that your own application does not. `Image.from_req_stream/2` needs `:req` started before it is called, so depend on `:req` yourself or add it to `:extra_applications`; otherwise the request returns `{:error, %Image.Error{reason: :request_failed}}`.

See [`Image.Supervisor`](https://hexdocs.pm/image/Image.Supervisor.html) for details.

## Configuring libvips

`libvips` exposes several environment variables that control debugging, concurrency, memory leak detection, and security. Each has a sensible default; the most commonly tuned ones:

* `VIPS_BLOCK_UNTRUSTED=TRUE` blocks the loaders libvips marks as untrusted, such as SVG and CSV. libvips reads it once, when it starts, so it must be exported in the operating-system environment before the BEAM starts; `System.put_env/2` has no effect. `Vix.Vips.block_untrusted_set/1` does the same at runtime. It is not set by default.

* `VIPS_CONCURRENCY=N` caps the libvips thread pool. Default is the system core count. Lower it if image processing is competing with other workloads.

* `VIPS_LEAK=true` enables libvips' memory leak reporter.

* `G_DEBUG=fatal-criticals` aborts on the first GLib critical.

You can also set the concurrency programmatically with `Image.put_concurrency/1` and read it back with `Image.get_concurrency/0`.

## FFmpeg / Xav log noise

If you use `Image.Video` (which is backed by [Xav](https://hex.pm/packages/xav) / FFmpeg) you may see lines like

```text
[swscaler @ 0x1490a0000] No accelerated colorspace conversion found from yuv420p to rgb24.
```

written to `stderr` during frame decoding. These are **informational notices** from FFmpeg's `libswscale`, **not errors**. They mean that `libswscale` does not have a hand-optimised SIMD path for that particular pixel-format conversion on your CPU, so it is using its generic C fallback. Decoded frames are bit-for-bit correct either way.

The messages come from FFmpeg writing directly to `stderr` at its default log level (`AV_LOG_INFO`). Xav does not currently expose `av_log_set_level/1`, so the only way to silence them from application code is to install an FFmpeg build that has the SIMD path for your architecture (typically an FFmpeg compiled with `--enable-runtime-cpudetect` and any of `--enable-asm`, `--enable-x86asm`, or platform ASM flags — most distribution packages already do this). On Apple Silicon the arm64 optimised path for `yuv420p → rgb24` is not in FFmpeg's `swscale` as of FFmpeg 7.x, which is why macOS users on M-series machines see the notice most often.

If the noise is disruptive during tests or automation, you can redirect stderr for the command in question, e.g. `mix test 2> /dev/null`. Do not do this for production — suppressing stderr will also hide real FFmpeg errors.

## Security considerations

* `libvips` and the underlying loaders are written in C; a malicious input has the potential to crash the BEAM if libvips itself crashes. In comparison to ImageMagick (638+ CVEs across its history), libvips has had a much smaller attack surface (~8 CVEs, all promptly fixed).

* To process images from untrusted sources, block libvips' untrusted loaders: export `VIPS_BLOCK_UNTRUSTED=TRUE` before the BEAM starts, or call `Vix.Vips.block_untrusted_set(true)`. Neither is the default. Blocking them also blocks the SVG loader, so `Image.from_svg/1` and `Image.Shape` then return errors; `Image.Draw`, `Image.circle/2`, `Image.rounded/2` and the text backgrounds keep working.

* When displaying user-supplied images on a web page, sanitise EXIF / XMP metadata before passing it to a browser — embedded HTML in metadata fields is a known vector.

* Image processing is CPU-intensive and the default libvips concurrency equals the host core count. For multi-tenant workloads, lower `VIPS_CONCURRENCY` to avoid CPU starvation.

## Documentation

* **[Thumbnailing](https://hexdocs.pm/image/thumbnailing.html)** — cropping strategies, rounded and squircle masks, and avatars.

* **[HDR and gain maps](https://hexdocs.pm/image/hdr_and_gain_maps.html)** — opening, transforming and writing UltraHDR images.

* **[Privacy and tracking metadata](https://hexdocs.pm/image/privacy.html)** — finding identifying and tracking data in an image, and removing it.

* **[Performance](https://hexdocs.pm/image/performance.html)** — getting the most throughput from a pipeline.

* **[Low quality image placeholders](https://hexdocs.pm/image/lqip_css.html)** — CSS-only placeholders generated from an image.

* **[Edge masking](https://hexdocs.pm/image/image_edge_masking.html)** and **[colour clustering](https://hexdocs.pm/image/color_clustering.html)** — livebooks to run locally.

* **[Developing Image](https://hexdocs.pm/image/development.html)** — setting up a local checkout to contribute, and what to run before opening a pull request.

The full API reference is at [hexdocs.pm/image](https://hexdocs.pm/image).

## License

Apache 2.0, with the bundled Anton font under the SIL Open Font License 1.1. See [LICENSE.md](https://github.com/elixir-image/image/blob/v1.3.0/LICENSE.md) for the full text.
