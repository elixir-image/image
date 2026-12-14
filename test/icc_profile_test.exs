defmodule Image.ICCProfileTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Image.ICCProfile
  alias Image.Pixel
  alias Vix.Vips.Image, as: Vimage
  alias Vix.Vips.Operation

  doctest Image.ICCProfile

  @red [200, 50, 20]
  # The same color in Display P3.
  @red_in_p3 [184, 63, 36]

  # An image in Display P3 that looks like one of `color` in sRGB.
  defp p3(color, width \\ 8) do
    {:ok, image} =
      width
      |> Image.new!(width, color: color)
      |> Image.to_colorspace(:p3, [])

    image
  end

  defp p3_profile do
    {:ok, profile} = ICCProfile.embedded(p3(:white))
    profile
  end

  defp tagged(image, profile) do
    {:ok, tagged} = ICCProfile.put(image, profile)
    tagged
  end

  defp grey(level) do
    Image.to_colorspace!(Image.new!(8, 8, color: [level, level, level]), :bw)
  end

  # A profile for grey with a curve of `gamma`, as an 8.8 fixed point number.
  defp grey_profile(gamma) do
    white = <<"XYZ ", 0::32, 0x0000F6D6::32, 0x00010000::32, 0x0000D32D::32>>
    curve = <<"curv", 0::32, 1::32, round(gamma * 256)::16, 0::16>>
    text = <<"desc", 0::32, 5::32, "grey", 0, 0::32, 0::32, 0::16, 0, 0::size(67)-unit(8)>>
    offset = 128 + 4 + 3 * 12

    tags =
      <<3::32, "wtpt", offset::32, 20::32, "kTRC", offset + 20::32, 14::32, "desc", offset + 36::32,
        byte_size(text)::32>>

    size = offset + 36 + byte_size(text)

    header =
      <<size::32, 0::32, 0x02100000::32, "mntr", "GRAY", "XYZ ", 2026::16, 1::16, 1::16, 0::16,
        0::16, 0::16, "acsp", 0::32, 0::32, 0::32, 0::32, 0::64, 0::32, 0x0000F6D6::32,
        0x00010000::32, 0x0000D32D::32, 0::32, 0::size(44)-unit(8)>>

    header <> tags <> white <> curve <> text
  end

  defp assert_color(image, expected, tolerance \\ 1) do
    actual = Image.get_pixel!(image, 0, 0)
    assert length(actual) == length(expected)

    for {value, wanted} <- Enum.zip(actual, expected) do
      assert_in_delta value, wanted, tolerance, "#{inspect(actual)}, not #{inspect(expected)}"
    end
  end

  # Whether the image is in sRGB, whose profile it may have.
  defp srgb?(image) do
    {:ok, srgb} = Operation.profile_load("srgb")
    ICCProfile.embedded(image) in [{:ok, srgb}] or not profile?(image)
  end

  defp profile?(image) do
    match?({:ok, _profile}, ICCProfile.embedded(image))
  end

  test "inbuilt/0 lists the libvips built-ins and the profiles Image ships" do
    assert ICCProfile.inbuilt() == [:none, :srgb, :cmyk, :p3, :adobe_rgb, :apple_rgb]
  end

  test "known?/1 accepts built-ins" do
    assert ICCProfile.known?(:none)
    assert ICCProfile.known?(:srgb)
    assert ICCProfile.known?(:cmyk)
    assert ICCProfile.known?(:p3)
  end

  test "known?/1 rejects nonsense" do
    refute ICCProfile.known?("/nonexistent.icc")
    refute ICCProfile.known?(:not_a_profile)
    refute ICCProfile.known?(42)
  end

  test "is_inbuilt/1 defguard" do
    require ICCProfile

    cases = [
      {:srgb, true},
      {:cmyk, true},
      {:p3, true},
      {:none, true},
      {:something_else, false},
      {"/path.icc", false}
    ]

    for {value, expected} <- cases do
      result =
        case value do
          v when ICCProfile.is_inbuilt(v) -> true
          _ -> false
        end

      assert result == expected, "is_inbuilt(#{inspect(value)}) expected #{expected}"
    end
  end

  describe "the profiles Image ships" do
    test "are exactly what the builder makes" do
      for name <- Map.keys(Image.TestSupport.ICCProfileBuilder.profiles()) do
        path = Application.app_dir(:image, ["priv", "icc", name])

        assert File.read!(path) == Image.TestSupport.ICCProfileBuilder.build(name),
               "#{name} differs from its build; see test/support/icc_profile_builder.ex"
      end
    end

    test "are built in and known" do
      assert :adobe_rgb in ICCProfile.inbuilt()
      assert :apple_rgb in ICCProfile.inbuilt()
      assert ICCProfile.known?(:adobe_rgb)
      assert ICCProfile.known?(:apple_rgb)
      refute ICCProfile.cmyk?(:adobe_rgb)
    end

    test "convert to each color space and embed its profile" do
      {:ok, adobe} = Image.to_colorspace(Image.new!(2, 2, color: [255, 0, 0]), :adobe_rgb, [])
      assert Image.get_pixel!(adobe, 0, 0) == [219, 0, 0]
      assert {:ok, profile} = ICCProfile.embedded(adobe)
      assert profile =~ "Compatible with Adobe RGB (1998)"

      {:ok, apple} = Image.to_colorspace(Image.new!(2, 2, color: @red), :apple_rgb, [])
      assert Image.get_pixel!(apple, 0, 0) == [186, 30, 17]
      assert {:ok, profile} = ICCProfile.embedded(apple)
      assert profile =~ "Compatible with Apple Generic RGB"

      {:ok, back} = Image.to_colorspace(apple, :srgb)

      for {value, expected} <- Enum.zip(Image.get_pixel!(back, 0, 0), @red) do
        assert_in_delta value, expected, 1
      end
    end

    test "are written into a file" do
      image = Image.open!(image_path("Kip_small.jpg"))
      {:ok, binary} = Image.write(image, :memory, suffix: ".jpg", icc_profile: :apple_rgb)
      path = Application.app_dir(:image, ["priv", "icc", "apple_rgb_compatible.icc"])

      assert ICCProfile.embedded(Image.from_binary!(binary)) == {:ok, File.read!(path)}
    end
  end

  describe "embedded/1, put/2 and remove/1" do
    test "read, write and remove a profile and leave the pixels" do
      image = Image.new!(4, 4, color: @red)
      assert {:error, %Image.Error{reason: :no_icc_profile}} = ICCProfile.embedded(image)

      assert {:ok, with_profile} = ICCProfile.put(image, p3_profile())
      assert ICCProfile.embedded(with_profile) == {:ok, p3_profile()}
      assert Image.get_pixel!(with_profile, 0, 0) == @red

      assert {:ok, without} = ICCProfile.remove(with_profile)
      refute profile?(without)
      assert Image.get_pixel!(without, 0, 0) == @red
      assert {:ok, ^without} = ICCProfile.remove(without)
    end
  end

  describe "required?/1" do
    test "is true for a profile other than sRGB" do
      for name <- ["Kip_small.jpg", "gain_map.jpg", "puppy.webp", "warp_perspective.jpg"] do
        assert ICCProfile.required?(Image.open!(image_path(name))), name
      end

      assert ICCProfile.required?(tagged(grey(100), grey_profile(1.0)))
      assert ICCProfile.required?(Image.to_colorspace!(Image.new!(2, 2, color: :red), :cmyk))
    end

    test "is false without a profile and for each profile of sRGB" do
      names = [
        "jose.png",
        "Hong-Kong-2015-07-1998.jpg",
        "gain_map_pixel_10_pro.jpg",
        "gain_map_odd_dimensions.jpg",
        "tulips.png"
      ]

      for name <- names do
        refute ICCProfile.required?(Image.open!(image_path(name))), name
      end
    end

    test "is false for a profile that cannot be read, or for another kind of image" do
      rgb = Image.new!(2, 2, color: @red)
      {:ok, cmyk} = ICCProfile.embedded(Image.to_colorspace!(rgb, :cmyk))
      cut_short = binary_part(p3_profile(), 0, 200)

      for profile <- ["", "nonsense", <<0::2400>>, cut_short, cmyk, grey_profile(1.0)] do
        refute ICCProfile.required?(tagged(rgb, profile))
      end

      refute ICCProfile.required?(tagged(grey(100), p3_profile()))
    end
  end

  describe "match/3" do
    test "converts an image to the profile of the base, and back" do
      base = p3(:white)
      image = Image.new!(4, 4, color: @red)

      assert {:ok, matched} = ICCProfile.match(image, base)
      assert ICCProfile.embedded(matched) == ICCProfile.embedded(base)
      assert_color(matched, @red_in_p3)

      assert {:ok, back} = ICCProfile.match(matched, image)
      assert srgb?(back)
      assert_color(back, @red)
    end

    test "converts between two profiles" do
      adobe = Image.open!(image_path("Kip_small.jpg"))
      assert {:ok, matched} = ICCProfile.match(p3(@red), adobe)
      assert ICCProfile.embedded(matched) == ICCProfile.embedded(adobe)
      assert_color(matched, [173, 53, 28])
    end

    test "returns the image as it is when there is nothing to convert" do
      image = p3(@red)
      assert {:ok, ^image} = ICCProfile.match(image, p3(:white))

      plain = Image.new!(4, 4, color: @red)
      assert {:ok, ^plain} = ICCProfile.match(plain, Image.new!(2, 2, color: :white))
    end

    test "keeps an alpha band and 16 bits, and takes a depth" do
      {:ok, matched} = ICCProfile.match(Image.new!(4, 4, color: @red ++ [77]), p3(:white))
      assert_color(matched, @red_in_p3 ++ [77])

      {:ok, deep} = Image.to_colorspace(Image.new!(4, 4, color: @red ++ [77]), :rgb16)
      {:ok, matched} = ICCProfile.match(deep, p3(:white))
      assert Image.band_format(matched) == {:u, 16}
      assert_color(matched, Enum.map(@red_in_p3 ++ [77], &(&1 * 257)), 257)

      {:ok, matched} = ICCProfile.match(deep, p3(:white), depth: 8)
      assert Image.band_format(matched) == {:u, 8}
      assert_color(matched, @red_in_p3 ++ [77])

      assert {:error, %Image.Error{reason: :invalid_option}} =
               ICCProfile.match(deep, p3(:white), depth: 12)
    end

    test "converts grey, CMYK, Lab and linear images" do
      image = Image.new!(4, 4, color: @red)

      for colorspace <- [:cmyk, :lab, :scrgb] do
        {:ok, matched} = ICCProfile.match(Image.to_colorspace!(image, colorspace), p3(:white))
        assert Image.bands(matched) == 3
        assert_color(matched, @red_in_p3, 16)
      end

      {:ok, matched} = ICCProfile.match(grey(100), p3(:white))
      assert_color(matched, [100, 100, 100])
    end

    test "does not make a color image grey" do
      base = tagged(grey(100), grey_profile(1.0))
      assert {:ok, matched} = ICCProfile.match(p3(@red), base)
      assert_color(matched, @red)

      assert {:ok, matched} = ICCProfile.match(grey(100), base)
      assert Image.bands(matched) == 1
      assert_color(matched, [33])
    end
  end

  describe "to_colorspace/2 of an image that needs its profile" do
    test "converts to sRGB by the profile, which that of sRGB replaces" do
      assert {:ok, srgb} = Image.to_colorspace(p3(@red), :srgb)
      assert_color(srgb, @red)
      assert srgb?(srgb)
    end

    test "gives what the same colors in sRGB give in every other colorspace" do
      srgb = Image.new!(8, 8, color: @red ++ [77])

      for colorspace <- [:lab, :lch, :scrgb, :xyz, :hsv, :rgb16, :bw, :grey16, :labs, :cmyk] do
        {:ok, expected} = Image.to_colorspace(srgb, colorspace)
        {:ok, converted} = Image.to_colorspace(p3(@red ++ [77]), colorspace)

        assert Image.colorspace(converted) == colorspace
        assert Image.band_format(converted) == Image.band_format(expected)

        expected = Image.get_pixel!(expected, 0, 0)
        largest = Enum.max(Enum.map(expected, &abs/1))
        assert_color(converted, expected, max(0.02 * largest, 0.01))
        assert srgb?(converted) == (colorspace != :cmyk), inspect(colorspace)
      end
    end

    test "keeps the colors outside sRGB where they can be held" do
      green = tagged(Image.new!(2, 2, color: [0, 255, 0]), p3_profile())
      assert [red, green, _blue] = Image.get_pixel!(Image.to_colorspace!(green, :scrgb), 0, 0)
      assert red < -0.2
      assert green > 1.03
    end

    test "leaves the values of an image in sRGB, with a profile or without" do
      for name <- ["jose.png", "Hong-Kong-2015-07-1998.jpg"] do
        image = Image.open!(image_path(name))
        {:ok, same} = Image.to_colorspace(image, :srgb)
        assert Image.average!(same) == Image.average!(image)
        assert profile?(same) == profile?(image)
      end
    end

    test "removes the gain map, whose gains are for the colors before" do
      image = Image.open!(image_path("gain_map.jpg"))
      {:ok, srgb} = Image.to_colorspace(image, :srgb)
      refute Image.GainMap.gain_map?(srgb)
    end

    test "converts a grey image by its profile, and stays grey" do
      image = tagged(grey(33), grey_profile(1.0))
      {:ok, converted} = Image.to_colorspace(image, :bw)
      assert_color(converted, [101], 2)
      assert srgb?(converted)
    end

    test "replaces the profile of a CMYK image converted to sRGB" do
      cmyk = Image.to_colorspace!(Image.new!(4, 4, color: @red), :cmyk)
      assert profile?(cmyk)

      {:ok, srgb} = Image.to_colorspace(cmyk, :srgb)
      assert srgb?(srgb)

      {:ok, same} = Image.to_colorspace(cmyk, :cmyk)
      assert ICCProfile.embedded(same) == ICCProfile.embedded(cmyk)
    end
  end

  describe "to_colorspace/2 there and back" do
    test "gives the colors of sRGB" do
      for colorspace <- [:lab, :xyz, :scrgb, :hsv, :rgb16] do
        {:ok, converted} = Image.to_colorspace(p3(@red), colorspace)
        {:ok, srgb} = Image.to_colorspace(converted, :srgb)
        assert_color(srgb, @red)
      end
    end

    # A cut off file shows whether the image is decoded: it opens, and fails
    # when its last rows are read.
    test "does not decode the image, and nor do put/2, match/3 and compose/3" do
      {:ok, wide} = Image.to_colorspace(Image.open!(image_path("cat.png")), :p3, [])
      {:ok, png} = Image.write(Image.flatten!(wide), :memory, suffix: ".png")
      cut = binary_part(png, 0, div(byte_size(png), 2))
      image = Image.from_binary!(cut, fail_on: :truncated)

      assert {:error, _reason} = Image.copy_memory(image)
      assert ICCProfile.required?(image)

      for colorspace <- [:srgb, :rgb16, :lab, :bw] do
        assert {:ok, _converted} = Image.to_colorspace(image, colorspace)
      end

      assert {:ok, _tagged} = ICCProfile.put(image, "profile")
      assert {:ok, _matched} = ICCProfile.match(image, Image.new!(2, 2, color: :red))
      assert {:ok, _composed} = Image.compose(Image.new!(50, 50, color: :red), image)
    end
  end

  describe "put/2" do
    test "keeps the pixels and the other headers of every kind of image" do
      photo = Image.open!(image_path("Kip_small.jpg"))

      for colorspace <- [:srgb, :rgb16, :lab, :labs, :scrgb, :cmyk, :bw, :grey16, :hsv] do
        image = Image.to_colorspace!(photo, colorspace)
        {:ok, tagged} = ICCProfile.put(image, "profile")

        assert ICCProfile.embedded(tagged) == {:ok, "profile"}
        assert Image.shape(tagged) == Image.shape(image)
        assert Image.band_format(tagged) == Image.band_format(image)
        assert Image.colorspace(tagged) == Image.colorspace(image)
        assert Vimage.xres(tagged) == Vimage.xres(image)
        assert Image.get_pixel!(tagged, 30, 40) == Image.get_pixel!(image, 30, 40)

        {:ok, fields} = Vimage.header_field_names(image)
        {:ok, tagged_fields} = Vimage.header_field_names(tagged)
        assert fields -- tagged_fields == [], inspect(colorspace)
      end
    end

    test "keeps the pages of an animation" do
      image = Image.open!(image_path("animated.gif"), pages: :all)
      {:ok, tagged} = ICCProfile.put(image, "profile")
      assert Image.pages(tagged) == Image.pages(image)
    end
  end

  describe "removing the metadata of an image that needs its profile" do
    test "keeps the profile" do
      image = Image.open!(image_path("gain_map.jpg"))

      for {:ok, cleaned} <- [
            Image.remove_metadata(image),
            Image.minimize_metadata(image),
            Image.minimize_metadata(image, keep: [:copyright])
          ] do
        assert ICCProfile.embedded(cleaned) == ICCProfile.embedded(image)
        {:ok, fields} = Vimage.header_field_names(cleaned)
        refute "exif-data" in fields
      end
    end

    test "removes a profile of sRGB, and any that is named" do
      {:ok, cleaned} = Image.remove_metadata(Image.open!(image_path("Hong-Kong-2015-07-1998.jpg")))
      refute profile?(cleaned)

      {:ok, cleaned} = Image.remove_metadata(p3(@red), "icc-profile-data")
      refute profile?(cleaned)
    end

    test "strip_metadata: true and minimize_file_size: true keep the profile in the file" do
      image = Image.open!(image_path("Kip_small.jpg"))

      for suffix <- [".jpg", ".png", ".webp", ".avif", ".tif"],
          option <- [:strip_metadata, :minimize_file_size],
          not (suffix == ".tif" and option == :minimize_file_size) do
        {:ok, binary} = Image.write(image, :memory, [{:suffix, suffix}, {option, true}])
        written = Image.from_binary!(binary)
        {:ok, fields} = Vimage.header_field_names(written)

        assert ICCProfile.embedded(written) == ICCProfile.embedded(image), "#{suffix} #{option}"
        refute Enum.any?(fields, &String.starts_with?(&1, "exif-ifd0-Copyright"))
      end
    end

    test "strip_metadata: true keeps it beside a gain map" do
      image = Image.open!(image_path("gain_map.jpg"))
      {:ok, binary} = Image.write(image, :memory, suffix: ".jpg", strip_metadata: true)
      written = Image.from_binary!(binary)

      assert Image.GainMap.gain_map?(written)
      assert ICCProfile.embedded(written) == ICCProfile.embedded(image)
    end

    test "strip_metadata: true removes a profile of sRGB" do
      image = Image.open!(image_path("Hong-Kong-2015-07-1998.jpg"))
      {:ok, binary} = Image.write(image, :memory, suffix: ".jpg", strip_metadata: true)
      refute profile?(Image.from_binary!(binary))
    end
  end

  describe "writing a GIF, which holds no profile" do
    @describetag :tmp_dir

    @tag :plug
    test "converts to sRGB for every destination", %{tmp_dir: tmp_dir} do
      image = p3(@red, 16)
      path = Path.join(tmp_dir, "file.gif")
      streamed = Path.join(tmp_dir, "stream.gif")

      assert {:ok, ^image} = Image.write(image, path)
      assert {:ok, ^image} = Image.write(image, File.stream!(streamed))
      assert {:ok, binary} = Image.write(image, :memory, suffix: ".GIF")
      assert {:ok, stream} = Image.stream(image, suffix: ".gif")

      conn = Plug.Conn.send_chunked(Plug.Test.conn(:get, "/"), 200)
      assert {:ok, conn} = Image.write(image, conn, suffix: ".gif")

      written = [
        File.read!(path),
        File.read!(streamed),
        binary,
        Enum.into(stream, <<>>),
        conn.resp_body
      ]

      for gif <- written do
        assert [red, green, blue | _alpha] = Image.get_pixel!(Image.from_binary!(gif), 0, 0)
        assert_in_delta red, 200, 4
        assert_in_delta green, 50, 4
        assert_in_delta blue, 20, 4
      end
    end

    test "still refuses a missing or wrong suffix" do
      assert {:error, %Image.Error{}} = Image.write(p3(@red), :memory, [])
      assert {:error, %Image.Error{}} = Image.write(p3(@red), :memory, suffix: :gif)
      assert {:error, %Image.Error{operation: :stream}} = Image.stream(p3(@red), suffix: 1)
    end
  end

  describe "putting one image into another" do
    test "compose/3 gives the overlay the colors of the base" do
      overlay = Image.new!(4, 4, color: @red)

      for composed <- [
            Image.compose(p3(:white), overlay, x: 0, y: 0),
            Image.compose(p3(:white), [{overlay, x: 0, y: 0}]),
            Image.compose(p3(:white), overlay, x: 0, y: 0, linear: true)
          ] do
        assert {:ok, composed} = composed
        assert ICCProfile.embedded(composed) == {:ok, p3_profile()}
        assert [184, 63, blue | _alpha] = Image.get_pixel!(composed, 0, 0)
        assert blue in 36..37
        assert [255, 255, 255 | _alpha] = Image.get_pixel!(composed, 7, 7)
      end
    end

    test "compose/3 converts an overlay with a profile for a base without" do
      {:ok, composed} = Image.compose(Image.new!(8, 8, color: :white), p3(@red, 4), x: 0, y: 0)
      assert srgb?(composed)
      assert_color(Image.flatten!(composed), @red)
    end

    test "compose/3 over an image in CMYK leaves no profile for CMYK" do
      base = Image.to_colorspace!(Image.new!(8, 8, color: :white), :cmyk)
      {:ok, composed} = Image.compose(base, Image.new!(4, 4, color: @red), x: 0, y: 0)
      assert Image.colorspace(composed) == :srgb
      assert srgb?(composed)
      assert_color(Image.flatten!(composed), @red)
    end

    test "compose/3 of a color image over a grey one with a profile" do
      base = tagged(grey(33), grey_profile(1.0))
      {:ok, composed} = Image.compose(base, p3(@red, 4), x: 0, y: 0)
      assert [200, _green, _blue | _alpha] = Image.get_pixel!(composed, 0, 0)
      assert [level | _rest] = Image.get_pixel!(composed, 7, 7)
      assert_in_delta level, 101, 2
    end

    test "join/2 gives every image the colors of the first" do
      {:ok, joined} = Image.join([p3(:white), Image.new!(8, 8, color: @red)], across: 2)
      assert ICCProfile.embedded(joined) == {:ok, p3_profile()}
      assert Image.get_pixel!(joined, 8, 0) == @red_in_p3

      {:ok, joined} = Image.join([Image.new!(8, 8, color: @red), p3(@red)], across: 2)
      assert srgb?(joined)
      assert_color(Image.crop!(joined, 8, 0, 8, 8), @red)
    end

    test "join/2 leaves images of one kind as they are" do
      cmyk = Image.to_colorspace!(Image.new!(8, 8, color: @red), :cmyk)
      {:ok, joined} = Image.join([cmyk, cmyk], across: 2)
      assert Image.colorspace(joined) == :cmyk
      assert ICCProfile.embedded(joined) == ICCProfile.embedded(cmyk)
    end

    test "if_then_else/4 gives the second image the colors of the first" do
      condition = Image.new!(8, 8, color: 0, bands: 1)
      {:ok, chosen} = Image.if_then_else(condition, p3(:white), Image.new!(8, 8, color: @red))
      assert Image.get_pixel!(chosen, 0, 0) == @red_in_p3
    end

    test "Image.Draw.image/5 gives the image the colors of the one drawn on" do
      overlay = Image.new!(4, 4, color: @red)

      {:ok, drawn} = Image.Draw.image(p3(:white), overlay, 0, 0)
      assert Image.get_pixel!(drawn, 0, 0) == @red_in_p3

      {:ok, drawn} =
        Image.mutate(p3(:white), fn mutable ->
          Image.Draw.image(mutable, overlay, 0, 0)
        end)

      assert Image.get_pixel!(drawn, 0, 0) == @red_in_p3

      {:ok, drawn} = Image.Draw.image(Image.new!(8, 8, color: :white), p3(@red, 4), 0, 0)
      assert_color(drawn, @red)
    end

    test "Image.Draw.image/5 adds amounts as they are" do
      black = tagged(Image.new!(8, 8, color: :black), p3_profile())
      {:ok, drawn} = Image.Draw.image(black, Image.new!(4, 4, color: @red), 0, 0, mode: :add)
      assert Image.get_pixel!(drawn, 0, 0) == @red
    end
  end

  test "a 16-bit image keeps its depth through to_srgb/1" do
    {:ok, deep} = Operation.colourspace(p3(@red), :VIPS_INTERPRETATION_RGB16)
    {:ok, srgb} = ICCProfile.to_srgb(deep)
    assert Image.band_format(srgb) == {:u, 16}
    assert_color(srgb, Enum.map(@red, &(&1 * 257)), 500)
  end

  describe "a color given as an option" do
    test "is the same color in an image with a profile, however it is given" do
      image = p3(:white)
      {:ok, struct} = Color.new(@red)

      for color <- [@red, "#c83214", struct, "rgb(200 50 20)"] do
        assert Pixel.to_pixel(image, color) == {:ok, @red_in_p3}
      end

      {:ok, pixel} = Pixel.to_pixel(image, :firebrick)
      {:ok, drawn} = Image.Draw.rect(image, 0, 0, 8, 8, color: :firebrick)
      assert Image.get_pixel!(drawn, 0, 0) == pixel
      assert_color(Image.to_colorspace!(drawn, :srgb), [178, 34, 34])
    end

    test "keeps its gamut when it is a Display P3 color" do
      {:ok, red} = Color.new("color(display-p3 1 0 0)")

      assert Pixel.to_pixel(p3(:white), red) == {:ok, [255, 0, 0]}
    end

    test "is in the range of a 16-bit image and keeps its alpha" do
      deep = tagged(Image.to_colorspace!(Image.new!(8, 8, color: :white), :rgb16), p3_profile())
      {:ok, pixel} = Pixel.to_pixel(deep, "#c83214")
      assert Enum.map(pixel, &round(&1 / 257)) == @red_in_p3
      assert Pixel.to_pixel(deep, Enum.map(@red, &(&1 * 257))) == {:ok, pixel}

      alpha = Image.add_alpha!(p3(:white), 255)
      assert Pixel.to_pixel(alpha, @red) == {:ok, @red_in_p3 ++ [255]}
      assert Pixel.to_pixel(alpha, @red ++ [100]) == {:ok, @red_in_p3 ++ [100]}
      assert Pixel.to_pixel(alpha, "#c8321480") == {:ok, @red_in_p3 ++ [128]}
      assert Pixel.to_pixel(alpha, @red, opacity: 0.5) == {:ok, @red_in_p3 ++ [128]}
    end

    test "is one value of the profile of a grey image" do
      # A level of 128 is 0.216 of white, which is 0.465 in a gamma of 2.0.
      image = tagged(grey(128), grey_profile(2.0))

      for color <- [[128], 128, "#808080", [128, 128, 128]] do
        assert Pixel.to_pixel(image, color) == {:ok, [118]}
      end

      {:ok, drawn} = Image.Draw.rect(image, 0, 0, 8, 8, color: 128)
      assert_color(Image.to_colorspace!(drawn, :srgb), [128, 128, 128])
    end

    test "is written as it is where the profile is of sRGB, or is missing" do
      image = Image.new!(8, 8, color: :white)
      {:ok, srgb} = Operation.profile_load("srgb")

      for image <- [image, tagged(image, srgb)] do
        assert Pixel.to_pixel(image, @red) == {:ok, @red}
      end
    end

    test "is the inks that a CMYK image of it has" do
      cmyk = Image.to_colorspace!(Image.new!(8, 8, color: :white), :cmyk)

      for color <- [:red, :black, :white, "#808080", @red, 128] do
        {:ok, drawn} = Image.Draw.rect(cmyk, 0, 0, 8, 8, color: color)
        converted = Image.to_colorspace!(Image.new!(8, 8, color: color), :cmyk)

        assert Image.colorspace(drawn) == :cmyk
        assert_color(drawn, Image.get_pixel!(converted, 0, 0))
      end
    end

    test "is in inks when drawn on a mutable CMYK image" do
      cmyk = Image.to_colorspace!(Image.new!(8, 8, color: :white), :cmyk)
      {:ok, red} = Pixel.to_pixel(cmyk, :red)

      for {image, alpha} <- [{cmyk, []}, {Image.add_alpha!(cmyk, 255), [255]}],
          {color, inks} <- [{:red, red}, {[10, 20, 30, 40] ++ alpha, [10, 20, 30, 40]}] do
        {:ok, drawn} =
          Image.mutate(image, fn mutable ->
            {:ok, _mutable} = Image.Draw.rect(mutable, 0, 0, 8, 8, color: color)
            :ok
          end)

        assert Image.get_pixel!(drawn, 0, 0) == inks ++ alpha
      end
    end

    test "is four inks, or three Lab floats, as they are given" do
      cmyk = Image.to_colorspace!(Image.new!(8, 8, color: @red), :cmyk)
      assert Pixel.to_pixel(cmyk, [10, 20, 30, 40]) == {:ok, [10, 20, 30, 40]}

      lab = Image.to_colorspace!(p3(:white), :lab)
      assert Pixel.to_pixel(lab, [50.0, 20.0, 10.0]) == {:ok, [50.0, 20.0, 10.0]}
    end

    test "is not changed by a profile that cannot be read" do
      profile = p3_profile()

      for size <- [0, 60, 130, 200, byte_size(profile) - 20] do
        image = tagged(Image.new!(8, 8, color: :white), binary_part(profile, 0, size))
        assert {:ok, [_red, _green, _blue]} = Pixel.to_pixel(image, @red)
      end

      assert {:error, %Image.Error{reason: :invalid_color}} =
               Pixel.to_pixel(p3(:white), "not a color")
    end

    test "is the color that each function shows" do
      image = p3(:white)
      condition = Image.new!(8, 8, color: 0, bands: 1)
      transparent = tagged(Image.new!(8, 8, color: [0, 0, 0, 0]), p3_profile())

      results = [
        Image.if_then_else(condition, image, @red),
        Image.replace_color(image, color: :white, replace_with: @red),
        Image.shift_color(image, color: :white, replace_with: @red),
        Image.flatten(transparent, background: @red),
        Image.embed(image, 12, 12, background: @red),
        Image.translate(image, 4, 4, background: @red),
        Image.tint(image, @red),
        Image.Draw.rect(image, 0, 0, 4, 4, color: @red),
        Image.mutate(image, fn mutable ->
          {:ok, _mutable} = Image.Draw.rect(mutable, 0, 0, 4, 4, color: @red)
          :ok
        end)
      ]

      for {:ok, result} <- results do
        assert ICCProfile.embedded(result) == {:ok, p3_profile()}
        assert_color(result, @red_in_p3)
        assert_color(Image.to_colorspace!(result, :srgb), @red)
      end
    end

    test "is found in the image" do
      {:ok, framed} = Image.embed(p3(:white), 16, 16, background: @red)
      assert {:ok, trimmed} = Image.trim(framed, background: @red)
      assert Image.shape(trimmed) == {8, 8, 3}

      {:ok, keyed} = Image.chroma_key(framed, color: @red, threshold: 5)
      assert [_red, _green, _blue, 0] = Image.get_pixel!(keyed, 0, 0)
      assert [_red, _green, _blue, 255] = Image.get_pixel!(keyed, 8, 8)
    end

    test "is converted once by compare/3" do
      image = p3(:white)
      {:ok, changed} = Image.Draw.rect(image, 0, 0, 4, 4, color: :black)

      {:ok, _metric, difference} =
        Image.compare(image, changed, difference_color: @red, difference_boost: 1.0)

      assert ICCProfile.embedded(difference) == {:ok, p3_profile()}
      assert_color(difference, @red_in_p3 ++ [255])
    end
  end
end
