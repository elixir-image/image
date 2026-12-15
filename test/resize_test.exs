defmodule Image.Resize.Test do
  use ExUnit.Case, async: true

  import Image.TestSupport

  setup do
    image = image_path("Kamchatka-2019-8754.jpg")
    {:ok, image} = Image.open(image, access: :random)

    {:ok, %{image: image}}
  end

  describe "thumbnail/3" do
    @tag :heic
    test "thumbnails a HEIC file from its path" do
      assert {:ok, thumbnail} = Image.thumbnail(image_path("aircraft.HEIC"), 64)
      assert Image.shape(thumbnail) == {64, 48, 3}
      assert {:ok, [_red, _green, _blue]} = Image.get_pixel(thumbnail, 32, 24)
    end

    test "Resize to fit", %{image: image} do
      validate_path = validate_path("resize/kamchatka_fit.png")

      {:ok, resized} = Image.thumbnail(image, 200)

      assert_images_equal resized, validate_path
    end

    test "Resize to fill with attention crop", %{image: image} do
      validate_path = validate_path("resize/kamchatka_fill.png")

      {:ok, resized} = Image.thumbnail(image, 200, height: 50, crop: :attention)

      assert_images_equal(resized, validate_path)
    end

    test "Resize to fill with low crop", %{image: image} do
      validate_path = validate_path("resize/kamchatka_fill_low.png")

      {:ok, resized} = Image.thumbnail(image, 200, height: 50, crop: :low)

      assert_images_equal(resized, validate_path)
    end

    test "Resize to fill with high crop", %{image: image} do
      validate_path = validate_path("resize/kamchatka_fill_high.png")

      {:ok, resized} = Image.thumbnail(image, 200, height: 50, crop: :high)

      assert_images_equal(resized, validate_path)
    end

    test "Resize to fill with center crop", %{image: image} do
      validate_path = validate_path("resize/kamchatka_fill_center.png")

      {:ok, resized} = Image.thumbnail(image, 200, height: 50, crop: :center)

      assert_images_equal(resized, validate_path)
    end

    test "Returns an error tuple if path is not found" do
      assert {:error, %Image.Error{reason: :enoent}} =
               Image.thumbnail("some-non-existing-path", 200)
    end

    test "Resize to fill with none crop", %{image: image} do
      validate_path = validate_path("resize/kamchatka_fill_none.png")

      {:ok, resized} = Image.thumbnail(image, 200, height: 50, crop: :none)

      assert_images_equal(resized, validate_path)
    end

    @tag :tmp_dir
    test "fail_on: :truncated refuses a file cut short", %{tmp_dir: tmp_dir} do
      whole = File.read!(image_path("Hong-Kong-2015-07-1998.jpg"))
      path = Path.join(tmp_dir, "truncated.jpg")
      File.write!(path, binary_part(whole, 0, div(byte_size(whole) * 95, 100)))

      {:ok, lenient} = Image.thumbnail(path, 200)
      assert {:ok, _png} = Image.write(lenient, :memory, suffix: ".png")

      {:ok, strict} = Image.thumbnail(path, 200, fail_on: :truncated)
      assert {:error, _reason} = Image.write(strict, :memory, suffix: ".png")
    end

    test "fail_on with resize, crop and an export profile matches libvips' thumbnail" do
      path = image_path("Hong-Kong-2015-07-1998.jpg")

      {:ok, thumbnail} =
        Image.thumbnail(path, 300,
          fail_on: :truncated,
          resize: :down,
          crop: :center,
          height: 200,
          export_icc_profile: :srgb
        )

      {:ok, expected} =
        Vix.Vips.Operation.thumbnail(path, 300,
          height: 200,
          "fail-on": :VIPS_FAIL_ON_TRUNCATED,
          size: :VIPS_SIZE_DOWN,
          crop: :VIPS_INTERESTING_CENTRE,
          "export-profile": "srgb"
        )

      assert Image.shape(thumbnail) == {300, 200, 3}
      assert_images_equal(thumbnail, expected)
    end

    test "an unknown fail_on is an error" do
      assert {:error, %Image.Error{reason: :invalid_option, value: {:fail_on, :never}}} =
               Image.thumbnail(image_path("Kip_small.jpg"), 100, fail_on: :never)
    end
  end

  describe "thumbnail!/3" do
    test "Resize to fit", %{image: image} do
      validate_path = validate_path("resize/kamchatka_fit.png")

      resized = Image.thumbnail!(image, 200)

      assert_images_equal resized, validate_path
    end

    test "Resize to fill with attention crop", %{image: image} do
      validate_path = validate_path("resize/kamchatka_fill.png")

      resized = Image.thumbnail!(image, 200, height: 50, crop: :attention)

      assert_images_equal(resized, validate_path)
    end

    test "Resize to fill with low crop", %{image: image} do
      validate_path = validate_path("resize/kamchatka_fill_low.png")

      resized = Image.thumbnail!(image, 200, height: 50, crop: :low)

      assert_images_equal(resized, validate_path)
    end

    test "Resize to fill with high crop", %{image: image} do
      validate_path = validate_path("resize/kamchatka_fill_high.png")

      resized = Image.thumbnail!(image, 200, height: 50, crop: :high)

      assert_images_equal(resized, validate_path)
    end

    test "Resize to fill with center crop", %{image: image} do
      validate_path = validate_path("resize/kamchatka_fill_center.png")

      resized = Image.thumbnail!(image, 200, height: 50, crop: :center)

      assert_images_equal(resized, validate_path)
    end

    test "Raises if path is not found" do
      assert_raise Image.Error, fn ->
        Image.thumbnail!("some-non-existing-path", 200)
      end
    end

    test "Resize to fill with none crop", %{image: image} do
      validate_path = validate_path("resize/kamchatka_fill_none.png")

      resized = Image.thumbnail!(image, 200, height: 50, crop: :none)

      assert_images_equal(resized, validate_path)
    end

    test "Resize image with alpha" do
      image_path = image_path("penguin_with_alpha.png")
      validate_path = validate_path("resize/penguin_with_alpha.png")

      {:ok, image} = Image.open(image_path)
      {:ok, resized} = Image.resize(image, 1.5)

      # Image.write!(resized, validate_path)
      assert_images_equal(resized, validate_path)
    end

    test "with a WxH string" do
      image = Image.open!(image_path("Kip_small.jpg"))
      thumb = Image.thumbnail!(image, "50x50")
      assert Image.width(thumb) <= 50
    end

    test "with a single dimension string" do
      image = Image.open!(image_path("Kip_small.jpg"))
      assert %Vix.Vips.Image{} = Image.thumbnail!(image, "50")
    end

    test "raises with invalid dimensions" do
      image = Image.open!(image_path("Kip_small.jpg"))

      assert_raise Image.Error, fn ->
        Image.thumbnail!(image, "notxnumbers")
      end
    end
  end

  describe "thumbnail!/3 bang contract" do
    # Regression: thumbnail! either returned {:error, _} (dimension-string
    # clause had no else) or raised WithClauseError (path clause only matched
    # %Image.Error{} reasons) instead of raising Image.Error.

    test "raises for an invalid dimension string" do
      image = Image.new!(100, 100, color: :red)

      assert_raise Image.Error, ~r/Invalid dimensions/, fn ->
        Image.thumbnail!(image, "axb")
      end
    end

    test "raises for an invalid option with a path source" do
      assert_raise Image.Error, ~r/Invalid Image.thumbnail option/, fn ->
        Image.thumbnail!(image_path("Kip_small.jpg"), 50, bad_option: 1)
      end
    end

    test "raises for a non-existent path" do
      assert_raise Image.Error, fn ->
        Image.thumbnail!("does/not/exist.jpg", 50)
      end
    end

    test "raises Image.Error for a stream" do
      assert_raise Image.Error, ~r/Invalid image/, fn ->
        Image.thumbnail!(File.stream!(image_path("Kip_small.jpg"), 2048), 50)
      end
    end
  end

  # Regression: a stream, any other non-image term, or a length that is not a
  # positive integer raised FunctionClauseError.
  describe "thumbnail/3 invalid arguments" do
    test "returns an error for a stream, with a length or dimensions" do
      stream = File.stream!(image_path("Kip_small.jpg"), 2048)

      assert {:error, %Image.Error{reason: :invalid_argument, value: ^stream}} =
               Image.thumbnail(stream, 50)

      assert {:error, %Image.Error{reason: :invalid_argument}} = Image.thumbnail(stream, "50x50")
    end

    test "returns an error for a term that is not an image or a path" do
      for term <- [nil, 3, %{}, :""] do
        assert {:error, %Image.Error{reason: :invalid_argument, value: ^term}} =
                 Image.thumbnail(term, 50)
      end
    end

    test "returns an error for a length that is not a positive integer", %{image: image} do
      path = image_path("Kip_small.jpg")

      for image_or_path <- [image, path], length <- [0, -1, 1.5, nil, :""] do
        assert {:error, %Image.Error{reason: :invalid_argument, value: ^length}} =
                 Image.thumbnail(image_or_path, length)
      end
    end
  end

  describe "resize/3 and resize!/3" do
    test "resizes by a scale factor" do
      image = Image.new!(20, 20, color: :white)

      assert {:ok, resized} = Image.resize(image, 2.0)
      assert Image.width(resized) == 40
      assert Image.height(resized) == 40
    end

    test "downsizes by a scale factor" do
      image = Image.new!(20, 20, color: :white)

      assert {:ok, resized} = Image.resize(image, 0.5)
      assert Image.width(resized) == 10
      assert Image.height(resized) == 10
    end

    test "resizes with a vertical_scale option" do
      image = Image.new!(20, 20, color: :white)

      assert {:ok, resized} = Image.resize(image, 2.0, vertical_scale: 0.5)
      assert Image.width(resized) == 40
      assert Image.height(resized) == 10
    end

    test "resizes an image with an alpha band preserving the band format" do
      image = Image.open!(image_path("penguin_with_alpha.png"))

      assert {:ok, resized} = Image.resize(image, 0.5)
      assert Image.bands(resized) == 4
      assert Image.band_format(resized) == Image.band_format(image)
    end

    test "returns an error for an invalid option" do
      image = Image.new!(20, 20, color: :white)

      assert {:error, %Image.Error{}} = Image.resize(image, 2.0, interpolate: :invalid)
    end

    test "resize!/3 returns an image" do
      image = Image.new!(20, 20, color: :white)

      resized = Image.resize!(image, 2.0)
      assert Image.width(resized) == 40
    end

    test "resize!/3 raises on an invalid option" do
      image = Image.new!(20, 20, color: :white)

      assert_raise Image.Error, fn ->
        Image.resize!(image, 2.0, interpolate: :invalid)
      end
    end
  end

  describe "thumbnail/3 and thumbnail!/3" do
    test "thumbnails an image to a length" do
      image = Image.open!(image_path("Kip_small.jpg"))

      assert {:ok, thumb} = Image.thumbnail(image, 100)
      assert max(Image.width(thumb), Image.height(thumb)) == 100
    end

    test "thumbnails from a file path" do
      assert {:ok, thumb} = Image.thumbnail(image_path("Kip_small.jpg"), 100)
      assert max(Image.width(thumb), Image.height(thumb)) == 100
    end

    test "thumbnails from a non-existent path returns an error" do
      assert {:error, %Image.Error{}} = Image.thumbnail("does/not/exist.jpg", 100)
    end

    test "thumbnails with a dimension string" do
      image = Image.open!(image_path("Kip_small.jpg"))

      assert {:ok, thumb} = Image.thumbnail(image, "50x50", crop: :center)
      assert Image.width(thumb) == 50
      assert Image.height(thumb) == 50
    end

    test "thumbnails with a width-only dimension string" do
      image = Image.open!(image_path("Kip_small.jpg"))

      assert {:ok, thumb} = Image.thumbnail(image, "100")
      assert max(Image.width(thumb), Image.height(thumb)) == 100
    end

    test "thumbnails with an invalid dimension string returns an error" do
      image = Image.open!(image_path("Kip_small.jpg"))

      assert {:error, %Image.Error{}} = Image.thumbnail(image, "not_a_dimension")
    end

    test "thumbnail!/3 returns an image" do
      image = Image.open!(image_path("Kip_small.jpg"))

      thumb = Image.thumbnail!(image, 100)
      assert max(Image.width(thumb), Image.height(thumb)) == 100
    end

    test "thumbnail!/3 from a path returns an image" do
      thumb = Image.thumbnail!(image_path("Kip_small.jpg"), 100)
      assert max(Image.width(thumb), Image.height(thumb)) == 100
    end

    test "thumbnail!/3 raises for a non-existent path" do
      assert_raise Image.Error, fn ->
        Image.thumbnail!("does/not/exist.jpg", 100)
      end
    end

    test "thumbnail!/3 raises for an invalid dimension string" do
      image = Image.open!(image_path("Kip_small.jpg"))

      assert_raise Image.Error, fn ->
        Image.thumbnail!(image, "not_a_dimension")
      end
    end
  end
end
