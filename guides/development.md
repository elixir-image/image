# Developing Image

This guide is for contributors working on `Image` itself. Using the library in your own project needs none of it — `libvips` ships prebuilt with `vix` and the optional dependencies are genuinely optional there.

## What you need

* **A C toolchain** — `cc` and `make`. Xcode command line tools on macOS, `build-essential` on Debian and Ubuntu.

* **ffmpeg** — only to work on `Image.Video`. The `xav` dependency binds to it, so a mismatch between the installed ffmpeg and the version `xav` expects shows up as a compilation failure.

* **An S3-compatible server** — only to run the S3 streaming tests, which are excluded by default. See "The S3 streaming tests" below.

`libvips` itself is bundled by `vix`, so there is nothing to install for it. The bundled build cannot decode or encode HEIC, JPEG XL or JPEG 2000; to test those, build libvips from source as described in [Testing against libvips built from source](#testing-against-libvips-built-from-source).

## Getting started

```bash
git clone https://github.com/elixir-image/image.git
cd image
mix deps.get
git config core.hooksPath .githooks
mix test
```

The `core.hooksPath` line is worth doing first. It enables `.githooks/pre-commit`, which runs `mix format` over staged Elixir files so that CI's formatting check has nothing to flag. Git does not enable committed hooks on clone, so each contributor sets this once per checkout.

## Optional dependencies are not optional here

Every dependency marked `optional: true` in `mix.exs` is still fetched and compiled in this repository's own `dev` and `test` environments. `optional: true` only means a *consumer* of the published package may leave it out — the test suite here exercises all of them.

That matters because large parts of the library are compiled conditionally. A module whose dependency is missing is not merely untested, it does not exist. Tests that need an optional dependency are therefore tagged with it, and `test/test_helper.exs` excludes them when it is not loaded; test files that need one throughout are defined only when it is. See "Testing without the optional dependencies" below.

| Dependency | What it enables |
|---|---|
| `nx` | `Image.to_nx/2`, `Image.from_nx/1` and parts of `Image.BandFormat` |
| `evision` | `Image.to_evision/1` and `Image.from_evision/1` |
| `xav` | `Image.Video` |
| `kino` | `Image.Kino` |
| `plug` | `Image.write/3` to a `Plug.Conn`, and the streaming tests |
| `req` | `Image.from_req_stream/2`, `Image.from_req_stream_with_response/2` |
| libvips built with FFTW | `Image.fft`, `Image.fft!` and `Image.skew_angle` |

The last row is not a mix dependency. Those three functions exist only when the libvips in use was built with FFTW, which the bundled build may not have been, so they can be undefined on your machine and defined in CI. They are written without an arity above for that reason — a documentation reference to a function that does not exist on the machine building the documentation fails the build.

## Running the tests

```bash
mix test
```

`test/test_helper.exs` decides what to exclude, and prints what it left out:

* **Text rendering** — the `:text` and `:text_avatar` tests compare rendered text with reference images, so they run only with the fonts the references were made with: `PANGOCAIRO_BACKEND=fc FONTCONFIG_FILE=$PWD/test/support/fonts/fonts.conf mix test`. CI sets both.

* **Gain maps** — the `:gain_map` tests run only when libvips was built with libuhdr, which the precompiled libvips is.

* **HEIC, JPEG XL and JPEG 2000** — tests tagged `:heic`, `:jxl` or `:jp2` run only when libvips can both decode and encode the format, which the precompiled libvips cannot. They run against a libvips built from source, as described below.

* **S3 streaming** — the `:s3` tests run only with `--include s3`, as described below.

* **Optional dependencies** — tests tagged `:nx`, `:video` (xav), `:kino`, `:plug` or `:s3` (ExAws) run only when that dependency is loaded.

### Testing without the optional dependencies

A consumer who adds only `:image` builds it without any optional dependency, and CI has a row that does the same. `mix test` has no flag for it, so compile without them first, in a build directory of its own so that the normal build is untouched:

```bash
MIX_ENV=test MIX_BUILD_ROOT=_build_no_optional mix compile --no-optional-deps --warnings-as-errors
```

```bash
MIX_ENV=test MIX_BUILD_ROOT=_build_no_optional mix test --no-compile --no-deps-check
```

A warning in the first command, such as a call to an optional module that is not guarded at compile time, is a defect a consumer would see too.

### Testing against libvips built from source

The precompiled libvips that `vix` ships has no HEIC, JPEG XL or JPEG 2000 codec, so those code paths are tested against a libvips built by `scripts/build_libvips.sh`, as one CI row does. The script builds a pinned libvips release with those codecs required, checks that every format encodes and decodes, and installs it into `_build/libvips/<version>` with an `env.sh` beside it. `--install-deps` installs the build dependencies with Homebrew or apt first:

```bash
scripts/build_libvips.sh --install-deps
```

Then compile `vix` against it and run the suite in a build directory of its own, so the normal build keeps the precompiled libvips:

```bash
source _build/libvips/8.18.8/env.sh
```

```bash
MIX_ENV=test MIX_BUILD_ROOT=_build_libvips mix deps.compile vix --force
```

```bash
MIX_BUILD_ROOT=_build_libvips mix test
```

The script rebuilds only when it has changed, so running it again is cheap. On macOS one test fails: Homebrew's libtiff has no WebP codec, so a WebP-compressed TIFF cannot be written, and the script warns about it. The CI row runs on Ubuntu, whose libtiff has WebP. HEIC encoding uses x265, which is GPL licensed; the build is for testing and is never distributed.

### Testing at the minimum dependency versions

CI also runs the suite on the oldest toolchain with every dependency at the lowest version `mix.exs` allows. `.github/scripts/pin_minimum_dependencies.exs` rewrites the requirements to those versions, and stops if one no longer satisfies its requirement, so a floor raised in `mix.exs` needs its pin raised too. To run it locally, work in a copy of the repository, since the script rewrites `mix.exs`:

```bash
elixir .github/scripts/pin_minimum_dependencies.exs && mix deps.unlock --all && mix deps.get && mix test
```

### The S3 streaming tests

`test/stream_image_s3_test.exs` streams images to and from an S3-compatible server. Its tests are tagged `:s3`, and `test/test_helper.exs` excludes them unless they are asked for:

```bash
mix test --include s3
```

The Elixir side is `ex_aws_s3`, declared `only: [:dev, :test]` in `mix.exs`, using `ExAws.Request.Req` over Image's optional `req` dependency, so nothing extra needs adding. The endpoint is configured in `config/test.exs`: host `127.0.0.1`, port `9000`, bucket `images`, region `local`, with credentials read from `MINIO_ROOT_USER` and `MINIO_ROOT_PASSWORD`. The tests create the bucket if it is missing and upload the image they read, so a fresh server needs no seeding.

CI runs [Adobe S3Mock](https://github.com/adobe/S3Mock) as a service container, and the same image is the quickest way to run the tests locally. S3Mock accepts any credentials, but ExAws will not sign a request without them, so export any two values:

```bash
docker run --rm -d --name image-s3mock -p 9000:9090 adobe/s3mock:5.2.3
export MINIO_ROOT_USER=s3mock
export MINIO_ROOT_PASSWORD=s3mock
mix test --include s3
```

[minio](https://min.io) works too. It uses the same two variables for its root credentials, so exporting them once serves both:

```bash
export MINIO_ROOT_USER=minioadmin
export MINIO_ROOT_PASSWORD=minioadmin
minio server ~/.minio-image-dev --console-address :9001
```

Run with `--include s3` and no server, or without the credentials exported, and the six tests are reported invalid with `Required key: :secret_access_key is nil in config!` or a connection error. Nothing else in the suite depends on them.

## Test images

Every image the tests need is committed, so a clone is all you need and there is nothing to download.

* **`test/support/images`** — the source images tests read, around 25MB across 43 files.

* **`test/support/validate`** — the reference images that output is compared against, 88 files.

A test that compares output against a reference calls `assert_images_equal/3`, which scores the difference rather than demanding an exact match. When the score is outside tolerance it writes the image it actually produced, plus a comparison image, into `test/support/did_not_match`. That directory is gitignored, so expect files to appear there when a visual test fails and do not commit them — open them to see what changed.

Adding a fixture is fine when an existing image cannot show the behaviour. Keep it as small as the test allows, since these files live in the repository forever, and make sure its licence permits redistribution. `test/support/images/bitonal.jpg` is an example: a single band JPEG contributed by the reporter of a greyscale bug, derived from a public domain painting.

## Before opening a pull request

These are the same checks CI runs, in the order they fail fastest:

```bash
mix format
mix credo --strict
mix test
mix dialyzer
```

Documentation is also checked, and a broken reference fails the build:

```bash
MIX_ENV=release mix docs --warnings-as-errors
```

`mix docs` writes both HTML and Markdown, the latter so that coding agents and other tooling can read the documentation. Both must build cleanly.

CI runs the suite against every Elixir from 1.17 to 1.20 on each OTP release it supports. One row — the most recent Elixir on the most recent OTP — additionally runs the formatter check, Credo, Dialyzer and the documentation build. The whole matrix must pass.

## Conventions

* **Public functions document their arguments, options, returns and examples** — under `### Arguments`, `### Options`, `### Returns` and `### Examples` headings, in that order. Examples are doctests wherever the function can be called without external state.

* **A function that can fail returns `{:ok, result}` or `{:error, reason}`** — never an exception. The `!` variant raises `Image.Error`. A guard that rejects bad input without a matching fall-through clause turns invalid input into a `FunctionClauseError`, which is a defect.

* **Errors are an `Image.Error` with an atom `:reason`** — so callers can match on the reason rather than scraping the message. Anything parameterising the error goes in `:value`. A binary `:reason` means a libvips message with no structured form yet.

* **Changelog entries are at most two sentences** — naming the function, what changed and the migration, with the detail left to the documentation and the diff.

## Troubleshooting

### xav fails to compile

`xav` binds to the ffmpeg installed on your machine, and ffmpeg removes and renames symbols between major versions. A failure naming an undeclared identifier or a missing struct member, such as `sample_fmts` with ffmpeg 9, means the installed ffmpeg is newer than the `xav` version in `mix.lock` expects.

`xav` is optional and only `Image.Video` needs it, so `mix compile --no-deps-check` will get you a working build while it is broken. Updating `xav` is the real fix.

### A function is undefined that the documentation describes

The dependency that gates it is missing, or the bundled libvips lacks a feature it needs. Check the table above, then `mix deps.get`.
