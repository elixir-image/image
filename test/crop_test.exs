defmodule Image.Crop.Test do
  use ExUnit.Case, async: true

  import Image.TestSupport

  setup do
    image = image_path("Kamchatka-2019-8754.jpg")
    {:ok, image} = Image.open(image, access: :random)

    {:ok, %{image: image}}
  end

  test "Crop from top left", %{image: image} do
    validate_path = validate_path("crop/kamchatka_top_left.tif")

    {:ok, cropped} = Image.crop(image, 0, 0, 500, 200)

    assert_images_equal(cropped, validate_path)
  end

  test "Crop from bottom left", %{image: image} do
    validate_path = validate_path("crop/kamchatka_bottom_left.tif")

    {:ok, cropped} = Image.crop(image, 0, -1, 500, 200)

    assert_images_equal(cropped, validate_path)
  end

  test "Crop from top right", %{image: image} do
    validate_path = validate_path("crop/kamchatka_top_right.tif")

    {:ok, cropped} = Image.crop(image, -1, 0, 500, 200)

    assert_images_equal(cropped, validate_path)
  end

  test "Crop from bottom right", %{image: image} do
    validate_path = validate_path("crop/kamchatka_bottom_right.tif")

    {:ok, cropped} = Image.crop(image, -1, -1, 500, 200)

    assert_images_equal(cropped, validate_path)
  end

  test "Crop using percentages", %{image: image} do
    assert Image.shape(Image.crop!(image, 0.0, 0.0, 1.0, 1.0)) == Image.shape(image)
    assert Image.shape(Image.crop!(image, 0.0, 0.0, 0.5, 1.0)) == {500, 542, 3}
    assert Image.shape(Image.crop!(image, 0.0, 0.0, 1.0, 0.5)) == {1000, 271, 3}

    assert Image.shape(Image.crop!(image, 0.5, 0.5, 0.5, 0.5)) == {500, 271, 3}
    assert Image.shape(Image.crop!(image, -0.5, 0.5, 0.5, 0.5)) == {500, 271, 3}
    assert Image.shape(Image.crop!(image, 0.5, -0.5, 0.5, 0.5)) == {500, 271, 3}
  end

  test "Crop using invalid percentages", %{image: image} do
    # A box that starts inside the image but runs past its edge.
    assert {:error,
            %Image.Error{reason: :out_of_bounds, operation: :crop, value: {0.5, 0.5, 0.6, 0.5}}} =
             Image.crop(image, 0.5, 0.5, 0.6, 0.5)

    assert {:error,
            %Image.Error{reason: :out_of_bounds, operation: :crop, value: {0.5, 0.5, 0.5, 0.6}}} =
             Image.crop(image, 0.5, 0.5, 0.5, 0.6)

    assert {:error,
            %Image.Error{
              reason: :invalid_argument,
              value: -0.5,
              message: "width must be a percentage" <> _
            }} =
             Image.crop(image, 0.5, 0.5, -0.5, 0.6)

    assert {:error,
            %Image.Error{
              reason: :invalid_argument,
              value: -0.6,
              message: "height must be a percentage" <> _
            }} =
             Image.crop(image, 0.5, 0.5, 0.5, -0.6)
  end

  test "Cropping a multipage webp image" do
    image_path = image_path("animated.webp")
    validate_path = validate_path("crop/animated_cropped.webp")

    {:ok, image} = Image.open(image_path, pages: :all)
    {:ok, cropped} = Image.crop(image, 0, 100, 150, 150)

    # {:ok, _} = Image.write(cropped, validate_path)
    {:ok, validate_image} = Image.open(validate_path, pages: :all)
    assert_images_equal(cropped, validate_image, 160)
  end

  test "Cropping a multipage webp image via Image.map_pages/2" do
    image_path = image_path("animated.webp")
    validate_path = validate_path("crop/animated_cropped.webp")

    {:ok, image} = Image.open(image_path, pages: :all)
    {:ok, cropped} = Image.map_join_pages(image, &Image.crop(&1, 0, 100, 150, 150))

    # {:ok, _} = Image.write(cropped, validate_path)
    {:ok, validate_image} = Image.open(validate_path, pages: :all)

    assert_images_equal(cropped, validate_image, 160)
  end

  test "Cropping a multipage gif image" do
    image_path = image_path("animated.gif")
    validate_path = validate_path("crop/animated_cropped.gif")

    {:ok, image} = Image.open(image_path, pages: :all)
    {:ok, cropped} = Image.crop(image, 0, 100, 150, 150)

    # {:ok, _} = Image.write(cropped, validate_path)
    {:ok, validate_image} = Image.open(validate_path, pages: :all)
    assert_images_equal(cropped, validate_image)
  end

  describe "a crop box that does not lie inside the image" do
    setup do
      %{small: Image.new!(300, 200, color: :red)}
    end

    test "placed past the right or bottom edge is :out_of_bounds", %{small: small} do
      for {left, top, width, height} <- [
            {250, 0, 100, 100},
            {0, 150, 100, 100},
            {300, 0, 1, 1},
            {0.9, 0.0, 0.5, 0.5}
          ] do
        assert {:error, %Image.Error{reason: :out_of_bounds, operation: :crop} = error} =
                 Image.crop(small, left, top, width, height)

        assert error.value == {left, top, width, height}
      end
    end

    test "with a negative position past the far edge is :out_of_bounds", %{small: small} do
      # These used to wrap round to an unrelated position and crop it.
      for {left, top} <- [{-250, 0}, {-4000, 0}, {0, -150}, {0, -4000}] do
        assert {:error, %Image.Error{reason: :out_of_bounds}} =
                 Image.crop(small, left, top, 100, 100)
      end
    end

    test "as wide or as tall as the image with a negative position returns", %{small: small} do
      # These used to recurse forever.
      assert {:error, %Image.Error{reason: :out_of_bounds}} = Image.crop(small, -1, 0, 300, 100)
      assert {:error, %Image.Error{reason: :out_of_bounds}} = Image.crop(small, 0, -1, 100, 200)
    end

    test "with a negative position and an invalid size is :invalid_argument", %{small: small} do
      # This used to raise ArithmeticError.
      assert {:error, %Image.Error{reason: :invalid_argument}} = Image.crop(small, -1, 0, :x, 10)
    end

    test "a box that fits is still cropped", %{small: small} do
      assert {:ok, cropped} = Image.crop(small, -10, -10, 100, 100)
      assert Image.shape(cropped) == {100, 100, 3}

      assert {:ok, cropped} = Image.crop(small, 0, 0, 300, 200)
      assert Image.shape(cropped) == {300, 200, 3}

      assert {:ok, cropped} = Image.crop(small, :right, :bottom, 100, 100)
      assert Image.shape(cropped) == {100, 100, 3}
    end
  end

  describe "a crop box less than one pixel wide or high" do
    setup do
      %{small: Image.new!(300, 200, color: :red)}
    end

    test "is :invalid_argument with the sizes as given", %{small: small} do
      for {left, top, width, height} <- [
            {0, 0, 0, 10},
            {0, 0, 10, -5},
            {0, 0, 0.0, 0.5},
            {0.5, 0.0, 0.001, 1.0},
            {:center, :middle, 0.0, 0.5},
            {:center, 0, 0, 10}
          ] do
        assert {:error, %Image.Error{reason: :invalid_argument, operation: :crop} = error} =
                 Image.crop(small, left, top, width, height)

        assert error.value == {width, height}
        assert error.message =~ "less than one pixel wide or high"
      end
    end
  end

  describe "a negative crop position" do
    setup do
      %{small: Image.new!(300, 200, color: :red)}
    end

    test "places the far edge of the box that far in from the far edge", %{small: small} do
      {:ok, marked} = Image.Draw.rect(small, 270, 0, 20, 200, color: :blue)

      assert {:ok, cropped} = Image.crop(marked, -10, 0, 20, 200)
      assert Image.get_pixel(cropped, 0, 0) == {:ok, [0, 0, 255]}
      assert Image.get_pixel(cropped, 19, 0) == {:ok, [0, 0, 255]}

      assert {:ok, same} = Image.crop(marked, -10 / 300, 0.0, 20 / 300, 1.0)
      assert Image.shape(same) == {20, 200, 3}
      assert Image.get_pixel(same, 19, 0) == {:ok, [0, 0, 255]}
    end

    test "a negative fraction that rounds to 0 pixels is flush with the far edge" do
      image = Image.new!(100, 80, color: :red)
      {:ok, right} = Image.Draw.rect(image, 90, 0, 10, 80, color: :blue)
      {:ok, bottom} = Image.Draw.rect(image, 0, 70, 100, 10, color: :blue)

      assert {:ok, cropped} = Image.crop(right, -0.004, 0, 10, 10)
      assert Image.get_pixel(cropped, 0, 0) == {:ok, [0, 0, 255]}

      assert {:ok, cropped} = Image.crop(bottom, 0, -0.004, 10, 10)
      assert Image.get_pixel(cropped, 0, 0) == {:ok, [0, 0, 255]}
    end

    test "a negative fraction further out than the image is out of bounds" do
      image = Image.new!(100, 80, color: :red)

      for left <- [-0.95, -1.0] do
        assert {:error, %Image.Error{reason: :out_of_bounds}} = Image.crop(image, left, 0, 10, 10)
      end
    end
  end

  describe "a fractional crop box" do
    setup do
      # An odd-sized image, where each half is not a whole number of pixels.
      %{odd: Image.new!(301, 201, color: :red)}
    end

    test "the two halves fit and together cover the image", %{odd: odd} do
      assert {:ok, left_half} = Image.crop(odd, 0.0, 0.0, 0.5, 1.0)
      assert {:ok, right_half} = Image.crop(odd, 0.5, 0.0, 0.5, 1.0)
      assert Image.width(left_half) + Image.width(right_half) == 301

      assert {:ok, top_half} = Image.crop(odd, 0.0, 0.0, 1.0, 0.5)
      assert {:ok, bottom_half} = Image.crop(odd, 0.0, 0.5, 1.0, 0.5)
      assert Image.height(top_half) + Image.height(bottom_half) == 201
    end

    test "thirds cover the image without a gap", %{odd: odd} do
      third = 1.0 / 3

      widths =
        for left <- [0.0, third, 2 * third] do
          {:ok, cropped} = Image.crop(odd, left, 0.0, third, 1.0)
          Image.width(cropped)
        end

      assert Enum.sum(widths) == 301
    end

    test "a negative position measures the far edge from the image's far edge", %{odd: odd} do
      assert {:ok, half} = Image.crop(odd, -0.5, -0.5, 0.5, 0.5)
      assert {:ok, left_half} = Image.crop(odd, 0.0, 0.0, 0.5, 1.0)

      assert Image.width(half) == Image.width(left_half)

      assert {:ok, flush} = Image.crop(odd, -0.25, 0.0, 0.75, 1.0)
      assert Image.width(flush) == 226
    end

    test "with a negative position past the near edge is :out_of_bounds", %{odd: odd} do
      assert {:error, %Image.Error{reason: :out_of_bounds}} =
               Image.crop(odd, -0.5, 0.0, 0.8, 1.0)
    end

    test "with a symbolic position crops the box its fraction stands for", %{odd: odd} do
      for {symbolic, fraction} <- [{:left, 0.0}, {:center, 0.25}, {:right, 0.5}] do
        assert {:ok, by_symbol} = Image.crop(odd, symbolic, 0.0, 0.5, 1.0)
        assert {:ok, by_fraction} = Image.crop(odd, fraction, 0.0, 0.5, 1.0)
        assert Image.width(by_symbol) == Image.width(by_fraction)
      end

      for {symbolic, fraction} <- [{:top, 0.0}, {:middle, 0.25}, {:bottom, 0.5}] do
        assert {:ok, by_symbol} = Image.crop(odd, 0, symbolic, 10, 0.5)
        assert {:ok, by_fraction} = Image.crop(odd, 0, fraction, 10, 0.5)
        assert Image.height(by_symbol) == Image.height(by_fraction)
      end
    end

    test "with a symbolic position tiles the image", %{odd: odd} do
      assert {:ok, left} = Image.crop(odd, :left, 0.0, 0.5, 1.0)
      assert {:ok, right} = Image.crop(odd, :right, 0.0, 0.5, 1.0)
      assert Image.width(left) + Image.width(right) == Image.width(odd)
    end

    test "that rounds to no pixels is :invalid_argument", %{odd: odd} do
      assert {:error, %Image.Error{reason: :invalid_argument}} =
               Image.crop(odd, 0.5, 0.0, 0.001, 1.0)
    end
  end

  describe "a multi-page image" do
    setup do
      {:ok, image} = Image.open(image_path("animated.webp"), pages: :all)
      {:ok, page_height} = Image.Vips.Image.header_value(image, "page-height")
      %{animated: image, page_height: page_height, pages: Image.pages(image)}
    end

    test "resolves a fractional box against one page", context do
      %{animated: animated, page_height: page_height, pages: pages} = context

      assert {:ok, cropped} = Image.crop(animated, 0.0, 0.0, 0.5, 0.05)
      cropped_page_height = round(page_height * 0.05)

      assert Image.width(cropped) == div(Image.width(animated), 2)
      assert Image.height(cropped) == cropped_page_height * pages
      assert {:ok, ^cropped_page_height} = Image.Vips.Image.header_value(cropped, "page-height")
    end

    test "resolves negative and symbolic positions against one page", context do
      %{animated: animated, pages: pages} = context

      for top <- [-10, :middle, :bottom, 0.5] do
        assert {:ok, cropped} = Image.crop(animated, 0, top, 10, 10)
        assert Image.height(cropped) == 10 * pages
      end

      assert {:ok, cropped} = Image.crop(animated, 0, 0, 10, 0.5)
      assert Image.height(cropped) == div(Image.height(animated), 2)
    end

    test "is :out_of_bounds for a box taller than one page", context do
      %{animated: animated, page_height: page_height} = context

      assert {:error, %Image.Error{reason: :out_of_bounds, operation: :crop}} =
               Image.crop(animated, 0, page_height - 100, 10, 200)
    end
  end

  describe "a quadrilateral crop" do
    setup do
      %{image: Image.new!(101, 51, color: :red)}
    end

    test "crops the rectangle between its corners", %{image: image} do
      assert {:ok, cropped} = Image.crop(image, [{0, 0}, {49, 0}, {49, 29}, {0, 29}])
      assert {50, 30, 3} = Image.shape(cropped)
    end

    test "is :out_of_bounds for a negative corner", %{image: image} do
      for quadrilateral <- [
            [{-1, 0}, {50, 0}, {50, 50}, {-1, 50}],
            [{0, -3}, {50, -3}, {50, 20}, {0, 20}]
          ] do
        assert {:error,
                %Image.Error{reason: :out_of_bounds, operation: :crop, value: ^quadrilateral}} =
                 Image.crop(image, quadrilateral)
      end
    end

    test "is :out_of_bounds for a corner past the far edge", %{image: image} do
      assert {:error, %Image.Error{reason: :out_of_bounds}} =
               Image.crop(image, [{50, 0}, {101, 0}, {101, 10}, {50, 10}])
    end
  end

  describe "crop/5 and crop!/5" do
    setup do
      {:ok, image: Image.new!(100, 100, color: :white)}
    end

    test "crops with absolute offsets", %{image: image} do
      assert {:ok, cropped} = Image.crop(image, 10, 10, 50, 40)
      assert Image.width(cropped) == 50
      assert Image.height(cropped) == 40
    end

    test "crops with negative offsets relative to right and bottom", %{image: image} do
      assert {:ok, cropped} = Image.crop(image, -50, -40, 50, 40)
      assert Image.width(cropped) == 50
      assert Image.height(cropped) == 40
    end

    test "crops with :left, :top", %{image: image} do
      assert {:ok, cropped} = Image.crop(image, :left, :top, 30, 30)
      assert Image.shape(cropped) == {30, 30, 3}
    end

    test "crops with :center, :middle", %{image: image} do
      assert {:ok, cropped} = Image.crop(image, :center, :middle, 30, 30)
      assert Image.shape(cropped) == {30, 30, 3}
    end

    test "crops with :right, :bottom", %{image: image} do
      assert {:ok, cropped} = Image.crop(image, :right, :bottom, 30, 30)
      assert Image.shape(cropped) == {30, 30, 3}
    end

    test "crops with percentage dimensions", %{image: image} do
      assert {:ok, cropped} = Image.crop(image, 0.1, 0.1, 0.5, 0.5)
      assert Image.width(cropped) == 50
      assert Image.height(cropped) == 50
    end

    test "crops with negative float offsets", %{image: image} do
      assert {:ok, cropped} = Image.crop(image, -0.5, -0.5, 0.5, 0.5)
      assert Image.width(cropped) == 50
      assert Image.height(cropped) == 50
    end

    test "returns an error when the crop area is out of bounds", %{image: image} do
      assert {:error, %Image.Error{}} = Image.crop(image, 90, 90, 50, 50)
    end

    test "crop!/5 returns an image", %{image: image} do
      cropped = Image.crop!(image, 0, 0, 10, 10)
      assert Image.shape(cropped) == {10, 10, 3}
    end

    test "crop!/5 raises when the crop area is out of bounds", %{image: image} do
      assert_raise Image.Error, fn ->
        Image.crop!(image, 90, 90, 50, 50)
      end
    end
  end

  describe "crop/2 with a quadrilateral" do
    test "crops to a rectangular bounding box" do
      image = Image.new!(100, 100, color: :white)
      quadrilateral = [{10, 10}, {59, 10}, {59, 39}, {10, 39}]

      assert {:ok, cropped} = Image.crop(image, quadrilateral)
      assert Image.width(cropped) == 50
      assert Image.height(cropped) == 30
    end

    test "returns an error for a non-rectangular quadrilateral" do
      image = Image.new!(100, 100, color: :white)
      quadrilateral = [{10, 10}, {60, 15}, {60, 40}, {10, 45}]

      assert {:error, %Image.Error{}} = Image.crop(image, quadrilateral)
    end

    test "crop!/2 raises for a non-rectangular quadrilateral" do
      image = Image.new!(100, 100, color: :white)
      quadrilateral = [{10, 10}, {60, 15}, {60, 40}, {10, 45}]

      assert_raise Image.Error, fn ->
        Image.crop!(image, quadrilateral)
      end
    end

    test "returns the cropped image" do
      image = Image.new!(20, 20, color: :white)
      cropped = Image.crop!(image, [{0, 0}, {9, 0}, {9, 9}, {0, 9}])
      assert Image.width(cropped) == 10
      assert Image.height(cropped) == 10
    end
  end

  describe "center_crop/3 and center_crop!/3" do
    test "crops the center of an image" do
      image = Image.new!(100, 100, color: :white)

      assert {:ok, cropped} = Image.center_crop(image, 40, 20)
      assert Image.shape(cropped) == {40, 20, 3}
    end

    test "returns an error when larger than the image" do
      image = Image.new!(100, 100, color: :white)

      assert {:error, %Image.Error{}} = Image.center_crop(image, 200, 200)
    end

    test "center_crop!/3 returns an image" do
      image = Image.new!(100, 100, color: :white)

      cropped = Image.center_crop!(image, 40, 20)
      assert Image.shape(cropped) == {40, 20, 3}
    end

    test "center_crop!/3 raises when larger than the image" do
      image = Image.new!(100, 100, color: :white)

      assert_raise Image.Error, fn ->
        Image.center_crop!(image, 200, 200)
      end
    end
  end

  describe "smart_crop/3 and smart_crop!/3" do
    test "cuts the area libvips' attention measure picks, without resizing", %{image: image} do
      for {width, height} <- [{500, 200}, {120, 400}, {33, 33}] do
        {:ok, {expected, _point}} =
          Vix.Vips.Operation.smartcrop(image, width, height,
            interesting: :VIPS_INTERESTING_ATTENTION
          )

        assert {:ok, cropped} = Image.smart_crop(image, width, height)
        assert Image.shape(cropped) == {width, height, 3}

        assert Vix.Vips.Image.write_to_binary(cropped) ==
                 Vix.Vips.Image.write_to_binary(expected)
      end
    end

    test "takes a size as a fraction of the image" do
      image = Image.new!(200, 100, color: :white)

      assert {:ok, cropped} = Image.smart_crop(image, 0.5, 0.25)
      assert Image.shape(cropped) == {100, 25, 3}
    end

    test "returns an error when larger than the image" do
      image = Image.new!(100, 100, color: :white)

      assert {:error, %Image.Error{operation: :smart_crop}} = Image.smart_crop(image, 200, 50)
      assert {:error, %Image.Error{}} = Image.smart_crop(image, 0, 50)
      assert {:error, %Image.Error{}} = Image.smart_crop(image, :wide, 50)
    end

    test "crops every page of an animated image at one place" do
      {:ok, image} = Image.open(image_path("animated.webp"), pages: :all)

      assert {:ok, cropped} = Image.smart_crop(image, 20, 20)
      assert Image.width(cropped) == 20
      assert Image.height(cropped) == 20 * 12
    end

    test "smart_crop!/3 returns an image, or raises" do
      image = Image.new!(100, 100, color: :white)

      assert Image.shape(Image.smart_crop!(image, 40, 20)) == {40, 20, 3}

      assert_raise Image.Error, fn ->
        Image.smart_crop!(image, 200, 200)
      end
    end
  end

  describe "crop on multi-page images" do
    test "crops each page of an animated image" do
      {:ok, image} = Image.open(image_path("animated.webp"), pages: :all)
      {:ok, single} = Image.open(image_path("animated.webp"))

      page_width = Image.width(single)
      page_height = Image.height(single)

      assert page_width > 20 and page_height > 20

      assert {:ok, cropped} = Image.crop(image, 0, 0, 20, 20)
      assert Image.width(cropped) == 20
      assert Image.height(cropped) == 20 * 12
    end
  end
end
