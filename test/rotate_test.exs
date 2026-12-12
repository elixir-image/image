defmodule Image.Rotate.Test do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Vix.Vips.Image, as: Vimage

  # A black canvas with a single white pixel drawn at (x, y). Gives us a
  # deterministic feature to track through a rotation.
  defp white_dot(width, height, x, y) do
    Image.new!(width, height, color: [0, 0, 0])
    |> Image.Draw.rect!(x, y, 1, 1, color: [255, 255, 255])
  end

  describe "Image.rotate/3 options" do
    test ":interpolate selects an interpolator from the public vocabulary" do
      image = white_dot(20, 20, 2, 3)

      for interpolator <- [:nearest, :bilinear, :bicubic, :lbb, :nohalo, :vsqbs] do
        assert {:ok, %Vimage{}} = Image.rotate(image, 45, interpolate: interpolator)
      end
    end

    test "rejects an unknown :interpolate value" do
      image = white_dot(20, 20, 2, 3)

      assert {:error, %Image.Error{reason: :invalid_option, value: {:interpolate, :unknown}}} =
               Image.rotate(image, 45, interpolate: :unknown)
    end

    test "rejects an unknown option" do
      image = white_dot(20, 20, 2, 3)

      assert {:error, %Image.Error{reason: :invalid_option, value: {:not_an_option, 1}}} =
               Image.rotate(image, 45, not_an_option: 1)
    end

    test "routes :background through to_pixel and fills the exposed canvas with it" do
      # A four-element (RGBA) background also exercises the alpha case the
      # original API could not express.
      image =
        Image.new!(20, 20, color: [0, 0, 0, 255])
        |> Image.Draw.rect!(2, 3, 1, 1, color: [255, 255, 255, 255])

      {:ok, result} = Image.rotate(image, 45, background: [10, 20, 30, 255])
      assert Image.bands(result) == 4
      assert Image.get_pixel!(result, 0, 0) == [10, 20, 30, 255]
    end

    test "accepts :average as the :background fill" do
      image = white_dot(20, 20, 2, 3)
      assert {:ok, %Vimage{}} = Image.rotate(image, 45, background: :average)
    end

    test "resolves :average against an image with an alpha band" do
      image = Image.new!(20, 20, color: [10, 20, 30, 255])

      assert {:ok, result} = Image.rotate(image, 45, background: :average)
      assert Image.bands(result) == 4
      assert Image.get_pixel!(result, 0, 0) == [10, 20, 30, 255]
    end

    test "rejects an invalid :background" do
      image = white_dot(20, 20, 2, 3)
      assert {:error, _reason} = Image.rotate(image, 45, background: :not_a_colour)
    end

    test "defaults :interpolate to bilinear and injects no :background" do
      image = white_dot(20, 20, 2, 3)
      {:ok, options} = Image.Options.Rotate.validate_options(image, [])

      assert %Vix.Vips.Interpolate{} = Keyword.get(options, :interpolate)
      # No :background is injected. libvips uses its native all-zeros fill.
      refute Keyword.has_key?(options, :background)
    end

    test "the default fill is transparent for alpha images" do
      image =
        Image.new!(20, 20, color: [0, 0, 0, 255])
        |> Image.Draw.rect!(2, 3, 1, 1, color: [255, 255, 255, 255])

      {:ok, rotated} = Image.rotate(image, 45)
      assert Image.get_pixel!(rotated, 0, 0) == [0, 0, 0, 0]
    end

    test "a nil :background is treated as unset and falls back to the default" do
      image = Image.new!(20, 20, color: [0, 0, 0, 255])

      {:ok, rotated} = Image.rotate(image, 45, background: nil)
      # falls back to the native default -> transparent corner
      assert Image.get_pixel!(rotated, 0, 0) == [0, 0, 0, 0]
    end

    test "rotate!/3 raises on error" do
      image = white_dot(20, 20, 2, 3)
      assert_raise Image.Error, fn -> Image.rotate!(image, 45, interpolate: :unknown) end
    end

    test "a 90-degree rotation still uses the discrete path despite options" do
      image = white_dot(20, 20, 2, 3)
      # No crash even though :interpolate/:background are resolved but unused.
      assert {:ok, %Vimage{}} = Image.rotate(image, 90, interpolate: :nearest, background: :red)
    end

    test "a partially transparent :background fill is reproduced exactly" do
      image = Image.new!(20, 20, color: [255, 0, 0, 255])

      {:ok, result} = Image.rotate(image, 45, background: [10, 20, 30, 40])

      # Corner is exposed canvas, center is source content.
      assert Image.get_pixel!(result, 1, 1) == [10, 20, 30, 40]
      assert Image.band_format(result) == Image.band_format(image)

      {width, height, 4} = Image.shape(result)
      assert Image.get_pixel!(result, div(width, 2), div(height, 2)) == [255, 0, 0, 255]
    end
  end

  describe "rotate/3 and rotate!/3" do
    test "discrete rotation by 90 degrees swaps dimensions" do
      image = Image.new!(20, 40, color: :white)

      assert {:ok, rotated} = Image.rotate(image, 90)
      assert Image.width(rotated) == 40
      assert Image.height(rotated) == 20
    end

    test "rotation by 180 degrees preserves dimensions" do
      image = Image.new!(20, 40, color: :white)

      assert {:ok, rotated} = Image.rotate(image, 180)
      assert Image.width(rotated) == 20
      assert Image.height(rotated) == 40
    end

    test "arbitrary angle rotation enlarges the canvas" do
      image = Image.new!(20, 20, color: :white)

      assert {:ok, rotated} = Image.rotate(image, 45)
      assert Image.width(rotated) > 20
      assert Image.height(rotated) > 20
    end

    test "rotation with a background color" do
      image = Image.new!(20, 20, color: :white)

      assert {:ok, rotated} = Image.rotate(image, 45, background: :red)
      assert Image.get_pixel!(rotated, 0, 0) == [255, 0, 0]
    end

    test "returns an error for an invalid option" do
      image = Image.new!(20, 20, color: :white)

      assert {:error, %Image.Error{}} = Image.rotate(image, 45, interpolate: :invalid)
    end

    test "rotate!/3 returns an image" do
      image = Image.new!(20, 40, color: :white)

      rotated = Image.rotate!(image, 90)
      assert Image.width(rotated) == 40
    end

    test "rotate!/3 raises for an invalid option" do
      image = Image.new!(20, 20, color: :white)

      assert_raise Image.Error, fn ->
        Image.rotate!(image, 45, interpolate: :invalid)
      end
    end
  end

  describe "autorotate/1 and autorotate!/1" do
    test "autorotates an image with EXIF orientation" do
      image = Image.open!(image_path("Kip_small_rotated.jpg"), access: :random)

      assert {:ok, {rotated, flags}} = Image.autorotate(image)
      assert %Vimage{} = rotated
      assert flags[:angle] in [0, 90, 180, 270]
      assert is_boolean(flags[:flip])
    end

    test "autorotate!/1 returns an image" do
      image = Image.open!(image_path("Kip_small_rotated.jpg"), access: :random)

      assert %Vimage{} = Image.autorotate!(image)
    end
  end

  describe "set_orientation/2 and set_orientation!/2" do
    setup do
      %{
        hk: Image.open!(image_path("Hong-Kong-2015-07-1998.jpg"))
      }
    end

    test "writes the EXIF orientation header", %{hk: image} do
      {:ok, with_o} = Image.set_orientation(image, 6)
      assert Vix.Vips.Image.header_value(with_o, "orientation") == {:ok, 6}
    end

    test "leaves pixels untouched", %{hk: image} do
      orig = Image.get_pixel!(image, 100, 100)
      {:ok, with_o} = Image.set_orientation(image, 8)
      assert Image.get_pixel!(with_o, 100, 100) == orig
    end

    test "returns an error for out-of-range orientations", %{hk: image} do
      assert {:error, %Image.Error{reason: :invalid_argument, value: 0}} =
               Image.set_orientation(image, 0)

      assert {:error, %Image.Error{reason: :invalid_argument, value: 9}} =
               Image.set_orientation(image, 9)
    end

    test "returns an error for an orientation of the wrong type", %{hk: image} do
      for orientation <- [nil, "", :"", :bad, [1], %{}] do
        assert {:error, %Image.Error{reason: :invalid_argument, value: ^orientation}} =
                 Image.set_orientation(image, orientation),
               "#{inspect(orientation)} was not rejected"
      end
    end

    test "set_orientation!/2 raises Image.Error, not FunctionClauseError", %{hk: image} do
      assert_raise Image.Error, fn -> Image.set_orientation!(image, 0) end
    end
  end
end
