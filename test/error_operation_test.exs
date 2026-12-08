defmodule Image.ErrorOperationTest do
  use ExUnit.Case, async: true

  # Every error the library builds names, in `:operation`, the function
  # that was called. A validator that several functions share names
  # itself when called directly and is overridden by the function that
  # called it.

  setup do
    {:ok, image: Image.new!(20, 20, color: :red)}
  end

  describe "Image.Pixel names its own functions" do
    test "to_pixel/3", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_color, operation: :to_pixel}} =
               Image.Pixel.to_pixel(image, "not a color")

      assert {:error, %Image.Error{reason: :unsupported_interpretation, operation: :to_pixel}} =
               Image.Pixel.to_pixel(Image.new!(4, 4, colorspace: :fourier), :red)
    end

    test "to_srgb/1, alpha_for/2, put_alpha/3 and opacity_fraction/1", %{image: image} do
      assert {:error, %Image.Error{operation: :to_srgb}} = Image.Pixel.to_srgb("not a color")
      assert {:error, %Image.Error{operation: :alpha_for}} = Image.Pixel.alpha_for(image, 2.0)

      assert {:error, %Image.Error{operation: :put_alpha}} =
               Image.Pixel.put_alpha([0, 0, 0], image, 2.0)

      assert {:error, %Image.Error{operation: :opacity_fraction}} =
               Image.Pixel.opacity_fraction(2.0)
    end
  end

  describe "an options module names its function for errors from shared validators" do
    test "a bad color in Image.Draw", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_color, operation: :circle}} =
               Image.Draw.circle(image, 5, 5, 3, color: "not a color")
    end

    test "a bad background in Image.embed/4", %{image: image} do
      assert {:error, %Image.Error{operation: :embed}} =
               Image.embed(image, 30, 30, background: "not a color")
    end

    test "a bad extend mode in Image.embed/4", %{image: image} do
      assert {:error, %Image.Error{operation: :embed}} =
               Image.embed(image, 30, 30, extend_mode: :nope)
    end
  end

  describe "shared validators called directly name themselves" do
    test "enum validators" do
      assert {:error, %Image.Error{operation: :validate_band_format}} =
               Image.BandFormat.validate(:nope)

      assert {:error, %Image.Error{operation: :validate_blend_mode}} =
               Image.BlendMode.validate_blend_mode(:nope)

      assert {:error, %Image.Error{operation: :validate_combine_mode}} =
               Image.CombineMode.validate(:nope)

      assert {:error, %Image.Error{operation: :validate_extend}} =
               Image.ExtendMode.validate_extend(:nope)

      assert {:error, %Image.Error{operation: :validate_interpretation}} =
               Image.Interpretation.validate_interpretation(:nope)

      assert {:error, %Image.Error{operation: :validate_kernel}} =
               Image.Kernel.validate_kernel(:nope)
    end
  end

  describe "functions name themselves" do
    test "a bad background in Image.flatten/2" do
      image = Image.new!(4, 4, color: [255, 0, 0, 128])

      assert {:error, %Image.Error{operation: :flatten}} =
               Image.flatten(image, background: "not a color")
    end

    test "positional argument errors", %{image: image} do
      assert {:error, %Image.Error{operation: :rotate}} = Image.rotate(image, :nope)
      assert {:error, %Image.Error{operation: :gamma}} = Image.gamma(image, -1)
      assert {:error, %Image.Error{operation: :join_bands}} = Image.join_bands([])
      assert {:error, %Image.Error{operation: :from_svg}} = Image.from_svg(:nope)
    end

    test "Image.to_colorspace/3", %{image: image} do
      assert {:error, %Image.Error{operation: :to_colorspace, value: :nope}} =
               Image.to_colorspace(image, :nope)

      assert {:error, %Image.Error{operation: :to_colorspace, value: {:intent, :nope}}} =
               Image.to_colorspace(image, :srgb, intent: :nope)

      assert {:error, %Image.Error{operation: :to_colorspace, value: {:depth, 12}}} =
               Image.to_colorspace(image, :srgb, depth: 12)
    end

    test "Image.dominant_color/2 reports an unknown method as an invalid option", %{image: image} do
      assert {:error,
              %Image.Error{
                reason: :invalid_option,
                operation: :dominant_color,
                value: {:method, :nope}
              }} =
               Image.dominant_color(image, method: :nope)
    end

    test "Image.warp_perspective/4 with a bad quadrilateral", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_quadrilateral, operation: :warp_perspective}} =
               Image.warp_perspective(image, [{0, 0}], [{0, 0}])
    end

    test "Image.map_join_pages/2 without a page height" do
      image = Image.open!("./test/support/images/animated.webp")

      assert {:error, %Image.Error{reason: :missing_page_height, operation: :map_join_pages}} =
               Image.map_join_pages(image, &{:ok, &1})
    end

    test "Image.thumbnail/3 and Image.avatar/2 with a missing file" do
      assert {:error, %Image.Error{reason: :enoent, operation: :thumbnail}} =
               Image.thumbnail("/no/such/file.jpg", 10)

      assert {:error, %Image.Error{reason: :enoent, operation: :avatar}} =
               Image.avatar("/no/such/file.jpg")
    end

    test "Image.Math operators", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_argument, operation: :add}} =
               Image.Math.add(image, :nope)
    end

    test "Image.Blurhash.decode/3" do
      assert {:error, %Image.Error{reason: :invalid_blurhash, operation: :blurhash_decode}} =
               Image.Blurhash.decode("nonsense", 10, 10)

      assert {:error, %Image.Error{operation: :blurhash_decode}} =
               Image.Blurhash.decode("nonsense", 0, 10)
    end
  end

  describe "Image.YUV" do
    test "decode/4 with too little data" do
      assert {:error, %Image.Error{reason: :invalid_yuv_data, operation: :yuv_decode}} =
               Image.YUV.decode(<<1, 2, 3>>, 8, 8, :C444)
    end

    test "new_from_binary/4 names itself" do
      assert {:error, %Image.Error{operation: :yuv_new_from_binary}} =
               Image.YUV.new_from_binary(<<1, 2, 3>>, 8, 8, :C444)
    end

    test "new_from_file/4 returns an Image.Error for a missing file" do
      assert {:error,
              %Image.Error{reason: :enoent, operation: :yuv_new_from_file, path: "/no/such.yuv"}} =
               Image.YUV.new_from_file("/no/such.yuv", 8, 8, :C444)
    end

    test "write_to_file/3 returns an Image.Error when the file cannot be written", %{image: image} do
      assert {:error, %Image.Error{operation: :yuv_write_to_file}} =
               Image.YUV.write_to_file(image, "/no/such/dir/out.yuv", :C444)
    end
  end
end
