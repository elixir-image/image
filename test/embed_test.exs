defmodule Image.Embed.Test do
  use ExUnit.Case, async: true

  import Image.TestSupport

  test "Image.embed/4 with the default background gives a transparent border on an alpha image" do
    # The default `background: :transparent` fills the border. On an alpha image
    # that is transparent black, the same output as the explicit
    # `background: {:black, opacity: :transparent}`.
    image_file = "penguin_with_alpha.png"
    validate_file = "embed/penguin_with_alpha_embed_black_transparent.png"

    image_path = image_path(image_file)
    validate_path = validate_path(validate_file)

    image = Image.open!(image_path, access: :random)
    {width, height, _bands} = Image.shape(image)
    {:ok, embedded} = Image.embed(image, width, height + 50, x: 0, y: 0)

    # {:ok, _image} = Image.write(embedded, validate_path)
    assert_images_equal(embedded, validate_path)
  end

  test "Image.embed/4 with an explicit background: :black gives an opaque black border" do
    image_file = "penguin_with_alpha.png"
    validate_file = "embed/penguin_with_alpha_embed_black.png"

    image_path = image_path(image_file)
    validate_path = validate_path(validate_file)

    image = Image.open!(image_path, access: :random)
    {width, height, _bands} = Image.shape(image)
    {:ok, embedded} = Image.embed(image, width, height + 50, x: 0, y: 0, background: :black)

    # {:ok, _image} = Image.write(embedded, validate_path)
    assert_images_equal(embedded, validate_path)
  end

  test "Image.embed/4 with background: {:black, opacity: :transparent}" do
    image_file = "penguin_with_alpha.png"
    validate_file = "embed/penguin_with_alpha_embed_black_transparent.png"

    image_path = image_path(image_file)
    validate_path = validate_path(validate_file)

    image = Image.open!(image_path, access: :random)
    {width, height, _bands} = Image.shape(image)

    {:ok, embedded} =
      Image.embed(image, width, height + 50,
        x: 0,
        y: 0,
        background: {:black, opacity: :transparent}
      )

    # {:ok, _image} = Image.write(embedded, validate_path)
    assert_images_equal(embedded, validate_path)
  end

  test "Image.embed/4 with a background color" do
    image_file = "jose.png"
    validate_file = "embed/jose_with_border.png"

    image_path = image_path(image_file)
    validate_path = validate_path(validate_file)

    image = Image.open!(image_path, access: :random)

    {width, height, _bands} = Image.shape(image)
    {:ok, embedded} = Image.embed(image, width, height + 50, background: :blue)

    # {:ok, _image} = Image.write(embedded, validate_path)
    assert_images_equal(embedded, validate_path)
  end

  test "Image.embed/4 with an explicit opaque background on an image with an alpha band" do
    image_file = "penguin_with_alpha.png"
    validate_file = "embed/penguin_with_alpha_embed_background.png"

    image_path = image_path(image_file)
    validate_path = validate_path(validate_file)

    image = Image.open!(image_path, access: :random)
    assert Image.has_alpha?(image)

    {width, height, _bands} = Image.shape(image)
    {:ok, embedded} = Image.embed(image, width, height + 50, x: 0, y: 0, background: :black)

    # {:ok, _image} = Image.write(embedded, validate_path)
    assert_images_equal(embedded, validate_path)
  end

  test "Image.embed/4 with an explicit background on a single-band image" do
    validate_file = "embed/sydney_opera_house_bw_embed_background.png"
    validate_path = validate_path(validate_file)

    image =
      image_path("Sydney-Opera-House-BW.jpg")
      |> Image.open!(access: :random)
      |> Image.to_colorspace!(:bw)

    {width, height, bands} = Image.shape(image)
    assert bands == 1
    refute Image.has_alpha?(image)

    {:ok, embedded} = Image.embed(image, width, height + 50, x: 0, y: 0, background: :black)

    # {:ok, _image} = Image.write(embedded, validate_path)
    assert_images_equal(embedded, validate_path)
  end

  describe "Image.embed/4 options" do
    alias Image.Options.Embed

    test "the default is a background extend with no injected background" do
      # With no :background passed, libvips fills with its native all-zeros
      # pixel: transparent on this alpha image.
      assert {:ok, %{extend_mode: :VIPS_EXTEND_BACKGROUND} = options} =
               Embed.validate_options(Image.new!(20, 20, color: [10, 20, 30, 255]), 40, 40, [])

      refute Map.has_key?(options, :background)
    end

    test "an explicit :background combined with a content extend_mode is an error" do
      # A content mode consumes no color, so the combination is contradictory
      # rather than one option silently winning.
      assert {:error, %Image.Error{reason: :invalid_option, message: message}} =
               Embed.validate_options(Image.new!(20, 20, color: [10, 20, 30, 255]), 40, 40,
                 background: :red,
                 extend_mode: :copy
               )

      assert message =~ "cannot be combined with an explicit :background"
    end

    test "a geometric extend_mode is honored when no :background is given" do
      assert {:ok, %{extend_mode: :VIPS_EXTEND_COPY}} =
               Embed.validate_options(Image.new!(20, 20, color: [10, 20, 30, 255]), 40, 40,
                 extend_mode: :copy
               )
    end

    test "extend_mode: :background explicitly selects the color fill" do
      assert {:ok, %{extend_mode: :VIPS_EXTEND_BACKGROUND, background: [255, 0, 0, 255]}} =
               Embed.validate_options(Image.new!(20, 20, color: [10, 20, 30, 255]), 40, 40,
                 extend_mode: :background,
                 background: :red
               )
    end

    test "extend_mode: :background with no color uses the native fill" do
      assert {:ok, %{extend_mode: :VIPS_EXTEND_BACKGROUND} = options} =
               Embed.validate_options(Image.new!(20, 20, color: [10, 20, 30, 255]), 40, 40,
                 extend_mode: :background
               )

      refute Map.has_key?(options, :background)
    end

    test ":background nil is treated as unset and does not override a content extend mode" do
      assert {:ok, %{extend_mode: :VIPS_EXTEND_COPY}} =
               Embed.validate_options(Image.new!(20, 20, color: [10, 20, 30, 255]), 40, 40,
                 background: nil,
                 extend_mode: :copy
               )
    end

    test ":average background color on an alpha image" do
      assert {:ok, embedded} =
               Image.embed(Image.new!(20, 20, color: [10, 20, 30, 255]), 40, 40,
                 background: :average
               )

      assert Image.shape(embedded) == {40, 40, 4}
    end

    test ":average background color on an rgb image" do
      assert {:ok, embedded} =
               Image.embed(Image.new!(20, 20, color: [10, 20, 30]), 40, 40, background: :average)

      assert Image.get_pixel!(embedded, 0, 0) == [10, 20, 30]
    end

    test "negative offsets are normalized from the far edge" do
      assert {:ok, embedded} =
               Image.embed(Image.new!(20, 20, color: [10, 20, 30]), 40, 40, x: -1, y: -1)

      assert Image.shape(embedded) == {40, 40, 3}
    end

    test "invalid offsets return errors" do
      assert {:error, %Image.Error{}} =
               Image.embed(Image.new!(20, 20, color: [10, 20, 30]), 40, 40, x: :bogus)
    end
  end

  describe "embed/4 and embed!/4" do
    test "embeds an image centered in a larger canvas" do
      image = Image.new!(20, 20, color: :white)

      assert {:ok, embedded} = Image.embed(image, 40, 40)
      assert Image.shape(embedded) == {40, 40, 3}
      # Default background is black
      assert Image.get_pixel!(embedded, 0, 0) == [0, 0, 0]
      # Original image is centered
      assert Image.get_pixel!(embedded, 20, 20) == [255, 255, 255]
    end

    test "embeds with x and y offsets" do
      image = Image.new!(20, 20, color: :white)

      assert {:ok, embedded} = Image.embed(image, 40, 40, x: 0, y: 0)
      assert Image.get_pixel!(embedded, 0, 0) == [255, 255, 255]
      assert Image.get_pixel!(embedded, 30, 30) == [0, 0, 0]
    end

    test "embeds with a background color" do
      image = Image.new!(20, 20, color: :white)

      assert {:ok, embedded} = Image.embed(image, 40, 40, background: :red)
      assert Image.get_pixel!(embedded, 0, 0) == [255, 0, 0]
    end

    test "returns an error for an invalid option" do
      image = Image.new!(20, 20, color: :white)

      assert {:error, %Image.Error{}} = Image.embed(image, 40, 40, x: :invalid_position)
    end

    test "embed!/4 returns an image" do
      image = Image.new!(20, 20, color: :white)

      embedded = Image.embed!(image, 40, 40)
      assert Image.shape(embedded) == {40, 40, 3}
    end

    test "embed!/4 raises for an invalid option" do
      image = Image.new!(20, 20, color: :white)

      assert_raise Image.Error, fn ->
        Image.embed!(image, 40, 40, x: :invalid_position)
      end
    end
  end

  describe "embed/4 with an invalid canvas size" do
    test "returns :invalid_argument" do
      image = Image.new!(20, 20, color: :red)

      assert {:error, %Image.Error{reason: :invalid_argument, operation: :embed, value: {:x, 30}}} =
               Image.embed(image, :x, 30)
    end
  end
end
