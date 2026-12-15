# Changelog

## Image 1.3.0

This is the changelog for Image version 1.3.0, not yet released. For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Added

* `Image.write/3` writes JPEG XL (`.jxl`) with `:quality`, `:lossy`, `:effort` and `:minimize_file_size`, or a `:jxl` option group. It needs a libvips built with libjxl; see `Image.encodes?/1`.

* `Image.display_size/1` returns the `{width, height}` at which an image is shown: swapped for EXIF orientations 5 to 8, and one page of an animation.

* `Image.has_metadata?/1` says whether an image carries EXIF, XMP, IPTC, PNG text or a GIF comment, which `strip_metadata: true` would remove. What the image needs to be shown, such as its ICC profile or orientation, is not counted.

* `Image.write/3` writes JPEG 2000 (`.jp2`) with `:quality`, `:lossy` and `:chroma_subsampling`, or a `:jp2` option group. It needs a libvips built with OpenJPEG.

### Fixed

* `Image.open/2` recognises a JPEG XL or JPEG 2000 binary, in codestream or container form, rather than taking it for a file path and returning `:enoent`.

## Image 1.2.0

This is the changelog for Image version 1.2.0 released on December 14th, 2026. For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Added

* `Image.thumbnail/3` takes `:fail_on`, as `Image.open/2` does, so a thumbnail made from a path can refuse a file that is cut short or damaged.

* `Image.decodes?/1` and `Image.encodes?/1` say whether the libvips in use can decode or encode a format such as `:heic`, `:avif` or `:jxl`. Decoding is checked on a tiny sample's pixels, since a HEIC header opens even without an HEVC decoder.

### Changed

* Requires `vix ~> 0.45`, which fixes a VM crash when many images are streamed or saved concurrently.

## Image 1.1.0

This is the changelog for Image version 1.1.0 released on December 14th, 2026. For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Added

* `Image.from_req_stream_with_response/2` returns `{:ok, image, response}`, so a caller can read the upstream headers (such as `etag` and `last-modified`) without a second request.

* `Image.from_req_stream/2` and `from_req_stream_with_response/2` take the options of `Image.open/2`. `fail_on: :truncated` refuses a JPEG, PNG or GIF that is cut short at its source.

* `Image.unsharp_mask/2` sharpens by the difference from a gaussian or box average, with `:sigma`, `:radius`, `:amount` and `:threshold`; a negative `:amount` blurs. `alpha: :keep` leaves an alpha band as it is.

* `Image.blur/2` and `Image.feather/2` take `precision: :float`, for a mask that is not rounded to whole numbers, which is coarse at a small `:sigma`. With a `:min_amplitude` up to `0.05` a strong blur is computed on a reduced image.

* `Image.compose/3` takes `linear: true` to blend in linear light instead of by encoded values, for one overlay or a list. The default is unchanged.

* `Image.shift_color/2` moves the pixels near `:color` to `:replace_with` and keeps their shading, where `Image.replace_color/2` paints one flat color. `:threshold` sets how near, in Lab units.

* `Image.cartoonify/2` and `cartoonify!/2` draw an image as a cartoon, with flat colors, black dark areas and black outlines. Its `:line_strength` and `:color_reduction` (or `:bw`) are fitted to Cloudinary's `e_cartoonify`, so the same numbers give a similar picture.

* `:adobe_rgb` and `:apple_rgb` are built-in ICC profiles, compatible with Adobe RGB (1998) and Apple's Generic RGB, for `Image.to_colorspace/3`, `Image.write/3` and `Image.thumbnail/3`. Image builds them from the published primaries, white point and gamma, and ships them in `priv/icc`.

* `Image.threshold/2` and `threshold!/2` turn an image black and white at a grey level, default 128, keeping an alpha band.

* `Image.write/3` takes `:compression` for TIFF: `:none`, `:lzw`, `:deflate`, `:packbits`, `:jpeg`, `:webp`, `:zstd`, `:jp2k` or `:ccittfax4`, as libvips writes them.

* `Image.smart_crop/3` and `smart_crop!/3` crop to the area most likely to draw attention without resizing, by libvips' attention measure, and carry the gain map as `Image.crop/5` does.

* `Image.rounded/2` takes `radius: {x_radius, y_radius}` for elliptical corners, each radius reduced to half its own side.

* `Image.open/2`, `from_binary/2` and the Req stream functions take `shrink:` as a function of the header image, which returns the factor the caller will reduce by. The image is then opened shrunk as libvips `thumbnail` opens it: a JPEG by 2, 4 or 8 and a WebP at the reduced size.

* `Image.stream/2` returns `{:ok, stream}`, or an error for invalid options instead of raising like `Image.stream!/2`.

* `Image.ICCProfile` has `embedded/1`, `put/2` and `remove/1` for the profile of an image, `required?/1` for whether its colors depend on it, and `match/3`, which converts an image to the profile of another.

* `Image.Supervisor` supervises the task each `from_req_stream` request runs in. The `:image` application starts it; a host using `runtime: false` lists it in its own tree.

### Changed

* Image requires color 1.3, which converts a colour within one space without drift.

* `Image.write/3` takes `:quality` for a PNG written as a palette (`lossy: true` or `minimize_file_size: true`), where a lower quality keeps fewer colours. It was ignored.

### Fixed

* `Image.Text.text_with_fit/2` returns quickly for long markup with an unfinished tag on OTP 26 and 27. It took time that grew with the square of the markup's length.

* `Image.open/2` on a stream, and so `Image.from_req_stream/2`, take `:pages` and `:page` for a JPEG or PNG, as a path does. They refused to open it.

* `Image.from_binary/2` takes `:access`, as `Image.open/2` documents, so `access: :sequential` decodes an image as it is read. It was dropped.

* `Image.posterize/2` spreads its levels from the lowest value a band holds to the highest, so 2 levels give 0 and 255 rather than 0 and 128. 16-bit and float images keep their range rather than being clipped to 8 bits.

* `Image.stream/2`, and `Image.write/3` to a stream or `Plug.Conn`, write TIFF and HEIF, whose savers seek, through memory as one chunk. They raised "Failed to write to target" when the stream was read.

* `Image.Privacy.scan/1` reports the thumbnails in the Photoshop resources, IPTC and XMP as well as the EXIF one, and `Image.Privacy.remove/2` removes them. It found only the EXIF thumbnail.

* A color given as an option to a 16-bit CMYK image is written as 16-bit inks, and four 16-bit inks are taken as they are; 8-bit inks gave almost no ink. A color drawn in `Image.mutate/2` is encoded for the color space and depth of the image, where a 16-bit or Lab image got 8-bit sRGB values.

* `Image.to_colorspace/3` converts to and from CMYK accurately, so a color drawn on a CMYK result matches its pixels. They were up to 30 of 255 levels off; the conversion now takes about four to six times as long.

* `Image.to_colorspace/2` converts an image by its ICC profile, so a Display P3 or Adobe RGB photo has the right colors in `:srgb`. The result has the profile of sRGB, and no gain map. It ignored the profile.

* `Image.remove_metadata/2`, `Image.minimize_metadata/2` and the `:strip_metadata` and `:minimize_file_size` options keep an ICC profile that is not sRGB, without which the colors were wrong. A GIF, which holds no profile, is written in sRGB.

* A color given as an option, such as `color: :red` or `background: [200, 50, 20]`, is converted to the ICC profile of the image, so it is the same color on a Display P3 or CMYK photo as in sRGB. A list of numbers is an sRGB color, but four inks for a CMYK image are written as given.

* `Image.saturation/2` and `Image.modulate/2` with a saturation of `0.0` give a grey whose channels are equal. They could differ by 1, or by 7 in a 16-bit image.

* `Image.remove_metadata/2` with no fields, and `Image.minimize_metadata/2`, keep the frames and timing of an animation, the orientation and an UltraHDR gain map. An animation became one tall image.

* A saved photo no longer shows what was blurred, pixelated, covered, cropped away or made transparent, in its EXIF or Photoshop thumbnail or, for an UltraHDR photo, its gain map. The `Image.Draw` functions now remove a gain map.

* `Image.compose/3`, `Image.join/2`, `Image.if_then_else/4` and `Image.Draw.image/5` convert an image to the ICC profile of the one it goes into, so its colors no longer change.

* `Image.blur/2` and `Image.sharpen/2` weight color by opacity in an image with an alpha band, so the color hidden by transparent pixels no longer shows at an edge. Transparent images come out different from 1.0.0, also from `Image.enhance/2`.

* `Image.enhance/2`, and `Image.blur/2`, `Image.sharpen/2` and `Image.unsharp_mask/2` of an image with an alpha band, compute their result into memory. A few of them in a row could stop the VM.

* `Image.enhance/2` takes an image that can be read only once, such as an `Image.thumbnail/3` of a path, which failed when it was saved.

* `Image.if_then_else/4` and `Image.replace_color/2` encode a color for the image it goes into. A 16-bit image got black instead of the color, and the result of a `:scrgb`, `:lab`, `:hsv` or `:cmyk` image was marked `:srgb`.

* A color on a greyscale image keeps its grey value, so `200` draws `200`, not `206`, and `replace_color/2`, `trim/2` and `chroma_key/2` match it. `Image.Pixel.to_pixel/3` gives the grey that `Image.to_colorspace/2` does.

* `Image.rounded/2`, `Image.squircle/2`, `Image.circle/2` and `Image.chroma_key/2` write the alpha band in the range of the image, so a 16-bit image no longer comes out almost transparent.

* The `:threshold` of `Image.chroma_mask/2`, `Image.chroma_key/2`, `Image.replace_color/2`, `Image.trim/2` and `Image.find_trim/2` counts 8-bit levels for 16-bit and `:scrgb` images too. It was near zero for the first and matched everything in the second.

* `Image.resize/2` and `Image.pixelate/2` keep the pages of an animation, which was saved with twice the pages or as one tall image, and a page from `Image.extract_pages/1` or in `Image.map_join_pages/2` is an ordinary image that no longer splits when enlarged.

* `Image.equalize/2` with `:each` stretches the light end of each band as well as the dark end, so its images come out brighter than in 1.0.0. A 16-bit image no longer comes out almost black.

* `Image.equalize/2` with `:luminance` or `:each`, and `Image.enhance/2`, no longer stretch an image of one color, which changed it or made it black.

* `Image.pixelate/2` gives each block the mean color of the pixels it covers, as Cloudinary does. The colors took in pixels around the block, and were about 4 levels out.

* `Image.pixelate/2` keeps the size of the image at every scale. A 640x480 image in blocks of 100 became 600x500, and a block far larger than the image was an error.

* `Image.extract_pages/1`, `Image.map_join_pages/2` and `Image.crop/5` accept an image opened with some of its pages, such as `pages: 5`, which was an error.

* `Image.mutate/2`, `Image.Draw` and the functions that change metadata no longer change the image they are given, or the binary it was made from, when it is already in memory.
  A drawn image is one such image, so drawing on it again changed the first result too.

* `Image.Text` and `Image.Shape` colour options accept any `t:Image.Pixel.t/0`, as every other colour option does, such as `0.5`, `128` or `"hsl(0 0% 50%)"`, with alpha kept.
  `[0.5, 0.5, 0.5]` is mid grey there, not `#010101`.

* `Image.crop/5` reports a box less than one pixel wide or high, such as a width of `0.0`, with the sizes as given, not as "negative sizes" with the resolved ones.
  Its docs say `left` is the left edge and how a negative position places the box.

* `Image.crop/5` returns reason `:out_of_bounds` for a box that runs past the image's edge, instead of a libvips message.
  A negative position past the far edge no longer wraps round to another place or, for a full-width or full-height box, recurses forever.

* A fractional `Image.crop/5` box, with a fractional or symbolic position, rounds its two edges, so the right half of an odd-width image (`0.5, 0.0, 0.5, 1.0`) fits.
  Its size can now differ by one pixel from 1.0.0's: `crop(image, 0.25, 0.25, 0.5, 0.5)` and `crop(image, :center, :middle, 0.5, 0.5)` are 25 rows on a 51-row image, not 26.

* The `Image.crop/5` and `Image.crop!/5` specs accept fractional positions and sizes, so Dialyzer no longer rejects `Image.crop(image, 0.5, 0.0, 0.5, 1.0)` in callers.

* `Image.crop/5` on a multi-page image (an animated GIF or WebP opened with `pages: :all`) resolves the box against one page, not the whole page strip, so fractional, negative and symbolic positions crop each page correctly.

* `Image.crop/5` crops flush with the right or bottom edge for a negative fractional position that rounds to 0 pixels, such as `-0.004` of 100, instead of from the left or top edge.

* `Image.crop/2` returns reason `:out_of_bounds` for a quadrilateral with a negative corner, instead of reading it as measured from the far edge and cropping the wrong region.

* `Image.from_req_stream/2` and `from_req_stream_with_response/2` return reason `:invalid_argument` for a source that is not an http or https URL or a `Req.Request`, and `:invalid_option` for a bad `:timeout`, instead of raising. A keyword list of Req options and `timeout: nil`, which 1.0.0 accepted, are errors too.

* `Image.from_req_stream/2` and `from_req_stream_with_response/2` run the request in a task under the new `Image.Supervisor`, so a bad host, port or redirect, a pool timeout or a dropped connection returns an error instead of exiting the caller. `:timeout` applies to body chunks only, so a retried request returns Req's final error, and a body cut short is not retried; unknown options are rejected.

* `Image.flatten/2` returns `:invalid_argument` for options that are not a keyword list and `:invalid_color` for an invalid `:background` on any image, and `Image.stream/2` and `Image.write/3` return `:invalid_option` with the value given for a `:suffix` that is not an extension string such as `".png"`; `suffix: nil` is treated as not given.

* `Image.Text` shortens a long text, or crops long markup, given `:max_lines`, or a list of font sizes and a `:height`, instead of returning a libvips error that it is too big. It accepts a number or an atom as the text there instead of raising.

* `Image.Text` no longer shortens plain text that would fit `:max_lines` or `:height` but for blank lines or spaces around it, and a very large `:max_lines` no longer returns an error for text short enough to draw.

* `Image.Text` applies a `:font_weight` given as a string, such as `"bold"` or `"Semi-Bold"`, instead of ignoring it.

* `Image.Text` functions return `:invalid_argument`, instead of raising, for `nil`, a list, or a tuple other than `{:safe, iodata}` as text, for options that are not a keyword list (or, for `simple_text/2` and the `add_background*` functions, the map `Image.Options.Text.validate_options/1` returns), and `:invalid_option` for a `:width`, `:height` or `:dpi` of 0 or an unknown `:font_weight`. Text that is not valid UTF-8 is rejected too.

* `Image.Draw.image/5` and `image!/5` document their `:mode` option instead of a `:color` option they reject, and `Image.CombineMode.validate/1` rejects `:last`, libvips' end-of-list marker, which crashed `mode: :last`.

* The `Image.Draw.image/5` option type includes `mode: :set | :add` and the `Image.Draw.circle/5` option type includes `:stroke_width`, so Dialyzer no longer rejects callers that pass them.

* `Image.Draw` functions and `Image.mutate/2` return an error for an image that cannot be read into memory (a truncated file, for example) instead of killing the caller.

* `Image.Draw.image/5` and `image!/5` name their offsets `left, top`, the order they are used in; the signature had them swapped.

* `Image.Pixel.to_srgb/1`, and the functions that resolve a colour with it, turn a mid grey (`0.5` or `[0.5, 0.5, 0.5]`) into `[128, 128, 128]`, not `[128, 127, 128]`.
  `Image.new/3` takes a list of numbers as raw band values, so give it `color: 0.5`.

* The `Image.new/3` `:color` option type accepts colour names and hex strings, as the function does, so Dialyzer no longer rejects `Image.new(w, h, color: "#fde2e2")` in callers.

* `Image.flatten/2` returns reason `:invalid_option` for an unknown option instead of ignoring it, so a misspelled `:background` is caught.

## Image 1.0.0

This is the changelog for Image version 1.0.0 released on December 9th, 2026. For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Breaking changes

* `Image.new/3` labels an image by band count and format as libvips does: `:bw` (or `:grey16`) for one or two bands, `:srgb` (or `:rgb16`) for three or four, `:multiband` for more. A two-band image now has an alpha band, and a named colour is fitted to an explicit `:bands`.

* `Image.k_means/2`, `Image.reduce_colors/2` and `Image.Palette` no longer need Scholar or Nx: colours are binned by libvips and clustered in Oklab by `Color.Palette.KMeans.fit/3`. The Nx `:key` option is replaced by an integer `:seed`, and results are deterministic.

* `Image.k_means/2` weights colours by pixel count and returns clusters heaviest first. Options other than `:num_clusters`, `:seed`, `:ab_weight`, `:max_iterations` and `:tolerance` are rejected.

* `Image.opacity/2` and `Image.opacity!/2`, deprecated since 0.73.0, are removed. Use `Image.multiply_alpha/2` and `Image.multiply_alpha!/2`.

* Errors that carried their message as a string `:reason` now carry an atom (`:invalid_argument`, `:invalid_option`, `:unknown_blend_mode`, `:invalid_polygon` and others), with the offending input in `:value`. Only libvips and eVision messages remain strings.

* The `Image: transform` Livebook smart cell (`Image.SmartCell.Transform`), added in 0.74.0, moves to the `kino_image` package. `Image.Kino` stays.

* `Image.Scholar` (including `unique_colors/1` and `unique_color_count/1`) and the Nx-only `Image.Color` are removed, and the `:scholar` dependency with them. `Image.Palette.extract/2` no longer takes `:max_pixels`.

* A positional argument that Image validates and rejects returns reason `:invalid_argument`, replacing per-argument reasons such as `:invalid_scale`, `:invalid_factor`, `:invalid_image` and `:invalid_affine_matrix`. Colors, opacities, backgrounds, matrices, polygons and blurhash strings keep their own reasons, such as `:invalid_color`.

* `Image.to_colorspace/3`'s `:intent` and `:depth` and `Image.Video.seek/2`'s offsets return reason `:invalid_option` with `{key, value}`, replacing `:invalid_intent`, `:invalid_depth`, `:negative_offset` and `:invalid_seek_options`.

* `Image.Exif.extract_exif/1` and `Image.Xmp.extract_xmp/1` return `{:ok, map}` or `{:error, %Image.Error{}}` (reasons `:invalid_exif` and `:invalid_xmp`), like `Image.Iptc.extract_iptc/1`; they returned a bare map or a bare atom.

* `Image.new/3`'s `:interpretation` option is renamed `:colorspace`, matching `Image.colorspace/1` and `Image.to_colorspace/2`. `:interpretation` now returns an `:invalid_option` error.

### Added

* `Image.ColorHistogram` bins an image's colours into a weighted Oklab point set in one libvips pass. It is the first step of `Image.Palette.extract/2`, `Image.k_means/2` and `Image.reduce_colors/2`.

* `Image.Pixel` converts colors for images in OKLab, OKLCh, XYZ, Yxy, CMC and LabQ, so background, fill and drawing colors work in every libvips color space. `Image.compare/3` scales their difference masks by each space's own range.

### Changed

* The `:image` application no longer sets `VIPS_BLOCK_UNTRUSTED` when it starts: libvips never saw it, so untrusted loaders were never blocked. Export it before the BEAM starts, or call `Vix.Vips.block_untrusted_set/1`.

* `Image.Social` keeps `:twitter` as an alias for `:x`; it is no longer deprecated.

* `vix` is required at `~> 0.44 and >= 0.44.1`, from the release the suite runs against; it was `~> 0.42`.

* The optional `:nx` dependency allows `~> 1.0` as well as `~> 0.12.1`. The suite passes on Nx 1.1.

* Dependency floors are raised and tested in CI: `req` 0.6.1 (earlier releases carry EEF-CVE-2026-49755), `xav` 0.12 (the first to build against FFmpeg 8), `color` 1.2, `plug` 1.15, `nx` 0.12.1 and `phoenix_html` 2.14. The unused optional `rustler` dependency is removed.

* `Image.warp_perspective/4`, `Image.straighten_perspective/3`, `Image.transform_matrix/3` and `Image.distort/4` no longer need `Nx` and are always available. The perspective transform is solved in Elixir.

### Fixed

* `Image.apply_tone_curve/2` curves an image in a colour space other than RGB or grey in 16-bit sRGB and converts back, so Lab, LCh, scRGB and other float images no longer error and HSV and CMYK images are curved correctly.

* `Image.local_contrast/2` equalizes Lab lightness only, so it works on images of any colour space and band format, keeps hue and chroma, and leaves the alpha band unchanged. It errored on all but 8-bit images, equalized alpha, and shifted colours towards grey.

* `Image.tint/2` tints in sRGB and converts back, so a greyscale image is tinted instead of returning a pixel list, and CMYK, Lab, scRGB and other colour spaces no longer error.

* `Image.if_then_else/4` returns an `:invalid_argument` error for a condition that is not an image or a branch that is neither an image nor a colour, such as a `{color, opacity: o}` tuple, instead of raising `FunctionClauseError`.

* `Image.sepia/2` tones in sRGB and converts back, so greyscale and CMYK images no longer error and Lab, LCh, HSV, XYZ, OKLab and OKLCh images are toned correctly. Its result keeps the input's band format instead of becoming float.

* `Image.saturation/2` and `Image.enhance/2` work on images with an alpha band, adjusting the colour and keeping the alpha; they returned a libvips `linear` error.

* `Image.Video.seek/2` reports a non-integer offset as `:invalid_option` rather than `:frame_out_of_range`, both offsets as `{key, value}` and no offset as `:missing_option`. `Image.Video.stream!/2` raises with an atom reason.

* `Image.crop/5` reports a size or position it rejects with the argument alone in `:value`, as every `:invalid_argument` error does, rather than `{:width, value}`.

* A non-bang function no longer raises when libvips rejects an argument for its type or range, such as `Image.get_pixel(image, -1, 0)`. It returns `:invalid_argument` naming the libvips operation, and bang functions raise `Image.Error`.

* `Image.Math.divide/2` by zero, `Image.embed/4`, `Image.reduce_noise/2`, `Image.compose/3` offsets, `Image.open(nil)` and unknown `Image.to_nx/2` options return an error instead of raising, as do invalid positions and sizes in `Image.Draw` and `Image.Shape`.

* `Image.Text.text/2` with a value that cannot be HTML-escaped and `Image.Iptc.remove_datasets/2` with names that are not a list return an error. `Image.mutate/2` returns `{:ok, {image, term}}` for any `{:ok, term}` and an error for an unexpected callback result.

* `Image.hamming_distance/3` works for any `Image.dhash/2` hash size, including hashes that are not a whole number of bytes, and returns an error for mismatched arguments instead of raising.

* `Image.preview/1` returns the image it was given rather than the resized preview, and an error rather than `{:ok, {:error, reason}}`. `Image.to_evision/2` and `Image.from_evision/1` return an `Image.Error` for an eVision failure.

* The `Image.Draw` specs return the image type passed in (`Vix.Vips.MutableImage` as well as `Vix.Vips.Image`), and `Image.Draw.flood!/4` accepts a mutable image.

* Using Image as a path or git dependency on OTP 26 no longer fails with `Unknown dependency json_polyfill`. On OTP 26, add `json_polyfill` to the application's own dependencies, as the README describes.

* The gain map transforms return an `Image.Error` for a libvips failure rather than a bare string.

* `Image.from_req_stream/2` receives only Req's messages for its response, leaving the caller's other messages in the mailbox, instead of raising on one. A non-200 status or failed request now returns `:http_error` or `:request_failed` instead of a loader error.

* `Image.exif/1`, `Image.Exif.extract_exif/1` and `Image.Privacy.scan/1` no longer raise on a malformed EXIF value, such as a date stored as a number or an enum holding an invalid code point.

* `Image.Draw.mask/5` is documented correctly (`0` leaves the image unchanged, `255` paints the color) and its `@spec` returns the image it actually returns.

* Every error `Image` builds names the function that was called in `:operation`, including one that delegates (`Image.center_crop/3` names `:center_crop`, not `:crop`). A shared validator such as `Image.Pixel.to_pixel/3` names itself only when called directly; a libvips failure names the libvips operation, such as `:hist_find_indexed`.

* `Image.YUV.new_from_file/6`, `Image.YUV.write_to_file/5` and `Image.from_kino/2` return an `Image.Error` for a file error instead of a bare atom such as `:enoent`.

* `Image.dominant_color/2` reports an unknown `:method` as an `:invalid_option` error with an atom reason; the reason was the message string.

* Every `:invalid_option` error names the function that was called in `:operation` and holds `{key, value}` in `:value`. Several options modules, `Image.Draw`, `Image.Shape`, `Image.Text` and `Image.k_means/2` left `:operation` as `nil` or held only the value.

* `Image.if_then_else/4` with two colors and a one-band mask returns an sRGB image in those colors again (green, not grey), with alpha when either color has one. Numbers such as `255` and `0` still give a one-band image.

* `Image.Draw.image/5` and `Image.Draw.mask/5` return the libvips error instead of raising `MatchError` when drawing fails, as do the other `Image.Draw` functions on a mutable image.

* `Image.new/3` converts a named color into the requested `:colorspace` (red in Lab is red, not white), in the format libvips uses for that space unless `:format` is given.

* `Image.colorspace/1` no longer raises for an image in OKLab or OKLCh: `:oklab` and `:oklch` are known interpretations, so `Image.to_colorspace/2` accepts them too.

* `Image.band_format/1`, `Image.range/1` and `Image.average/1` no longer raise for a complex image: `Image.BandFormat` knows `{:c, 64}` and `{:c, 128}`.

* `Image.distort/4` returns `:invalid_argument` for points that are not `{x, y}` numbers or lists of different lengths, and `Image.dhash/2` an error for an image whose pixels cannot be read, instead of raising.

* `Image.dominant_color/2`, `Image.delta_e/3` and `Image.equalize/2` with `:luminance` return an error for an image whose pixels cannot be read instead of raising, and `Image.vignette/2` no longer raises for a 1×1 image.

* `Image.radial_gradient/3` and `Image.linear_gradient/3` return `:invalid_argument` for a width or height that is not a positive integer instead of raising.

* `Image.Kino.show/2` returns an error for a `:max_height` that is not a positive number, and `Image.Text.add_background_padding/2` one for a colour it cannot resolve, instead of raising.

* A perspective quadrilateral with three corners on one line returns `{:error, %Image.Error{reason: :degenerate_quadrilateral}}` instead of a meaningless image.

* `Image.Palette.extract/2` errors carry an atom `:reason` (`:invalid_option` or `:no_opaque_pixels`) instead of the message string.

* `Image.Palette.extract/2` returns `:invalid_option` for a `:sort` strategy that `Color.Palette.Sort.strategies/0` does not list, instead of raising `Color.PaletteError`.

* Compiling Image without its optional dependencies no longer warns, and CI now builds and tests that configuration.

* Errors from `Vix.Vips.Image` and `Vix.Vips.MutableImage` are wrapped in `Image.Error` like every other libvips error, so functions such as `Image.from_kino/2` no longer return a bare string.

* `Image.crop/5` with a non-numeric width or height returns `:invalid_argument` instead of claiming the region is larger than the image, and an `Image.embed/4` offset that cannot fit returns an `Image.Error` instead of a bare string.

* `Image.delta_e/3`, `Image.to_nx/2`, `Image.from_nx/1` and `Image.from_evision/1` errors carry an atom `:reason` (`:invalid_argument`, `:invalid_option` or `:invalid_tensor_shape`) with the offending input in `:value`.

* `Image.compare/3` documents that its difference image is returned in sRGB for interpretations outside the sRGB family, such as `:lab` and `:cmyk`.

## Image 0.75.0

This is the changelog for Image version 0.75.0 released on November 28th, 2026. For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Added

* `Image.Text.text_with_fit/2` returns the image with the font size chosen, the text shown and whether it was truncated.

* `Image.Text` takes `shorten_at: :sentence` to shorten text that fits at no size to whole sentences, falling back to a word.

* `Image.radial_gradient/3` takes `radius: {:pixels, n}` for a radius in pixels and `:fade` (`:linear`, `:ease_in`, `:ease_out` or `:smooth`) for the curve. A `:radius` that is not positive is now an error.

* `Image.to_ico/2` encodes an image as a Windows icon of PNG entries at `:sizes` (default `[16, 32, 48]`), and `Image.write/3` writes `.ico` paths and `suffix: ".ico"` through it.

### Fixed

* The privacy guide and `Image.Privacy.remove/2` now say that saving re-encodes the pixels (lossily for JPEG) and drops animation frames unless the image was opened with `pages: :all`.

* The `:font_file` docs no longer say it is unsupported on macOS: `Image.Text` now documents `PANGOCAIRO_BACKEND=fc`, which makes it work there, and a `FONTCONFIG_FILE` configuration as the alternative.

* `Image.circle/2`, `Image.rounded/2`, `Image.squircle/2`, `Image.avatar/2`, `Image.fade/2` and `Image.Text` backgrounds and borders no longer need libvips' SVG loader, so they work with `VIPS_BLOCK_UNTRUSTED` set.

* `Image.circle/2`, `Image.rounded/2` and `Image.squircle/2` scale an existing alpha band by the mask instead of keeping it whole up to the edge, so the antialiased edge is no longer lost.

* `Image.Blurhash.decode/3` returns `{:error, %Image.Error{}}` instead of raising `FunctionClauseError` when the blurhash is not a string or the width or height is not a positive integer.

## Image 0.74.0

This is the changelog for Image version 0.74.0 released on November 18th, 2026. For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Added

* `Image.skew_angle!/1`.

* `Image.Math` accepts a number or a list of numbers on the left of arithmetic and comparisons, such as `100 - image`, `5 < image` and `2 ** image`, and `exp/1` and the `!` unary functions accept numbers.

* Adds an `Image: transform` Livebook smart cell for building an image transformation visually; it is registered automatically when `kino` is loaded. ([#31](https://github.com/elixir-image/image/issues/31))

* Adds `Image.GainMap` to detect, read, inspect, remove and apply the gain map of an UltraHDR image, and a `:gain_map` option to `Image.open/2` that keeps, drops or applies it on load.

* Adds the [HDR and gain maps](https://hexdocs.pm/image/hdr_and_gain_maps.html) guide, covering how each function treats an UltraHDR image's gain map.

* Adds the [Privacy and tracking metadata](https://hexdocs.pm/image/privacy.html) guide, covering what `Image.Privacy.scan/1` finds, what it cannot find, and how to remove it.

* Adds `Image.iptc/1` and `Image.Iptc.extract_iptc/1` to read an image's IPTC metadata, including the `FBMD` identifier Facebook writes to Special Instructions.

* Adds `Image.Privacy.scan/1`, which reports tracking and identifying data in an image's IPTC, EXIF, XMP and PNG text, such as Facebook's `FBMD` identifier, serial numbers, GPS coordinates, document IDs and AI labels. It also reports EXIF thumbnails and, given a JPEG or PNG file's path or bytes, comment segments and data hidden after the end of the image.

* Adds `Image.Privacy.remove/2`, which removes the data that chosen findings describe and keeps the rest of the metadata. Each EXIF field, IPTC dataset, XMP property and PNG text chunk is removed on its own.

* Adds `:camera_owner_name`, `:photographer`, `:image_editor`, `:host_computer`, `:camera_serial_number` and the Windows `:xp_author`, `:xp_comment`, `:xp_title`, `:xp_subject` and `:xp_keywords` to `Image.exif/1`. Adds GPS coordinates, the digital source type, document identifiers and editing history, people shown, face region names, creator contact details and IPTC locations to `Image.xmp/1`.

* `Image.Text.text/2` and `Image.Text.simple_text/2` fit text to a box: `:font_size` takes a list of sizes, tried largest first, and `:max_lines` limits the lines. Text that fits at no size is cut at a word, and `:ellipsis` (default `"…"`) is added.

* `Image.radial_gradient/3` takes `:x` and `:y` to place the gradient's centre anywhere, including off the canvas, as a pixel offset, a fraction of the size, or a keyword such as `:right` or `:top`.

### Changed

* `Image.Text` breaks a word wider than `:width` between characters rather than letting it overflow. Text whose words all fit a line is set exactly as before.

* `Image.squircle/2` draws superellipse corners joined by straight edges, so the shape is the same at every size and aspect ratio. `:radius` is now the corner radius (default 46.2% of the shorter side) and `:exponent` sets the corner's curve (default 3).

* `Image.meme/3` defaults to the bundled Anton font, under the SIL Open Font License 1.1, in place of a copy of Impact whose licence did not allow redistribution. The three Impact font files are no longer in the package.

* `Image.Math.top_n/2`, `bottom_n/2`, `maxpos/2` and `minpos/2` return `{:ok, result}` or `{:error, reason}` rather than a bare tuple, and `Image.skew_angle/1` returns `{:ok, angle}`.

* `Image.Social.image_usages/1` and `Image.Social.default_image_usage/1` return `{:ok, result}` or `{:error, reason}` rather than a bare value, nil or `FunctionClauseError`. `Image.Social` errors carry atom reasons, and `Image.Social.resize/3` returns an error for a non-image or an invalid thumbnail option rather than raising.

* `Image.Social` names Twitter `:x`, with `:twitter` accepted as a deprecated alias until 1.0, and every platform has a default usage. Sizes follow current platform guidance, and the obsolete usages `:stream`, `:shared`, `:banner` (Facebook), `:board`, `:cover` (Instagram, YouTube) and `:share` are removed.

* `Image.Math.cos/1` and `Image.Math.sin/1` take a number in degrees, as they always took an image's pixel values, rather than in radians.

* `Image.Math` functions return `{:error, %Image.Error{reason: :invalid_argument}}` for an invalid operand, and the `!` functions and operators raise `Image.Error`, rather than `FunctionClauseError`. With no image involved the operators behave as `Kernel` and `Bitwise`.

* `Image.Exif.read_exif/2`, an undocumented helper, is now private.

* The `Image.Options.*` modules export only `validate_options` and no longer expose their helpers. The `Image.Options.ToneCurve` guards `is_set_point/1` and `is_tone_adjustment/1` are now private.

* `Image.exif/1` and `Image.xmp/1` return the reason `:no_exif` or `:no_xmp` for an image without that metadata, rather than the string `"No such field"`, matching `:no_iptc` from `Image.iptc/1`.

* `Image.exif/1` returns `:user_comment` as text, decoded according to its character code, rather than as a list of bytes.

* `Image.Xmp.extract_xmp/1` accepts the XMP packet only as a binary, no longer a parsed SweetXml document, and `sweet_xml` is no longer a dependency.

* Requires `vix` 0.42.0 or later, the first release whose precompiled libvips (8.18.7) supports gain maps.

* Requires `color` 1.0.0 or later. Image does not call the Color functions whose return values changed in 1.0 (`to_hex/1`, `to_css/1,2`, `to_ansi/1,2`), so code that calls `Image` works unchanged.

### Fixed

* Fix `Image.Text.text/2` and `Image.Text.simple_text/2` returning a "would place the text outside the image bounds" error when `:width` was given and a glyph overhang (as in Persian) or a long word made the text wider than `:width`.

* Fix `Image.radial_gradient/3` extrapolating past `:finish_color` beyond the radius, which brightened or darkened the corners; pixels beyond the radius are now the finish color.

* Fix `Image.rounded/2` writing an unvalidated `:radius` into the SVG it renders; an invalid radius now returns an `:invalid_option` error.

* Fix `Image.transform_matrix/3` returning a string error for an invalid quadrilateral; it now returns an `Image.Error` with reason `:invalid_quadrilateral`.

* Fix `Image.Histogram.as_image!/2` returning an error tuple rather than raising.

* Fix several functions, among them `Image.new/3`, `Image.avatar/2`, `Image.meme/3`, `Image.equalize/2` and `Image.Kino.show/2`, raising `MatchError` when a libvips operation failed, rather than returning the error.

* Fix a comparison operator with the image on the right, such as `5 < image` under `use Image.Math`, returning a boolean from term ordering instead of comparing each pixel.

* Fix the `@spec` of `Image.Math.less_than!/2` and the other comparison `!` functions, which return a boolean, not a number, when given two numbers.

* Fix `Image.squircle/2` and `Image.avatar/2` with `shape: :squircle` drawing a spiked shape on images smaller than about 40 pixels, and returning an error rather than raising for an invalid option.

* Fix `Image.remove_metadata(image, :exif)` leaving EXIF in the saved file. libvips rebuilds EXIF from per-tag `exif-ifd…` fields when it saves, so `:exif` now removes those and the EXIF thumbnail too, keeping only the orientation.

* Fix `Image.exif/1` never returning `:thumbnail`. It now reads IFD1, which describes the thumbnail, including when IFD1 comes before IFD0 as in files Photoshop writes.

* Fix `Image.exif/1` returning `:invalid_exif` for every PNG with EXIF. A PNG's `eXIf` chunk holds bare TIFF data without the `Exif` prefix JPEG and WebP use.

* Fix `Image.exif/1` raising `ArgumentError` when a malformed file stores a text tag, such as the artist, with a numeric type.

* Fix `Image.xmp/1` creating an atom for every XML name in an image's XMP, which untrusted images could use to exhaust the atom table. XMP is now parsed with `:xmerl_sax_parser`, and a malformed packet returns `:invalid_xmp` rather than exiting or raising.

* Fix `Image.resize/3`, `Image.crop/5`, `Image.flip/2`, `Image.rotate/3`, `Image.autorotate/1`, `Image.embed/4`, `Image.affine/3`, `Image.translate/4` and `Image.shear/4`, and the functions built on them, writing a stale gain map that misaligned an UltraHDR image's HDR rendition. The gain map is now transformed with the image.

* Fix the coordinate-remapping functions, `Image.compose/3`, `Image.join/2` and `Image.to_colorspace/2,3` writing a stale gain map. They now remove it so the image saves as valid SDR; converting to the image's own colorspace keeps it.

* Fix `strip_metadata: true` and `minimize_file_size: true` in `Image.write/3` removing an UltraHDR image's gain map along with its metadata. The gain map is now kept; with libvips 8.18 the UltraHDR saver skips the size-reducing JPEG options.

* Fix `Image.thumbnail/3` raising `FunctionClauseError` when given a stream or another term that is not an image or a path, or a length that is not a positive integer. It now returns an `Image.Error` with reason `:invalid_image` or `:invalid_length`.

## Image 0.73.0

This is the changelog for Image version 0.73.0 released on October 28th, 2026.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

A large release on the way to 1.0, with 30 breaking changes in five areas:

* **One opacity vocabulary** — `opacity` is now the value a caller sets and `alpha` the band it is written to, so `transparency` is gone and `Image.opacity/2` is deprecated in favour of `Image.multiply_alpha/2`.

* **Alpha and colour scale to the interpretation** — 16-bit and scRGB images were given 8-bit values, leaving them 0.4% opaque or out of range, which corrects `Image.add_alpha/2`, `Image.Pixel.to_pixel/3`, `Image.fade/2` and `Image.drop_shadow/2`.

* **Errors instead of exceptions** — around twenty functions return `{:error, %Image.Error{}}` where they raised `FunctionClauseError`, `ArithmeticError` or a `NimbleOptions` error, and `Image.Pixel` returns an `Image.Error` on every path.

* **`Image.compare/3` works beyond three-band sRGB** — it failed outright on a greyscale image, and its default `:ae` metric counted only the first band, so images differing in any other compared as identical.

* **`Image.reduce_colors/2` keeps its input's type** — it returns `{:u, 8}` rather than `{:f, 32}`, and the colorspace it was given rather than always sRGB.

It also adds `Image.copy_memory/1`, for the pipelines that need to be consumed more than once.

Many many thanks to @hlindset who took on the monumental task of significantly improving the way in which standard vocabulary is used, validated and applied. Thank you very much Håvard.

### Added

* Adds `:background` and `:interpolate` options to the `mapim`-based transformations — `Image.ripple/2`, `Image.to_polar_coordinates/2` and `Image.distort/4` gain both, `Image.to_rectangular_coordinates/2`, `Image.warp_perspective/4`, `Image.straighten_perspective/3` and `Image.map/3` gain `:interpolate`, and `Image.distort/4` also gains `:extend_mode` (`:background` or `:copy`). `:interpolate` defaults to `:bilinear` except for `Image.distort/4`, which keeps its `:bicubic` default. ([#216](https://github.com/elixir-image/image/pull/216))

* Adds `Image.chroma_color!/1` as a companion to `Image.chroma_color/1`. ([#219](https://github.com/elixir-image/image/pull/219))

* Adds `Image.Pixel.strip_alpha/2` which returns a resolved pixel without its alpha component. It consolidates the truncation that `Image.flatten/2`, `Image.chroma_mask/2`, `Image.Options.Trim` and `Image.Options.Write` each did separately before. ([#222](https://github.com/elixir-image/image/pull/222))

* Adds `Image.Pixel.put_alpha/3` and `Image.Pixel.put_alpha!/3`, which return a pixel with its alpha component set to a given opacity, scaled to the image's alpha band. The pixel is returned unchanged when the image has no alpha band. ([#231](https://github.com/elixir-image/image/pull/231))

* Adds `Image.Pixel.opacity_fraction/1` and `Image.Pixel.opacity_fraction!/1`, which return an opacity as a fraction of full opacity. Unlike `Image.Pixel.alpha_for/2` the result belongs to no particular image. ([#231](https://github.com/elixir-image/image/pull/231))

* Adds `Image.Pixel.alpha_for/2` and `Image.Pixel.alpha_for!/2`, which scale an opacity to the alpha band of a given image, whose range depends on the interpretation. ([#231](https://github.com/elixir-image/image/pull/231))

* Adds `Image.multiply_alpha/2` and `Image.multiply_alpha!/2`, which multiply an image's alpha band by a `0.0..1.0` factor. They replace `Image.opacity/2`, which is deprecated and delegates to them.

* Adds `Image.copy_memory/1` and `Image.copy_memory!/1`, which return an image guaranteed to be resident in memory. A thumbnail taken from a pathname streams from the file and can only be consumed once, so a pipeline that runs over one more than once needs this. ([#175](https://github.com/elixir-image/image/issues/175))

* Documents the pipeline depth limit in the Performance guide. A loop that accumulates more than roughly 150 pending operations exhausts the stack of the thread libvips is evaluated on and takes the VM down; flattening every 25 to 50 operations with `Image.copy_memory/1` avoids it. ([#192](https://github.com/elixir-image/image/issues/192))

* Adds `text_fill_color: :markup` to `Image.Text.text/2` and `Image.Text.simple_text/2`, which takes the color of each part of the text from the Pango markup so one string can render in more than one color. Text with no color set in the markup renders black. ([#233](https://github.com/elixir-image/image/issues/233))

### Changed

* `Image.Pixel.to_pixel/3` now applies the `:opacity` option to a color given as a list of numbers. It was previously ignored for those, so `to_pixel(image, [255, 0, 0, 255], opacity: 0.5)` returned a fully opaque pixel. ([#231](https://github.com/elixir-image/image/pull/231))

* The `:opacity` options of `Image.Shape` and the `:background_fill_opacity` / `:background_stroke_opacity` options of `Image.Text.text/2` accept any `t:Image.Pixel.opacity/0` rather than only a float, so every function taking an opacity now accepts the same values. ([#231](https://github.com/elixir-image/image/pull/231))

* **Breaking:** The `:opacity` option of `Image.drop_shadow/2` accepts any `t:Image.Pixel.opacity/0` rather than any number in `0.0..1.0`. Only `1` changes meaning — it was fully opaque and is now 8-bit notation for `1/255`, so use `1.0` instead; `0` remains fully transparent. ([#231](https://github.com/elixir-image/image/pull/231))

* **Breaking:** `Image.Pixel` returns an `Image.Error` on every error path, which reaches every function that resolves a color, including the `:background` options. An unsupported interpretation was a bare string and is now `reason: :unsupported_interpretation`; an invalid color was the `Color` library's own exception and is now `reason: :invalid_color` with the color in `value`. ([#231](https://github.com/elixir-image/image/pull/231))

* **Breaking:** An invalid opacity reports `reason: :invalid_opacity` instead of `:invalid_transparency`. ([#231](https://github.com/elixir-image/image/pull/231))

* **Breaking:** `Image.Pixel.to_pixel/3` returns linear light values for an `:scrgb` image, which affects every function that resolves a color against one. It previously returned gamma encoded sRGB, so a color drawn onto an scRGB image came out too bright and desaturated. ([#230](https://github.com/elixir-image/image/pull/230))

* **Breaking:** `Image.Pixel.to_pixel/3` returns relative luminance (CIE `Y`) for a single band `:scrgb` image. It previously returned a `0..255` integer, so `:white` resolved to `255` rather than `1.0`. ([#230](https://github.com/elixir-image/image/pull/230))

* **Breaking:** `Image.Pixel.to_pixel/3` no longer rounds a float `:opacity` to a byte before scaling it, so `opacity: 0.5` resolves to `0.5` on an `:scrgb` image and `32768` on a 16-bit image where both previously went via `128` and came out as `0.50196` and `32896`. Interpretations with an 8-bit alpha band are unaffected, including Lab and LCH. ([#231](https://github.com/elixir-image/image/pull/231))

* `Image.add_alpha/2` accepts a float in `0.0..1.0` as well as the integer and atom forms it already took. An integer is a fraction of 255, so a float is the only way to add exactly half opacity to a 16-bit or `:scrgb` image. ([#231](https://github.com/elixir-image/image/pull/231))

* `Image.add_alpha/2` returns `{:error, %Image.Error{reason: :invalid_opacity}}` for an invalid opacity, where it previously raised `FunctionClauseError`. ([#231](https://github.com/elixir-image/image/pull/231))

* **Breaking:** `Image.add_alpha/2` scales the alpha band it adds to the image's interpretation, so `:opaque` resolves to `65535` on a 16-bit image and `1.0` on an `:scrgb` image where it previously wrote `255` into both, leaving 16-bit images 0.4% opaque and scRGB images out of range. An integer is now a fraction of `255`, so `128` means the same opacity everywhere; interpretations with an 8-bit alpha band are unaffected, including Lab and LCH. ([#231](https://github.com/elixir-image/image/pull/231))

* **Breaking:** `Image.average/1` and `Image.chroma_color/1` now return `{:ok, [number()]} | {:error, Image.Error.t()}` instead of a bare list on success. The previous success type was documented as `Pixel.t()` but was always a list of numbers. ([#219](https://github.com/elixir-image/image/pull/219))

* **Breaking:** `Image.warp_perspective/4` and `Image.straighten_perspective/3` now preserve image alpha instead of always flattening, so the band count and pixels of the result may change; images without alpha are unaffected. An omitted `:background` defers to libvips' fill rather than defaulting to `:black`, matching the other background-taking functions. ([#216](https://github.com/elixir-image/image/pull/216))

* **Breaking:** `Image.map/3` now fills exposed pixels of an alpha image with transparent black rather than opaque black, matching the `:background` default of the other `mapim` transformations. ([#216](https://github.com/elixir-image/image/pull/216))

* **Breaking:** `Image.to_rectangular_coordinates/2` now clamps boundary samples to the source edge color instead of blending towards a zero fill. ([#216](https://github.com/elixir-image/image/pull/216))

* **Breaking:** The `Image.Options.*` validators accept keyword lists only, so passing a pre-validated map now raises `FunctionClauseError` and `map()` is removed from 22 option union types. This affects `Image.blur/2`, `Image.feather/2`, `Image.sharpen/2`, `Image.modulate/2`, `Image.vignette/2`, `Image.embed/4`, `Image.chroma_mask/2`, `Image.chroma_key/2`, `Image.trim/2`, `Image.find_trim/2`, `Image.vibrance/3`, `Image.rotate/3`, `Image.affine/3`, `Image.shear/4`, `Image.resize/3`, `Image.thumbnail/3`, the `Image.Draw` functions and all their `!` variants; hoist the color resolution instead if the validation cost matters in a tight loop. ([#220](https://github.com/elixir-image/image/pull/220))

* **Breaking:** `Image.from_binary/2` returns `{:error, %Image.Error{}}` rather than `{:error, binary}`, and `Image.write/3` to a `Plug.Conn` returns `%Image.Error{reason: :closed}` rather than `{:error, :closed}`. Every error path in `Image.open/2` and `Image.write/3` now returns a structured `Image.Error` with `:operation` set. ([#218](https://github.com/elixir-image/image/pull/218))

* **Breaking:** `Image.Error.exception(reason: :enoent, path: path)` now produces `Image.Error.wrap/2`'s message, and a `{atom, value}` reason built through `Image.Error.wrap/2` gains the `"Image error: "` prefix. ([#218](https://github.com/elixir-image/image/pull/218))

* **Breaking:** `Image.drop_shadow/2` returns `{:error, %Image.Error{}}` for a non-numeric `:sigma` instead of raising `ArithmeticError`, and its `:opacity` and `:sigma` errors now carry `reason: :invalid_option` with `value` set to `{:opacity, value}` or `{:sigma, value}`. `:dx`, `:dy` and unknown options remain unvalidated, pending a move to an `Image.Options.DropShadow` module. ([#221](https://github.com/elixir-image/image/pull/221))

* **Breaking:** `Image.chroma_mask/2`, `Image.chroma_key/2`, `Image.replace_color/2` and their `!` variants now return `{:error, %Image.Error{reason: :invalid_option}}` when options from both masking strategies are supplied, or when only one of `:greater_than` and `:less_than` is supplied. The two strategies were always documented as mutually exclusive, but nothing enforced it: the color range strategy won and `:color` and `:threshold` were silently discarded, and a lone bound was discarded and replaced by auto chroma detection with the default threshold. ([#224](https://github.com/elixir-image/image/pull/224))

* **Breaking:** `Image.Scholar.k_means/2` returns `{:ok, model}` instead of a bare fitted `Scholar.Cluster.KMeans` on success, matching `Image.Scholar.unique_colors/1` and the rest of the library. ([#227](https://github.com/elixir-image/image/pull/227))

* **Breaking:** `Image.k_means/2` and `Image.reduce_colors/2` return `{:error, %Image.Error{reason: :invalid_option}}` for an invalid or unknown option instead of raising `NimbleOptions.ValidationError`, and the `!` variants raise `Image.Error` rather than the NimbleOptions exception. `operation` is set to `k_means` or `reduce_colors`, and `value` is `{key, value}` for an invalid value or the list of keys for unknown options. ([#227](https://github.com/elixir-image/image/pull/227))

* **Breaking:** `Image.reduce_colors/2` returns `{:u, 8}` instead of `{:f, 32}`, rounding the result into the band format it clustered where k-means produced a float image that nothing cast back. libvips truncated those float values when casting on save, so output values can change by up to 1 per channel. ([#229](https://github.com/elixir-image/image/pull/229))

* **Breaking:** `Image.reduce_colors/2` returns the image in the colorspace it was given. A `:cmyk` image returns four bands and a greyscale image returns one, where previously every image came back as 3-band `:srgb`. ([#229](https://github.com/elixir-image/image/pull/229))

* `Image.reduce_colors/2` clamps `:colors` to the number of unique colors in the image. Previously a `:colors` greater than the image's pixel count failed. ([#229](https://github.com/elixir-image/image/pull/229))

* `Image.affine/3` and `Image.rotate/3` now premultiply alpha explicitly only when the background is non-opaque, since libvips handles the other cases itself. `Image.shear/4` and `Image.translate/4` inherit this. ([#217](https://github.com/elixir-image/image/pull/217))

* `Image.multiply_alpha/2` returns `{:error, %Image.Error{reason: :invalid_factor}}` for a factor outside `0.0..1.0` or of the wrong type, where `Image.opacity/2` previously raised `FunctionClauseError`. The `!` variant raises `Image.Error`.

* Deprecates `Image.opacity/2` and `Image.opacity!/2` in favour of `Image.multiply_alpha/2` and `Image.multiply_alpha!/2`, whose argument is a multiplier rather than a `t:Image.Pixel.opacity/0`. The old names still work and delegate.

* `Image.brightness/2`, `Image.saturation/2`, `Image.vibrance/3`, `Image.dilate/2`, `Image.erode/2`, `Image.dhash/2`, `Image.pixelate/2`, `Image.rotate/3`, `Image.shear/4`, `Image.translate/4`, `Image.meme/3`, `Image.from_binary/2`, `Image.from_svg/2` and `Image.join_bands/1` return `{:error, %Image.Error{}}` for an invalid argument instead of raising `FunctionClauseError`. Each reason is an `:invalid_<argument>` atom, and ten `!` variants that duplicated their guard now raise `Image.Error` as intended rather than `FunctionClauseError`.

* `Image.posterize/2`, `Image.sepia/2`, `Image.gamma/2` and `Image.set_orientation/2` return `{:error, %Image.Error{}}` for an invalid argument, where they previously raised `FunctionClauseError` despite each declaring `{:error, error()}` in its spec. The reasons are `:invalid_levels`, `:invalid_strength`, `:invalid_exponent` and `:invalid_orientation`, and the `!` variants raise `Image.Error`.

* Widens the specs of `Image.multiply_alpha/2`, `Image.sepia/2` and `Image.gamma/2` from `float()` to `number()` and `Image.set_orientation/2` from `1..8` to `integer()`, matching the values their guards have always accepted and their new error clauses reject.

### Fixed

* Fix `Image.warp_perspective/4`, `Image.straighten_perspective/3` and `Image.map/3` reproducing non-opaque backgrounds incorrectly. ([#216](https://github.com/elixir-image/image/pull/216))

* Fix `Image.chroma_mask/2` and `Image.find_trim/2` using an error tuple as a pixel when an `:auto` color lookup failed. They now propagate the error. ([#219](https://github.com/elixir-image/image/pull/219))

* Fix `Image.open!/2` putting the whole image into the error's `:path` and interpolating it into `:message`. ([#218](https://github.com/elixir-image/image/pull/218))

* Fix the specs for `Image.Math.cos/1` and `Image.Math.sin/1`, which omitted `{:error, Image.error()}`, and for eight math operators, which omitted the `Vimage.t()` they already accepted. All `@dialyzer` opt-outs and the `.dialyzer_ignore_warnings` file are removed. ([#221](https://github.com/elixir-image/image/pull/221))

* Fix the `:greater_than` and `:less_than` documentation for `Image.chroma_mask/2`, `Image.chroma_key/2` and `Image.replace_color/2`, which described the bounds the wrong way round in all six places they appeared. The mask covers the range between the two, so `:greater_than` is the lower bound and `:less_than` the upper. ([#224](https://github.com/elixir-image/image/pull/224))

* Fix `Image.reduce_colors/2` silently producing wrong output above 256 colors. A cast to `{:u, 8}` wrapped every color index above 255 back around (256 became 0, 257 became 1, and so on), so those pixels were painted with the color reached by the wraparound. ([#229](https://github.com/elixir-image/image/pull/229))

* Fix `Image.reduce_colors/2` raising instead of returning an error tuple, both for the `ArgumentError` that `Scholar.Cluster.KMeans.fit/2` raises for checks it makes outside its option schema, and for the `ArithmeticError` it raises when given a single sample. ([#229](https://github.com/elixir-image/image/pull/229))

* Fix `Image.reduce_colors/2` raising when the image could not be converted to a tensor. ([#229](https://github.com/elixir-image/image/pull/229))

* Fix `Image.multiply_alpha/2` (formerly `Image.opacity/2`) and `Image.fade/2` casting the scaled alpha band to `uchar` unconditionally, which saturated a 16-bit alpha to `255` and truncated a float one to `0`. A half-opacity call returned a fully transparent scRGB image and a 0.4%-opacity 16-bit one, and `Image.fade/2` lost its gradient on both.

* Fix `Image.compare/3` failing with `composite2: images do not have same numbers of bands` for any image that is not three-band sRGB. The composed difference is one band wider than the base, and libvips only infers the extra alpha band for sRGB band counts, so a greyscale comparison never composited. ([#232](https://github.com/elixir-image/image/issues/232))

* Fix `Image.compare/3` resolving `:difference_color` against the image before flattening it, so a two-band greyscale image resolved `:red` to a two-element pixel that no longer matched the one-band difference. ([#232](https://github.com/elixir-image/image/issues/232))

* **Breaking:** Fix the `:rmse` metric of `Image.compare/3`, which scales the error by the range of the band format and so returned about `1.0e-9` for a float image and raised `CaseClauseError` for a signed one. Float formats now return `{:error, %Image.Error{reason: :unsupported_metric}}` and signed formats are scaled like unsigned ones. ([#232](https://github.com/elixir-image/image/issues/232))

* **Breaking:** Fix the `:ae` metric of `Image.compare/3`, the default, counting a pixel as different only when its *first* band differed, so two images differing solely in the blue band compared as an exact match. Any band differing now counts. ([#232](https://github.com/elixir-image/image/issues/232))

* Fix `Image.compare/3` highlighting a difference in the wrong colour when it was confined to some bands: the difference was a per-band condition, so a blue-only change came out dark grey and a Lab one lost its `a` and `b` bands. The colour is now applied wherever the pixel differs, with the mask as the overlay's alpha. ([#232](https://github.com/elixir-image/image/issues/232))

* Fix `Image.compare/3` under-weighting the difference mask for `:lab` and `:lch` images. Each band's difference is now a fraction of that band's own range before the largest is taken, so `L` is measured against `0..100`, `a` and `b` against `±128` and LCH's `h` against `0..360`, rather than every band against one range. ([#232](https://github.com/elixir-image/image/issues/232))

* Fix `Image.compare/3` inverting its difference mask for a CMYK image, where a zero difference is no ink and so converted to white and to full opacity, blanking the background. The mask is now the largest absolute difference across the bands, which is zero for an unchanged pixel in every interpretation. ([#232](https://github.com/elixir-image/image/issues/232))

* Fix `Image.compare/3` writing an 8-bit difference mask into the alpha band of a 16-bit image, which left the highlight at 0.4% opacity and invisible. ([#232](https://github.com/elixir-image/image/issues/232))

* Fix `Image.join_bands/1` raising `ArgumentError` for a list holding anything other than an image. Its guard checked only that the argument was a list, so the contents reached `vips_bandjoin` unvalidated.

* Fix `Image.resize/3`'s guard, which tested `scale >= 0` without `is_number/1`, so a string, atom or list sorted above every number, passed the guard and raised `ArgumentError` from libvips. It now returns `{:error, %Image.Error{reason: :invalid_scale}}`.

* Fix `Image.drop_shadow/2` building its shadow and canvas as 8-bit sRGB whatever the source interpretation, so a 16-bit shadow saturated to fully opaque, an scRGB one returned an alpha of `127` in a `0.0..1.0` band, and a CMYK one lost a band. It now composites in the source's own format and returns the interpretation, band format and band count it was given.

### Removed

* **Breaking:** Removes `Image.Pixel.transparency/1`, `Image.Pixel.max_opacity/0` and `Image.Pixel.min_opacity/0`. Use `Image.Pixel.alpha_for/2` for a value to write into an image's alpha band, or `Image.Pixel.opacity_fraction/1` for the opacity itself. ([#231](https://github.com/elixir-image/image/pull/231))

* **Breaking:** Removes the `t:Image.transparency/0` and `t:Image.Pixel.transparency/0` types. Use `t:Image.Pixel.opacity/0`, which is now the only opacity type. ([#231](https://github.com/elixir-image/image/pull/231))

* **Breaking:** Removes the `:alpha` option of `Image.Pixel.to_pixel/3` and the `{color, alpha: alpha}` background form. Use `:opacity` and `{color, opacity: opacity}`, which are the same options under new names. ([#231](https://github.com/elixir-image/image/pull/231))

* **Breaking:** Removes `:none` as an opacity, though not as a color. Use `:transparent` instead, which it was a synonym for. ([#231](https://github.com/elixir-image/image/pull/231))

* **Breaking:** Removes `Image.Options.WarpPerspective`, replaced by `Image.Options.Mapim`. ([#216](https://github.com/elixir-image/image/pull/216))

* **Breaking:** Removes `Image.Options.Meme.validate_options/1` and `Image.Draw.maybe_add_alpha/2`. ([#220](https://github.com/elixir-image/image/pull/220))

* **Breaking:** Removes the `Image.Error` tuple constructors. `raise Image.Error, {:enoent, path}` and `raise Image.Error, {message, path}` now fall through to the catch-all clause. ([#218](https://github.com/elixir-image/image/pull/218))

* **Breaking:** Removes the `:sigma` and `:min_amplitude` options from `Image.chroma_mask/2`, `Image.chroma_key/2` and `Image.replace_color/2`. They were accepted and validated, but never read by any code path. ([#224](https://github.com/elixir-image/image/pull/224))

## Image 0.72.0

This is the changelog for Image version 0.72.0 released on July 22nd, 2026.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Changed

* **Breaking:** Unifies background handling under a single `:background` option across `Image.embed/4`, `Image.flatten/2`, `Image.join/2`, `Image.rotate/3` and the affine family (`Image.affine/3`, `Image.translate/4`, `Image.shear/4`, `Image.warp_perspective/4`), replacing the previous `:background_color` and `:background_transparency` options. Set a transparent or semi-transparent fill by wrapping any color as `{color, alpha: a}`. Thanks to @hlindset for the PR.

* **Breaking:** An omitted or `nil` `:background` now defers to libvips' native fill everywhere (transparent for alpha images, black otherwise, paper-white in CMYK), so `Image.flatten/2` with no background matches how `Image.write/3` flattens. Previously `Image.flatten/2` and an alpha `Image.embed/4` defaulted to opaque black.

### Removed

* **Breaking:** Removes the `:black` and `:white` extend modes from `Image.embed/4` and narrows the affine-family `:extend_mode` to `:background | :copy`; combining a content extend mode with an explicit `:background` now errors. Use an explicit `:background` color in place of the removed modes. Thanks to @hlindset for the PR.

### Fixed

* Fix numeric array save options (for example `background: [0, 128, 0]`) being silently dropped on `:memory` and stream writes; the filename suffix joined array values with `:` rather than spaces, which libvips ignores. Thanks to @hlindset for the PR.

## Image 0.71.0

This is the changelog for Image version 0.71.0 released on July 8th, 2026.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Added

* Adds `### Examples` doctest sections to more than 220 public functions across `Image` and its submodules. All examples run as doctests.

* Adds a `range` argument (`:limited` or `:full`) to the `Image.YUV` encode and decode functions, and `Image.YUV.valid_ranges/0`. `:limited` (studio-swing) is the default and matches the previous behaviour.

### Fixed

* Fix `Image.YUV` to use studio-swing (limited range) coefficients in both directions by default. Previously the encoder was studio-swing but the decoder was full-range, so YUV round trips compressed colors toward grey.

### Removed

* Removes the unused internal modules `Image.Nx`, `Image.Exif.ReadError` and `Image.Exif.FieldNames`. These were private implementation modules with no callers.

## Image 0.70.0

This is the changelog for Image version 0.70.0 released on July 8th, 2026.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Added

* Adds `Image.Lqip.Css` to encode an image as a packed [LQIP CSS](https://hexdocs.pm/image/lqip_css.html) placeholder value, with a new guide including the copy-and-paste stylesheet. Thanks to @hlindset for the PR.

* Adds `Image.BackgroundColor` to resolve background color specifications (including `:average`) into concrete pixels; used by `Image.rotate/3`, affine and warp operations. Thanks to @hlindset for the PRs.

* Adds `:background` color resolution to `Image.write/3` so alpha images flatten onto a resolved background when writing to formats without alpha. Thanks to @hlindset for the PR.

* Adds `Image.YUV.valid_encodings/0` and `Image.YUV.valid_colorspaces/0`.

* Adds `Image.Scholar.unique_color_count/1`, which returns the number of distinct colors in an image and accepts either an image or its tensor. ([#229](https://github.com/elixir-image/image/pull/229))

### Changed

* `Image.average/1` now weights the average by the alpha band so transparent pixels do not contribute; fully transparent images fall back to the unweighted color-band average, and float-format images return unrounded averages.

* All validation and libvips errors are now returned as `{:error, %Image.Error{}}` as `t:Image.error/0` documents; previously many paths returned bare strings.

* `Image.to_nx/2` with `shape: :whc` now performs a true transpose; `Image.from_nx/1` interprets unnamed tensors as `{height, width, bands}` and narrows 64-bit integer tensors to 32 bits.

* `Image.circle/2` center-crops non-square images and merges an existing alpha band instead of adding a second one.

* `Image.embed/4` honors `:mirror`/`:repeat`/`:copy` extend modes and explicit background colors on images with an alpha band.

* `Image.compose/3` with a composition list applies top-level options as per-entry defaults instead of ignoring them.

* `Image.join/2` accepts the documented `:top` and `:center` alignment values.

### Fixed

* Fix the alpha scale for `:lab`, `:lch` and `:labs` interpretations in `Image.Pixel.to_pixel/3` — opaque alpha is `255`, matching libvips. Thanks to @hlindset for the PR.

* Fix `Image.Math.divide/2` for two numbers (it previously subtracted) and `Image.dominant_color/2` black-bin correction for alpha images.

* Fix `Image.Draw` functions on greyscale and CMYK images, `Image.Shape.line/5` end coordinate, and `Image.Shape.star/2` accepting 3 points as documented.

* Fix crashes on malformed EXIF payloads, non-base83 blurhash input, GIF writes with `:effort`, extensionless write paths, and `Image.stream!/2` with small `:buffer_size` values.

* Fix `Image.YUV` round trips for odd image dimensions and `Image.trim/2` with an explicit `:background` on alpha images.

* Fix `Image.thumbnail!/3` and `Image.straighten_perspective/3` error contracts, `Image.from_req_stream/2` timeout handling, and `Image.equalize/2` on constant-color bands.

* Fix `Image.write/3` to a `t:File.Stream.t/0` to infer the image type from the stream path's file extension when no `:suffix` option is given.

## Image 0.69.0

This is the changelog for Image version 0.69.0 released on June 18th, 2026.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Update `Image.rotate/3` to use `Vix.Vips.Operation.rot/2` as a fast path for rotations that are multiples of 90 when no displacement options are set. Falls back to `Vix.Vips.Operation.rotate/3` otherwise. Thanks to @hlindset for the PR. Closes #199.

## Image 0.68.0

This is the changelog for Image version 0.68.0 released on May 31st, 2026.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fix `remove_metadata/2` with `:xmp` selector. It was a silent no-op due to a typo in the header map. Thanks to @hlindset for the PR. Closes #198.

## Image 0.67.0

This is the changelog for Image version 0.67.0 released on May 3rd, 2026.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Adds `Image.vignette/2`.

* Adds `Image.Palette.extract/2` — perceptual palette extraction from an image via K-means in Oklab plus the `Color.Palette.Cluster` merge / phantom-guard / centroid-aware-rep pipeline (requires `:scholar` and `:nx`).

* Adds `Image.gamma/2` — per-band gamma curve adjustment (wraps `Vix.Vips.Operation.gamma/2`).

* Adds `Image.sepia/2` — single-pass sepia tone via a 3×3 colour-recombination matrix; accepts a `0.0..1.0` strength that blends the matrix with the identity (matching imgix's `sepia=N` percentage).

* Adds `Image.posterize/2` — quantises each band to `2..256` evenly-spaced levels for a flat-shaded, comic-strip rendering.

* Adds `Image.opacity/2` — multiplies the alpha band by a `0.0..1.0` factor; adds an opaque alpha band first when the input has none.

* Adds `Image.set_orientation/2` — overrides the EXIF orientation tag without rotating the underlying pixels (paired with `Image.open/2`'s default `autorotate: false` for full caller control over orientation; matches imgix's `or=N`).

* Adds `:lossy` and `:chroma_subsampling` options to `Image.write/3`. `:lossy` (boolean) toggles the lossless wire format on WebP / AVIF and palette-quantisation on PNG. `:chroma_subsampling` selects `:auto` / `:on` (4:2:0) / `:off` (4:4:4) on JPEG and AVIF.

* Adds `Image.tint/2` — colour-tinted monochrome via a single 3×3 luminance + tint colour-recombination matrix. Used for the imgix `monochrome=#hex` / ImageKit `e-monochrome` family of CDN options.

* Adds `Image.fade/2` — alpha-gradient fade-out on one or more edges via SVG `<linearGradient>` masks combined with a per-pixel min. Supports `:top`, `:bottom`, `:left`, `:right`, or `:all`, with `:length` as either pixels or a fraction of the relevant dimension. Used for Cloudinary `e_fade`.

* Adds `Image.drop_shadow/2` — soft drop shadow under the image's alpha-shaped silhouette. Composites a Gaussian-blurred, opacity-scaled, tinted copy of the alpha band beneath the original. Used for ImageKit `e-shadow` and Cloudinary `e_shadow`.

* Adds `Image.minimize_metadata/2` with a `:keep` option — caller-controlled list of EXIF fields to preserve when minimising metadata. The 1-arity variant continues to default to `[:copyright, :artist]`; the 2-arity variant lets callers pass `keep: [:copyright]` (preserve only copyright), `keep: []` (strip everything), or any other subset.

* Adds `Image.enhance/2` — content-aware automatic enhancement composed of luminance equalisation + mild saturation boost + mild sharpen. Approximates the CDN-style "improve" / "auto-enhance" calls used by Cloudinary, imgix, and ImageKit. Tunable via `:saturation` and `:sharpen_sigma` options.

* Adds `Image.to_colorspace/3` — ICC-profile-driven colourspace conversion. Accepts the libvips built-in profile atoms (`:srgb`, `:cmyk`, `:p3`) or a path to an `.icc` file via `Image.ICCProfile.known?/1` validation. Options: `:input_profile`, `:intent` (`:relative` / `:perceptual` / `:saturation` / `:absolute`), and `:depth` (`8` / `16`). Wraps `Vix.Vips.Operation.icc_transform/3`.

### Removed

* `Image.QRcode` is removed. QR encoding and decoding move to the sibling [`image_qrcode`](https://hex.pm/packages/image_qrcode) package, which is built on Nayuki's QR-Code-generator + `quirc` and does not depend on `:evision`. It is not a drop-in: add `{:image_qrcode, "~> 0.1"}` to your deps, call `Image.QRCode.encode/2` / `Image.QRCode.decode/1` (note the capital "C"), and expect `decode/1` to return a list of maps, one per code found (`[%{payload: payload, ...}]`), rather than a string; an `Evision.Mat` is not accepted. The `Image.to_evision/2` and `Image.from_evision/1` interop helpers are unchanged.

### Bug Fixes

* `Image.add_alpha/2`'s `:opaque` and `:transparent` atoms now produce alpha = 255 and alpha = 0 respectively, matching the standard libvips / RGBA convention. The previous values were inverted relative to their names; integer values pass through unchanged.

## Image 0.66.0

This is the changelog for Image version 0.66.0 released on April 25th, 2026.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Relax Nx support to allow `~> 0.10` (not ~> 0.11). This allows Bumblebee to be configured in `image_vision` since Bumblebee only supports Nx `~> 0.9.0 or ~> 0.10.0`.

## Image 0.65.0

This is the changelog for Image version 0.65.0 released on April 9th, 2026.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Use the updated colorspace names in Color 0.4.0.

## Image 0.64.0

This is the changelog for Image version 0.64.0 released on April 9th, 2026.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

The primary intent of this release is to stablise the code in readiness for a 1.0 release. Deprecated code has been removed, a standardised color model introduced (via the new library [color](https://hex.pm/packages/color)) and objective classification and detection has been removed to a new `image_detection` library.

### Breaking Changes

* Five long-deprecated functions have been removed:
  * `Image.interpretation/1` — use `Image.colorspace/1`.
  * `Image.type/1` (was `format/1`) — use `Image.band_format/1`.
  * `Image.convert_to_mask/1` — use `Image.convert_alpha_to_mask/1`.
  * `Image.convert_to_mask!/1` — use `Image.convert_alpha_to_mask!/1`.
  * `Image.map_pages/2` — use `Image.map_join_pages/2`.

* `Image.Color` has been removed. Color handling now lives in two new modules and one new dependency:

* `Image.Classification` and `Image.Generation` have moved to a new sibling package, [`:image_detection`](https://hex.pm/packages/image_detection).

* `:bumblebee` is no longer a dependency of `:image`. It is configured in the new library `image_detection`.

* `Image.Video` is now backed by [Xav](https://hex.pm/packages/xav) (a thin Elixir wrapper around FFmpeg) instead of `:evision` / OpenCV. The public API surface is largely unchanged but the underlying type, options, and a few semantic details have moved:

  * The video struct is now `%Image.Video{}` (with fields `:reader`, `:source`, `:fps`, `:duration_seconds`, `:frame_count`, `:width`, `:height`) rather than `%Evision.VideoCapture{}`. Pattern-match on the new struct module if your code does so.

  * `Image.Video.open/2`'s `:backend` option has been removed. FFmpeg picks the demuxer automatically and there is no concept of pluggable backends in Xav.

  * `Image.Video.known_backends/0`, `available_backends/0`, `known_backend?/1`, `known_backend_values/0`, and `available_backend?/1` have been removed for the same reason. `Image.Options.Video` (the module that owned the backend table) has been deleted.

  * Camera input is now opened via a platform-specific device path. `:default_camera` resolves to `/dev/video0` on Linux, `"0"` (AVFoundation device 0) on macOS, and `"video=0"` on Windows. An integer camera index is mapped to the corresponding `/dev/videoN` (or platform equivalent). For non-default cameras you can also pass an explicit FFmpeg device string.

  * Frame-based seeking (`Image.Video.seek/2` with `frame: n`, and `Image.Video.image_from_video/2` with `frame: n`) is now implemented as a time-based seek to `n / fps` followed by zero or more `next_frame` calls. For most files this lands on the requested frame; for very inter-frame-compressed files FFmpeg may snap to the nearest preceding keyframe.

  * `Image.Video.close/1` is now a no-op that returns `{:ok, %Image.Video{reader: nil}}`. Xav garbage-collects the underlying FFmpeg context, so explicit close is no longer necessary. The function is retained for source compatibility; subsequent operations on the closed struct return `{:error, %Image.Error{reason: :video_closed}}`.

  * Image and audio frames are decoded by FFmpeg + libswscale rather than by OpenCV's videoio backend. Pixel-exact comparisons against fixtures generated by the previous version will not match; the test fixture `test/support/validate/video/video_sample_frame_0.png` has been regenerated.

* `:xav` is now an optional dependency. It requires FFmpeg ≥ 6.0 to be installed on the system. Add it to your `mix.exs` if you use `Image.Video`:

      {:xav, "~> 0.10", optional: true}

* `:evision` is no longer needed for `Image.Video`. It is still required for `Image.QRcode` and for the `Image.to_evision/2` / `Image.from_evision/1` interop helpers, which are unchanged. The README's optional-dependency table reflects the new split.

* `Image.Error` is now a structured public exception. It carries `:reason` (atom or `{atom, value}` tuple), `:operation`, `:path`, `:value`, and a derived `:message`. Every fallible function in the library now returns `{:ok, value}` or `{:error, %Image.Error{}}` — bare-string error tuples have been eliminated. Bang variants raise the same struct. The new `Image.Error.wrap/2` helper attaches structured context to a raw libvips or `File.*` error. Pattern-match on `:reason` instead of scraping `:message`:

      case Image.open(path) do
        {:ok, image} -> ...
        {:error, %Image.Error{reason: :enoent}} -> not_found_handler()
        {:error, %Image.Error{} = err} -> raise err
      end

### Enhancements

* `Image.dominant_color/2` now accepts a `:method` option of either `:histogram` (the existing default) or `:imagequant`. The `:imagequant` method routes through `libimagequant` (via `vips_gifsave_buffer`) and returns a palette of `{r, g, b}` tuples ordered by perceptual importance. New `:effort` and `:dither` options tune the quantiser. See `guides/performance.md` for a comparison of the two methods.

* Colour arguments to drawing, embedding, trimming, gradient, chroma key, comparison, warp-perspective, meme, replace-colour, flatten, and `if_then_else` operations are now correctly converted to the target image's colour space. Drawing `:red` on a Lab image now produces actual Lab red, not the bytes `[255, 0, 0]` reinterpreted as Lab.

* New `Image.Pixel` and `Image.ICCProfile` modules. `Image.Pixel.to_pixel/3` is the canonical way to turn any user-friendly colour input into a libvips-ready pixel for a particular image; `Image.Pixel.to_srgb/1` is the image-independent equivalent for callers (SVG renderers, gradients) that need a fixed sRGB output.

* The `:color` library is now a dependency of `:image`. It is now the canonical colour science layer for the project.

* `Image.Video` now supports HTTP/HTTPS/RTSP/RTMP URLs as video sources for free, since FFmpeg supports them natively.

* `Image.xav_configured?/0` is the new compile-time predicate that gates the `Image.Video` module (analogous to `Image.evision_configured?/0` and `Image.bumblebee_configured?/0`).

* The `Image.Video.frame_to_image/1` helper exposes the raw `Xav.Frame` → `Vix.Vips.Image.t()` conversion (used internally by `image_from_video/2` and `stream!/2`). Useful if you have a frame from elsewhere in the Xav ecosystem and want to bring it into `Image`.

## Image 0.63.0

This is the changelog for Image version 0.63.0 released on January 19th, 2026.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Breaking Changes

* Image is supported on Elixir 1.16 and greater only. Previously support was claimed for Elixir 1.12 and later.

### Bug Fixes

* Fix compiler warnings on Elixir 1.20.

* Fix RGB to hex conversion. Thanks to @akoutmos for the issue and PR. Closes #196.

## Image 0.62.1

This is the changelog for Image version 0.62.1 released on October 23rd, 2025.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fix decoding EXIF component configuration if the value is invalid. Fixes #194. Thanks to @ethangunderson for the report.

* Fix `Image.minimize_metadata/1` when the image does not have an author or copyright field.

## Image 0.62.0

This is the changelog for Image version 0.62.0 released on August 8th, 2025.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Breaking Change

* `Image.histogram/1` previously normalized the results which meant that the pixel counts for each bucket could not be resolved. The function no longer normalises the histogram so the raw pixel counts per bucket are retained.

### Bug Fixes

* `Image.histogram/1` is fixed to *not* normalize histogram entries. Therefore the histogram now returns correct pixel counts.

* Fix `Image.Text.add_background_padding/2` when the padding is derived from a base image.

### Enhancements

* Add `Image.to_list/1` to return an image as a nested list.

* Added an example for `Image.histogram/1` to illustrate what data is returned and how to interpret it.

## Image 0.61.1

This is the changelog for Image version 0.61.1 released on July 14th, 2025.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fix "function get_req_message/1" compiler warning.

## Image 0.61.0

This is the changelog for Image version 0.61.0 released on July 2nd, 2025.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Adds `Image.from_req_stream/2`. This function returns a `Vix.Vips.Image.t/0` from streaming a `Req` request using the `Req.get/2` option `into: :self`,

## Image 0.60.0

This is the changelog for Image version 0.60.0 released on June 27th, 2025.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Breaking Changes

* `Image.Math.maxpos/2` is renamed to `Image.Math.top_n/2` to better reflect its intent. The keyword options argument is also replaced with a simple integer argument `n`.

* `Image.Math.minpos/2` is renamed to `Image.Math.bottom_n/2` to better reflect its intent. The keyword options argument is also replaced with a simple integer argument `n`.

* The return value from `Image.Math.top_n/2` and `Image.Math.bottom_n/2` have changed. They will now return the form `{max, max_x, max_y, [{x_max_1, y_max_1}, {x_max_2, y_max_2}, ...]}`.

### Bug Fixes

* Improve the error messages for `Image.crop/5` when the crop bounding box is invalid. Closes #190.

### Enhancements

* Add `Image.band_and/1`, `Image.band_or/1` and `Image.band_xor/1` to apply the appropriate boolean operation across the bands of an image.

* Add new (and different) `Image.Math.maxpos/2` and `Image.Math.minpos/2` which return only coordinates whose values match the image maximum or minimum.

## Image 0.59.3

This is the changelog for Image version 0.59.3 released on April 27th, 2025.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fix `:compression` option handling for `Image.write/2` when the image type is `.heic` or `:avif`. Thanks to @olivermt for the report. Closes #189.

## Image 0.59.2

This is the changelog for Image version 0.59.2 released on April 21st, 2025.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fixes `Image.rounded/1` and `Image.squircle/1` when the image has an alpha band. Thanks to @Neophen for the report. Closes #182.

## Image 0.59.1

This is the changelog for Image version 0.59.1 released on April 21st, 2025.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Deprecation

* The option `:fontfile` to `Image.Text.text/2` is deprecated in favour of `:font_file` to be compatible with other functions that use the same option name.

### Bug Fixes

* Remove pattern matching on `Stream.t` in `Image.open/2`. Thanks to @dcrck for the PR. Closes #187.

* Fix `Image.Text.text/2` when `:height` is specified but not `:width`. In this case an error is returned since `:height` can only be specified if `:width` is also specified. Thanks to @Neophen for the report. Closes #185.

* Fix `Image.Text.text/2` when the option `:font_weight` is specified. The options `:font_weight` and `:letter_spacing` are implemented by wrapping the text in a [Pango markup](https://docs.gtk.org/Pango/pango_markup.html) `span` tag. If the `string` parameter starts with `<span` then these two options are ignored since this implies the user is taking full control of the markup. Closes #183.

* Add option documentation for `:font_file` to `Image.Text.text/2` and note the requirement to also specify `:font` if `:font_file` is specified.

* Clarify that `Image.Text.text/2` option `:font_file` is not supported on MacOS. On that platform, only FontBook fonts are supported. It is known to work on Linux. The status on Windows is currently unknown by the author - feedback would be welcome.

## Image 0.59.0

This is the changelog for Image version 0.59.0 released on March 14th, 2025.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Breaking Change

* `Image.radial_distortion_correction/5` and `Image.vignette_correction/4` have moved to a new library [image_lens_correction](https://github.com/elixir-image/image_lens_correction).

### Enhancements

* Tolerate non-compliant null-terminated datatime strings in Exif. Thanks to @hansihe for the PR. Closes #181.

* Add `Image.Math.max/1`, `Image.Math.min/1`, `Image.Math.max!/1`, `Image.Math.min!/1` and `Image.Complex.polar/1`.

## Image 0.58.0

This is the changelog for Image version 0.58.0 released on March 11th, 2025.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Add `Image.barrel_correction/5` to correct barrel distortion in an image.

* Add `Image.Math.abs/1`.

## Image 0.57.0

This is the changelog for Image version 0.57.0 released on March 11th, 2025.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fixes `Image.from_kino!/2` to accept `format: :png` images.

### Enhancements

* Adds `Image.distort/2` to perform a freeform image distortion using [Shepard's algorithm](https://legacy.imagemagick.org/Usage/distorts/#shepards)

## Image 0.56.1

This is the changelog for Image version 0.56.1 released on March 11th, 2025.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Support `:png` image types in `Image.from_kino/2`. Although the option is called `:png` in Kino, it actually allows any image format as long as it can be opened with `Image.open/2`.

## Image 0.56.0

This is the changelog for Image version 0.56.0 released on January 28th, 2025.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Adds `Image.find_trim/2` and `Image.find_trim!/2` to return the bounding box of the non-background area of an image.

## Image 0.55.2

This is the changelog for Image version 0.55.2 released on December 8th, 2024.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Update the version number only so that there is no retired version as the latest on hex.

## Image 0.55.1

This is the changelog for Image version 0.55.1 released on December 8th, 2024.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Deprecated and retired.

## Image 0.55.0

This is the changelog for Image version 0.55.0 released on December 8th, 2024.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fixes `Image.mutate/4` to correctly interpret the return results of mutation functions in `Image.Draw`. Thanks to @ramyma for the issue and the PR.  Closes #173, closes #174.

* Fix spec for `Image.crop!/4`. Thanks to @BobbyMcWho for the PR. Closes #171.

### Enhancements

* Support the `:pyramid` option for saving `.tiff` files. Thanks to @dersmon for the suggestion. Closes #172.

## Image 0.54.4

This is the changelog for Image version 0.54.4 released on October 3rd, 2024.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Raises minimum Elixir version to 1.14 since that is the minimum requriement now for [Nx](https://hex.pm/packages/nx).

* Add Elixir 1.14 to the CI matrix. Thanks very much to @@leandrocp for the PR. Closes #164.

* Fix some EXIF tag decoding. Thanks to @hansihe for the PR. Closes #169.

## Image 0.54.3

This is the changelog for Image version 0.54.3 released on September 6th, 2024.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fix parsing invalid date time in Exif data. When invalid, the raw underlying string is returned.

* Trim strings in Exif data. As a result, empty strings will be returned now as `nil` rather than `""`.

* Replace a `<<0, ....>>` sequence in an Exif string value with `nil`.

* Decode additional tags:

  * Exif tag `0xA005`, Interop Offset. The value is in internal file pointer so has no meaningful interpretation in `image`.

  * TIFF tag `0xC4A5`, Print Image Matching. According to [this source](https://www.loc.gov/preservation/digital/formats/content/tiff_tags.shtml) the field has no standardised values so the raw value is returned.

## Image 0.54.2

This is the changelog for Image version 0.54.2 released on September 1st, 2024.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Return the updated `t:Plug.Conn.t/0` when calling `Image.write/2` with the destination being a plug. Thanks to @lostkobrakai for the issue. Closes #159.

* Fixes `Image.Application` to use `Image.bumblebee_configured?/0`. Thanks to @mat-hek for the PR. Closes #160.

* Fix the spec for `Image.Video.with_video/2`. Thanks to @nikitosing for the report. Closes #162.

## Image 0.54.1

This is the changelog for Image version 0.54.1 released on August 20th, 2024.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Adjust `Image.Math.-/1` (unary minus) syntax to be compatible on more elixir versions. Should be ok back to Elixir 1.12 depending on vix version support requirement on OTP.

## Image 0.54.0

This is the changelog for Image version 0.54.0 released on August 18th, 2024.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fix typespecs in `Image.Draw`, improve tests and clarify docs. In particular, document that the function passed to `Image.mutate/2` *must* return either `:ok` or `{:ok, term}`.

* Fix `Image.get_pixel/3` to ensure only integer values are returned when the image band format is integer. This is required because the underlying `Vix.Vips.Operation.getpoint/3` always returns floats.

* Fix using `Image.open/2` with binary HEIC files. HEIC magic numbers are now used to identify if a binary is an HEIC image (as is already done for other image types).

* Return an error if opening a video stream returns a `Evision.VideoCapture.t` struct but the `isOpened` field is `false`.

### Enhancements

* Adds `Image.vibrance/3` and `Image.vibrance!/3` following the [libvips discussion](https://github.com/libvips/libvips/discussions/4039).

* Add documentation to `Image.Video.open/2` illustrating how to open RTSP video streams.

## Image 0.53.0

This is the changelog for Image version 0.53.0 released on July 14th, 2024.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Adds `Image.join_bands/1` and `Image.join_bands!/1`. Thanks to @Solido for the suggestion. Closes #146.

## Image 0.52.3

This is the changelog for Image version 0.52.3 released on July 13th, 2024.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fix `Image.Color.sort/2`. Thanks to @Solido for the report. Closes #145.

## Image 0.52.2

This is the changelog for Image version 0.52.2 released on July 9th, 2024.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fix the return from `Image.contrast/2`. Thanks to @RyoWakabayashi for the report and the PR. Closes #144.

## Image 0.52.1

This is the changelog for Image version 0.52.1 released on July 3rd, 2024.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fix including `Image.Nx` only if `Nx` is configured.  Closes #143.

## Image 0.52.0

This is the changelog for Image version 0.52.0 released on July 3rd, 2024.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Adds `:background_color` option to `Image.flatten/2`.

* Add `Image.Nx` to host some `Nx` convenience functions.

### Bug Fixes

* Fix `Image.delta_e/2` to return a float (not an integer)

* Fix `Image.k_means/2` to work with images in color spaces other than sRGB.

## Image 0.51.0

This is the changelog for Image version 0.51.0 released on June 29th, 2024.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Adds Image.to_kino/1 to convert an image to a Kino image struct. Only available if [Kino](https://hex.pm/packages/kino) is configured.

* Adds `Image.delta_e!/2`

* Adds `Image.reduce_colors!/2`

## Image 0.50.0

This is the changelog for Image version 0.50.0 released on June 28th, 2024.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Adds `Image.reduce_colors/2` to reduce the number of colors in an image. `Scholar.Cluster.KMeans.fit/2` is used to cluster the colors. The clusters are then used to recolor the image.

## Image 0.49.0

This is the changelog for Image version 0.49.0 released on June 28th, 2024.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Updates `Image.dominant_color/2` to take an optional `:top_n` which indicates how many of the most dominant colors to return. The default is `1`. In addition, the implementation of `Image.dominant_color/2` has been simplified following the advice at https://github.com/libvips/libvips/discussions/4016

* Adds `Image.delta_e/3` to calculate a difference between two colors using one of the CIE color difference algorithms.

* Adds `Image.k_means/2` to cluster image colors into a color palette. This function is only available if [scholar](https://hex.pm/packages/scholar) is configured. As for any [Nx](https://hex.pm/packages/nx) installation, performance is affected by configuration options. It is likely that setting the following in `config.exs` will be a good idea:

```elixir
config :nx,
  default_backend: EXLA.Backend

config :nx, :default_defn_options,
  compiler: EXLA
```

* Adds `Image.Color.sort/2` to sort colors perceptually.

* Adds `Image.Color.convert/3` to convert a color from one color space to another. Currently only supports `srgb_to_hsv`.

## Image 0.48.1

This is the changelog for Image version 0.48.1 released on June 6th, 2024.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Relax `evision` dependency to allow the `0.2` chain as well as the `0.1` chain. Thanks to @davydog187 for the report. Closes #140.

* Fix `Evision.resize/3` parameter to be `:interpolation` rather than `:interpolate`.

## Image 0.48.0

This is the changelog for Image version 0.48.0 released on May 30th, 2024.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Add `:model_options` and `:featurizer_options` configuration keys for `Image.Classifier`. These options are expected to be the options passed to `Bumblebee.load_model/2` and `Bumblebee.load_featurizer/2` respectively.

* Add `:batch_size` as a configuration option. The value is passed to `Bumblebee.Vision.image_classification/4`. The default value is `10`.

## Image 0.47.0

This is the changelog for Image version 0.47.0 released on May 14th, 2024.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fix warnings for Elixir 1.17

### Enhancements

* Add `Image.from_nx!/2`

## Image 0.46.0

This is the changelog for Image version 0.46.0 released on May 11th, 2024.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Adds `:dpi` as an option to `Image.Text.text/2` and `Image.Text.simple_text/2`.

## Image 0.45.0

This is the changelog for Image version 0.45.0 released on May 6th, 2024.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Breaking changes

The implementations of `Image.text/2` and `Image.simple_text/2` have been simplified to use only the built-in Pango renderer. A bug in font sizing using the Pango renderer has also been fixed. As a result, there may be some small visual differences between text images generated by Image 0.45.0 compared to previous releases.

* `Image.text/2` now uses only the built-in [Pango](https://docs.gtk.org/Pango/pango_markup.html) renderer for all use cases. SVG is not nhow used for any rendering in `Image.text/2` or `Image.simple_text/2`. This gives a more consistent output and less ambiguity. However as a result, a small number of options are no longer available since they cannot be honoured by Pango:

  * `:text_stroke_color`

  * `:text_stroke_width`

* The `:autofit` option to `Image.text/2` is also removed. The autofit capability is now controlled by whether the `:width` and/or `:height` options are provided.

* Some other options are now treated differently in `Image.text/2`:

  * `:width` and `:height` are now truly optional. If ommitted, the renderer will calculate the required image size based upon the other options. It is acceptable to specify `:width` and omit `:height` in which case the maximum width is fixed and the height is variable.

### Bug Fixes

* Fix warnings on upcoming Elixir 1.17.

* A bug resulting in incorrect font sizing with using the Pango renderer has been fixed. Font sizing is now very similar to the sizing of the previously used SVG renderer.

## Image 0.44.0

This is the changelog for Image version 0.44.0 released on April 9th, 2024.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Adds `Image.Blurhash.encode/2` and `Image.Blurhash.decode/1` to encode and decode [blurhashes](https://blurha.sh). Based upon a fork of [rinpatch_blurhash](https://github.com/rinpatch/blurhash). Thanks to @stiang for the suggestion. Thanks very much to @rinpatch for the implementation.

## Image 0.43.2

This is the changelog for Image version 0.43.2 released on April 2nd, 2024.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fix typo in exif `:subsec_time_original`.

* Remove spurious leading space from exif tag description " Standard Output Sensitivity and Recommended Exposure Index"

* Fix decoding exif tags that have an empty string as a value.

Thanks to Cam Cook for the issues.

## Image 0.43.1

This is the changelog for Image version 0.43.1 released on March 22nd, 2024.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* `Image.from_kino/2` and `Image.from_kino!/2` now use the `:file_ref` field in the Kino input structure to identify the required image. This changed was added in [Kino 0.11](https://github.com/livebook-dev/kino/blob/main/CHANGELOG.md#v0110-2023-10-06) which is therefore now a minimum version requirement. Thanks to @kevinschweikert for the PR. Closes #133.

* Improve the thumbnailing guide. Thanks to @nathanl for the PR. Closes #132.

## Image 0.43.0

This is the changelog for Image version 0.43.0 released on February 27th, 2024.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Breaking Changes

* `Image.erode/2` and `Image.dilate/2` now take a `radius` parameter rather than a `pixels` parameter. Both functions have been refactored to allow a radius in the range `1..5` with a default of `1`. The radius represents the dimension of the matrix used in the `Vix.Vips.Operations.range/4` function that underpins dilation and erosion. As such they represent the *approximate* number of pixels eroded or dilated.  In addition, this function now results in a single `libvips` operation. The previous implementation created `n` operations (where `n` was the value of the `pixels` param) that could result in a slow imaging pipeline and in some cases a [segfault of the entire VM due to stack space exhaustion in libvips](https://github.com/elixir-image/image/issues/125).

* The signature for `Image.linear_gradient/{1..3}` has changed. The function now takes:
  * An image and an optional keyword list of options
  * A width and height as numbers and a keyword list of options

* `Image.dominant_color/2` now returns an `{:ok, rgb_color}` tuple rather than a `[r, g, b]` list. Use `Image.dominant_color!/2` if only the color value return is required.

* `Image.map_pages/2` is deprecated in favour of `Image.map_join_pages/2` to better reflect the intent of the function.

### Enhancements

* `Image.linear_gradient/{1..3}` now takes an `:angle` option which determines the angle of the gradient in degrees. Thanks to @severian1778 for considerable patience. Closes #67.

* Improve options handling and documentation for `Image.radial_gradient/3`.

* Add `Image.radial_gradient!/3` to mirror `Image.radial_gradient/3`.

* Add `Image.dominant_color!/2` to mirror `Image.dominant_color/2`.

* Add `Image.extract_pages/1` which will extract the pages of a multi-page into a list of separate images.

## Image 0.42.0

This is the changelog for Image version 0.42.0 released on January 23rd, 2024.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Deprecations

* `Image.interpretation/0` deprecated in favour of `Image.colorspace/0`. This is more orthogonal to the `Image.to_colorspace/2` call and more in line with common image lexicons.

* `Image.convert_to_mask/1` is deprecated in favour of `Image.covert_alpha_to_mask/1` which is more descriptive of the functions purpose.

* `Image.type/1` is deprecated in favour of `Image.band_format/1`. This function name expresses clearer intent.

### Bug Fixes

* Fix `:rbg` colorspace to be the correct name of `:rgb`.

### Enhancements

* Documentation updates for `Image.dilate/2` and `Image.erode/2`.

* Add `Image.cast!/2` to mirror `Image.cast/2`.

* Add `Image.invert/1` and `Image.invert!/2` to invert an image.

* Add livebook tutorial for edge masking. [![Run in Livebook](https://livebook.dev/badge/v1/blue.svg)](https://livebook.dev/run?url=https%3A%2F%2Fraw.githubusercontent.com%2Felixir-image%2Fimage%2Fmain%2Flivebook%2Fimage_edge_masking.livemd)

## Image 0.41.0

This is the changelog for Image version 0.41.0 released on January 18th, 2024.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Adds `Image.YUV` module that provides functions to convert between YUV and RGB image data. Thanks very much to @mat-hek for the collaboration. This module makes it easier to work with video image data which is typically in YUV encoded. The module supports [4:4:4, 4:2:2 and 4:2:0](https://en.wikipedia.org/wiki/Chroma_subsampling) encoding in either of the [BT601](https://en.wikipedia.org/wiki/Rec._601) or [BT709](https://en.wikipedia.org/wiki/Rec._709) colorspaces.

## Image 0.40.0

This is the changelog for Image version 0.40.0 released on January 6th, 2024.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fix

* Fix docs for `Image.new/1` (the docs for `Image.new/{2, 3}` are correct).

### Enhancements

* Adds `Image.join/2` which takes a list of images and joins them into a grid.

## Image 0.39.3

This is the changelog for Image version 0.39.3 released on January 4th, 2024.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fix

* Fix typespec of `Image.write!/3` to include `:memory` as a valid destination.  Thanks to @LostKobrakai for the PR. Closes #124.

## Image 0.39.2

This is the changelog for Image version 0.39.2 released on January 2nd, 2024.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fix

* Fix `Image.avatar/2` to correctly resize and maintain aspect ratio. Thanks to @samullen for the report and patience. Closes #123.

## Image 0.39.1

This is the changelog for Image version 0.39.1 released on December 28th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fix

* Adds support for `phoenix_html` ~4.0 in addition to ~3.2 and ~2.1. Thanks to @tapickell for the PR.

* Don't include `priv/models` in the hex package.

## Image 0.39.0

This is the changelog for Image version 0.39.0 released on December 15th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Breaking change

* `Image.open/2` no longer supports the `:autorotate` option. Instead, call `Image.autorotate/1` after opening the image. There reasons are:
  * `:autorotate` is only supported by `libvips` for a few image types, *not* including `png` images. Hence the option cannot be used in a generalised way.
  * No signalling is done to indicate whether the image was actually rotated whereas `Image.autorotate/1` does return this information.
  * Using `autorotate: true` does not appear to remove the `orientation` EXIF tag and therefore calling `Image.autorotate/1` would result in a second rotation.

### Bug Fixes

* Fix finding the dominant color for images with an alpha band. Thansk to @mayel for the report. Closes #114.

## Image 0.38.5

This is the changelog for Image version 0.38.5 released on December 7th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Breaking change

* The `Image.embed/4` option `:background` is renamed to `:background_color` to better align with other functions.

### Bug Fixes

* Fix `Image.Text.add_background_padding/2` when the base image doesn't already have an alpha band. Thanks to @tielur for the report. Closes #120.

* Fix `Image.embed/4` to default to `x: :center, y: :center` as stated in the documentation.

* Fix `Image.embed/4` to set `extend_mode: :background` if `:background_color` is specified.

## Image 0.38.4

This is the changelog for Image version 0.38.4 released on November 9th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fixes `Image.dhash/2`. Thanks to @jhonathas for the report. Closes #118.

* Fixes compiler warnings for Elixir 1.16.

## Image 0.38.3

This is the changelog for Image version 0.38.3 released on October 17th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Due to [the fix](https://github.com/akash-akya/vix/pull/129) for [this issue](https://github.com/akash-akya/vix/issues/126) in [vix](https://github.com/akash-akya/vix), a fix is applied in `Image.nx/2` to ensure correct operation. There should be no change to user code other than the requirement for the versions of `image` and `vix` to correctly match.  This release of `image` requires `vix` version `0.23` to ensure compatibility.

## Image 0.38.2

This is the changelog for Image version 0.38.2 released on September 27th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fix `Image.dominant_color/2` for images with an alpha band.  Thanks to @mayel for the report. Closes #114.

## Image 0.38.1

This is the changelog for Image version 0.38.1 released on September 23rd, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fix `t:Image.Options.Avatar.avatar_options/0`. Thanks to @jarrodmoldrich. Closes #113.

* Improves `Image.avatar/2` documentation and brings the docs into line with the implementation.

## Image 0.38.0

This is the changelog for Image version 0.38.0 released on September 11th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fix `extend_mode: :black` color handling for images with an alpha band. Also fixes when the image is a single band image.  Thanks to @icefoxen for reporting the issue. Closes #108.

### Enhancements

* Adds a [squircle](https://en.wikipedia.org/wiki/Squircle) mask function and a squircle avatar shape option. Thanks to @gf3 for the PR.

* Adds `Image.map_pages/2` to execute a function for each page in a `.webp` or `.gif` image then reassemble the pages into a new image. This can be used to crop all the frames of an animated image.  Thanks to @Mefgalm for the prompt to get this done. Eventually this function will be used by default for `Image.crop/5` and `Image.thumnail/3`.

* Adds `Image.pages/1` to return the number of pages in an image. For normal images the result will be `1`. For animated images it will be the number of frames in the animation.

* Adds support for cropping multi-page images (like animated `.webp` and `.gif` images) in `Image.crop/5`.

* Adds `Image.Shape.circle/2`, `Image.Shape.ellipse/3` and `Image.Shape.line/5` as well as their `!` counterparts.

* Allow `pages: :all` as a synonym for `pages: -1` when opening an image.

## Image 0.37.0

This is the changelog for Image version 0.37.0 released on August 17th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Adds `background: :alpha` as an option to `Image.trim/2`. When set, the image is trimmed to the bounds of the mask in the alpha band of an image.

## Image 0.36.2

This is the changelog for Image version 0.36.2 released on July 24th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fix `Image.from_nx/1` by respecting the axis name order in the tensor. Thanks to @gBillal for the PR. Closes #101.

## Image 0.36.1

This is the changelog for Image version 0.36.1 released on July 23rd, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Support negative offsets `:x` and `:y` for `Image.compose/3`.

## Image 0.36.0

This is the changelog for Image version 0.36.0 released on July 16th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Adds `Image.Histogram.as_svg/2` and `Image.Histogram.as_image/2` to return the histogram of an image as either an SVG format suitable to adding to an HTML page or as an `t:Vix.Vips.Image.t/0`.

## Image 0.35.0

This is the changelog for Image version 0.35.0 released on July 4th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Breaking change

* Removes `Image.autolevel/1` which is replaced by `Image.equalize(image, :each)`.

* Removes `Image.normalize/1` which is replaced by `Image.equalize(image, :luminance)`.

### Enhancements

* Adds `Image.equalize/2` which expands an image to fill the tone range. Equalization can be performed on all bands, on each band or only on the luminance band. This function replaces `Image.normalize/1` and `Image.autolevel/1`.

* Adds `Image.contrast/2` to apply simple contrast adjustments to an image. The contrast parameter is provided as a float >= 0.0 with contrast less than 1.0 meaning reduce contrast and greater than 1.0 meaning increase contrast.

* Adds `Image.apply_tone_curve/2` which applies a [tone curve](https://en.wikipedia.org/wiki/Curve_(tonality)) to an image. This is typically used to affect overall image contrast.

* Adds `Image.local_contrast/2` which applies a [Constrast Limited Adaptive histogram equalization (CLAHE)](https://en.wikipedia.org/wiki/Adaptive_histogram_equalization#Contrast_Limited_AHE) to improve local contrast in images.

* Adds `Image.sharpen/2` to apply sharpening to an image.

* Adds `Image.modulate/2` to adjust an image using brightness, saturation, hue rotation and lightness in a single call.

* Adds `Image.band_format/1` to return the band format of an image in `Nx` notation.

* Adds `Image.with_band_format/3` to cast an image to a new band format, execute a function on the cast image and then re-cast the image back to its original band format if the function returns successfully.

* Adds `Image.range/1` that returns the possible range of values for a pixel as a tuple in the form `{min_value, max_value}`.

* Adds `Image.reduce_noise/2` and `Image.reduce_noise!/2` that applies a median filter to reduce salt and pepper noise in an image.

## Image 0.34.0

This is the changelog for Image version 0.34.0 released on June 24th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Corrects generating text images with `Image.Text.text/2` whent the `text_stroke_color` and `text_fill_color` are black. Closes #87 (again).

* Fixes using a combination of atom and numeric arguments to `Image.compose/3`. Thanks to @sodapopcan for the PR. Closes #97.

* Removes a warning when testing without minio being installed. Thanks to @sodapopcan for the PR. Closes #95.

### Enhancements

* Adds `Image.compare/3` to compare two images for similarity using a given metric (default is `:ae` or absolute error). The three metrics implemented in this release are `:ae` (absolute error which returns a value between 0.0 and 1.0), `:mse` (mean squared error) and `:rmse` (root mean squared error which returns a value between 0.0 and 1.0).

* Adds `Image.brightness/2` and `Image.saturation/2` to adjust the image brightness and saturation by a percentage amount between `0.0` and `1.0`. Also adds `Image.brightness!/2` and `Image.saturation!/2`.

* Adds `hash_size` as an argument to `Image.hamming_distance/3`. This is the size in bits of the returned hash. The default is 64. The size of the returned hash is only guaranteed to be this size if the `:math.sqrt(hash_size)` is an integer.

* Adds `:letter_spacing` as an option to `Image.Text.text/2`. Thanks to @sodapopcan for the PR. Closes #97.

## Image 0.33.0

This is the changelog for Image version 0.33.0 released on June 2nd, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Breaking Changes

* `Image.dhash/1` now returns a 64-bit hash (by default) rather than a 512-bit hash. The original algorithm is intended to return a 64-bit hash so this is both a breaking change and bug fix.

* Fix generation of images from text when `autofit: false` (the default). In these cases the text image is generated from SVG. The original implementation operated on the basis that the image would be generated with a height and width necessary to contain the text of a given font size. The result is not consistent and is influenced by whether the text has ascenders or desenders.  The new implementation creates an SVG container of a size large enough to contain the text at the given font-size and then trims away the background to produce the final result. Thanks to @ilesar for the report. Closes #86. **As a result of this fix, existing text-generated images may not now be the same as previous releases.**

## Image 0.32.0

This is the changelog for Image version 0.32.0 released on May 24th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fix `Image.Text.text/2` when the text fill color is black (within a tolerance). When the text image is created, `Vix.Vips.Operation.find_trim/2` is called to trim the image assuming a black background. Since the fill color is also black, the resulting trim is 0 pixels wide and 0 pixels high. When then cropping the image, the crop fails because the crop size is invalid.  The fix is to not crop if there is no trim detected. Thanks to @tielur for the report. Closes #84.

* Fix specification for `Image.compose/3` to remove dialyzer error (and include test case). Thanks to @tielur for the report. Closes #85.

* Fix `Image.add_alpha/2` when providing a "color". In fact the value should be an integer in the range 0..255 representing the level of transparency of the alpha band. The function spec, documentation and implementation are now changed to accept only an integer (or the atoms :opaque and :transparent).

### Enhancements

* Adds `Image.from_svg/2` and `Image.from_svg!/2` to provide a more discoverable means of creating an image from an SVG string.

## Image 0.31.1

This is the changelog for Image version 0.31.1 released on May 10th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fix spec for `Image.replace_color/2` and `Image.replace_color!/2`. Thanks to @tielur. Closes #79.

## Image 0.31.0

This is the changelog for Image version 0.31.0 released on May 7th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fix resolution of the image returned from `Image.replace_color/2`. Thanks to @tielur for the report. Closes #78.

### Enhancements

* Add `:blend` option to `Image.if_then_else/4`. When set to true with smoothly blend between the `then` and `else`  images. The default is `false`.

## Image 0.30.0

This is the changelog for Image version 0.30.0 released on April 20th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Add documentation for `Image.with_colorspace/3`.

* Fix `Image.trim/2` reflecting the updated `vix` return data structure.

* Fix `Image.if_then_else/3` to validate color options correctly.

### Enhancements

* Adds `Image.cast/2` to convert the band format of an image to a different numeric type.

* Adds `Image.replace_color/2` and `Image.replace_color!/2`.

* Adds `Image.if_then_else!/3`.

## Image 0.29.0

This is the changelog for Image version 0.29.0 released on April 14th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Supports [vix version 0.17.0](https://hex.pm/packages.vix/0.17.0).

## Image 0.28.2

This is the changelog for Image version 0.28.2 released on April 13th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* `Image.Classification.serving/2` was applying the option `top_k: 1` which means not all predictions were being returned. This option is now removed. Thanks to @tmariaz for raising the issue.

## Image 0.28.1

This is the changelog for Image version 0.28.1 released on April 7th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fixes `Image.add_alpha/2`. Thanks to @kwando for the PR. Closes #71.

* Fixes `:threshold` option in `Image.Options.ChromaKey` to allow a value of `0`.

* Fixes `Image.warp_perspective/4` to correctly flatten an image with an alpha band before the transform. Closes #70.

## Image 0.28.0

This is the changelog for Image version 0.28.0 released on April 6th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fixes resizing images with alpha bands. Resizing images with alpha bands requires premultiplying the alpha band into the image and reversing that after resizing.

### Enhancements

* Adds `Image.warp_perspective/4` to apply a warp transformation to an image. Thanks very much to @sodapopcan for the PR and collaboration.

* Adds `Image.straighten_perspective/3` to apply a warp perspective that straighens the image. It is basically `Image.warp_perspective/4` with algorithmically derived `destination` parameter.

* Adds `Image.map/2` which applies a transformation matrix (not a convolution kernel) to an image. A transformation matrix can be returned from `Image.transform_matrix/3`. These two functions underpin `Image.warp_perspective/4`.

* Adds `Image.crop/2` which is a variation of `Image.crop/5` that takes the same format of bounding box as that applied to `Image.warp_perspective/4` making it easy to apply a warp transform and then crop to the transformed area. Note that cropping requires that the bounding box be a rectangle, not an arbitrary quadrilateral.

## Image 0.27.1

This is the changelog for Image version 0.27.1 released on March 20th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Behaviour Change

* Changes the default position for an image embedded via `Image.embed/2` to be `[0, 0]` not `[:center, :center]`.

## Image 0.27.0

This is the changelog for Image version 0.27.0 released on March 20th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Image packaging future

In a future release, Image will be split into several packages

* `:image` which will retain all the core components of image transformation based upon `vix` and `libvips`.
* `:image_nx` which will provide `:nx` interoperability (and will depend on `:image`)
* `:image_exif` which will provide metadata support (and will depend on `:image`)
* `:image_classification` which will provide image classification (and will depend on `:image` and `:bumblebee`)
* `:image_generation` which will provide image generation (and will depend on `:image` and `:bumblebee`)
* `:image_detection` which will provide object detection (and will depend on `:image`, `:axon`, `:axon_onnx`)
* `:image_qrcode` which will provide QRcode scanning and production (and will depend on`:image` and `:evision`)
* `:image_video` which will provide video frame extraction (and will depend on`:image` and `:evision`)

### Enhancements

* Add `Image.from_kino/2` and `Image.from_kino!/2` to simplify create an image from a [Kino](https://hex.pm/packages/kino) image in [Livebook](https://livebook.dev).

* Add `Image.average/1` and `Image.average!/1` to calulate the average color of an image.

* Add `Image.center_crop/3` and `Image.center_crop!/3`

* Add `Image.embed/4` and `Image.embed!/4` to embed an image in a larger canvas, generating additional border pixels as required.

* Add `Image.Shape.rect/3` to draw a rectangle image.

## Image 0.26.0

This is the changelog for Image version 0.26.0 released on March 12th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Breaking change

* `Image.avatar/3` is now `Image.avatar/2`. The `size` parameter is now the `:size` option. The default value of 180 pixels remains.

### Enhancements

* `Image.avatar/2` takes a `:shape` option that is either `:circle` (the default) or `:square`. This allows the generation of either circular or square avatars.

### Bug Fixes

* Fix `Image.open/2` for SVG binaries and add note to show that SVG images can be opened.

* Fix `Image.avatar/2` to square the image after thumbnailing but before applying any mask. This ensures a circular mask is centred on the thumbnailed image.

* Fix `Image.avatar/2` for image path parameters which no correctly flattens the image.

* Fix `Image.avatar!/2` to accept either an image or an image path.

## Image 0.25.1

This is the changelog for Image version 0.25.1 released on March 1st, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fix `is_webp/1` guard and downcase all suffixes before validation. Thanks to @quentin-bettoum for the report and fix. Closes #64.

* Fix `Image.avatar/3` to flatten the source image before compositing with the mask. Thanks to @jarrodmoldrich for the report. Closes #63.

* Fix `Image.flatten/1` to only flatten if there is an alpha band.

## Image 0.25.0

This is the changelog for Image version 0.25.0 released on February March 1st, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Behavior Change

* The default access mode for `Image.open/2` is now `access: :random` in line with `libvips` native default. Although `access: :sequential` optimizes for many cases (especially with regard to memory) it resulted in poor developer experience since the error messages when trying to re-use a `access: :sequential` image are difficult to understand and very difficult to re-interpret in `image`.

### Bug Fixes

* Adds `:heic` and `:avif` suffixes to the list of valid suffixes for `heif` file formats.  Thanks to @quentin-bettoum for the PR. Closes #50.

* Allows specifying the option `padding: 0` for `Image.Text.text/2`. Previously this only supported positive integers.

* Fix `Image.write/3` documentation. Thanks to @jeregrine for the PR. Closes #62.

### Enhancements

* Update `README.md` to include updated documentation for installing `libvips` with `Vix`.

* Adds `:x` and `:y` options to `Image.Text.text/2` which allows placing the text on its background in the specified location.  `:x` can be specified as a non-negative integer or one of `:left`, `:right` or `:center` with the default being `:center`. `:y` can be specified as a non-negative integer or one of `:top`, `:bottom` or `:middle` with the default being `:middle`. Thanks to @severian1778 for the issue and collaboration. Closes #44.

* Adds an option `:effort` to `Image.write/3` for `:png`, `:heif`, `:heic`, `:avif` and `:webp` images that determines the amount of CPU effort permitted when compressing the image data.  Thanks to @quentin-bettoum for the PR. Closes #45.

## Image 0.24.1

This is the changelog for Image version 0.24.1 released on February 14th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fixes `:weight` option handling in `Image.meme/3` to include `:ultralight`. Thanks to @quentin-bettoum. Closes #42.

* Fixes `:intent` option handling in `Image.thumbnail/3`. Thanks to @quentin-bettoum. Closes #43.

## Image 0.24.0

This is the changelog for Image version 0.24.0 released on February 6th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Adds `Image.Draw.flood!/4` to align with `Image.Draw.flood/4`.

* Adds `Image.add_alpha/2` and `Image.add_alpha!/2`.

* Adds `:stroke_width` to `Image.Draw.rect/6` and `Image.Draw.circle/5`. Thanks to @RyoWakabayashi for the suggestion and sample code.

## Image 0.23.2

This is the changelog for Image version 0.23.2 released on January 31st, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* `Image.Kino.show/2` returns the type `t:Kino.Image.t/0` which as a side effect does not show a duplicate image and plays nicely with `Kino.Layout.grid/2`.  Thanks to @RyoWakabayashi. Closes #37.

## Image 0.23.1

This is the changelog for Image version 0.23.1 released on January 30th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* `Kino.show/2` returns the image instead of `:ok` so that it works correctly in a grid. Thanks to @RyoWakabayashi for the [suggestion](https://github.com/elixir-image/image/discussions/1#discussioncomment-4826961).

## Image 0.23.0

This is the changelog for Image version 0.23.0 released on January 29th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fix specs for `Image.Options.Write`. Thanks to @jarrodmoldrich. Closes #36.

* Fix spec for `Image.exif/1`. Thanks to @ntodd for the PR. Closes #35.

### Enhancements

* Adds `Image.normalize/1` which normalizes an image by expanding the luminance of an image to cover the full dynamic range.

* Adds `Image.autolevel/1` which scales each band of an image to fit the full dynamic range. Unlike `Image.normalize/1`, each band is scaled separately.

* Adds `Image.erode/2` which erodes pixels from the edge of an image mask. This can be useful to remove a small amount of colour fringing around the edge of an image.

* Adds `Image.dilate/2` which dilates pixels from the edge of an image mask.

* Adds `Image.trim/2` which trims an image to the bounding box of the non-background area.

* Adds `Image.flatten/1` which flattens an alpha layer out of an image

* `Image.Options.Write.validate_options/2` now validates options appropriate to each image type in order to make validation more robust.

* Adds `:minimize_file_size` option to `Image.write/2` for JPEG and PNG files which if `true` will apply a range of techniques to minimize the size of the image file at the expense of time to save the image and potentially image quality.

## Image 0.22.1

This is the changelog for Image version 0.22.1 released on January 9th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Don't compile `Image.Options.Video` unless Evision is configured and compiled.

## Image 0.22.0

This is the changelog for Image version 0.22.0 released on January 9th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Adds `Image.Video.stream!/2` that returns an enumerable stream of frames as images.

* Adds `Image.Video.scrub/2` that scubs the video head forward a number of frames.

## Image 0.21.0

This is the changelog for Image version 0.21.0 released on January 8th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Breaking change

* `Image.Video.image_at_millisecond/2` and `Image.Video.image_from_frame/2` are removed and replaced by `Image.Video.image_from_video/2`.

### Enhancements

* Adds `Image.Video.image_from_video/2` with support for `:frame` and `:millisecond` seek options. Seek options are only supported for video files, not video streams.

* Adds `Image.Video.seek/2` to seek the extraction point to the requested frame or millisecond. Seeking is supported for video files only, not video streams.

* Adds support for capturing images from video streams (not only video files). For example, `Image.Video.open(:default_camera)`. See the updated documentation for `Image.Video.open/1`.  An image stream does not support seeking.

## Image 0.20.0

This is the changelog for Image version 0.20.0 released on January 8th, 2023.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fix `Image.from_evision/1` to correctly orient the dimensions as `{width, height, bands}`

### Enhancements

* Add support for extracting frames from video as images using `eVision`.  See `Image.Video`.

* Supports `vix` upcoming prebuilt `libvips`.  The prebuilt `libvips` may not include the FFT dependency so `Image.skew_angle/1` and `Image.fft/1` are only included if `Vix.Vips.Operation.fft!/1` is available.

## Image 0.19.0

This is the changelog for Image version 0.19.0 released on December 24th, 2022.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Adds `Image.Generation.text_to_image/2` the uses [Stable Diffusion](https://en.wikipedia.org/wiki/Stable_Diffusion) support in [Bumblebee](https://hex.pm/packages/bumblebee) to generate an image from a text description of scene.

## Image 0.18.1

This is the changelog for Image version 0.18.1 released on December 21st, 2022.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fix `Image.Application.start/2`. Previously it would return `nil` if Bumblebee was not configured and `nil` is not a valid return from an application start function. Thanks to @haste for the report and PR.  Closes #34.

## Image 0.18.0

This is the changelog for Image version 0.18.0 released on December 20th, 2022.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Adds `Image.Classification.classify/2` and `Image.Classification.labels/2` to execute image classification models over an image using [Bumblebee](https://hex.pm/packages/bumblebee).

* Adds an option `:max_height` to `Image.Kino.show/2`. Thanks to @kwando for the PR.  Closes #33.

## Image 0.17.0

This is the changelog for Image version 0.17.0 released on December 19, 2022.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Breaking change

* Rename `Image.orientation/1` to be `Image.aspect/1` to better reflect its purpose. Orientation has a more specific meaning in image metadata and in `Vips.Vix.Image.orientation/1`.

### Bug Fixes

* Fix `Image.aspect/1` for exactly square images.

* Draw functions now default to opaque if the base image has an alpha band (previously they would be transparent). Thanks for @kwando for the collaboration. Closes #32.

### Enhancements

* Adds a `:fit` option to `Image.thumbnail/3` that uses the same terminology as the CSS [object-fit](https://www.w3schools.com/css/css3_object-fit.asp) property. This option sets overwrites the options `:crop` and `:resize` to produce the specified outcome.

* Add `Image.Draw.point!/4`, `Image.Draw.rect!/6`, `Image.Draw.circle!/5` and `Image.Draw.line!/6`.

## Image 0.16.0

This is the changelog for Image version 0.16.0 released on Decmber 18th, 2022.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Allow percentages to be specified as `Image.crop/5` parameters for left, top, width and height.  Percentages are expressed as floats in the range -1.0 to 1.0 (for left and top) and greater than 0.0 and less than or equal to 1.0 (for width and height). Thanks to @tmjoen for the suggestion.

## Image 0.15.1

This is the changelog for Image version 0.15.1 released on Decmber 13th, 2022.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fixes interpretation of color encoded as `#xxxxxx`. Closes #26. Thanks to @a8t for the report.

## Image 0.15.0

This is the changelog for Image version 0.15.0 released on Decmber 4th, 2022.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fix `Image.minimize_metadata/1` which was previously creating malformed exif data.

### Enhancements

* Add `:autofit` option to `Image.Text.text/2`. When set to `true`, text is rendered with `Vix.Vips.Operation.text/2`. The default, `false`, uses SVG rendering. There are pros and cons to both strategies. The main difference is that `autofit: true` will automatically size the text and perform line wrapping to fit the specified `:width` and `:height`.  Thanks to @dmitriid for the suggestion!

## Image 0.14.4

This is the changelog for Image version 0.14.4 released on November 14th, 2022.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fix the return type for `Image.write/3` for `Plug.Conn`. Thanks to @andreyuhai for the PR.

* Fix type specs for `Image.write/3` when the destination is `:memory`. Thanks to @georgfaust for raising the issue.

* Fixes the rbga color model for integer alpha values *again* (which are automatically cast to the appropriate float value). Thanks to @andreyuhai for your patience and collaboration while this was sorted out.

## Image 0.14.3

This is the changelog for Image version 0.14.3 released on November 14th, 2022.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fixes the rbga color model for integer alpha values (which are automatically cast to the appropriate float value). Thanks to @andreyuhai for your patience and collaboration while this was sorted out.

* Casts the color to the correct number of bands in `Image.Draw` functions. This will either add or remove an alpha band to the color of the shape being drawn to match the underlying image.  Thanks to @andreyuhai for the PR. Closes #22.

## Image 0.14.2

This is the changelog for Image version 0.14.2 released on November 13th, 2022.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fix `Image.split_bands/1`

* Fix `Image.split_alpha/1`

## Image 0.14.1

This is the changelog for Image version 0.14.1 released on November 11th, 2022.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fix streaming image writes. Previously the stream chunks were being written in reverse order. Closes #19. Thanks to @loics2 for the report.

## Image 0.14.0

This is the changelog for Image version 0.14.0 released on November 11th, 2022.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Fixes extracting exif data when there is an exif blob but no exif tags. Closes #21.  Thanks to @feld for the report.

### Enhancements

* Add `Image.pixelate/2` and `Image.pixelate!/2`

* Add `Image.resize!/3`

## Image 0.13.1

This is the changelog for Image version 0.13.1 released on October 23rd, 2022.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug fixes

* Since a font named `Impact` isn't available on all systems, default meme generator can produce unexpected results for the rendered text.  The `Impact` font is now included in `Image` and will be used if the font name is `Impact`.

## Image 0.13.0

This is the changelog for Image version 0.13.0 released on October 23rd, 2022.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Breaking change

* `Image.resize/3` renamed to `Image.thumbnail/3`

### Bug fixes

* Fix `Image.open/2` when opening JPEG images from a binary. Seems JPEG files agree on the `<<0xff, 0xd8, 0xff>>` header for the first three bytes. But not completely consistent with the following bytes.

* Fix options for `Image.Draw` functions which are expected to be a map after validation (but were a keyword list).

### Enhancements

* Add `Image.chroma_key/2` and `Image.chroma_mask/2`.

* Add `Image.meme/3` and `Image.meme!/3`.

* Add `Image.QRcode.encode/1` and `Image.QRcode.decode/1`.

* Add `Image.blur/2`.

* Add `Image.feather/2`.

* Add `Image.new/2` that creates a new image of the same shape as the provided image.

* Add `Image.resize/3`.

* Add `Image.split_bands/1`.

* Add `Image.if_then_else/3`.

* Add `Image.preview/1` (and `Image.p/1` that delegates to it) to preview an image inline in an iTerm2 terminal windows.

* Add `Image.split_bands/1` to return a list single band images, one for each band in the original image.

## Image 0.12.0

This is the changelog for Image version 0.12.0 released on October 14th, 2022.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Updates to support [eVision 0.1.11](https://hex.pm/packages/evision/0.1.11) which has API breaking changes. There is no change to the `Image.QRcode.decode/1` function which uses `eVision`.

## Image 0.11.0

This is the changelog for Image version 0.11.0 released on October 8th, 2022.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Now uses `eVision` version `0.1` or later from [hex.pm](https://hex.pm/packages/evision)

## Image 0.10.0

This is the changelog for Image version 0.10.0 released on October 5th, 2022.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug Fixes

* Since the mix build process does a `File.cwd!/1` to the directory of each dependency we can't use the dirname of the dependency to decide whether to configure `:evision` or not. The strategy is now changed to configure `:evision` only if the environment `CONFIGURE_EVISION` is set.  Note this is only relevant when developing `:image` itself.  Consumers of the library should add `:evision` as a dependency manually in their application `mix.exs` as described in the `readme`.  Thanks to @martosaur for the report.  Closes #13.

## Image 0.9.0

This is the changelog for Image version 0.9.0 released on October 1st, 2022.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* `Image.open/2` supports opening `.gif` and `.tif` images from raw binary data in addition to the previous `.jpeg`, `.png` and `.webp`.

* Add `Image.shape/1`

* Add `Image.interpretation/1`

* Add `Image.type/1`

* Add initial support for [eVision](https://github.com/cocoa-xu/evision). In this release the function `Image.QRcode.decode/1` is provided to decode images that contain a QRcode. See the `eVision` repository for installation instructions since this library is not yet on `hex.pm`.

* Removed most dialyzer warnings. The remaining warnings require an update to `Vix` (a PR has been submitted).

## Image 0.8.0

This is the changelog for Image version 0.8.0 released on September 30, 2022.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* `Image.open/2` now accepts raw image data for the image types `.jpeg`, `.png`, `.webp`

## Image 0.7.0

This is the changelog for Image version 0.7.0 released on September 30, 2022.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Set the environment variable `VIPS_BLOCK_UNTRUSTED` at application start if it is not already set. As of [libvips 8.13](https://www.libvips.org/2022/05/28/What's-new-in-8.13.html) this environment variable will cause `libvips` to not use any image loaders that are "unfuzzed".

* Add mutable draw operations. These operations mutate an image directly and hence special care is taken to avoid race conditions. All mutuable operations are serialized via a `GenServer`. See the `Image.Draw` module.  These functions are experimental for now pending additional testing.

* Add `Image.from_binary/2` to support creating an image from a raw binary.

* Thanks to @timothyvanderaerden for the PR to support getting dialyzer under control.  Work will continue on this over the next several releases.

## Image 0.6.0

This is the changelog for Image version 0.6.0 released on July 19th, 2022.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Bug fixes

* Don't attempt to compile code that refers to `Plug.t` if `Plug` is not configured. Thanks to @kwando. Closes #7.

### Enhancements

* Adds `Image.dshash/1` to return a 512-bit image hash.

* Adds `Image.hamming_distance/2` to compare the similarity of two images or two image hashes.

* Adds `Image.radial_gradient/3` to great a radial gradient image. This could be used to composite over another image to add a vignette.

* Adds `Image.Math` logical functions `boolean_and/2`, `boolean_or/2`, `boolean_xor/2`, `boolean_lshift/2` and `boolean_rshift/2`. Also includes the `!` versions.

* Add operator `use Image.Math` overloads for image `&&&` (`and`), `|||` (`or`), `<<<` (`lshift`) and `>>>` (`rshift`).

## Image 0.5.0

This is the changelog for Image version 0.5.0 released on June 24th, 2022.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Adds `Image.to_nx/1` to convert an image to an Nx tensor.

* Adds `Image.from_nx/1` to convert an Nx tensor into an image.

## Image 0.4.0

This is the changelog for Image version 0.4.0 released on June 23rd, 2022.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Adds support for opening streaming images. This allows images to be streamed from `File.stream!/3` or from any `t:Stream.t/0` including those created from [ExAws.S3](https://hexdocs.pm/ex_aws_s3/ExAws.S3.html) by [ExAws.stream!/2](https://hexdocs.pm/ex_aws/ExAws.html#stream!/2).

* Adds support writing streaming images. This allows images to be streamed as an enumerable which can then be consumed by `Plug.Conn.chunk/2`, by `ExAws.S3.upload/3`, `File.stream/3` or any other function that processes stream resources. See the `test/stream_image_test.exs` for examples.

* Adds a `:memory` option to `Image.write/3`. Instead of a path name or stream, use `:memory` if you'd like to return a `binary` form of an image in its formatted type. Note that this will run the image transformation pipeline resulting in the entire final image being loaded into memory. Therefore this option should be used sparingly since most use cases do not require this option. It is primarily added to facilitate passing images to other libraries in the Elixir ecosystem.

## Image 0.3.0

This is the changelog for Image version 0.3.0 released on June 4th, 2022.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Add `Image.dominant_color/2` to return the dominant color of an image

* Add `Image.histogram/1` to return a histogram of an image

* Add `Image.get_pixel` to get the pixel value at a given `x` and `y` offset into an image.

## Image 0.2.0

This is the changelog for Image version 0.2.0 released on May 18th, 2022.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Adds `Image.Text` to support generating an image from a string. See `Image.Text.text/2`.

* Adds `Image.Shape` to support generating images from shapes. In this release there is a generalised support for polygons and stars.  See `Image.Shape.polygon/2` and `Image.Shape.star/2`.

* Improves `Image.compose/3` to support composing with image lists, relative image placement and more.

## Image 0.1.0

This is the changelog for Image version 0.1.0 released on May 4th, 2022.  For older changelogs please consult the release tag on [GitHub](https://github.com/elixir-image/image/tags)

### Enhancements

* Initial release
