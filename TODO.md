# TODO

Work tracking for `Image`. Design documents live under [plans/](plans/), and anything longer than a short paragraph belongs there rather than here.

## Open

* [ ] **Reject unknown options everywhere** — low priority. These read options without rejecting unknown keys, as `flatten/2` did: `from_req_stream/2`, `if_then_else/4`, `minimize_metadata/2`, `dominant_color/2`, `to_colorspace/3`, `enhance/2`, `aspect/2`, `Image.Kino.show/2`, `replace_color/2`, `Image.GainMap.affine/6`, `Image.Shape.polygon/2` and `star/2`, `Image.Palette.extract/2`. Use `Image.Error.check_known_options/3`; first re-scan for functions that pass options to a callee that does not check them.

## Blocked

* [ ] **Drawing on an unreadable image kills the caller** — `Vix.Vips.MutableImage.new/1` uses `start_link`, so when `init` cannot copy the image into memory the link takes the caller down, and `Vix.Vips.Image.mutate/2` matches `{:ok, _}` on it. Every `Image.Draw` call and `Image.mutate/2` on such a `Vimage` is affected. Still present in vix 0.44.1; blocked on a later vix release fixing it upstream.

* [ ] **`:font_file` has no effect on macOS** — the precompiled libvips renders text with Pango's CoreText backend, which never sees a font registered through fontconfig, so `Image.meme/3` and `Image.Text` fall back to a system font unless `PANGOCAIRO_BACKEND=fc` is set. Linux is unaffected. Blocked on a fix upstream in libvips or vix's precompiled build; low priority, since the workaround is documented under "Fonts" in `Image.Text`.

## Deferred

* [ ] **Maker notes in the privacy scan** — camera makers' proprietary EXIF blocks can hold body serial numbers and owner names (Canon's `OwnerName` and `InternalSerialNumber`, for example), and `Image.Privacy.scan/1` does not read them. Needs a parser per maker, starting with Canon, Nikon, Sony and Apple, and sample photos to test against. `Image.remove_metadata(image, :exif)` and `strip_metadata: true` already remove them. Detail in [plans/privacy-scan.md](plans/privacy-scan.md).

## Done

* [x] **`Image.crop/5` box past the edge** — returns `:out_of_bounds`; negative positions no longer wrap or recurse forever. 2026-12-11, 1.1.0.

* [x] **`Image.from_req_stream_with_response/2`** — returns the upstream `Req.Response` with the image, for image_plug's ETag. 2026-12-11, 1.1.0.

* [x] **`Image.Palette.extract/2` raises for an unknown `:sort`** — `:sort` is checked against `Color.Palette.Sort.strategies/0` and an unknown one returns `:invalid_option`; the `color` floor is 1.2. 2026-12-09, 1.0.0.

* [x] **Readiness review nits** — `### Example` for one example and `### Examples` for more, missing `### Options` sections added, `Image.Shape.polygon/2` examples and doctests, `Image.ColorHistogram` conversions reject bad values at the head, guide and CHANGELOG corrections. 2026-12-08, 1.0.0.

* [x] **Error vocabulary drift** — `crop` `:invalid_argument` values hold the argument alone; `Video.seek/2` non-integer offsets are `:invalid_option`, no offset `:missing_option`; `Video.stream!/2` raises atom reasons. 2026-12-08, 1.0.0.

* [x] **Non-bang functions return errors** — Vix argument errors rescued in the `Image.Vips` proxies; `Math.divide` by zero, `embed`, `reduce_noise`, `compose`, `open(nil)`, `to_nx`, `Draw`, `Shape`, `Text`, `Iptc` and `mutate` validated. 2026-12-08, 1.0.0.

* [x] **CHANGELOG accuracy** — delegating functions name themselves in `:operation`, `k_means` option errors hold `{key, value}`, and the CHANGELOG claims and `Image.ColorHistogram` entry are corrected. 2026-12-08, 1.0.0.

* [x] **Specs match returns** — `Image.Draw` specs, `dhash/2` bitstring hashes in `hamming_distance/3`, `preview/1`, eVision errors, and bang-function Returns docs. 2026-12-08, 1.0.0.

* [x] **Dependency floors tested** — floors raised to versions that pass (req 0.5.11, plug 1.15, nx 0.12.1, phoenix_html 2.14), a CI row runs them on Elixir 1.17 / OTP 26, `rustler` removed. 2026-12-08, 1.0.0.

* [x] **Every libvips operation goes through `Image.Vips.Operation`** — `Image.ColorHistogram` and `Image.GainMap` no longer call `Vix.Vips.Operation` directly; the proxy test scans for it. 2026-12-08, 1.0.0.

* [x] **`from_req_stream` leaves the caller's mailbox alone** — selective receive on the response's ref; non-200 and failed requests return `:http_error` and `:request_failed`. 2026-12-08, 1.0.0.

* [x] **`VIPS_BLOCK_UNTRUSTED` documented as it works** — the start-up `System.put_env/2` never reached libvips and is removed; the README says to export the variable or call `Vix.Vips.block_untrusted_set/1`. 2026-12-08, 1.0.0.

* [x] **Malformed EXIF values** — dates, enum tags and versions of any type decode without raising, found by the 1.0 readiness review's fuzzing. 2026-12-08, 1.0.0.

* [x] **`json_polyfill` on OTP 26** — scoped to dev and test, so a path or git dependency on Image no longer fails on OTP 26; OTP 26 applications add it themselves, as for Localize. 2026-12-08, 1.0.0.

* [x] **Livebook smart cell moved to `kino_image`** — `Image.SmartCell.Transform`, its catalogue and its JavaScript client leave `image` before 1.0, so the untested client can change at 0.x; `Image.Kino` stays. 2026-12-08, 1.0.0.

* [x] **CI row for Nx 1.x** — the latest-dependencies row again without xav, whose requirement holds Nx at 0.x; it fails if Nx 1.x is not resolved. 2026-12-08, 1.0.0.

* [x] **`:invalid_option` for the remaining option errors** — `Image.to_colorspace/3` and `Image.Video.seek/2` report bad options as `:invalid_option` with `{key, value}`. 2026-12-08, 1.0.0.

* [x] **`:invalid_argument` for every positional argument** — the 20-odd per-argument reasons in `Image`, `Image.Blurhash`, `Image.Privacy`, `Image.Social` and `Image.to_ico/2` are one reason, with the argument in `:value`. 2026-12-08, 1.0.0.

* [x] **EXIF and XMP extractors return tagged tuples** — `Image.Exif.extract_exif/1` and `Image.Xmp.extract_xmp/1` return `{:ok, map}` or an `Image.Error`, as `Image.Iptc.extract_iptc/1` does. 2026-12-08, 1.0.0.

* [x] **`vix` floor raised to `~> 0.44 and >= 0.44.1`** — the lock and every CI run use 0.44.1; nothing ran against 0.42 or 0.43. 2026-12-08, 1.0.0.

* [x] **`:operation` on every error** — set on every error the library builds; options modules stamp their function on errors from shared validators, which name themselves when called directly. 2026-12-08, 1.0.0.

* [x] **Doc template gaps** — 42 public docs given `### Arguments` and `### Returns`: the guards, bang variants and zero-arity lists, and `Image.Draw.mask/5`, whose description and `@spec` were wrong. 2026-12-08, 1.0.0.

* [x] **`:operation` on every `:invalid_option` error** — set across the options modules, `Image.Draw`, `Image.Shape`, `Image.Text` and `Image.to_ico/2`; shared validators get the caller's name. 2026-12-08, 1.0.0.

* [x] **`Image.if_then_else/4` with two colors and a mask** — colors were encoded for the one-band mask and came out grey since v0.64.0; they are resolved in sRGB again. 2026-12-08, 1.0.0.

* [x] **Rule 2 match-bangs** — the seven in `Image.Draw` and the one in `Image.Lqip.Css` became `with` steps; the infallible ones in `put_concurrency/1`, `Image.ColorHistogram` and `Image.Palette` are annotated. 2026-12-08, 1.0.0.

* [x] **`Image.new/3` converts a named color into its color space** — the option is renamed `:colorspace`; a named color is converted by libvips and keeps libvips' format unless `:format` is given. 2026-12-08, 1.0.0.

* [x] **Every libvips colourspace in `Image.Pixel`** — OKLab, OKLCh, XYZ, Yxy, CMC and LabQ encoders matching libvips' scales, verified by round-trips through libvips; compare masks know their ranges. 2026-12-08, 1.0.0.

* [x] **Rule 2 bang sweep** — every `!` call inside a non-bang function judged: calls that read pixels or take caller input now return errors (14 public functions fixed); lazy pipelines over images the library built, guarded lookups and the `Image.Math` operators keep theirs. 2026-12-08, 1.0.0.

* [x] **Value attributes moved to the top of each module** — 45 attributes in nine modules (24 in `lib/image.ex`) moved, with their comments, into the block before the first function. 2026-12-08, 1.0.0.

* [x] **Test without optional dependencies** — a CI row compiles with `--no-optional-deps --warnings-as-errors` and runs the suite; tests needing Nx, xav, Kino, Plug or ExAws are tagged or guarded. 2026-12-08, 1.0.0.

* [x] **`Vix.Vips.Image` and `MutableImage` errors wrapped** — `Image.Vips.Image` and `Image.Vips.MutableImage` proxies wrap libvips errors in `Image.Error`; a test fails if library code calls the fallible Vix functions directly. 2026-12-08, 1.0.0.

* [x] **Atom error reasons** — every error `Image` builds itself has an atom `:reason` with the input in `:value`; only libvips messages are strings, and `raise Image.Error, "message"` keeps its string reason (user's choice). 2026-12-08, 1.0.0.

* [x] **Atom reasons for `compare/3`, `delta_e/3` and the Nx conversions** — `compare/3`'s string "Invalid metric" clause was unreachable and is removed; its sRGB difference image is documented. 2026-12-08, 1.0.0.

* [x] **`:twitter` alias kept** — `Image.Social` accepts `:twitter` for `:x` permanently and no longer calls it deprecated (user's decision). 2026-12-08, 1.0.0.

* [x] **`Image.opacity/2` and `Image.opacity!/2` removed** — replaced by `Image.multiply_alpha/2` and `multiply_alpha!/2`. 2026-12-08, 1.0.0.

* [x] **ICO writer** — `Image.to_ico/2` and `.ico` support in `Image.write/3`, PNG entries only; reading ICO is not supported. Mishka gap 20, user's decision. 2026-11-28.

* [x] **`radial_gradient/3` pixel radius and fade curve** — `radius: {:pixels, n}` and `:fade` added; the unitless `:radius` and linear fade remain the defaults. Mishka gap 19. 2026-11-28.

* [x] **Text fitting reports what it chose** — `Image.Text.text_with_fit/2` returns the font size, the text shown and `truncated?`; `shorten_at: :sentence` cuts at whole sentences. Mishka gap 18. 2026-11-28.

* [x] **Masks no longer need SVG loading** — circle, rounded and squircle masks, `Image.fade/2` and `Image.Text` backgrounds are computed from pixels; an existing alpha is now scaled by the mask. Mishka gap 17. 2026-11-28.

* [x] **`:font_file` and `FONTCONFIG_FILE` documented** — `Image.Text` explains both and the `PANGOCAIRO_BACKEND=fc` setting macOS needs. Mishka gap 16. 2026-11-28.

* [x] **Privacy docs cover re-encoding and frame loss** — the guide and `Image.Privacy.remove/2` say saving re-encodes and drops frames without `pages: :all`. Mishka gap 15. 2026-11-28.

* [x] **`Image.Social` sizes and names reviewed** — `:twitter` renamed `:x` with an alias, sizes corrected against current platform guidance, every platform given a default usage. 2026-11-21, v0.74.0.

* [x] **Doc bullet punctuation** — every bullet in `lib` docs ends in a period or `, or`, with a blank line after it; 475 items punctuated and 93 tight items spaced. 2026-11-21, v0.74.0.

* [x] **`Image.Social` returns errors instead of raising** — `image_usages/1` and `default_image_usage/1` return tagged tuples, errors carry atom reasons, `resize/3` has no bang calls. 2026-11-21, v0.74.0.

* [x] **Every test runs in CI** — text tests render with fontconfig and fonts bundled in `test/support/fonts`, so their references match on every platform; CI sets `PANGOCAIRO_BACKEND` and `FONTCONFIG_FILE`, and locally the text tests run only when both are set. 2026-11-21.

* [x] **House-rule violations** — the smart cell no longer creates atoms from text fields, no `with` has an `else`, and no `{:ok, _} =` match remains on a runtime path. 2026-11-21, v0.74.0.

* [x] **Every public function has a `@spec`** — including the `Image.Math` operators and the options modules' `validate_options`, whose docs now follow the house template and run as doctests. 2026-11-20, v0.74.0.

* [x] **Consistent `Image.Math` operands** — invalid operands return or raise `Image.Error`, numbers and lists may be the left operand, operators fall back to `Kernel` and `Bitwise` without an image, and trigonometry is in degrees throughout. 2026-11-20, v0.74.0.

* [x] **Document `Image.Math`** — the 44 undocumented functions have docs and doctests; the module stays public for `use Image.Math`. 2026-11-20, v0.74.0.

* [x] **Options modules stop exposing helpers** — each `Image.Options.*` module shows only `validate_options`; helpers other modules need are `@doc false`, the rest private, and dead ones removed. 2026-11-20, v0.74.0.

* [x] **Bundled meme font** — `Image.meme/3` uses Anton (SIL OFL 1.1) in place of a copy of Monotype's Impact, and the three Impact files are gone from the package. 2026-11-20, v0.74.0.

* [x] **Flat-sided superellipse squircle** — `Image.squircle/2` draws superellipse corners joined by straight edges, the same shape at every size; design in [plans/squircle.md](plans/squircle.md). 2026-11-20, v0.74.0.

* [x] **XMP editing history in the privacy scan** — reported as `:document_history` and removable with `Image.Privacy.remove/2`. 2026-11-15, v0.74.0.

* [x] **Targeted removal in the privacy scan** — `Image.Privacy.remove(image, findings)` removes each EXIF field, IPTC dataset, XMP property and PNG text chunk on its own, keeping the rest. 2026-11-15, v0.74.0.

* [x] **Privacy scan** — `Image.Privacy.scan/1` reports tracking and identifying data in IPTC, EXIF, XMP and PNG text, and JPEG and PNG trailing data, with the privacy guide. C2PA deliberately not scanned; maker notes deferred. 2026-11-15, v0.74.0.

* [x] **`Image.exif/1` returns `:thumbnail`** — `Image.Exif` reads IFD1, in either order relative to IFD0; the broken, unused `Image.Exif.Thumbnail.to_image/2` was removed. 2026-11-15, v0.74.0.

* [x] **Gain map support** — UltraHDR gain maps stay aligned through every geometric operation, or are removed where they cannot be; `Image.GainMap` and the HDR and gain maps guide. 2026-11-01, v0.74.0.

* [x] **Dead CI exclusion** — `.github/workflows/ci.yml` no longer excludes the `heic_compression` tag, which no test used. 2026-10-10.
