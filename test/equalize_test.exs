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

    # {:ok, _image} = Image.write(levelled, validate_path)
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
