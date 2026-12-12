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
end
