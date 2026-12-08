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

  describe "a function that delegates names itself, not the function it calls" do
    test "Image.center_crop/3", %{image: image} do
      assert {:error, %Image.Error{reason: :crop_too_large, operation: :center_crop}} =
               Image.center_crop(image, 100, 100)
    end

    test "Image.find_trim/2 and Image.trim/2", %{image: image} do
      assert {:error, %Image.Error{reason: :nothing_to_trim, operation: :find_trim}} =
               Image.find_trim(image)

      assert {:error, %Image.Error{reason: :invalid_option, operation: :find_trim}} =
               Image.find_trim(image, background: "not a color")

      assert {:error, %Image.Error{reason: :nothing_to_trim, operation: :trim}} =
               Image.trim(image)
    end

    test "Image.replace_color/2", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_option, operation: :replace_color}} =
               Image.replace_color(image, color: "not a color")
    end

    test "Image.shear/4 and Image.translate/4", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_option, operation: :shear}} =
               Image.shear(image, 0.1, 0.1, bogus: 1)

      assert {:error, %Image.Error{reason: :invalid_option, operation: :translate}} =
               Image.translate(image, 1, 1, bogus: 1)
    end

    test "Image.with_band_format/3", %{image: image} do
      assert {:error, %Image.Error{reason: :unknown_band_format, operation: :with_band_format}} =
               Image.with_band_format(image, :nope, &{:ok, &1})
    end

    test "Image.Histogram.as_image/2", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_option, operation: :histogram_as_image}} =
               Image.Histogram.as_image(image, bogus: 1)
    end

    test "Image.Text background functions", %{image: image} do
      assert {:error, %Image.Error{operation: :add_background}} =
               Image.Text.add_background(image, background_fill_color: "not a color")

      assert {:error, %Image.Error{operation: :add_background_padding}} =
               Image.Text.add_background_padding(image, background_fill_color: "not a color")

      assert {:error, %Image.Error{operation: :add_background_border}} =
               Image.Text.add_background_border(image, bogus: 1)
    end

    test "Image.BackgroundColor.resolve/2", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_color, operation: :resolve}} =
               Image.BackgroundColor.resolve(image, "not a color")

      assert {:error, %Image.Error{reason: :invalid_background, operation: :resolve}} =
               Image.BackgroundColor.resolve(image, {:red, bogus: 1})
    end

    test "Image.Blurhash.encode/2" do
      assert {:error, %Image.Error{reason: :wrong_band_count, operation: :blurhash_encode}} =
               Image.Blurhash.encode(Image.new!(4, 4, bands: 4))
    end

    test "Image.k_means/2 and Image.reduce_colors/2 report an unknown option as {key, value}",
         %{image: image} do
      assert {:error, %Image.Error{operation: :k_means, value: {:bogus, 1}}} =
               Image.k_means(image, bogus: 1)

      assert {:error, %Image.Error{operation: :reduce_colors, value: {:bogus, 1}}} =
               Image.reduce_colors(image, bogus: 1)
    end

    @tag :video
    test "Image.Video.image_from_video/2" do
      {:ok, video} = Image.Video.open("./test/support/video/video_sample.mp4")

      assert {:error, %Image.Error{operation: :image_from_video}} =
               Image.Video.image_from_video(video, frame: -1)

      Image.Video.close(video)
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
