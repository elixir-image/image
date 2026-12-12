defmodule Image.FeatherTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Vix.Vips.Image, as: Vimage

  describe "Image.feather/2" do
    test "feathers the alpha band of an image" do
      image = Image.open!(image_path("penguin_with_alpha.png"))

      assert {:ok, feathered} = Image.feather(image, sigma: 2)
      assert Image.bands(feathered) == 4
    end

    test "feathers a single band mask" do
      mask = Image.new!(50, 50, color: 255, bands: 1)

      assert {:ok, feathered} = Image.feather(mask, sigma: 2)
      assert Image.bands(feathered) == 1

      # The border is embedded and blurred so it is no longer
      # fully opaque.
      assert [edge] = Image.get_pixel!(feathered, 0, 0)
      assert edge < 255
    end

    test "returns an error when a mask is too small to feather" do
      mask = Image.new!(10, 10, color: 255, bands: 1)

      assert {:error, %Image.Error{reason: :image_too_small, value: {10, 10}, message: message}} =
               Image.feather(mask, sigma: 5)

      assert message =~ "too small to feather"
    end

    test "returns an error for a multi-band image with no alpha" do
      image = Image.new!(50, 50, color: :green)

      assert {:error, %Image.Error{reason: :no_alpha_band, message: message}} = Image.feather(image)
      assert message =~ "no alpha band"
    end

    test "feather!/2 raises for a multi-band image with no alpha" do
      image = Image.new!(50, 50, color: :green)

      assert_raise Image.Error, fn ->
        Image.feather!(image)
      end
    end

    test "feather!/2 with default options" do
      image = Image.open!(image_path("dice_transparent.png"))
      assert %Vimage{} = Image.feather!(image)
    end
  end
end
