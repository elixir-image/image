defmodule Image.Options.Geometry.Test do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Vix.Vips.Image, as: Vimage

  setup_all do
    {:ok, image: Image.new!(20, 20, color: :red)}
  end

  describe "Image.resize/3 options" do
    test "with default options", %{image: image} do
      assert {:ok, resized} = Image.resize(image, 2.0)
      assert Image.width(resized) == 40
      assert Image.height(resized) == 40
    end

    test "with a valid :center option", %{image: image} do
      assert {:ok, %Vimage{}} = Image.resize(image, 0.5, center: true)
    end

    test "a falsy :center option is normalized", %{image: image} do
      assert {:ok, %Vimage{}} = Image.resize(image, 0.5, center: nil)
    end

    test "with a valid :interpolate kernel", %{image: image} do
      assert {:ok, %Vimage{}} = Image.resize(image, 2.0, interpolate: :cubic)
    end

    test "with a vips-form :interpolate kernel", %{image: image} do
      assert {:ok, %Vimage{}} = Image.resize(image, 2.0, interpolate: :VIPS_KERNEL_LINEAR)
    end

    test "with a valid :vertical_scale", %{image: image} do
      assert {:ok, resized} = Image.resize(image, 2.0, vertical_scale: 0.5)
      assert Image.width(resized) == 40
      assert Image.height(resized) == 10
    end

    test "with an unknown :interpolate kernel", %{image: image} do
      assert {:error, %Image.Error{}} = Image.resize(image, 2.0, interpolate: :bogus)
    end

    test "with an integer :vertical_scale", %{image: image} do
      assert {:error, %Image.Error{}} = Image.resize(image, 2.0, vertical_scale: 1)
    end

    test "with an unknown option", %{image: image} do
      assert {:error, %Image.Error{}} = Image.resize(image, 2.0, scale: 2)
    end
  end

  describe "Image.thumbnail/3 options" do
    test "with default options", %{image: image} do
      assert {:ok, thumb} = Image.thumbnail(image, 10)
      assert Image.width(thumb) == 10
    end

    test "from an image path" do
      # Kip_small.jpg is 300x328 so a length of 50 constrains the height.
      assert {:ok, thumb} = Image.thumbnail(image_path("Kip_small.jpg"), 50)
      assert Image.height(thumb) == 50
      assert Image.width(thumb) <= 50
    end

    test "with dimensions as a string", %{image: image} do
      assert {:ok, %Vimage{}} = Image.thumbnail(image, "10x10")
      assert {:ok, %Vimage{}} = Image.thumbnail(image, "10x")
      assert {:ok, %Vimage{}} = Image.thumbnail(image, "10")
    end

    test "with invalid string dimensions", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_argument, value: "axb", message: message}} =
               Image.thumbnail(image, "axb")

      assert message =~ "Invalid dimensions"
    end

    test "with a valid :autorotate", %{image: image} do
      assert {:ok, %Vimage{}} = Image.thumbnail(image, 10, autorotate: true)
    end

    test "with a valid :linear", %{image: image} do
      assert {:ok, %Vimage{}} = Image.thumbnail(image, 10, linear: true)
    end

    test "with a valid :resize", %{image: image} do
      assert {:ok, %Vimage{}} = Image.thumbnail(image, 10, resize: :down)
      assert {:ok, %Vimage{}} = Image.thumbnail(image, 10, resize: :force)
    end

    test "with a valid :intent", %{image: image} do
      assert {:ok, %Vimage{}} = Image.thumbnail(image, 10, intent: :perceptual)
    end

    test "with a valid :height", %{image: image} do
      assert {:ok, %Vimage{}} = Image.thumbnail(image, 10, height: 8)
    end

    test "with a valid :crop", %{image: image} do
      assert {:ok, %Vimage{}} = Image.thumbnail(image, 10, crop: :center)
      assert {:ok, %Vimage{}} = Image.thumbnail(image, 10, crop: :attention)
    end

    test "with each :fit mode", %{image: image} do
      assert {:ok, %Vimage{}} = Image.thumbnail(image, 10, fit: :fill)
      assert {:ok, %Vimage{}} = Image.thumbnail(image, 10, fit: :contain)
      assert {:ok, %Vimage{}} = Image.thumbnail(image, 10, fit: :cover)
    end

    test "with valid ICC profiles", %{image: image} do
      assert {:ok, %Vimage{}} =
               Image.thumbnail(image, 10, import_icc_profile: :srgb, export_icc_profile: :srgb)
    end

    test "with an invalid :resize", %{image: image} do
      assert {:error, %Image.Error{}} = Image.thumbnail(image, 10, resize: :sideways)
    end

    test "with an invalid :intent", %{image: image} do
      assert {:error, %Image.Error{}} = Image.thumbnail(image, 10, intent: :bogus)
    end

    test "with an invalid :crop", %{image: image} do
      assert {:error, %Image.Error{}} = Image.thumbnail(image, 10, crop: :bogus)
    end

    test "with a zero :height", %{image: image} do
      assert {:error, %Image.Error{}} = Image.thumbnail(image, 10, height: 0)
    end

    test "with a non-boolean :autorotate", %{image: image} do
      assert {:error, %Image.Error{}} = Image.thumbnail(image, 10, autorotate: "yes")
    end

    test "with a non-boolean :linear", %{image: image} do
      assert {:error, %Image.Error{}} = Image.thumbnail(image, 10, linear: 1)
    end

    test "with an unknown import ICC profile", %{image: image} do
      assert {:error, %Image.Error{message: message}} =
               Image.thumbnail(image, 10, import_icc_profile: "bogus.icc")

      assert message =~ "not known"
    end

    test "with an unknown export ICC profile", %{image: image} do
      assert {:error, %Image.Error{message: message}} =
               Image.thumbnail(image, 10, export_icc_profile: "bogus.icc")

      assert message =~ "not known"
    end

    test "with an unknown option", %{image: image} do
      assert {:error, %Image.Error{}} = Image.thumbnail(image, 10, scale: 2)
    end
  end

  describe "Image.crop/5 options" do
    test "with integer coordinates", %{image: image} do
      assert {:ok, cropped} = Image.crop(image, 2, 2, 10, 10)
      assert Image.width(cropped) == 10
      assert Image.height(cropped) == 10
    end

    test "with percentage coordinates", %{image: image} do
      assert {:ok, cropped} = Image.crop(image, 0.25, 0.25, 0.5, 0.5)
      assert Image.width(cropped) == 10
      assert Image.height(cropped) == 10
    end

    test "with symbolic :center and :middle", %{image: image} do
      assert {:ok, cropped} = Image.crop(image, :center, :middle, 10, 10)
      assert Image.width(cropped) == 10
    end

    test "with symbolic :left and :top", %{image: image} do
      assert {:ok, %Vimage{}} = Image.crop(image, :left, :top, 10, 10)
    end

    test "with symbolic :right and :bottom", %{image: image} do
      assert {:ok, %Vimage{}} = Image.crop(image, :right, :bottom, 10, 10)
    end

    test "with negative offsets", %{image: image} do
      assert {:ok, %Vimage{}} = Image.crop(image, -5, -5, 5, 5)
    end

    test "with a crop region larger than the image", %{image: image} do
      assert {:error, %Image.Error{reason: :crop_too_large, value: {100, 100}, message: message}} =
               Image.crop(image, 0, 0, 100, 100)

      assert message =~ "larger than the image"
    end

    test "with a zero width", %{image: image} do
      assert {:error, %Image.Error{}} = Image.crop(image, 0, 0, 0, 10)
    end

    test "with an out of range float left", %{image: image} do
      assert {:error, %Image.Error{message: message}} = Image.crop(image, 2.0, 0, 5, 5)
      assert message =~ "left"
    end

    test "with an invalid quadrilateral", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_quadrilateral, message: message}} =
               Image.crop(image, [{0, 0}, {5, 0}, {5, 5}])

      assert message =~ "Invalid crop bounding box"
    end

    test "normalize_box rejects invalid top and generic invalid combinations" do
      assert {:error, %Image.Error{}} =
               Image.Options.Crop.normalize_box({100, 100}, 0, :bogus, 10, 10)

      assert {:error, %Image.Error{}} =
               Image.Options.Crop.normalize_box({100, 100}, :bogus, :bogus, :x, :y)
    end

    test "validate_options passes unknown options through" do
      assert {:ok, []} = Image.Options.Crop.validate_options([])
      assert {:ok, [crop: :bogus]} = Image.Options.Crop.validate_options(crop: :bogus)
    end
  end

  describe "Image.trim/2 options" do
    setup %{image: _image} do
      base = Image.new!(40, 40, color: :white)
      dot = Image.new!(10, 10, color: :black)
      {:ok, composed} = Image.compose(base, dot, x: 15, y: 15)
      {:ok, flattened} = Image.flatten(composed)
      {:ok, trimmable: flattened}
    end

    test "with default options", %{trimmable: trimmable} do
      assert {:ok, trimmed} = Image.trim(trimmable)
      assert Image.width(trimmed) == 10
      assert Image.height(trimmed) == 10
    end

    test "with a named :background color", %{trimmable: trimmable} do
      assert {:ok, trimmed} = Image.trim(trimmable, background: :white)
      assert Image.width(trimmed) == 10
    end

    test "with a numeric :background color", %{trimmable: trimmable} do
      assert {:ok, %Vimage{}} = Image.trim(trimmable, background: [255, 255, 255])
    end

    test "with a valid :threshold", %{trimmable: trimmable} do
      assert {:ok, %Vimage{}} = Image.trim(trimmable, threshold: 20)
    end

    test "with an :alpha background" do
      dice = Image.open!(image_path("dice_transparent.png"))
      assert {:ok, %Vimage{}} = Image.trim(dice, background: :alpha)
    end

    test "with an invalid :background color", %{trimmable: trimmable} do
      assert {:error, %Image.Error{}} = Image.trim(trimmable, background: :not_a_color)
    end

    test "with a zero :threshold", %{trimmable: trimmable} do
      assert {:error, %Image.Error{}} = Image.trim(trimmable, threshold: 0)
    end

    test "with a negative :threshold", %{trimmable: trimmable} do
      assert {:error, %Image.Error{}} = Image.trim(trimmable, threshold: -5)
    end

    test "with an unknown option", %{trimmable: trimmable} do
      assert {:error, %Image.Error{}} = Image.trim(trimmable, tolerance: 5)
    end

    test "trim with :alpha background option" do
      assert {:ok, _} =
               Image.Options.Trim.validate_options(Image.new!(20, 20, color: [10, 20, 30, 255]),
                 background: :alpha
               )
    end

    test "trim with an explicit background on an alpha image strips the alpha band" do
      canvas = Image.new!(30, 30, color: [255, 0, 0, 255])
      assert {:ok, options} = Image.Options.Trim.validate_options(canvas, background: :red)
      assert options.background == [255, 0, 0]
    end
  end

  describe "Image.open/2 options" do
    test "with default options" do
      assert {:ok, %Vimage{}} = Image.open(image_path("Kip_small.jpg"))
    end

    test "with :access modes" do
      assert {:ok, %Vimage{}} = Image.open(image_path("Kip_small.jpg"), access: :sequential)
      assert {:ok, %Vimage{}} = Image.open(image_path("Kip_small.jpg"), access: :random)
    end

    test "with a valid :fail_on" do
      assert {:ok, %Vimage{}} = Image.open(image_path("Kip_small.jpg"), fail_on: :error)
      assert {:ok, %Vimage{}} = Image.open(image_path("Kip_small.jpg"), fail_on: :warning)
    end

    test "with a valid :shrink" do
      assert {:ok, image} = Image.open(image_path("Kip_small.jpg"), shrink: 2)
      assert Image.width(image) == 150
    end

    test "with a valid :page on a multi-page image" do
      assert {:ok, %Vimage{}} = Image.open(image_path("animated.webp"), page: 1)
    end

    test "with :pages as :all on a multi-page image" do
      assert {:ok, image} = Image.open(image_path("animated.webp"), pages: :all)
      assert Image.pages(image) > 1
    end

    test "with :pages as an integer" do
      assert {:ok, %Vimage{}} = Image.open(image_path("animated.webp"), pages: 2)
    end

    test "with a valid :scale on a webp image" do
      assert {:ok, %Vimage{}} = Image.open(image_path("animated.webp"), scale: 0.5)
      assert {:ok, %Vimage{}} = Image.open(image_path("animated.webp"), scale: 2)
    end

    test "with an invalid :access" do
      assert {:error, %Image.Error{}} = Image.open(image_path("Kip_small.jpg"), access: :bogus)
    end

    test "with an invalid :fail_on" do
      assert {:error, %Image.Error{}} =
               Image.open(image_path("Kip_small.jpg"), fail_on: :sometimes)
    end

    test "with a negative :page" do
      assert {:error, %Image.Error{}} = Image.open(image_path("animated.webp"), page: -1)
    end

    test "with an invalid :pages" do
      assert {:error, %Image.Error{}} = Image.open(image_path("animated.webp"), pages: 0)
    end

    test "with an out of range :shrink" do
      assert {:error, %Image.Error{}} = Image.open(image_path("Kip_small.jpg"), shrink: 0)
      assert {:error, %Image.Error{}} = Image.open(image_path("Kip_small.jpg"), shrink: 17)
    end

    test "with an invalid :scale" do
      assert {:error, %Image.Error{}} = Image.open(image_path("animated.webp"), scale: 0)
      assert {:error, %Image.Error{}} = Image.open(image_path("animated.webp"), scale: :big)
    end

    test "with the removed :autorotate option" do
      assert {:error, %Image.Error{message: message}} =
               Image.open(image_path("Kip_small.jpg"), autorotate: true)

      assert message =~ "no longer a supported option"
    end

    test "with an unknown option" do
      assert {:error, %Image.Error{}} = Image.open(image_path("Kip_small.jpg"), quality: 80)
    end
  end

  describe "Image.new/3 options" do
    test "with default options" do
      assert {:ok, image} = Image.new(20, 20)
      assert Image.width(image) == 20
      assert Image.bands(image) == 3
    end

    test "with a named :color" do
      assert {:ok, %Vimage{}} = Image.new(20, 20, color: :blue)
    end

    test "with a numeric list :color derives the band count" do
      assert {:ok, image} = Image.new(20, 20, color: [10, 20, 30, 255])
      assert Image.bands(image) == 4
    end

    test "with an integer :color" do
      assert {:ok, %Vimage{}} = Image.new(20, 20, color: 128)
    end

    test "with an explicit :bands" do
      assert {:ok, image} = Image.new(20, 20, bands: 4)
      assert Image.bands(image) == 4
    end

    test "with a valid :format" do
      assert {:ok, %Vimage{}} = Image.new(20, 20, format: {:u, 8})
    end

    test "with a valid :colorspace" do
      assert {:ok, %Vimage{}} = Image.new(20, 20, colorspace: :srgb)
    end

    test "with valid resolution and offset options" do
      assert {:ok, %Vimage{}} =
               Image.new(20, 20, x_res: 72, y_res: 72, x_offset: 1, y_offset: 1)
    end

    test "with an unknown :color name" do
      assert {:error, _reason} = Image.new(20, 20, color: :not_a_color)
    end

    test "with a negative :bands" do
      assert {:error, %Image.Error{message: message}} = Image.new(20, 20, bands: -1)
      assert message =~ "Invalid option"
    end

    test "with an invalid tuple :format" do
      assert {:error, %Image.Error{}} = Image.new(20, 20, format: {:x, 99})
    end

    test "with an invalid atom :format" do
      assert {:error, %Image.Error{}} = Image.new(20, 20, format: :bogus_format)
    end

    test "with an invalid :colorspace" do
      assert {:error, %Image.Error{}} = Image.new(20, 20, colorspace: :bogus)
    end

    test "with a negative :x_res" do
      assert {:error, %Image.Error{message: message}} = Image.new(20, 20, x_res: -1)
      assert message =~ "Invalid option"
    end

    test "with the removed :interpretation option" do
      assert {:error, %Image.Error{reason: :invalid_option, operation: :new} = error} =
               Image.new(20, 20, interpretation: :lab)

      assert error.value == {:interpretation, :lab}
    end

    # A named color is converted into the requested color space, in the
    # format libvips uses for it, and converts back to the same color.
    for {colorspace, format} <- [
          srgb: {:u, 8},
          lab: {:f, 32},
          lch: {:f, 32},
          labs: {:s, 16},
          cmc: {:f, 32},
          xyz: {:f, 32},
          yxy: {:f, 32},
          hsv: {:u, 8},
          oklab: {:f, 32},
          oklch: {:f, 32},
          scrgb: {:f, 32},
          rgb16: {:u, 16}
        ] do
      test "converts a named color into #{inspect(colorspace)}" do
        assert {:ok, image} = Image.new(3, 3, color: :red, colorspace: unquote(colorspace))
        assert Image.colorspace(image) == unquote(colorspace)
        assert Image.band_format(image) == unquote(Macro.escape(format))
        assert Image.bands(image) == 3
        assert rounded_srgb_pixel(image) == [255, 0, 0]
      end
    end

    test "converts a named color into :cmyk through the ICC profile" do
      assert {:ok, image} = Image.new(3, 3, color: :red, colorspace: :cmyk)
      assert Image.colorspace(image) == :cmyk
      assert Image.bands(image) == 4
      assert [red, green, blue] = rounded_srgb_pixel(image)
      assert red > 200 and green < 60 and blue < 60
    end

    test "converts a named color into :labq" do
      assert {:ok, image} = Image.new(3, 3, color: :red, colorspace: :labq)
      assert Image.colorspace(image) == :labq
      assert [red, green, blue] = rounded_srgb_pixel(image)
      assert red > 250 and green < 5 and blue < 20
    end

    test "converts a named color into the grey color spaces" do
      assert {:ok, bw} = Image.new(3, 3, color: :red, colorspace: :bw)
      assert {Image.bands(bw), Image.band_format(bw)} == {1, {:u, 8}}

      assert {:ok, grey16} = Image.new(3, 3, color: :red, colorspace: :grey16)
      assert {Image.bands(grey16), Image.band_format(grey16)} == {1, {:u, 16}}
    end

    test "keeps the alpha of a named color it converts" do
      assert {:ok, image} = Image.new(2, 2, color: "#ff000080", colorspace: :lab)
      assert {:ok, [l, a, b, alpha]} = Image.get_pixel(image, 0, 0)
      assert_in_delta l, 53.24, 0.1
      assert_in_delta a, 80.09, 0.1
      assert_in_delta b, 67.2, 0.1
      assert alpha == 128.0
    end

    test "returns an error for a named color with alpha in :labq" do
      assert {:error, %Image.Error{reason: :has_alpha_band, operation: :new}} =
               Image.new(2, 2, color: "#ff000080", colorspace: :labq)
    end

    test "uses an explicit :format for a converted named color" do
      assert {:ok, image} = Image.new(2, 2, color: :red, colorspace: :lab, format: {:u, 8})
      assert Image.band_format(image) == {:u, 8}
      assert {:ok, [53, 80, 67]} = Image.get_pixel(image, 0, 0)
    end

    test "uses a numeric :color as already encoded for the color space" do
      assert {:ok, image} = Image.new(2, 2, color: [50, 20, 10], colorspace: :lab)
      assert Image.band_format(image) == {:u, 8}
      assert {:ok, [50, 20, 10]} = Image.get_pixel(image, 0, 0)
    end

    test "does not convert a named color for a non-color interpretation" do
      assert {:ok, image} = Image.new(2, 2, color: :red, colorspace: :multiband)
      assert {:ok, [255, 0, 0]} = Image.get_pixel(image, 0, 0)
    end

    test "a hex color is converted via to_srgb" do
      assert {:ok, image} = Image.new(4, 4, color: "#ff0000")
      assert Image.get_pixel!(image, 0, 0) == [255, 0, 0]
    end

    test "a format option is validated" do
      assert {:ok, image} = Image.new(4, 4, format: {:u, 16})
      assert Image.band_format(image) == {:u, 16}
    end

    test "an invalid color list returns an error" do
      assert {:error, _} = Image.new(4, 4, color: ["not", "numbers", "here"])
    end

    test "defaults the colour space by band count and format, as libvips does" do
      for {bands, format, colorspace, alpha?} <- [
            {1, {:u, 8}, :bw, false},
            {2, {:u, 8}, :bw, true},
            {3, {:u, 8}, :srgb, false},
            {4, {:u, 8}, :srgb, true},
            {5, {:u, 8}, :multiband, false},
            {1, {:u, 16}, :grey16, false},
            {2, {:u, 16}, :grey16, true},
            {3, {:u, 16}, :rgb16, false},
            {4, {:u, 16}, :rgb16, true}
          ] do
        assert {:ok, image} = Image.new(2, 2, bands: bands, format: format)
        assert Image.colorspace(image) == colorspace, "#{bands} bands #{inspect(format)}"
        assert Image.has_alpha?(image) == alpha?, "#{bands} bands #{inspect(format)}"
      end
    end

    test "keeps an explicit :colorspace whatever the band count" do
      assert {:ok, image} = Image.new(2, 2, color: 128, bands: 1, colorspace: :srgb)
      assert Image.colorspace(image) == :srgb
    end

    test "fits a named color to an explicit :bands" do
      assert {:ok, grey} = Image.new(2, 2, color: :red, bands: 1)
      assert {Image.colorspace(grey), Image.bands(grey)} == {:bw, 1}

      assert {:ok, grey_alpha} = Image.new(2, 2, color: :red, bands: 2)
      assert {Image.colorspace(grey_alpha), Image.has_alpha?(grey_alpha)} == {:bw, true}
      assert [_luma, 255] = Image.get_pixel!(grey_alpha, 0, 0)

      assert {:ok, opaque} = Image.new(2, 2, color: :red, bands: 4)
      assert Image.get_pixel!(opaque, 0, 0) == [255, 0, 0, 255]

      assert {:ok, without_alpha} = Image.new(2, 2, color: "#ff000080", bands: 3)
      assert Image.get_pixel!(without_alpha, 0, 0) == [255, 0, 0]

      assert {:ok, grey16} = Image.new(2, 2, color: :red, bands: 2, format: {:u, 16})
      assert Image.colorspace(grey16) == :grey16
      assert [_luma, 65_535] = Image.get_pixel!(grey16, 0, 0)
    end

    test "fits a named color to the bands of a given image" do
      with_alpha = Image.new!(2, 2, color: [0, 0, 0, 255])

      assert {:ok, image} = Image.new(with_alpha, color: :red)
      assert Image.get_pixel!(image, 0, 0) == [255, 0, 0, 255]
    end

    test "returns an error for a band count a named color cannot fit" do
      assert {:error, %Image.Error{reason: :wrong_band_count, operation: :new, value: 5}} =
               Image.new(2, 2, color: :red, bands: 5)

      assert {:error, %Image.Error{reason: :wrong_band_count, value: 1}} =
               Image.new(2, 2, color: :red, bands: 1, colorspace: :srgb)
    end
  end

  defp rounded_srgb_pixel(image) do
    {:ok, srgb} = Image.to_colorspace(image, :srgb)
    {:ok, pixel} = Image.get_pixel(srgb, 1, 1)
    Enum.map(pixel, &round/1)
  end

  describe "Image.join/2 options" do
    setup do
      images = [Image.new!(10, 10, color: :red), Image.new!(10, 10, color: :blue)]
      {:ok, images: images}
    end

    test "with default options", %{images: images} do
      assert {:ok, joined} = Image.join(images)
      assert Image.width(joined) == 10
      assert Image.height(joined) == 20
    end

    test "with a valid :across", %{images: images} do
      assert {:ok, joined} = Image.join(images, across: 2)
      assert Image.width(joined) == 20
      assert Image.height(joined) == 10
    end

    test "with valid spacing options", %{images: images} do
      assert {:ok, %Vimage{}} =
               Image.join(images, across: 2, horizontal_spacing: 15, vertical_spacing: 15)
    end

    test "with a valid :shim", %{images: images} do
      assert {:ok, %Vimage{}} = Image.join(images, shim: 2)
    end

    test "with a valid :background", %{images: images} do
      assert {:ok, %Vimage{}} = Image.join(images, background: :green, shim: 2)
    end

    test "with valid alignment options", %{images: images} do
      assert {:ok, %Vimage{}} =
               Image.join(images, vertical_align: :middle, horizontal_align: :centre)
    end

    test "with a zero :across", %{images: images} do
      assert {:error, %Image.Error{}} = Image.join(images, across: 0)
    end

    test "with a negative :shim", %{images: images} do
      assert {:error, %Image.Error{}} = Image.join(images, shim: -1)
    end

    test "with an invalid :background", %{images: images} do
      assert {:error, %Image.Error{}} = Image.join(images, background: :not_a_color)
    end

    test "with a negative :vertical_spacing", %{images: images} do
      assert {:error, %Image.Error{}} = Image.join(images, vertical_spacing: -1)
    end

    test "with a non-integer :horizontal_spacing", %{images: images} do
      assert {:error, %Image.Error{}} = Image.join(images, horizontal_spacing: :big)
    end

    test "with an invalid :vertical_align", %{images: images} do
      assert {:error, %Image.Error{}} = Image.join(images, vertical_align: :diagonal)
    end

    test "with an invalid :horizontal_align", %{images: images} do
      assert {:error, %Image.Error{}} = Image.join(images, horizontal_align: :up)
    end

    test "with an unknown option", %{images: images} do
      assert {:error, %Image.Error{}} = Image.join(images, spacing: 3)
    end

    test "with an empty image list" do
      assert {:error, %Image.Error{message: message}} = Image.join([])
      assert message =~ "empty list"
    end
  end

  describe "Image.compose/3 options" do
    setup do
      base = Image.new!(100, 100, color: :white)
      overlay = Image.new!(20, 20, color: :blue)
      {:ok, base: base, overlay: overlay}
    end

    test "with default options", %{base: base, overlay: overlay} do
      assert {:ok, %Vimage{}} = Image.compose(base, overlay)
    end

    test "with integer offsets", %{base: base, overlay: overlay} do
      assert {:ok, %Vimage{}} = Image.compose(base, overlay, x: 10, y: 10)
    end

    test "with a valid :blend_mode", %{base: base, overlay: overlay} do
      assert {:ok, %Vimage{}} = Image.compose(base, overlay, blend_mode: :over)
    end

    test "with an invalid :blend_mode", %{base: base, overlay: overlay} do
      assert {:error, %Image.Error{message: message}} =
               Image.compose(base, overlay, blend_mode: :bogus)

      assert message =~ "blend mode"
    end

    test "composition list with integer offsets", %{base: base, overlay: overlay} do
      assert {:ok, %Vimage{}} = Image.compose(base, [{overlay, x: 5, y: 5}])
    end

    test "composition list with symbolic positions", %{base: base, overlay: overlay} do
      assert {:ok, %Vimage{}} = Image.compose(base, [{overlay, x: :center, y: :middle}])
      assert {:ok, %Vimage{}} = Image.compose(base, [{overlay, x: :left, y: :top}])
      assert {:ok, %Vimage{}} = Image.compose(base, [{overlay, x: :right, y: :bottom}])
    end

    test "composition list with relative offsets and baselines", %{base: base, overlay: overlay} do
      assert {:ok, %Vimage{}} =
               Image.compose(base, [
                 {overlay, x: 5, y: 5},
                 {overlay, dx: 5, dy: 5, x_baseline: :left, y_baseline: :top}
               ])
    end

    test "composition list with an invalid :x", %{base: base, overlay: overlay} do
      assert {:error, %Image.Error{reason: :invalid_option, value: {:x, :bogus}, message: message}} =
               Image.compose(base, [{overlay, x: :bogus, y: 10}])

      assert message =~ "Invalid value for :x"
    end

    test "composition list with an invalid :y", %{base: base, overlay: overlay} do
      assert {:error, %Image.Error{reason: :invalid_option, value: {:y, :bogus}, message: message}} =
               Image.compose(base, [{overlay, x: 10, y: :bogus}])

      assert message =~ "Invalid value for :y"
    end

    test "a function-valued :x and :y are evaluated" do
      base = Image.new!(50, 50, color: :white)
      overlay = Image.new!(10, 10, color: :red)

      x_fun = fn _image, prev_x, _prev_width, _x, _dx, _baseline -> prev_x + 5 end
      y_fun = fn _image, prev_y, _prev_height, _y, _dy, _baseline -> prev_y + 5 end

      assert {:ok, %Vix.Vips.Image{}} =
               Image.compose(base, [{overlay, x: x_fun, y: y_fun}])
    end

    test "a function-valued :dx and :dy are evaluated" do
      base = Image.new!(50, 50, color: :white)
      overlay = Image.new!(10, 10, color: :red)

      dx_fun = fn _image, _prev_x, _prev_width, _x, _dx, _baseline -> 2 end
      dy_fun = fn _image, _prev_y, _prev_height, _y, _dy, _baseline -> 2 end

      assert {:ok, %Vix.Vips.Image{}} =
               Image.compose(base, [{overlay, x: 1, y: 1, dx: dx_fun, dy: dy_fun}])
    end

    test "a nil :x with an :x_baseline of :right" do
      base = Image.new!(50, 50, color: :white)
      overlay = Image.new!(10, 10, color: :red)

      assert {:ok, %Vix.Vips.Image{}} =
               Image.compose(base, [{overlay, x: nil, y: 1, x_baseline: :right}])
    end

    test "numeric x with atom y" do
      base = Image.new!(20, 20, color: :white)
      overlay = Image.new!(5, 5, color: :red)
      assert {:ok, %Vimage{}} = Image.compose(base, overlay, x: 2, y: :middle)
    end

    test "atom x with numeric y" do
      base = Image.new!(20, 20, color: :white)
      overlay = Image.new!(5, 5, color: :red)
      assert {:ok, %Vimage{}} = Image.compose(base, overlay, x: :center, y: 2)
    end

    test "invalid offset atom returns an invalid option error" do
      base = Image.new!(20, 20, color: :white)
      overlay = Image.new!(5, 5, color: :red)

      assert {:error, %Image.Error{reason: :invalid_option, value: {:x, :bogus}}} =
               Image.compose(base, overlay, x: :bogus, y: :bogus)
    end
  end

  describe "Image.chroma_key/2 options" do
    setup do
      {:ok, green: Image.new!(20, 20, color: :green)}
    end

    test "with default options", %{green: green} do
      assert {:ok, keyed} = Image.chroma_key(green)
      assert Image.has_alpha?(keyed)
    end

    test "with a named :color and :threshold", %{green: green} do
      assert {:ok, %Vimage{}} = Image.chroma_key(green, color: :green, threshold: 30)
    end

    test "with a numeric :color", %{green: green} do
      assert {:ok, %Vimage{}} = Image.chroma_key(green, color: [0, 255, 0])
    end

    test "with :greater_than and :less_than", %{green: green} do
      assert {:ok, %Vimage{}} =
               Image.chroma_key(green,
                 greater_than: [0, 180, 0],
                 less_than: [100, 255, 100]
               )
    end

    test "with an invalid :color", %{green: green} do
      assert {:error, %Image.Error{}} = Image.chroma_key(green, color: :not_a_color)
    end

    test "with an invalid :greater_than", %{green: green} do
      assert {:error, %Image.Error{}} =
               Image.chroma_key(green, greater_than: :not_a_color, less_than: [1, 1, 1])
    end

    test "with a negative :threshold", %{green: green} do
      assert {:error, %Image.Error{}} = Image.chroma_key(green, threshold: -1)
    end

    test "with a float :threshold", %{green: green} do
      assert {:error, %Image.Error{}} = Image.chroma_key(green, threshold: 1.5)
    end

    test "with a zero :sigma", %{green: green} do
      assert {:error, %Image.Error{}} = Image.chroma_key(green, sigma: 0)
    end

    test "with an integer :min_amplitude", %{green: green} do
      assert {:error, %Image.Error{}} = Image.chroma_key(green, min_amplitude: 1)
    end

    test "with an unknown option", %{green: green} do
      assert {:error, %Image.Error{}} = Image.chroma_key(green, feather: 2)
    end
  end
end
