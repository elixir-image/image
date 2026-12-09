defmodule Image.Resize.Test do
  use ExUnit.Case, async: true
  import Image.TestSupport

  setup do
    image = image_path("Kamchatka-2019-8754.jpg")
    {:ok, image} = Image.open(image, access: :random)

    {:ok, %{image: image}}
  end

  describe "thumbnail/3" do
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
end
