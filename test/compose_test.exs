defmodule Image.ComposeTest do
  use ExUnit.Case, async: true

  alias Vix.Vips.Image, as: Vimage

  describe "compose/3 with a composition list" do
    setup do
      base = Image.new!(50, 50, color: :white)
      overlay = Image.new!(10, 10, color: :red)
      {:ok, %{base: base, overlay: overlay}}
    end

    test "composes a valid list of overlays", %{base: base, overlay: overlay} do
      assert {:ok, %Vix.Vips.Image{}} =
               Image.compose(base, [{overlay, x: 5, y: 5}, {overlay, x: 20, y: 20}])
    end

    test "returns an error for an invalid composition option", %{base: base, overlay: overlay} do
      # Regression: an invalid option halted the reduction with the unwrapped
      # error, raising CaseClauseError instead of returning {:error, _}.
      assert {:error, %Image.Error{}} = Image.compose(base, [{overlay, x: "10"}])
    end

    test "returns a single-wrapped error for an unknown blend mode", %{
      base: base,
      overlay: overlay
    } do
      # Regression: unknown blend modes were double-wrapped as
      # {:error, {:error, %Image.Error{}}}.
      assert {:error, %Image.Error{reason: :unknown_blend_mode, value: :bogus, message: message}} =
               Image.compose(base, [{overlay, blend_mode: :bogus}])

      assert message =~ "Unknown blend mode"
    end

    test "applies top-level options as defaults for each composition", %{
      base: base,
      overlay: overlay
    } do
      # Regression: options were silently ignored for composition lists.
      # An invalid top-level option must now surface as an error because
      # it applies to each composition.
      assert {:error, %Image.Error{}} =
               Image.compose(base, [overlay], blend_mode: :bogus)

      # And a valid top-level option is inherited by list entries.
      assert {:ok, %Vix.Vips.Image{}} =
               Image.compose(base, [overlay, overlay], blend_mode: :multiply, x: 1, y: 1)
    end
  end

  describe "Image.compose/3 with a single overlay" do
    setup do
      base = Image.new!(40, 40, color: :green)
      overlay = Image.new!(10, 10, color: :red)
      {:ok, %{base: base, overlay: overlay}}
    end

    test "composes at integer offsets", %{base: base, overlay: overlay} do
      assert {:ok, composed} = Image.compose(base, overlay, x: 15, y: 15)
      assert Image.get_pixel!(composed, 20, 20) == [255, 0, 0, 255]
      assert Image.get_pixel!(composed, 0, 0) == [0, 128, 0, 255]
    end

    test "composes with keyword positions", %{base: base, overlay: overlay} do
      assert {:ok, composed} = Image.compose(base, overlay, x: :left, y: :top)
      assert Image.get_pixel!(composed, 0, 0) == [255, 0, 0, 255]

      assert {:ok, composed} = Image.compose(base, overlay, x: :right, y: :bottom)
      assert Image.get_pixel!(composed, 39, 39) == [255, 0, 0, 255]
    end

    test "centers the overlay by default", %{base: base, overlay: overlay} do
      assert {:ok, composed} = Image.compose(base, overlay)
      assert Image.get_pixel!(composed, 20, 20) == [255, 0, 0, 255]
      assert Image.get_pixel!(composed, 5, 5) == [0, 128, 0, 255]
    end

    test "negative offsets are relative to the right and bottom", %{
      base: base,
      overlay: overlay
    } do
      # x = base_width - overlay_width + x, so the overlay is
      # placed at {20, 20} for a -10 offset.
      assert {:ok, composed} = Image.compose(base, overlay, x: -10, y: -10)
      assert Image.get_pixel!(composed, 25, 25) == [255, 0, 0, 255]
      assert Image.get_pixel!(composed, 35, 35) == [0, 128, 0, 255]
    end

    test "accepts a :blend_mode", %{base: base, overlay: overlay} do
      assert {:ok, %Vimage{}} = Image.compose(base, overlay, blend_mode: :multiply)
    end

    test "returns an error for an unknown blend mode", %{base: base, overlay: overlay} do
      assert {:error,
              %Image.Error{
                reason: :unknown_blend_mode,
                value: :bogus,
                message: "Unknown blend mode. Found :bogus"
              }} =
               Image.compose(base, overlay, blend_mode: :bogus)
    end

    test "compose!/3 returns an image", %{base: base, overlay: overlay} do
      assert %Vimage{} = Image.compose!(base, overlay, x: 1, y: 1)
    end

    test "compose!/3 raises for an unknown blend mode", %{base: base, overlay: overlay} do
      assert_raise Image.Error, fn ->
        Image.compose!(base, overlay, blend_mode: :bogus)
      end
    end
  end

  describe "compose/3 with an invalid offset" do
    test "returns :invalid_option" do
      image = Image.new!(20, 20, color: :red)

      assert {:error,
              %Image.Error{reason: :invalid_option, operation: :compose, value: {:x, :nope}}} =
               Image.compose(image, image, x: :nope)

      assert {:error, %Image.Error{reason: :invalid_option, value: {:y, "x"}}} =
               Image.compose(image, image, y: "x")
    end
  end

  describe "compose/3 with linear: true" do
    setup do
      base = Image.new!(20, 20, color: [0, 0, 255])
      overlay = Image.new!(20, 20, color: "#ff000080")
      {:ok, %{base: base, overlay: overlay}}
    end

    # The value a CDN that blends in linear light (imgix) returns for these
    # colors.
    test "blends light, not encoded values", %{base: base, overlay: overlay} do
      assert pixel(Image.compose!(base, overlay)) == [128, 0, 126, 255]
      assert pixel(Image.compose!(base, overlay, linear: false)) == [128, 0, 126, 255]
      assert pixel(Image.compose!(base, overlay, linear: true)) == [188, 0, 187, 255]

      assert pixel(Image.compose!(base, [{overlay, x: 0, y: 0}], linear: true)) == [
               188,
               0,
               187,
               255
             ]
    end

    test "blends each image of a list in linear light", %{base: base, overlay: overlay} do
      position = [x: 0, y: 0]

      one_by_one =
        base
        |> Image.to_colorspace!(:scrgb)
        |> Image.compose!(overlay, linear: true)
        |> Image.compose!(overlay, linear: true)
        |> Image.to_colorspace!(:srgb)

      together =
        Image.compose!(base, [{overlay, position}, {overlay, position}], linear: true)

      assert pixel(together) == pixel(one_by_one)
      assert pixel(together) == [225, 0, 136, 255]
    end

    test "gives the colorspace and format it gives without the option", %{base: base} do
      overlay = Image.new!(20, 20, color: "#80402080")

      for colorspace <- [:srgb, :rgb16, :bw, :grey16, :cmyk, :lab, :hsv] do
        converted = Image.to_colorspace!(base, colorspace)
        encoded = Image.compose!(converted, overlay)
        linear = Image.compose!(converted, overlay, linear: true)

        assert Image.colorspace(linear) == Image.colorspace(encoded)
        assert Image.band_format(linear) == Image.band_format(encoded)
        assert Image.shape(linear) == Image.shape(encoded)
      end
    end

    test "keeps 16-bit precision", %{base: base, overlay: overlay} do
      base = Image.to_colorspace!(base, :rgb16)
      assert pixel(Image.compose!(base, overlay, linear: true)) == [48_276, 0, 48_107, 65_535]
    end

    test "keeps greyscale when every image is", %{base: base} do
      grey = Image.to_colorspace!(base, :bw)
      composed = Image.compose!(grey, Image.add_alpha!(grey, 128), linear: true)

      assert Image.colorspace(composed) == :bw
      assert pixel(composed) == pixel(Image.add_alpha!(grey, :opaque))
    end

    test "keeps a linear base image linear, with its values above 1.0", %{base: base} do
      {:ok, bright} =
        base
        |> Image.to_colorspace!(:scrgb)
        |> Image.Math.multiply(4.0)

      clear = Image.new!(20, 20, color: [0, 0, 0, 0], bands: 4)
      composed = Image.compose!(bright, clear, linear: true)

      assert Image.colorspace(composed) == :scrgb
      assert pixel(composed) == [0.0, 0.0, 4.0, 1.0]
    end

    test "leaves the pixels under a transparent overlay as they are" do
      # Every 8-bit level, one to a column.
      {:ok, levels} = Vix.Vips.Operation.identity(bands: 3)
      {:ok, ramp} = Vix.Vips.Operation.copy(levels, interpretation: :VIPS_INTERPRETATION_sRGB)
      clear = Image.new!(1, 1, color: [0, 0, 0, 0], bands: 4)

      for opacity <- [255, 128, 5] do
        base = Image.add_alpha!(ramp, opacity)
        assert Image.to_list(Image.compose!(base, clear, linear: true)) == Image.to_list(base)
      end
    end

    test "applies blend modes and positions", %{base: base} do
      overlay = Image.new!(5, 5, color: :white)
      composed = Image.compose!(base, overlay, linear: true, x: :right, y: 0, blend_mode: :dest_out)

      assert Image.get_pixel!(composed, 17, 2) == [0, 0, 0, 0]
      assert Image.get_pixel!(composed, 2, 2) == [0, 0, 255, 255]
      assert Image.get_pixel!(composed, 17, 17) == [0, 0, 255, 255]
    end

    test "returns an error for a value that is not a boolean", %{base: base, overlay: overlay} do
      for value <- [nil, :yes, "true", 1], images <- [overlay, [overlay], []] do
        assert {:error,
                %Image.Error{
                  reason: :invalid_option,
                  operation: :compose,
                  value: {:linear, ^value}
                }} = Image.compose(base, images, linear: value)
      end
    end

    test "returns an error when given for one image of a list", %{base: base, overlay: overlay} do
      assert {:error, %Image.Error{reason: :invalid_option, value: {:linear, true}}} =
               Image.compose(base, [overlay, {overlay, linear: true}])
    end
  end

  defp pixel(image) do
    Image.get_pixel!(image, 10, 10)
  end
end
