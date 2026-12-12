defmodule Image.FlattenTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  test "Image.flatten/2 with default background" do
    image_path = image_path("penguin_with_alpha.png")
    validate_path = validate_path("penguine_with_default_background.png")

    {:ok, image} = Image.open(image_path)
    {:ok, result} = Image.flatten(image)

    # Image.write! result, validate_path
    {:ok, result} = Vix.Vips.Image.write_to_buffer(result, ".png")

    assert_images_equal(result, validate_path)
  end

  test "Image.flatten/2 with green background" do
    image_path = image_path("penguin_with_alpha.png")
    validate_path = validate_path("penguine_with_green_background.png")

    {:ok, image} = Image.open(image_path)
    {:ok, result} = Image.flatten(image, background: :green)

    # Image.write! result, validate_path
    {:ok, result} = Vix.Vips.Image.write_to_buffer(result, ".png")

    assert_images_equal(result, validate_path)
  end

  test "Image.flatten/2 rejects an unknown option" do
    image = Image.new!(5, 5, color: [0, 255, 0, 128])

    assert {:error, %Image.Error{reason: :invalid_option, operation: :flatten} = error} =
             Image.flatten(image, background_color: :white)

    assert error.value == {:background_color, :white}

    assert_raise Image.Error, ~r/Unknown option :background_color/, fn ->
      Image.flatten!(image, background_color: :white)
    end
  end

  test "Image.flatten/2 rejects an unknown option on an image without alpha" do
    image = Image.new!(5, 5, color: :green)

    assert {:error, %Image.Error{reason: :invalid_option}} =
             Image.flatten(image, backgroud: :white)
  end

  test "Image.flatten/2 returns an error for options that are not a keyword list" do
    image = Image.new!(5, 5, color: [0, 255, 0, 255])

    for options <- [:nope, [:background], %{background: :white}, "white"] do
      assert {:error, %Image.Error{reason: :invalid_argument, value: ^options, operation: :flatten}} =
               Image.flatten(image, options)
    end

    assert_raise Image.Error, fn -> Image.flatten!(image, :nope) end
  end

  describe "flatten/2 and flatten!/2" do
    test "flattens an alpha band onto the default black background" do
      image = Image.new!(10, 10, color: [200, 100, 50])
      transparent = Image.add_alpha!(image, :transparent)

      assert {:ok, flattened} = Image.flatten(transparent)
      assert Image.bands(flattened) == 3
      refute Image.has_alpha?(flattened)
      assert Image.get_pixel!(flattened, 5, 5) == [0, 0, 0]
    end

    test "flattens onto a background color" do
      image = Image.new!(10, 10, color: [200, 100, 50])
      transparent = Image.add_alpha!(image, :transparent)

      assert {:ok, flattened} = Image.flatten(transparent, background: :white)
      assert Image.get_pixel!(flattened, 5, 5) == [255, 255, 255]
    end

    test "an image without alpha is returned unchanged" do
      image = Image.new!(10, 10, color: [200, 100, 50])

      assert {:ok, flattened} = Image.flatten(image)
      assert Image.get_pixel!(flattened, 5, 5) == [200, 100, 50]
    end

    test "a nil background falls back to the colorspace-native default (black for sRGB)" do
      image = Image.new!(10, 10, color: [200, 100, 50])
      transparent = Image.add_alpha!(image, :transparent)

      assert {:ok, flattened} = Image.flatten(transparent, background: nil)
      assert Image.get_pixel!(flattened, 5, 5) == [0, 0, 0]
    end

    test "flatten!/2 returns an image" do
      image = Image.new!(10, 10, color: [200, 100, 50])
      transparent = Image.add_alpha!(image, :transparent)

      flattened = Image.flatten!(transparent)
      refute Image.has_alpha?(flattened)
    end

    test "the default flattens onto the colorspace-native background (paper-white for CMYK)" do
      base = Image.new!(8, 8, color: [200, 100, 50]) |> Image.to_colorspace!(:cmyk)
      {:ok, transparent} = Image.add_alpha(base, :transparent)
      {:ok, cmyk} = Image.Draw.rect(transparent, 0, 0, 3, 3, color: [255, 0, 0, 255, 255])

      {:ok, flattened} = Image.flatten(cmyk)
      # CMYK's native empty is no-ink / paper-white, not full-K black.
      assert Image.get_pixel!(flattened, 6, 6) == [0, 0, 0, 0]
    end

    test "an explicit background is converted by the profile of a CMYK image, and inks are not" do
      base = Image.new!(8, 8, color: [200, 100, 50]) |> Image.to_colorspace!(:cmyk)
      {:ok, transparent} = Image.add_alpha(base, :transparent)
      {:ok, cmyk} = Image.Draw.rect(transparent, 0, 0, 3, 3, color: [255, 0, 0, 255, 255])

      black = Image.to_colorspace!(Image.new!(1, 1, color: :black), :cmyk)
      {:ok, flattened} = Image.flatten(cmyk, background: :black)
      assert Image.get_pixel!(flattened, 6, 6) == Image.get_pixel!(black, 0, 0)

      {:ok, flattened} = Image.flatten(cmyk, background: [0, 0, 0, 255, 255])
      assert Image.get_pixel!(flattened, 6, 6) == [0, 0, 0, 255]
    end
  end

  describe "an invalid :background" do
    test "is an error whether or not the image has alpha" do
      for image <- [Image.new!(2, 2, color: :red), Image.new!(2, 2, color: [255, 0, 0, 128])],
          background <- ["zz", -1] do
        assert {:error, %Image.Error{reason: :invalid_color, operation: :flatten}} =
                 Image.flatten(image, background: background)
      end
    end

    test "a valid background leaves an image without alpha unchanged" do
      image = Image.new!(2, 2, color: :red)
      assert {:ok, flattened} = Image.flatten(image, background: :white)
      assert Image.get_pixel!(flattened, 0, 0) == [255, 0, 0]
    end
  end
end
