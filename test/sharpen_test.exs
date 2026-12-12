defmodule Image.SharpenTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Vix.Vips.Image, as: Vimage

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

  describe "sharpen/2 with something that is not an image" do
    test "returns :invalid_argument" do
      assert {:error, %Image.Error{reason: :invalid_argument}} = Image.sharpen(:not_an_image)
    end
  end
end
