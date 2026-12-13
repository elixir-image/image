defmodule Image.GainMap.Operations.Test do
  use ExUnit.Case, async: true
  import Image.TestSupport

  alias Vix.Vips.Operation

  @moduletag :gain_map

  # The generated fixture is 480x260 with its HDR marker at this area, in base
  # image pixels. Each test transforms the image, saves and reloads it, then
  # checks that the gain map is high where the transform moved the marker and
  # low where the marker used to be, which a stale gain map would not be.
  @marker {48, 40, 120, 80}

  setup_all do
    %{image: Image.open!(image_path("gain_map.jpg"))}
  end

  describe "flip/2" do
    test "horizontally", %{image: image} do
      {:ok, flipped} = Image.flip(image, :horizontal)
      saved = round_trip(flipped)

      assert_marker_moved(saved, {312, 40, 120, 80}, @marker)
    end

    test "vertically", %{image: image} do
      {:ok, flipped} = Image.flip(image, :vertical)
      saved = round_trip(flipped)

      assert_marker_moved(saved, {48, 140, 120, 80}, @marker)
    end
  end

  describe "crop/5 and the functions that delegate to it" do
    test "crop/5", %{image: image} do
      {:ok, cropped} = Image.crop(image, 30, 20, 300, 200)
      saved = round_trip(cropped)

      assert {300, 200, 3} = Image.shape(elem(saved, 0))
      assert_marker_moved(saved, {18, 20, 120, 80}, {170, 110, 120, 80})
    end

    test "center_crop/3", %{image: image} do
      {:ok, cropped} = Image.center_crop(image, 400, 200)
      saved = round_trip(cropped)

      assert {400, 200, 3} = Image.shape(elem(saved, 0))
      assert_marker_moved(saved, {8, 10, 120, 80}, {200, 100, 120, 80})
    end

    test "crop/2 with a rectangle", %{image: image} do
      {:ok, cropped} = Image.crop(image, [{30, 20}, {329, 20}, {329, 219}, {30, 219}])
      saved = round_trip(cropped)

      assert_marker_moved(saved, {18, 20, 120, 80}, {170, 110, 120, 80})
    end

    test "smart_crop/3 cuts the gain map where it cuts the image", %{image: image} do
      {:ok, {_area, point}} =
        Operation.smartcrop(image, 300, 200, interesting: :VIPS_INTERESTING_ATTENTION)

      left =
        (point[:"attention-x"] - 150)
        |> min(Image.width(image) - 300)
        |> max(0)

      top =
        (point[:"attention-y"] - 100)
        |> min(Image.height(image) - 200)
        |> max(0)

      {:ok, smart} = Image.smart_crop(image, 300, 200)
      {:ok, cropped} = Image.crop(image, left, top, 300, 200)
      {:ok, smart_map} = Image.GainMap.gain_map(smart)
      {:ok, cropped_map} = Image.GainMap.gain_map(cropped)

      assert Vix.Vips.Image.write_to_binary(smart_map) ==
               Vix.Vips.Image.write_to_binary(cropped_map)
    end

    test "an odd-dimension gain map covers the whole crop" do
      image = Image.open!(image_path("gain_map_odd_dimensions.jpg"))
      {:ok, cropped} = Image.crop(image, 1, 1, 127, 95)
      {:ok, gain_map} = Image.GainMap.gain_map(cropped)

      # The near edges round down and the far edges up, so the 127x95 crop
      # keeps the whole 65x49 gain map rather than losing an edge.
      assert {65, 49, 1} = Image.shape(gain_map)

      {:ok, jpeg} = Image.write(cropped, :memory, suffix: ".jpg")
      {:ok, reloaded} = Image.from_binary(jpeg)
      assert {:ok, %Image.GainMap{scale_factor: 2}} = Image.GainMap.info(reloaded)
    end
  end

  describe "resize/3" do
    test "by half", %{image: image} do
      {:ok, resized} = Image.resize(image, 0.5)
      saved = round_trip(resized)

      assert {240, 130, 3} = Image.shape(elem(saved, 0))
      assert_marker_moved(saved, {24, 20, 60, 40}, {150, 80, 60, 40})
    end

    test "by a scale that is not a simple fraction", %{image: image} do
      {:ok, resized} = Image.resize(image, 0.37)
      saved = round_trip(resized)

      assert_marker_moved(saved, {18, 15, 44, 30}, {110, 55, 44, 30})
    end

    test "with a different vertical scale", %{image: image} do
      {:ok, resized} = Image.resize(image, 0.5, vertical_scale: 0.25)
      saved = round_trip(resized)

      assert {240, 65, 3} = Image.shape(elem(saved, 0))
      assert_marker_moved(saved, {24, 10, 60, 20}, {150, 40, 60, 20})
    end
  end

  describe "rotate/3" do
    # Rotation is clockwise, so the top-left marker moves to the top-right for
    # 90 degrees, the bottom-right for 180 and the bottom-left for 270.
    test "by 90 degrees", %{image: image} do
      {:ok, rotated} = Image.rotate(image, 90)
      saved = round_trip(rotated)

      assert {260, 480, 3} = Image.shape(elem(saved, 0))
      assert_marker_moved(saved, {140, 48, 80, 120}, {40, 48, 80, 120})
    end

    test "by 180 degrees", %{image: image} do
      {:ok, rotated} = Image.rotate(image, 180)
      saved = round_trip(rotated)

      assert_marker_moved(saved, {312, 140, 120, 80}, @marker)
    end

    test "by 270 degrees", %{image: image} do
      {:ok, rotated} = Image.rotate(image, 270)
      saved = round_trip(rotated)

      assert {260, 480, 3} = Image.shape(elem(saved, 0))
      assert_marker_moved(saved, {40, 312, 80, 120}, {40, 48, 80, 120})
    end

    test "by other angles", %{image: image} do
      for angle <- [30, -45, 200] do
        assert_aligned(image, &Image.rotate(&1, angle))
      end
    end

    test "with output displacements", %{image: image} do
      assert_aligned(image, &Image.rotate(&1, 30, odx: 25, ody: 13))
    end

    test "an image with an alpha band", %{image: image} do
      assert_aligned(image, &Image.rotate(Image.add_alpha!(&1, 255), 30))
    end

    test "fills the exposed corners with the gain for no boost", %{image: image} do
      # With these parameters the encoded value for a gain of 1.0 is 255 / 3.
      image = with_parameters(image, [0.5, 0.5, 0.5], [4.0, 4.0, 4.0], [1.0, 1.0, 1.0])
      {:ok, rotated} = Image.rotate(image, 30)
      {:ok, gain_map} = Image.GainMap.gain_map(rotated)

      assert {:ok, [corner]} = Image.get_pixel(gain_map, 0, 0)
      assert_in_delta corner, 85, 1
    end
  end

  describe "the affine family" do
    test "affine/3", %{image: image} do
      assert_aligned(image, &Image.affine(&1, [1.3, 0.2, -0.1, 0.7]))
      assert_aligned(image, &Image.affine(&1, [0.8, 0, 0, 0.8], idx: 30, idy: -10, odx: 12, ody: 3))
    end

    test "affine/3 with an output area", %{image: image} do
      assert_aligned(image, &Image.affine(&1, [1, 0, 0, 1], output_area: [33, 17, 300, 200]))
    end

    test "translate/4", %{image: image} do
      assert_aligned(image, &Image.translate(&1, 37, 21))
    end

    test "shear/4", %{image: image} do
      assert_aligned(image, &Image.shear(&1, 0.3, 0.2))
    end

    test "an RGB gain map with unequal axis scales" do
      image = Image.open!(image_path("gain_map_pixel_10_pro.jpg"))
      {:ok, rotated} = Image.rotate(image, 17)
      {:ok, gain_map} = Image.GainMap.gain_map(rotated)

      assert {2637, 2866, 3} = Image.shape(rotated)
      assert {1320, 1433, 3} = Image.shape(gain_map)
    end
  end

  describe "autorotate/1" do
    test "EXIF orientation 6 rotates the gain map 90 degrees", %{image: image} do
      {:ok, {rotated, %{angle: 90}}} = Image.autorotate(with_orientation(image, 6))
      saved = round_trip(rotated)

      assert {260, 480, 3} = Image.shape(elem(saved, 0))
      assert_marker_moved(saved, {140, 48, 80, 120}, {40, 48, 80, 120})
    end

    test "EXIF orientation 2 mirrors the gain map", %{image: image} do
      {:ok, {mirrored, %{flip: true}}} = Image.autorotate(with_orientation(image, 2))
      saved = round_trip(mirrored)

      assert_marker_moved(saved, {312, 40, 120, 80}, @marker)
    end

    test "an image without an orientation keeps its gain map", %{image: image} do
      {:ok, {unrotated, _flags}} = Image.autorotate(image)
      saved = round_trip(unrotated)

      assert_marker_moved(saved, @marker, {312, 40, 120, 80})
    end
  end

  describe "embed/4" do
    # The marker moves by the embed offset, and the new border has the gain
    # map value for no boost, which is 0 for this fixture's 1.0 minimum boost.
    # The comparison area is inside the embedded image but away from the
    # marker, since the marker's old position overlaps its new one here.
    test "with the default fill", %{image: image} do
      {:ok, embedded} = Image.embed(image, 600, 400, x: 60, y: 70)
      saved = round_trip(embedded)

      assert {600, 400, 3} = Image.shape(elem(saved, 0))
      assert_marker_moved(saved, {108, 110, 120, 80}, {300, 250, 120, 80})
      assert gain_mean(saved, {0, 0, 50, 60}) < 5
    end

    test "with a background colour", %{image: image} do
      {:ok, embedded} = Image.embed(image, 600, 400, x: 60, y: 70, background: :red)
      saved = round_trip(embedded)

      assert_marker_moved(saved, {108, 110, 120, 80}, {300, 250, 120, 80})
      assert gain_mean(saved, {0, 0, 50, 60}) < 5
    end

    test "with a content extend mode", %{image: image} do
      {:ok, embedded} = Image.embed(image, 600, 400, x: 60, y: 70, extend_mode: :copy)
      saved = round_trip(embedded)

      assert_marker_moved(saved, {108, 110, 120, 80}, {300, 250, 120, 80})
    end
  end

  # libvips' own thumbnail carries the gain map, so these confirm that
  # `Image.thumbnail/3` keeps that behaviour in each of its forms.
  describe "thumbnail/3" do
    test "from a path" do
      {:ok, thumbnail} = Image.thumbnail(image_path("gain_map.jpg"), 240)
      saved = round_trip(thumbnail)

      assert {240, 130, 3} = Image.shape(elem(saved, 0))
      assert_marker_moved(saved, {24, 20, 60, 40}, {150, 80, 60, 40})
    end

    test "from an image", %{image: image} do
      {:ok, thumbnail} = Image.thumbnail(image, 240)
      saved = round_trip(thumbnail)

      assert_marker_moved(saved, {24, 20, 60, 40}, {150, 80, 60, 40})
    end

    test "with a crop", %{image: image} do
      {:ok, thumbnail} = Image.thumbnail(image, "200x200", crop: :center)
      {thumbnail, _gain_map} = round_trip(thumbnail)

      assert {200, 200, 3} = Image.shape(thumbnail)
    end
  end

  describe "trim/2" do
    test "crops the gain map with the image", %{image: image} do
      {:ok, embedded} = Image.embed(image, 600, 400, x: 60, y: 70, background: :black)
      {:ok, {left, top, _width, _height}} = Image.find_trim(embedded)
      {:ok, trimmed} = Image.trim(embedded)
      saved = round_trip(trimmed)

      assert_marker_moved(saved, {108 - left, 110 - top, 120, 80}, {300, 150, 120, 80})
    end
  end

  # Operations that cannot yet transform the gain map remove it, so the result
  # saves as valid SDR rather than with a stale gain map.
  describe "operations that remove the gain map" do
    test "the coordinate remapping family", %{image: image} do
      corners = [{0, 0}, {479, 0}, {479, 259}, {0, 259}]
      {:ok, index} = Operation.xyz(480, 260)

      assert_gain_map_removed(Image.ripple(image))
      assert_gain_map_removed(Image.to_polar_coordinates(image))
      assert_gain_map_removed(Image.to_rectangular_coordinates(image))
      assert_gain_map_removed(Image.warp_perspective(image, corners, corners))
      {:ok, _destination, straightened} = Image.straighten_perspective(image, corners)
      assert_gain_map_removed({:ok, straightened})
      assert_gain_map_removed(Image.map(image, index))
    end

    test "compose/3 with one overlay and with a list", %{image: image} do
      overlay = Image.new!(40, 40, color: :white)

      assert_gain_map_removed(Image.compose(image, overlay))
      assert_gain_map_removed(Image.compose(image, [overlay, overlay]))
    end

    test "join/2", %{image: image} do
      assert_gain_map_removed(Image.join([image, image]))
    end
  end

  describe "colorspace conversion" do
    test "to the image's own colorspace keeps the gain map", %{image: image} do
      {:ok, untagged} = Image.ICCProfile.remove(image)
      {:ok, converted} = Image.to_colorspace(untagged, :srgb)
      assert_marker_moved(round_trip(converted), @marker, {312, 140, 120, 80})
    end

    test "to sRGB by the image's own ICC profile removes the gain map", %{image: image} do
      assert Image.ICCProfile.required?(image)
      assert_gain_map_removed(Image.to_colorspace(image, :srgb))
    end

    test "to another colorspace removes the gain map", %{image: image} do
      assert_gain_map_removed(Image.to_colorspace(image, :bw))
      assert_gain_map_removed(Image.to_colorspace(image, :lab))
    end

    test "with an ICC profile removes the gain map", %{image: image} do
      assert_gain_map_removed(Image.to_colorspace(image, :p3, []))
    end

    test "with_colorspace/3 round trips keep the gain map", %{image: image} do
      {:ok, adjusted} = Image.with_colorspace(image, :lab, fn lab -> {:ok, lab} end)
      assert_marker_moved(round_trip(adjusted), @marker, {312, 140, 120, 80})
    end
  end

  describe "blur/2, reduce_noise/2, dilate/2 and erode/2" do
    test "filter the gain map at its own scale", %{image: image} do
      {:ok, gain_map} = Image.GainMap.gain_map(image)
      {:ok, blurred} = Image.blur(image, sigma: 8.0)
      {:ok, blurred_map} = Image.GainMap.gain_map(blurred)

      assert Image.to_list(blurred_map) ==
               Image.to_list(elem(Operation.gaussblur(gain_map, 4.0, "min-ampl": 0.2), 1))

      # Each uses a window of 9 pixels, which is 5 pixels of the gain map.
      for {filtered, index} <- [
            {Image.erode!(image, 3), 0},
            {Image.reduce_noise!(image, 9), 12},
            {Image.dilate!(image, 3), 24}
          ] do
        {:ok, filtered_map} = Image.GainMap.gain_map(filtered)
        {:ok, ranked} = Operation.rank(gain_map, 5, 5, index)
        assert Image.to_list(filtered_map) == Image.to_list(ranked)
      end
    end

    test "leave no outline in the gain map of a saved file" do
      image = Image.open!(image_path("gain_map.jpg"))
      before = detail(round_trip(image))

      for {changed, left} <- [
            {Image.blur!(image, sigma: 40.0), 0.1},
            {Image.blur!(image, sigma: 40.0, precision: :float), 0.1},
            {Image.reduce_noise!(image, 61), 0.5}
          ] do
        assert detail(round_trip(changed)) < before * left
      end
    end

    test "work for a window larger than the gain map", %{image: image} do
      small = Image.crop!(image, 0, 0, 12, 12)

      for changed <- [Image.reduce_noise!(small, 11), Image.dilate!(small, 3)] do
        assert {:ok, %Vix.Vips.Image{} = gain_map} = Image.GainMap.gain_map(changed)
        assert Image.shape(gain_map) == {6, 6, 1}
        assert {:ok, _binary} = Image.write(changed, :memory, suffix: ".jpg")
      end
    end
  end

  describe "flatten/2 and writing a transparent image as a JPEG" do
    test "give what was transparent no boost, and keep the rest", %{image: image} do
      {left, top, width, height} = @marker
      mask = Image.new!(Image.width(image), Image.height(image), bands: 1, color: 255)
      hole = div(width, 2)
      {:ok, mask} = Image.Draw.rect(mask, left, top, hole, height, color: 0)
      {:ok, transparent} = Image.add_alpha(image, mask)
      {:ok, flattened} = Image.flatten(transparent, background: :white)
      # `Image.to_colorspace/2` would remove the gain map.
      {:ok, deep} = Operation.colourspace(transparent, :VIPS_INTERPRETATION_RGB16)
      {:ok, source_map} = Image.GainMap.gain_map(image)
      marker = gain_mean({image, source_map}, @marker)

      for result <- [flattened, transparent, Image.flatten!(deep)] do
        {_reloaded, gain_map} = round_trip(result)

        hidden = gain_mean({result, gain_map}, {left + 4, top + 4, hole - 8, height - 8})
        shown = gain_mean({result, gain_map}, {left + hole + 4, top + 4, hole - 8, height - 8})
        assert hidden < 4
        assert_in_delta shown, marker, 4
      end
    end

    test "leave the gain map of an opaque image as it is", %{image: image} do
      {:ok, gain_map} = Image.GainMap.gain_map(image)
      {:ok, flattened} = Image.flatten(Image.add_alpha!(image, :opaque))
      {:ok, kept} = Image.GainMap.gain_map(flattened)

      assert Image.to_list(kept) == Image.to_list(gain_map)
    end
  end

  describe "operations that cover part of an image" do
    test "remove the gain map", %{image: image} do
      {width, height, _bands} = Image.shape(image)
      box = Image.new!(20, 20, color: :black)

      for result <- [
            Image.Draw.rect(image, 0, 0, width, height, color: :black),
            Image.Draw.rect(image, 0, 0, 20, 20, color: :black, fill: false, stroke_width: 3),
            Image.Draw.circle(image, 50, 50, 20, color: :black),
            Image.Draw.circle(image, 50, 50, 20, color: :black, fill: false, stroke_width: 5),
            Image.Draw.line(image, 0, 0, 50, 50, color: :black),
            Image.Draw.point(image, 5, 5, color: :black),
            Image.Draw.image(image, box, 0, 0),
            Image.Draw.mask(image, Image.new!(20, 20, bands: 1, color: 255), 0, 0),
            Image.Draw.smudge(image, 0, 0, 50, 50),
            Image.mutate(image, &Image.Draw.rect!(&1, 0, 0, 20, 20, color: :black))
          ] do
        assert_gain_map_removed(result)
      end

      {:ok, {flooded, _box}} = Image.Draw.flood(image, 5, 5, color: :black)
      assert_gain_map_removed({:ok, flooded})
    end
  end

  describe "if_then_else/4 and replace_color/2" do
    # The mask chooses the if image in this rectangle, which holds a part of
    # the gain map that is bright and a part that is not.
    @chosen {40, 30, 200, 100}

    setup %{image: image} do
      {width, height, _bands} = Image.shape(image)
      black = Image.new!(width, height, bands: 1, color: 0)
      {left, top, chosen_width, chosen_height} = @chosen
      mask = Image.Draw.rect!(black, left, top, chosen_width, chosen_height, color: 255)
      {:ok, mask: mask, original: gain_map!(image)}
    end

    test "give a color no boost, and keep the gain map elsewhere", context do
      %{image: image, mask: mask, original: original} = context
      covered = Image.if_then_else!(mask, :black, image)
      uncovered = Image.if_then_else!(mask, image, :black)

      {_image, saved} = round_trip(covered)
      assert largest(inside(gain_map!(covered))) == 0
      assert largest(inside(saved)) == 0

      assert gain_map!(covered) |> below() |> Image.to_list() ==
               original |> below() |> Image.to_list()

      assert uncovered |> gain_map!() |> inside() |> Image.to_list() ==
               original |> inside() |> Image.to_list()

      assert uncovered |> gain_map!() |> below() |> largest() == 0
      assert largest(inside(original)) > 50
    end

    test "take the gain map of each image where it is chosen", context do
      %{image: image, mask: mask} = context
      blurred = Image.blur!(image, sigma: 30.0)
      hidden = gain_map!(Image.if_then_else!(mask, blurred, image))

      assert hidden |> inside() |> Image.to_list() ==
               blurred |> gain_map!() |> inside() |> Image.to_list()

      assert hidden |> below() |> Image.to_list() ==
               context.original |> below() |> Image.to_list()
    end

    test "take every condition that is not 0 as true, unless they blend", context do
      %{image: image, mask: mask, original: original} = context
      faint = Image.Math.divide!(mask, 255.0)
      {:ok, half} = Operation.linear(mask, [0.5], [0.0])

      assert largest(inside(gain_map!(Image.if_then_else!(faint, :black, image)))) == 0

      # libvips casts this one to 0, so it chooses the image.
      {:ok, too_faint} = Operation.linear(faint, [0.5], [0.0])
      kept = gain_map!(Image.if_then_else!(too_faint, :black, image))
      assert Image.to_list(kept) == Image.to_list(original)

      blended = gain_map!(Image.if_then_else!(half, :black, image, blend: true))
      assert_in_delta largest(inside(blended)), largest(inside(original)) / 2, 1
    end

    test "use the gain for no boost that the gain map has", %{image: image, mask: mask} do
      image = with_parameters(image, [0.5, 0.5, 0.5], [2.0, 2.0, 2.0], [1.0, 1.0, 1.0])
      covered = gain_map!(Image.if_then_else!(mask, :black, image))

      assert_in_delta Image.get_pixel!(covered, 70, 40) |> hd(), 127, 1
    end

    test "remove a gain map that the mask cannot choose", %{image: image, mask: mask} do
      other = with_parameters(image, [1.0, 1.0, 1.0], [8.0, 8.0, 8.0], [1.0, 1.0, 1.0])
      small = Image.crop!(image, 0, 0, 200, 100)
      {:ok, bands} = Operation.bandjoin([mask, mask, mask])
      once = once!()
      {:ok, from_once} = Image.Math.greater_than(once[0], 128)

      assert_gain_map_removed(Image.if_then_else(mask, other, image))
      assert_gain_map_removed(Image.if_then_else(mask, small, image))
      assert_gain_map_removed(Image.if_then_else(bands, :black, image))
      assert_gain_map_removed(Image.if_then_else(from_once, :black, once))
      assert_gain_map_removed(Image.if_then_else(mask, :black, Image.new!(480, 260)))
    end

    test "leave an image that can be read only once readable" do
      once = once!()
      {width, height, _bands} = Image.shape(once)
      mask = Image.new!(width, height, bands: 1, color: 255)
      {:ok, covered} = Image.if_then_else(mask, :black, once)

      {_image, gain_map} = round_trip(covered)
      assert largest(gain_map) <= 1
    end

    test "replace_color/2 gives the new color no boost", %{image: image, original: original} do
      marker = Image.get_pixel!(image, 60, 60)
      {:ok, replaced} = Image.replace_color(image, color: marker, replace_with: :black)
      {:ok, nothing} = Image.replace_color(image, color: [1, 255, 1], replace_with: :black)

      assert Image.get_pixel!(replaced, 60, 60) == [0, 0, 0]
      assert Image.get_pixel!(gain_map!(replaced), 30, 30) == [0]
      assert Image.to_list(gain_map!(nothing)) == Image.to_list(original)
    end
  end

  describe "sharpen/2 and unsharp_mask/2" do
    test "keep the gain map unchanged, as they hide nothing", %{image: image} do
      {:ok, gain_map} = Image.GainMap.gain_map(image)

      for changed <- [
            Image.sharpen!(image),
            Image.unsharp_mask!(image, amount: 2, threshold: 0.01)
          ] do
        assert {:ok, kept} = Image.GainMap.gain_map(changed)
        assert Image.to_list(kept) == Image.to_list(gain_map)
      end
    end
  end

  describe "feather/2" do
    # The single-band path crops and re-embeds the image; the gain map must
    # come through whole, not cropped.
    test "keeps the full gain map of a single-band image", %{image: image} do
      {:ok, single_band} = Operation.extract_band(image, 0)
      {:ok, feathered} = Image.feather(single_band)
      {:ok, gain_map} = Image.GainMap.gain_map(feathered)

      assert {480, 260, 1} = Image.shape(feathered)
      assert {240, 130, 1} = Image.shape(gain_map)
    end
  end

  # How much the gain map differs from itself blurred, which is its outlines.
  # A thumbnail of a path, which libvips reads once from the file.
  defp once! do
    {:ok, image} = Image.thumbnail(image_path("gain_map.jpg"), 240)
    assert Vix.Vips.Image.header_value(image, "vips-sequential") == {:ok, 1}
    image
  end

  defp gain_map!(image) do
    {:ok, %Vix.Vips.Image{} = gain_map} = Image.GainMap.gain_map(image)
    gain_map
  end

  # The part of a gain map inside the chosen rectangle, and a part below it,
  # both clear of the JPEG blocks that its edges cross.
  defp inside(gain_map) do
    Image.crop!(gain_map, 24, 24, 88, 32)
  end

  defp below(gain_map) do
    Image.crop!(gain_map, 0, 68, 240, 60)
  end

  defp largest(image) do
    {:ok, {largest, _position}} = Operation.max(image)
    largest
  end

  defp detail({_image, gain_map}) do
    {:ok, gain_map} = Operation.cast(gain_map, :VIPS_FORMAT_FLOAT)
    {:ok, blurred} = Operation.gaussblur(gain_map, 3.0)
    {:ok, difference} = Operation.subtract(gain_map, blurred)
    {:ok, size} = Operation.abs(difference)
    {:ok, mean} = Operation.avg(size)
    mean
  end

  defp assert_gain_map_removed(result) do
    assert {:ok, output} = result
    refute Image.GainMap.gain_map?(output)
  end

  defp with_orientation(image, orientation) do
    {:ok, image} =
      Vix.Vips.Image.mutate(
        image,
        &Vix.Vips.MutableImage.set(&1, "orientation", :gint, orientation)
      )

    image
  end

  # Saves `image` as a JPEG and reloads it, returning the reloaded image and
  # its gain map, so each test checks what a caller would actually write.
  defp round_trip(image) do
    {:ok, jpeg} = Image.write(image, :memory, suffix: ".jpg")
    {:ok, reloaded} = Image.from_binary(jpeg)
    {:ok, gain_map} = Image.GainMap.gain_map(reloaded)

    # The gain map must stay at about half the base resolution.
    assert_in_delta Image.width(gain_map), Image.width(reloaded) / 2, 1
    assert_in_delta Image.height(gain_map), Image.height(reloaded) / 2, 1

    {reloaded, gain_map}
  end

  # Applies `transform` to the fixture and to a mask with the marker drawn on
  # it, then checks that the saved gain map's bright region is centred where
  # the transform put the mask's, to within a gain map pixel. The mask is the
  # oracle for where the transform moves the marker, independent of the gain
  # map code.
  defp assert_aligned(image, transform) do
    {:ok, transformed} = transform.(image)
    {:ok, transformed_mask} = transform.(marker_mask())
    {reloaded, gain_map} = round_trip(transformed)

    {mask_x, mask_y} = centroid(transformed_mask)
    {gain_x, gain_y} = centroid(gain_map)
    x_scale = Image.width(reloaded) / Image.width(gain_map)
    y_scale = Image.height(reloaded) / Image.height(gain_map)

    # JPEG has no alpha band, so only the dimensions are compared.
    assert {Image.width(reloaded), Image.height(reloaded)} ==
             {Image.width(transformed), Image.height(transformed)}

    assert_in_delta gain_x * x_scale, mask_x, 2
    assert_in_delta gain_y * y_scale, mask_y, 2
  end

  defp marker_mask do
    {left, top, width, height} = @marker
    {:ok, marker} = Operation.black(width, height)
    {:ok, marker} = Operation.linear(marker, [1.0], [255.0])
    {:ok, mask} = Operation.black(480, 260)
    {:ok, mask} = Operation.insert(mask, marker, left, top)
    {:ok, mask} = Operation.cast(mask, :VIPS_FORMAT_UCHAR)
    mask
  end

  # The centroid, in pixels, of the first band's pixels above half its maximum.
  defp centroid(image) do
    {:ok, band} = Operation.extract_band(image, 0)
    {:ok, {maximum, _position}} = Operation.max(band)
    {:ok, bright} = Operation.relational_const(band, :VIPS_OPERATION_RELATIONAL_MORE, [maximum / 2])
    {:ok, weight} = Operation.linear(bright, [1 / 255], [0.0])
    {:ok, coordinates} = Operation.xyz(Image.width(band), Image.height(band))
    {:ok, total} = Operation.avg(weight)

    for index <- [0, 1] do
      {:ok, coordinate} = Operation.extract_band(coordinates, index)
      {:ok, weighted} = Operation.multiply(coordinate, weight)
      {:ok, mean} = Operation.avg(weighted)
      mean / total + 0.5
    end
    |> List.to_tuple()
  end

  defp with_parameters(image, min_boost, max_boost, gamma) do
    {:ok, image} =
      Vix.Vips.Image.mutate(image, fn mutable ->
        :ok =
          Vix.Vips.MutableImage.set(
            mutable,
            "gainmap-min-content-boost",
            :VipsArrayDouble,
            min_boost
          )

        :ok =
          Vix.Vips.MutableImage.set(
            mutable,
            "gainmap-max-content-boost",
            :VipsArrayDouble,
            max_boost
          )

        Vix.Vips.MutableImage.set(mutable, "gainmap-gamma", :VipsArrayDouble, gamma)
      end)

    image
  end

  defp assert_marker_moved(saved, marker, old_marker) do
    assert gain_mean(saved, marker) > 3 * gain_mean(saved, old_marker)
  end

  # The mean gain map value over an area given in base image pixels, inset by
  # one gain map pixel on each side so that blended edges are not sampled.
  defp gain_mean({image, gain_map}, {left, top, width, height}) do
    x_scale = Image.width(gain_map) / Image.width(image)
    y_scale = Image.height(gain_map) / Image.height(image)

    {:ok, region} =
      Operation.extract_area(
        gain_map,
        ceil(left * x_scale) + 1,
        ceil(top * y_scale) + 1,
        floor(width * x_scale) - 2,
        floor(height * y_scale) - 2
      )

    {:ok, mean} = Operation.avg(region)
    mean
  end
end
