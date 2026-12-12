defmodule Image.Equalize.Test do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Vix.Vips.Image, as: Vimage

  test "Image.autolevel/1" do
    image_file = "puppy.webp"
    validate_file = "puppy_autolevel.jpg"

    image_path = image_path(image_file)
    validate_path = validate_path(validate_file)

    image = Image.open!(image_path, access: :random)
    {:ok, levelled} = Image.equalize(image, :each)

    # {:ok, _image} = Image.write(levelled, validate_path, quality: 95)
    assert_images_equal(levelled, validate_path, 4.6)
  end

  test "Image.normalize/1" do
    image_file = "dark.jpeg"

    image_path = image_path(image_file)
    validate_path = validate_path(image_file)

    image = Image.open!(image_path, access: :random)
    {:ok, normalized} = Image.equalize(image, :luminance)

    # {:ok, _image} = Image.write(normalized, validate_path)
    assert_images_equal(normalized, validate_path)
  end

  describe "equalize/2 and equalize!/2" do
    test "equalizes all bands" do
      image = Image.open!(image_path("Kip_small.jpg"), access: :random)

      assert {:ok, equalized} = Image.equalize(image, :all)
      assert Image.shape(equalized) == Image.shape(image)
    end

    test "equalizes the luminance band" do
      image = Image.open!(image_path("Kip_small.jpg"), access: :random)

      assert {:ok, equalized} = Image.equalize(image, :luminance)
      assert Image.shape(equalized) == Image.shape(image)
      assert Image.colorspace(equalized) == Image.colorspace(image)
    end

    test "leaves an image of one color as it is" do
      for color <- [[200, 30, 30], [128, 128, 128], [0, 0, 0], [255, 255, 255], [90, 160, 10, 120]],
          bands <- [:luminance, :each] do
        image = Image.new!(8, 8, color: color)
        equalized = Image.equalize!(image, bands)

        assert {color, bands, Image.get_pixel!(equalized, 4, 4)} == {color, bands, color}
      end
    end

    test "stretches each band to both ends of the range" do
      {:ok, halves} =
        Image.join(
          [Image.new!(8, 8, color: [100, 60, 30]), Image.new!(8, 8, color: [200, 90, 30])],
          across: 2
        )

      equalized = Image.equalize!(halves, :each)

      # The last band has one level, so there is nothing to stretch.
      assert Image.get_pixel!(equalized, 2, 2) == [0, 0, 30]
      assert Image.get_pixel!(equalized, 12, 2) == [255, 255, 30]
    end

    test "stretches a 16-bit image to the range of 16 bits" do
      {:ok, halves} =
        Image.join([
          Image.new!(8, 8, color: [100, 100, 100]),
          Image.new!(8, 8, color: [200, 200, 200])
        ])

      equalized =
        halves
        |> Image.to_colorspace!(:rgb16)
        |> Image.equalize!(:each)

      assert Image.band_format(equalized) == {:u, 16}
      assert {:ok, {65_535.0, _position}} = Image.Vips.Operation.max(equalized)
    end

    test "ignores the few pixels outside the trimmed range of a band" do
      {:ok, ramp} = Image.Vips.Operation.identity(bands: 3)
      {:ok, ramp} = Image.Vips.Operation.linear(ramp, [0.5], [60.0], uchar: true)
      {:ok, ramp} = Image.Vips.Operation.copy(ramp, interpretation: :VIPS_INTERPRETATION_sRGB)
      {:ok, ramp} = Image.Vips.Operation.replicate(ramp, 1, 40)
      {:ok, speck} = Image.Draw.rect(ramp, 0, 0, 2, 2, color: :white)

      assert Image.get_pixel!(Image.equalize!(speck, :each), 255, 20) == [255, 255, 255]
    end

    test "default is :all" do
      image = Image.open!(image_path("Kip_small.jpg"), access: :random)

      assert {:ok, %Vimage{}} = Image.equalize(image)
    end

    test "returns an error for invalid bands" do
      image = Image.new!(10, 10, color: :white)

      assert {:error, %Image.Error{reason: :invalid_argument, value: :invalid, message: message}} =
               Image.equalize(image, :invalid)

      assert message =~ "Invalid bands parameter"
    end

    test "equalize!/2 returns an image" do
      image = Image.open!(image_path("Kip_small.jpg"), access: :random)

      assert %Vimage{} = Image.equalize!(image, :all)
    end

    test "equalize!/2 raises for invalid bands" do
      image = Image.new!(10, 10, color: :white)

      # Constructed at runtime so the compiler's type checker does not
      # flag the deliberately invalid bands argument.
      invalid_bands = String.to_atom("invalid")

      assert_raise Image.Error, fn ->
        Image.equalize!(image, invalid_bands)
      end
    end
  end

  describe "an image whose pixels cannot be read" do
    test "equalize/2 with :luminance returns an error" do
      broken = broken_image()

      assert {:error, %Image.Error{}} = Image.equalize(broken, :luminance)
    end
  end
end
