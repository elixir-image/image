defmodule Image.ChromaKey.Test do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Vix.Vips.Image, as: Vimage

  setup do
    Temp.track!()
    dir = Temp.mkdir!()
    {:ok, %{dir: dir}}
  end

  # A green base with a red square composed at (15, 15) gives a
  # scene with a known chroma (green) background and a known
  # foreground color for chroma and replacement tests.
  defp scene do
    base = Image.new!(40, 40, color: :green)
    foreground = Image.new!(10, 10, color: :red)

    base
    |> Image.compose!(foreground, x: 15, y: 15)
    |> Image.flatten!()
  end

  test "Chroma Key an image", %{dir: dir} do
    image = image_path("chroma_key/greenscreen.jpg")
    validate_path = validate_path("chroma_key/person.jpg")

    {:ok, image} = Vimage.new_from_file(image)
    {:ok, meme} = Image.chroma_key(image)

    out_path = Temp.path!(suffix: ".jpg", basedir: dir)
    assert :ok = Vimage.write_to_file(meme, out_path)

    # Image.write!(meme, validate_path)
    assert_images_equal out_path, validate_path
  end

  describe "strategy selection" do
    setup do
      {:ok, %{image: Image.new!(10, 10, color: [0, 255, 0])}}
    end

    test "no strategy options selects the threshold strategy", %{image: image} do
      assert {:ok, %{strategy: :threshold, color: :auto, threshold: 20}} =
               Image.Options.ChromaKey.validate_options(image, [])
    end

    test ":color and :threshold select the threshold strategy", %{image: image} do
      assert {:ok, %{strategy: :threshold, color: [0, 255, 0], threshold: 30}} =
               Image.Options.ChromaKey.validate_options(image, color: [0, 255, 0], threshold: 30)
    end

    test ":greater_than and :less_than select the color range strategy", %{image: image} do
      assert {:ok, %{strategy: :range, greater_than: [0, 200, 0], less_than: [50, 255, 50]}} =
               Image.Options.ChromaKey.validate_options(image,
                 greater_than: [0, 200, 0],
                 less_than: [50, 255, 50]
               )
    end

    test "options from both strategies are an error", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_option} = error} =
               Image.chroma_mask(image,
                 color: [0, 255, 0],
                 threshold: 30,
                 greater_than: [0, 200, 0],
                 less_than: [50, 255, 50]
               )

      assert error.value == [:color, :threshold, :greater_than, :less_than]
    end

    test ":threshold combined with a complete color range is an error", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_option} = error} =
               Image.chroma_mask(image,
                 threshold: 30,
                 greater_than: [0, 200, 0],
                 less_than: [50, 255, 50]
               )

      assert error.value == [:threshold, :greater_than, :less_than]
    end

    test ":greater_than without :less_than is an error", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_option} = error} =
               Image.chroma_mask(image, greater_than: [0, 200, 0])

      assert error.value == [:greater_than]
    end

    test ":less_than without :greater_than is an error", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_option} = error} =
               Image.chroma_mask(image, less_than: [50, 255, 50])

      assert error.value == [:less_than]
    end

    test "chroma_key/2 reports the strategy conflict", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_option}} =
               Image.chroma_key(image, color: [0, 255, 0], greater_than: [0, 200, 0])
    end

    test "chroma_mask!/2 raises on an incomplete color range", %{image: image} do
      assert_raise Image.Error, fn -> Image.chroma_mask!(image, less_than: [50, 255, 50]) end
    end

    test "the strategy is resolved before the option values are validated", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_option, value: [:greater_than]}} =
               Image.chroma_mask(image, greater_than: :not_a_color)
    end
  end

  describe "unknown options" do
    setup do
      {:ok, %{image: Image.new!(10, 10, color: [0, 255, 0])}}
    end

    test "an unknown option is an error", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_option, value: {:unknown, 1}}} =
               Image.chroma_mask(image, unknown: 1)
    end
  end

  describe "color range bounds" do
    test ":greater_than is the lower bound and :less_than the upper bound" do
      dark = Image.new!(1, 1, color: [0, 0, 0])
      mid = Image.new!(1, 1, color: [100, 100, 100])
      light = Image.new!(1, 1, color: [200, 200, 200])

      {:ok, image} = Image.join([dark, mid, light], across: 3)

      {:ok, mask} =
        Image.chroma_mask(image, greater_than: [50, 50, 50], less_than: [150, 150, 150])

      # Only the pixel inside the range is masked out. The mask keeps (255)
      # everything outside it.
      assert Enum.map(0..2, &Image.get_pixel!(mask, &1, 0)) == [[255], [0], [255]]
    end
  end

  describe "Image.chroma_color/1, chroma_mask/2 and chroma_key/2" do
    test "chroma_color/1 samples the top left of the image" do
      assert Image.chroma_color(scene()) == {:ok, [0, 128, 0]}
    end

    test "chroma_color!/1 returns the color unwrapped" do
      assert Image.chroma_color!(scene()) == [0, 128, 0]
    end

    test "chroma_color!/1 raises when chroma_color/1 errors" do
      # JPEG with a readable header, but truncated so opening it
      # succeeds, but reading pixels fails
      whole = File.read!(image_path("Hong-Kong-2015-07-1998.jpg"))
      image = Image.from_binary!(binary_part(whole, 0, div(byte_size(whole), 2)))

      assert_raise Image.Error, fn -> Image.chroma_color!(image) end
    end

    test "chroma_mask/2 with the default :auto color masks the background" do
      assert {:ok, mask} = Image.chroma_mask(scene())

      assert Image.bands(mask) == 1
      assert Image.get_pixel!(mask, 0, 0) == [0]
      assert Image.get_pixel!(mask, 20, 20) == [255]
    end

    test "chroma_mask/2 with an explicit color and threshold" do
      assert {:ok, mask} = Image.chroma_mask(scene(), color: :green, threshold: 20)

      assert Image.get_pixel!(mask, 0, 0) == [0]
      assert Image.get_pixel!(mask, 20, 20) == [255]
    end

    test "chroma_mask/2 with a color range" do
      assert {:ok, mask} =
               Image.chroma_mask(scene(),
                 greater_than: [0, 100, 0],
                 less_than: [50, 255, 50]
               )

      assert Image.bands(mask) == 1
      assert Image.get_pixel!(mask, 20, 20) == [255]
    end

    test "chroma_mask/2 returns an error for an invalid threshold" do
      assert {:error, %Image.Error{reason: :invalid_option}} =
               Image.chroma_mask(scene(), threshold: -5)
    end

    test "chroma_mask!/2 raises for an invalid option" do
      assert_raise Image.Error, fn ->
        Image.chroma_mask!(scene(), color: :bogus_color)
      end
    end

    test "chroma_key/2 adds an alpha band masking the chroma color" do
      assert {:ok, keyed} = Image.chroma_key(scene(), color: :green, threshold: 20)

      assert Image.bands(keyed) == 4
      assert Image.get_pixel!(keyed, 0, 0) == [0, 128, 0, 0]
      assert Image.get_pixel!(keyed, 20, 20) == [255, 0, 0, 255]
    end

    test "chroma_key/2 returns an error for an invalid option" do
      assert {:error, %Image.Error{reason: :invalid_option}} =
               Image.chroma_key(scene(), color: :bogus_color)
    end

    test "chroma_key!/2 returns an image" do
      assert %Vimage{} = Image.chroma_key!(scene())
    end

    test "chroma_key!/2 raises for an invalid option" do
      assert_raise Image.Error, fn ->
        Image.chroma_key!(scene(), threshold: -1)
      end
    end

    test "chroma_mask!/2 with default options" do
      image = Image.open!(image_path("chroma_key/greenscreen.jpg"))
      assert %Vimage{} = Image.chroma_mask!(image)
    end
  end

  describe "an image that is not 8-bit" do
    setup do
      image =
        100
        |> Image.new!(40, color: [40, 160, 90])
        |> Image.Draw.rect!(50, 0, 50, 40, color: [52, 170, 98])

      {:ok, image: image}
    end

    test "chroma_key/2 writes an alpha band for the format", %{image: image} do
      for {colorspace, opaque} <- [srgb: 255, rgb16: 65_535, scrgb: 1.0] do
        keyed =
          image
          |> Image.to_colorspace!(colorspace)
          |> Image.chroma_key!(threshold: 5)

        assert Image.colorspace(keyed) == colorspace
        assert List.last(Image.get_pixel!(keyed, 10, 20)) == 0
        assert List.last(Image.get_pixel!(keyed, 90, 20)) == opaque
      end
    end

    # The two halves are about 10 levels apart.
    test "the threshold counts 8-bit levels", %{image: image} do
      for colorspace <- [:srgb, :rgb16, :scrgb, :bw, :grey16],
          color <- [:auto, "#28a05a"],
          {threshold, right_half} <- [{5, [255]}, {20, [0]}],
          colorspace in [:srgb, :rgb16, :scrgb] or color == :auto do
        converted = Image.to_colorspace!(image, colorspace)
        mask = Image.chroma_mask!(converted, color: color, threshold: threshold)

        assert Image.get_pixel!(mask, 10, 20) == [0]
        assert Image.get_pixel!(mask, 90, 20) == right_half
      end
    end

    test "a color given as numbers is in the encoding of the image", %{image: image} do
      mask =
        image
        |> Image.to_colorspace!(:rgb16)
        |> Image.chroma_mask!(color: [40 * 257, 160 * 257, 90 * 257], threshold: 5)

      assert Image.get_pixel!(mask, 10, 20) == [0]
      assert Image.get_pixel!(mask, 90, 20) == [255]
    end
  end
end
