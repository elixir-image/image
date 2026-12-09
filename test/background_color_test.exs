defmodule Image.BackgroundColorTest do
  use ExUnit.Case, async: true

  alias Image.BackgroundColor

  doctest Image.BackgroundColor

  defp solid(color), do: Image.new!(4, 4, color: color)

  defp solid_in(color, colorspace),
    do: Image.to_colorspace!(solid(color), colorspace)

  describe "resolve/2 with :average" do
    test "resolves to the image's average color" do
      image = solid([10, 20, 30])
      assert BackgroundColor.resolve(image, :average) == {:ok, [10, 20, 30]}
    end

    test "matches a non-alpha image's band count" do
      image = solid([10, 20, 30])
      assert {:ok, pixel} = BackgroundColor.resolve(image, :average)
      assert length(pixel) == Image.bands(image)
    end

    test "appends an opaque alpha band for an image with alpha" do
      image = solid([10, 20, 30, 255])
      assert {:ok, pixel} = BackgroundColor.resolve(image, :average)

      # The average is computed on the flattened image, so the alpha band is
      # re-appended as fully opaque to match the image's band layout exactly.
      assert pixel == [10, 20, 30, 255]
      assert length(pixel) == Image.bands(image)
      assert List.last(pixel) == 255
    end
  end

  describe "resolve/2 with :average in a non-sRGB interpretation" do
    test "preserves LAB color bands verbatim (no sRGB re-interpretation)" do
      image = solid_in([120, 80, 40], :lab)
      raw = Image.average!(image)

      assert BackgroundColor.resolve(image, :average) == {:ok, raw}
    end

    test "LAB with alpha keeps the raw average and appends a 0..255 opaque alpha" do
      # Float LAB color bands do not imply a float alpha: libvips stores the
      # alpha band of a LAB image in the 0..255 range (see
      # `vips_interpretation_max_alpha/1`), so opaque is 255, not 1.0.
      image = solid_in([120, 80, 40, 255], :lab)
      raw = Image.average!(image)

      assert {:ok, pixel} = BackgroundColor.resolve(image, :average)
      assert pixel == raw ++ [255]
      assert length(pixel) == Image.bands(image)
    end

    test "CMYK with alpha keeps the raw average and appends a uchar opaque alpha" do
      image = solid_in([120, 80, 40, 255], :cmyk)
      raw = Image.average!(image)

      assert {:ok, pixel} = BackgroundColor.resolve(image, :average)
      assert pixel == raw ++ [255]
      assert length(pixel) == Image.bands(image)
    end

    test "16-bit RGB with alpha appends a ushort opaque alpha" do
      image = solid_in([120, 80, 40, 255], :rgb16)
      raw = Image.average!(image)

      assert {:ok, pixel} = BackgroundColor.resolve(image, :average)
      assert pixel == raw ++ [65_535]
      assert length(pixel) == Image.bands(image)
    end

    test "signed-short LAB (labs) with alpha uses libvips' 0..255 opaque alpha" do
      # `:labs` bands are signed shorts ({:s, 16}), but libvips'
      # `vips_interpretation_max_alpha/1` returns 255 for LABS (65_535 is
      # reserved for RGB16/GREY16). The opaque alpha therefore follows the
      # interpretation (255), matching what `Image.Pixel.to_pixel/3` does.
      image = solid_in([120, 80, 40, 255], :labs)
      raw = Image.average!(image)

      assert {:ok, pixel} = BackgroundColor.resolve(image, :average)
      assert pixel == raw ++ [255]
      assert length(pixel) == Image.bands(image)
    end

    # libvips counts a band as alpha only in a color interpretation, and
    # Image.Pixel supports them all, so the opaque alpha is always known.
    test "resolving :average for an alpha image in Yxy appends an opaque alpha" do
      alpha_image = Image.new!(2, 2, color: [10, 20, 30, 255])

      {:ok, yxy_alpha} =
        Vix.Vips.Operation.copy(alpha_image, interpretation: :VIPS_INTERPRETATION_YXY)

      assert {:ok, [10, 20, 30, 255]} = Image.BackgroundColor.resolve(yxy_alpha, :average)
    end
  end

  describe "resolve/2 with a color spec" do
    test "resolves a named color into the image's band layout" do
      image = solid([0, 0, 0])
      assert BackgroundColor.resolve(image, :red) == {:ok, [255, 0, 0]}
    end

    test "appends an opaque alpha band when the image has alpha" do
      image = solid([0, 0, 0, 255])
      assert {:ok, pixel} = BackgroundColor.resolve(image, :red)

      assert pixel == [255, 0, 0, 255]
      assert length(pixel) == Image.bands(image)
    end

    test "forwards other spec forms (hex string) to Image.Pixel" do
      image = solid([0, 0, 0])
      assert BackgroundColor.resolve(image, "#00ff00") == {:ok, [0, 255, 0]}
    end
  end

  describe "resolve/2 with a {color, opacity: o} spec" do
    test "applies the opacity to the color on an image with alpha" do
      image = solid([0, 0, 0, 255])
      assert BackgroundColor.resolve(image, {:red, opacity: 0.5}) == {:ok, [255, 0, 0, 128]}
    end

    test "resolves :average first, then applies the opacity, on an image with alpha" do
      image = solid([10, 20, 30, 255])
      assert BackgroundColor.resolve(image, {:average, opacity: 0.5}) == {:ok, [10, 20, 30, 128]}
    end

    test "supports fully-transparent via the :transparent atom" do
      image = solid([0, 0, 0, 255])
      assert BackgroundColor.resolve(image, {:black, opacity: :transparent}) == {:ok, [0, 0, 0, 0]}
    end

    test "strips the opacity on an image without an alpha band (color)" do
      image = solid([0, 0, 0])
      assert BackgroundColor.resolve(image, {:red, opacity: 0.5}) == {:ok, [255, 0, 0]}
    end

    test "strips the opacity on an image without an alpha band (:average)" do
      image = solid([10, 20, 30])
      assert BackgroundColor.resolve(image, {:average, opacity: 0.5}) == {:ok, [10, 20, 30]}
    end

    test "wraps an invalid color in an Image.Error" do
      image = solid([0, 0, 0, 255])

      assert {:error, %Image.Error{} = error} =
               BackgroundColor.resolve(image, {:definitely_not_a_color, opacity: 0.5})

      assert error.message =~ "Invalid background color :definitely_not_a_color"
    end

    test "reports an invalid opacity as an opacity error, not a color error" do
      image = solid([0, 0, 0, 255])

      assert {:error, %Image.Error{reason: :invalid_opacity, value: 5.0}} =
               BackgroundColor.resolve(image, {:red, opacity: 5.0})
    end

    test "validates the opacity even on an image without an alpha band" do
      # The alpha would be dropped, but an invalid value still errors so that
      # validity does not depend on the image's band layout.
      image = solid([0, 0, 0])

      assert {:error, %Image.Error{reason: :invalid_opacity, value: 5.0}} =
               BackgroundColor.resolve(image, {:red, opacity: 5.0})
    end

    test "a misspelled or missing :opacity key is an error, not a raise" do
      image = solid([0, 0, 0, 255])

      assert {:error, %Image.Error{} = error} =
               BackgroundColor.resolve(image, {:red, transparency: 0.5})

      assert error.message =~ "expected {color, opacity: opacity}"
      assert {:error, %Image.Error{}} = BackgroundColor.resolve(image, {:red, []})
    end

    test "extra keys alongside :opacity are rejected" do
      image = solid([0, 0, 0, 255])

      assert {:error, %Image.Error{}} =
               BackgroundColor.resolve(image, {:red, [opacity: 0.5, bogus: 1]})
    end
  end

  describe "resolve/2 error handling" do
    test "wraps an invalid color in an Image.Error" do
      image = solid([0, 0, 0])

      assert {:error, %Image.Error{} = error} =
               BackgroundColor.resolve(image, :definitely_not_a_color)

      assert error.message =~ "Invalid background color :definitely_not_a_color"
    end

    test "reports an invalid color with a structured reason" do
      image = solid([0, 0, 0])

      assert {:error, %Image.Error{reason: :invalid_color, value: "not-a-hex"}} =
               BackgroundColor.resolve(image, "not-a-hex")
    end

    test "resolving an invalid color errors" do
      image = Image.new!(2, 2, color: :black)

      assert {:error, %Image.Error{message: message}} =
               Image.BackgroundColor.resolve(image, "no-such-color")

      assert message =~ "Invalid background color"
    end
  end
end
