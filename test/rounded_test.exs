defmodule Image.RoundedTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Vix.Vips.Image, as: Vimage

  @opaque_alpha [srgb: 255, rgb16: 65_535, grey16: 65_535, scrgb: 1.0, lab: 255.0]

  describe "Image.rounded/2, Image.squircle/2 and Image.circle/2" do
    test "rounded/2 returns an error for an invalid radius" do
      image = Image.new!(40, 40, color: :red)

      for radius <- [-1, :bogus, "10\"/><rect", {-1, 2}, {2, :x}, {1, 2, 3}] do
        assert {:error, %Image.Error{reason: :invalid_option, value: {:radius, ^radius}}} =
                 Image.rounded(image, radius: radius)
      end
    end

    test "transform_matrix/3 returns an error for an invalid quadrilateral" do
      image = Image.new!(40, 40, color: :red)
      square = [{0, 0}, {39, 0}, {39, 39}, {0, 39}]

      assert {:error, %Image.Error{reason: :invalid_quadrilateral}} =
               Image.transform_matrix(image, [{0, 0}], square)

      assert {:error, %Image.Error{reason: :invalid_quadrilateral}} =
               Image.transform_matrix(image, square, [{0, 0}, {1, 0}, {1, 1}, {:x, 1}])
    end

    test "rounded/2 adds an alpha band with transparent corners" do
      image = Image.new!(30, 20, color: :red)
      assert {:ok, rounded} = Image.rounded(image, radius: 8)

      assert Image.shape(rounded) == {30, 20, 4}
      assert Image.get_pixel!(rounded, 0, 0) == [255, 0, 0, 0]
      assert Image.get_pixel!(rounded, 15, 10) == [255, 0, 0, 255]
    end

    test "rounded/2 with {x_radius, y_radius} has elliptical corners" do
      {width, height, x_radius, y_radius} = {60, 30, 24, 10}
      rounded = Image.rounded!(Image.new!(width, height, color: :red), radius: {x_radius, y_radius})
      {_image, alpha} = Image.split_alpha(rounded)

      # The curve meets the top edge at x = 24 and the left edge at y = 10.
      assert Image.get_pixel!(alpha, 24, 0) >= [250]
      assert Image.get_pixel!(alpha, 0, 10) >= [250]

      # A circular corner of radius 10 would cover this pixel; the
      # ellipse does not.
      assert Image.get_pixel!(alpha, 8, 1) == [0]

      # Every pixel of the corner is within a few levels of the area of
      # the ellipse it covers.
      errors =
        for x <- 0..x_radius, y <- 0..y_radius do
          [coverage] = Image.get_pixel!(alpha, x, y)
          abs(coverage - 255 * ellipse_coverage(x, y, x_radius, y_radius))
        end

      assert Enum.sum(errors) / length(errors) < 0.5
      assert Enum.max(errors) < 32
    end

    test "rounded/2 reduces each of {x_radius, y_radius} to half its own side" do
      image = Image.new!(100, 60, color: :red)

      assert Image.to_list(Image.rounded!(image, radius: {100, 100})) ==
               Image.to_list(Image.rounded!(image, radius: {50, 30}))

      {_image, alpha} = Image.split_alpha(Image.rounded!(image, radius: {51, 51}))
      assert Image.get_pixel!(alpha, 50, 0) >= [250]
      assert Image.get_pixel!(alpha, 0, 30) >= [250]
      assert Image.get_pixel!(alpha, 49, 0) < [255]
    end

    test "rounded/2 with equal radii is the same as one radius" do
      image = Image.new!(60, 40, color: :red)

      assert Image.to_list(Image.rounded!(image, radius: {12, 12})) ==
               Image.to_list(Image.rounded!(image, radius: 12))

      assert Image.to_list(Image.rounded!(image, radius: {0, 12})) ==
               Image.to_list(Image.rounded!(image, radius: 0))
    end

    test "rounded/2 preserves an existing alpha band" do
      image = Image.open!(image_path("penguin_with_alpha.png"))
      assert {:ok, rounded} = Image.rounded(image)
      assert Image.bands(rounded) == 4
    end

    test "rounded!/2 returns an image" do
      assert %Vimage{} = Image.rounded!(Image.new!(20, 20, color: :red))
    end

    test "squircle/2 adds an alpha band" do
      image = Image.new!(30, 30, color: :red)
      assert {:ok, squircled} = Image.squircle(image, radius: 20)

      assert Image.shape(squircled) == {30, 30, 4}
      assert Image.get_pixel!(squircled, 0, 0) == [255, 0, 0, 0]
      assert Image.get_pixel!(squircled, 15, 15) == [255, 0, 0, 255]
    end

    test "squircle/2 has the same shape at every size" do
      gauges =
        for size <- [30, 64, 180, 512] do
          {:ok, squircled} = Image.squircle(Image.new!(size, size, color: :red))
          {_image, alpha} = Image.split_alpha(squircled)
          inset = Enum.find(0..div(size, 2), &(hd(Image.get_pixel!(alpha, &1, &1)) > 127))
          1 - 2 * inset / size
        end

      # The Apple icon shape the defaults approximate has a gauge of 0.809.
      for gauge <- gauges do
        assert_in_delta gauge, 0.809, 0.02
      end
    end

    test "squircle/2 keeps the long sides of a wide image straight" do
      {:ok, squircled} = Image.squircle(Image.new!(360, 120, color: :red))
      {_image, alpha} = Image.split_alpha(squircled)

      # The default radius is 46.2% of the 120-pixel height, so the top
      # edge is straight from x = 56 to x = 304.
      for x <- [60, 120, 180, 240, 300] do
        assert Image.get_pixel!(alpha, x, 0) == [255]
      end

      assert Image.get_pixel!(alpha, 0, 0) == [0]
    end

    test "squircle/2 reduces a radius larger than half the shorter side" do
      {:ok, squircled} = Image.squircle(Image.new!(30, 30, color: :red), radius: 100)
      {_image, alpha} = Image.split_alpha(squircled)

      # The curve meets each edge at its midpoint, with no spike beyond it.
      assert hd(Image.get_pixel!(alpha, 15, 0)) > 200
      assert hd(Image.get_pixel!(alpha, 0, 15)) > 200
      assert Image.get_pixel!(alpha, 1, 1) == [0]
    end

    test "squircle/2 with an exponent of 2 has circular corners" do
      {:ok, squircled} =
        Image.squircle(Image.new!(100, 100, color: :red), radius: 50, exponent: 2)

      {:ok, circle} = Image.circle(Image.new!(100, 100, color: :red))
      {_image, squircle_alpha} = Image.split_alpha(squircled)
      {_image, circle_alpha} = Image.split_alpha(circle)

      {:ok, difference} = Image.Math.subtract(squircle_alpha, circle_alpha)
      {:ok, mean} = Image.average(Image.Math.abs!(difference))
      assert hd(mean) < 2
    end

    test "squircle/2 returns an error for an invalid radius or exponent" do
      image = Image.new!(30, 30, color: :red)

      assert {:error, %Image.Error{reason: :invalid_option, value: {:radius, -1}}} =
               Image.squircle(image, radius: -1)

      assert {:error, %Image.Error{reason: :invalid_option, value: {:radius, "big"}}} =
               Image.squircle(image, radius: "big")

      assert {:error, %Image.Error{reason: :invalid_option, value: {:exponent, 0}}} =
               Image.squircle(image, exponent: 0)

      assert {:error, %Image.Error{reason: :invalid_option, value: {:exponent, nil}}} =
               Image.squircle(image, exponent: nil)
    end

    test "squircle!/2 returns an image" do
      assert %Vimage{} = Image.squircle!(Image.new!(30, 30, color: :red))
    end

    test "circle/2 center-crops to a square and masks" do
      image = Image.new!(30, 20, color: :red)
      assert {:ok, circle} = Image.circle(image)

      assert Image.shape(circle) == {20, 20, 4}
      assert Image.get_pixel!(circle, 0, 0) == [255, 0, 0, 0]
      assert Image.get_pixel!(circle, 10, 10) == [255, 0, 0, 255]
    end

    test "circle/2 preserves an existing alpha band" do
      image = Image.open!(image_path("penguin_with_alpha.png"))
      assert {:ok, circle} = Image.circle(image)
      assert Image.bands(circle) == 4
    end

    test "circle!/2 returns an image" do
      assert %Vimage{} = Image.circle!(Image.new!(20, 20, color: :red))
    end
  end

  describe "the alpha band of an image that is not 8-bit" do
    test "is in the range of its colorspace" do
      image = Image.new!(60, 40, color: :blue)

      for {colorspace, opaque} <- @opaque_alpha, shape <- [:rounded, :squircle, :circle] do
        shaped = shape(Image.to_colorspace!(image, colorspace), shape)

        assert Image.colorspace(shaped) == colorspace
        assert alpha(shaped, 0, 0) == 0
        assert alpha(shaped, div(Image.width(shaped), 2), 20) == opaque
      end
    end

    test "is kept when the image has one" do
      image = Image.new!(60, 40, color: :blue)

      for {colorspace, opaque} <- @opaque_alpha, shape <- [:rounded, :squircle, :circle] do
        shaped =
          image
          |> Image.to_colorspace!(colorspace)
          |> Image.add_alpha!(:opaque)
          |> shape(shape)

        assert alpha(shaped, 0, 0) == 0
        assert_in_delta alpha(shaped, div(Image.width(shaped), 2), 20), opaque, 0.0001
      end
    end

    test "has the same antialiased edge as the 8-bit image" do
      image = Image.new!(60, 40, color: :blue)
      expected = Image.to_list(Image.rounded!(image, radius: 15))

      for colorspace <- [:rgb16, :scrgb, :lab] do
        rounded =
          image
          |> Image.to_colorspace!(colorspace)
          |> Image.rounded!(radius: 15)
          |> Image.to_colorspace!(:srgb)

        assert Image.to_list(rounded) == expected
      end
    end
  end

  defp shape(image, :rounded) do
    Image.rounded!(image, radius: 10)
  end

  defp shape(image, :squircle) do
    Image.squircle!(image)
  end

  defp shape(image, :circle) do
    Image.circle!(image)
  end

  # The share of the pixel at x, y inside the ellipse of the top-left
  # corner, sampled on an 8 x 8 grid.
  defp ellipse_coverage(x, y, x_radius, y_radius) do
    samples =
      for i <- 0..7, j <- 0..7 do
        u = (x_radius - (x + (i + 0.5) / 8)) / x_radius
        v = (y_radius - (y + (j + 0.5) / 8)) / y_radius
        u < 0 or v < 0 or u * u + v * v <= 1
      end

    Enum.count(samples, & &1) / 64
  end

  defp alpha(image, x, y) do
    image
    |> Image.get_pixel!(x, y)
    |> List.last()
  end
end
