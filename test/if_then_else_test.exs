defmodule Image.IfThenElseTest do
  use ExUnit.Case, async: true

  alias Vix.Vips.Image, as: Vimage

  # A green base with a red square composed at (15, 15) gives a
  # scene with a known chroma (green) background and a known
  # foreground color for chroma and replacement tests.
  defp scene do
    base = Image.new!(40, 40, color: :green)
    foreground = Image.new!(10, 10, color: :red)

    base
    |> Image.compose!(foreground, x: 15, y: 15)
    |> Image.flatten!()
  end

  describe "Image.if_then_else/4" do
    test "selects pixels from two images based on a mask" do
      {:ok, mask} = Image.chroma_mask(scene(), color: :green)
      red = Image.new!(40, 40, color: :red)
      blue = Image.new!(40, 40, color: :blue)

      assert {:ok, selected} = Image.if_then_else(mask, red, blue)
      assert Image.get_pixel!(selected, 0, 0) == [0, 0, 255]
      assert Image.get_pixel!(selected, 20, 20) == [255, 0, 0]
    end

    test "accepts colors for the if and else branches" do
      {:ok, mask} = Image.chroma_mask(scene(), color: :green)
      blue = Image.new!(40, 40, color: :blue)

      assert {:ok, selected} = Image.if_then_else(mask, :red, blue)
      assert Image.get_pixel!(selected, 20, 20) == [255, 0, 0]

      assert {:ok, selected} = Image.if_then_else(mask, Image.new!(40, 40, color: :red), :blue)
      assert Image.get_pixel!(selected, 0, 0) == [0, 0, 255]
    end

    test "the :blend option blends across the mask boundary" do
      {:ok, mask} = Image.chroma_mask(scene(), color: :green)
      {:ok, feathered_mask} = Image.feather(mask, sigma: 2)
      red = Image.new!(40, 40, color: :red)
      blue = Image.new!(40, 40, color: :blue)

      assert {:ok, blended} = Image.if_then_else(feathered_mask, red, blue, blend: true)

      # At the boundary of the feathered mask the result is a
      # mix of the two images.
      [r, _g, b] = Image.get_pixel!(blended, 19, 15)
      assert r > 0 and r < 255
      assert b > 0 and b < 255
    end

    test "returns an error for an unknown color" do
      {:ok, mask} = Image.chroma_mask(scene(), color: :green)
      assert {:error, _reason} = Image.if_then_else(mask, :bogus_color, :blue)
    end

    test "two colors with a one-band mask give an sRGB image in those colors" do
      {:ok, mask} = Image.chroma_mask(scene(), color: :green)
      assert Image.bands(mask) == 1

      assert {:ok, selected} = Image.if_then_else(mask, :green, :white)
      assert Image.shape(selected) == {40, 40, 3}
      assert Image.colorspace(selected) == :srgb
      assert Image.get_pixel!(selected, 20, 20) == [0, 128, 0]
      assert Image.get_pixel!(selected, 0, 0) == [255, 255, 255]
    end

    test "two colors keep an alpha band when either color has one" do
      {:ok, mask} = Image.chroma_mask(scene(), color: :green)

      assert {:ok, selected} = Image.if_then_else(mask, "#ff000080", 0)
      assert Image.bands(selected) == 4
      assert Image.get_pixel!(selected, 20, 20) == [255, 0, 0, 128]
      assert Image.get_pixel!(selected, 0, 0) == [0, 0, 0, 255]
    end

    test "two numbers with a one-band mask give a one-band image" do
      {:ok, mask} = Image.chroma_mask(scene(), color: :green)

      assert {:ok, selected} = Image.if_then_else(mask, 255, 0)
      assert Image.bands(selected) == 1
      assert Image.get_pixel!(selected, 20, 20) == [255]
      assert Image.get_pixel!(selected, 0, 0) == [0]
    end

    test "two colors with a three-band condition are encoded for the condition" do
      condition = Image.new!(4, 4, color: :white)

      assert {:ok, selected} = Image.if_then_else(condition, :green, :white)
      assert Image.get_pixel!(selected, 0, 0) == [0, 128, 0]
    end

    test "returns an error for an unknown else color with a mask" do
      {:ok, mask} = Image.chroma_mask(scene(), color: :green)
      assert {:error, %Image.Error{}} = Image.if_then_else(mask, :red, :bogus_color)
    end

    test "if_then_else!/4 returns an image" do
      {:ok, mask} = Image.chroma_mask(scene(), color: :green)
      assert %Vimage{} = Image.if_then_else!(mask, :red, :blue)
    end

    test "returns an image on success" do
      condition = Image.new!(4, 4, color: [255, 255, 255])
      assert %Vimage{} = Image.if_then_else!(condition, :red, :blue)
    end

    test "raises on an invalid color" do
      condition = Image.new!(4, 4, color: [255, 255, 255])

      assert_raise Image.Error, fn ->
        Image.if_then_else!(condition, :not_a_color_name, :blue)
      end
    end

    test "returns an error, not a raise, for a branch that is neither an image nor a color" do
      condition = Image.new!(4, 4, color: 255, bands: 1)
      image = Image.new!(4, 4, color: :blue)
      tuple = {:red, opacity: 0.5}

      assert {:error,
              %Image.Error{reason: :invalid_argument, operation: :if_then_else, value: ^tuple}} =
               Image.if_then_else(condition, tuple, image)

      assert {:error, %Image.Error{reason: :invalid_argument, value: ^tuple}} =
               Image.if_then_else(condition, image, tuple)

      assert {:error, %Image.Error{reason: :invalid_argument, value: ^tuple}} =
               Image.if_then_else(condition, :red, tuple)
    end

    test "returns an error for a condition that is not an image" do
      assert {:error, %Image.Error{reason: :invalid_argument, operation: :if_then_else, value: nil}} =
               Image.if_then_else(nil, :red, :blue)
    end
  end

  describe "Image.if_then_else/4 with a color and an image that is not 8-bit sRGB" do
    test "encodes the color for the image, in either branch" do
      condition = Image.new!(4, 4, color: 255, bands: 1)
      otherwise = Image.new!(4, 4, color: 0, bands: 1)
      image = Image.new!(4, 4, color: [10, 20, 30])

      for colorspace <- [:srgb, :rgb16, :scrgb, :lab, :hsv] do
        converted = Image.to_colorspace!(image, colorspace)

        for {:ok, result} <- [
              Image.if_then_else(condition, "#804020", converted),
              Image.if_then_else(otherwise, converted, "#804020")
            ] do
          assert Image.colorspace(result) == colorspace
          assert Image.band_format(result) == Image.band_format(converted)

          for {value, expected} <- Enum.zip(srgb_pixel(result), [128, 64, 32]) do
            assert_in_delta value, expected, 2
          end
        end
      end
    end

    test "writes a 16-bit file in the color" do
      condition = Image.new!(4, 4, color: 255, bands: 1)
      image = Image.to_colorspace!(Image.new!(4, 4, color: :blue), :rgb16)
      {:ok, result} = Image.if_then_else(condition, "#804020", image)
      {:ok, png} = Image.write(result, :memory, suffix: ".png")

      assert srgb_pixel(Image.open!(png)) == [128, 64, 32]
    end

    test "keeps 16 bits for two colors and a 16-bit condition" do
      condition = Image.to_colorspace!(Image.new!(4, 4, color: :white), :rgb16)
      {:ok, result} = Image.if_then_else(condition, "#804020", :black)

      assert Image.colorspace(result) == :rgb16
      assert Image.get_pixel!(result, 0, 0) == [128 * 257, 64 * 257, 32 * 257]
    end
  end

  defp srgb_pixel(image) do
    image
    |> Image.to_colorspace!(:srgb)
    |> Image.get_pixel!(0, 0)
  end
end
