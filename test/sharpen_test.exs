defmodule Image.SharpenTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Vix.Vips.Image, as: Vimage
  alias Vix.Vips.Operation

  describe "sharpen/2 and sharpen!/2" do
    test "sharpens an image" do
      image = Image.open!(image_path("Kip_small.jpg"), access: :random)

      assert {:ok, sharpened} = Image.sharpen(image)
      assert Image.shape(sharpened) == Image.shape(image)
    end

    test "sharpens with a sigma option" do
      image = Image.open!(image_path("Kip_small.jpg"), access: :random)

      assert {:ok, %Vimage{}} = Image.sharpen(image, sigma: 2.0)
    end

    test "returns an error for an invalid option" do
      image = Image.new!(10, 10, color: :white)

      assert {:error, %Image.Error{}} = Image.sharpen(image, sigma: :invalid)
    end

    test "sharpen!/2 returns an image" do
      image = Image.open!(image_path("Kip_small.jpg"), access: :random)

      assert %Vimage{} = Image.sharpen!(image)
    end

    test "sharpen!/2 raises for an invalid option" do
      image = Image.new!(10, 10, color: :white)

      assert_raise Image.Error, fn ->
        Image.sharpen!(image, sigma: :invalid)
      end
    end
  end

  describe "sharpen/2 of an image with an alpha band" do
    defp largest_difference(left, right) do
      {:ok, difference} = Operation.subtract(left, right)
      {:ok, size} = Operation.abs(difference)
      {:ok, {largest, _}} = Operation.max(size)
      largest
    end

    defp square_on_transparent(hidden) do
      40
      |> Image.new!(40, color: hidden ++ [0], bands: 4)
      |> Image.Draw.rect!(10, 10, 20, 20, color: [200, 50, 90, 255])
    end

    test "does not show the color that transparent pixels hide" do
      for options <- [[], [sigma: 2.0, flat_amount: 1.0, jagged_amount: 2.0]] do
        black = Image.sharpen!(square_on_transparent([0, 0, 0]), options)
        green = Image.sharpen!(square_on_transparent([0, 255, 0]), options)
        assert Image.to_list(black) == Image.to_list(green)
      end
    end

    test "leaves the alpha band as it is" do
      cat = Image.open!(image_path("cat.png"), access: :random)
      sharpened = Image.sharpen!(cat, sigma: 2.0)

      assert largest_difference(sharpened[3], cat[3]) == 0
      assert largest_difference(sharpened, cat) > 0
    end

    # The operations of 30 calls stop the VM when they are all pending.
    test "can be repeated" do
      image = Image.rounded!(Image.new!(64, 64, color: [200, 50, 90]))
      sharpened = Enum.reduce(1..30, image, fn _index, image -> Image.sharpen!(image) end)

      assert {:ok, _png} = Image.write(sharpened, :memory, suffix: ".png")
    end

    test "leaves an image that can be read only once to be used again" do
      thumbnail = Image.thumbnail!(image_path("cat.png"), 300)
      sharpened = Image.sharpen!(thumbnail)

      composed = Image.compose!(sharpened, thumbnail)

      assert {:ok, _png} = Image.write(composed, :memory, suffix: ".png")
    end

    test "leaves the pixels of an opaque image as without an alpha band" do
      photo = Image.open!(image_path("Kip_small.jpg"), access: :random)

      for colorspace <- [:srgb, :bw, :rgb16, :scrgb, :lab, :labs], sigma <- [1.0, 5.0] do
        image = Image.to_colorspace!(photo, colorspace)
        opaque = photo |> Image.add_alpha!(:opaque) |> Image.to_colorspace!(colorspace)
        sharpened = Image.sharpen!(opaque, sigma: sigma)
        {colors, _alpha} = Image.split_alpha(sharpened)

        assert largest_difference(colors, Image.sharpen!(image, sigma: sigma)) == 0
        assert Image.shape(sharpened) == Image.shape(opaque)
        assert Image.band_format(sharpened) == Image.band_format(opaque)
        assert Image.colorspace(sharpened) == colorspace
      end
    end
  end

  describe "sharpen/2 with something that is not an image" do
    test "returns :invalid_argument" do
      assert {:error, %Image.Error{reason: :invalid_argument}} = Image.sharpen(:not_an_image)
    end
  end
end
