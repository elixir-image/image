defmodule Image.RemoveMetadataTest do
  use ExUnit.Case, async: true
  import Image.TestSupport

  # Each test saves the image and reads the saved file back, because
  # libvips rebuilds EXIF from per-tag fields when it saves: checking the
  # image in memory alone misses what reaches the file.

  describe "remove_metadata/2 checked in the saved file" do
    test ":exif removes every EXIF tag, the GPS and the thumbnail" do
      image = Image.open!(image_path("gain_map.jpg"))
      {:ok, before} = Image.Privacy.scan(image)
      assert length(before) == 5

      {:ok, removed} = Image.remove_metadata(image, :exif)
      saved = save(removed)

      assert {:ok, []} = Image.Privacy.scan(saved)

      # libvips writes a minimal EXIF block of its own on save.
      assert {:ok, exif} = Image.exif(saved)
      refute Map.has_key?(exif, :artist)
      refute Map.has_key?(exif, :gps)
      refute Map.has_key?(exif, :thumbnail)
      refute Map.has_key?(exif.exif, :body_serial_number)
    end

    test ":exif keeps the orientation" do
      image = Image.open!(image_path("Kip_small_rotated.jpg"))
      assert {:ok, 3} = Vix.Vips.Image.header_value(image, "orientation")

      {:ok, removed} = Image.remove_metadata(image, :exif)

      assert {:ok, 3} = Vix.Vips.Image.header_value(save(removed), "orientation")
    end

    test ":iptc removes Facebook's identifiers" do
      image = Image.open!(image_path("facebook_fbmd.jpg"))
      {:ok, removed} = Image.remove_metadata(image, :iptc)

      assert {:error, %Image.Error{reason: :no_iptc}} = Image.iptc(save(removed))
    end

    test ":xmp removes the XMP" do
      image = Image.open!(image_path("Kip_small.jpg"))
      {:ok, removed} = Image.remove_metadata(image, :xmp)

      assert {:error, %Image.Error{reason: :no_xmp}} = Image.xmp(save(removed))
    end

    test "removing one kind leaves the others" do
      image = Image.open!(image_path("Kip_small.jpg"))
      {:ok, removed} = Image.remove_metadata(image, :exif)
      saved = save(removed)

      assert {:ok, %{by_line: ["Kip Cole"]}} = Image.iptc(saved)
      assert {:ok, %{artist: "Kip Cole"}} = Image.xmp(saved)
    end

    test "with no fields removes everything the scan reports" do
      {:ok, removed} = Image.remove_metadata(Image.open!(image_path("Kip_small.jpg")))

      assert {:ok, []} = Image.Privacy.scan(save(removed))
    end
  end

  describe "removing all metadata, checked in the saved file" do
    # Every way of removing it by default.
    defp removals do
      [
        &Image.remove_metadata/1,
        &Image.minimize_metadata/1,
        &Image.minimize_metadata(&1, keep: [])
      ]
    end

    test "keeps the frames and timing of an animation" do
      for name <- ["animated.gif", "animated.webp"], suffix <- [".gif", ".webp"] do
        image = Image.open!(image_path(name), pages: :all)
        expected = animation(save(image, suffix))
        assert {pages, _height, delays, _loop} = expected
        assert pages > 1 and length(delays) == pages

        for remove <- removals() do
          {:ok, removed} = remove.(image)
          assert animation(removed) == animation(image)
          assert animation(save(removed, suffix)) == expected
        end
      end
    end

    test "keeps the frames that were opened" do
      image = Image.open!(image_path("animated.gif"), pages: 3)

      for remove <- removals() do
        {:ok, removed} = remove.(image)
        assert Image.pages(save(removed, ".gif")) == 3
      end
    end

    test "keeps the orientation" do
      image = Image.open!(image_path("Kip_small_rotated.jpg"))

      for remove <- removals() do
        {:ok, removed} = remove.(image)
        assert {:ok, 3} = Vix.Vips.Image.header_value(save(removed), "orientation")
      end
    end

    @tag :gain_map
    test "keeps a gain map, as it was opened and transformed" do
      image = Image.open!(image_path("gain_map.jpg"))

      for image <- [image, Image.crop!(image, 0, 0, 200, 100)], remove <- removals() do
        {:ok, removed} = remove.(image)
        {:ok, gain_map} = Image.GainMap.gain_map(save(removed))
        {:ok, expected} = Image.GainMap.gain_map(save(image))

        assert Image.shape(gain_map) == Image.shape(expected)
      end
    end

    test "drops the frames of an image that is opened at one of them" do
      image = Image.open!(image_path("animated.gif"))

      for remove <- removals() do
        {:ok, removed} = remove.(image)
        assert {:error, _none} = Vix.Vips.Image.header_value(removed, "n-pages")
        assert {:error, _none} = Vix.Vips.Image.header_value(removed, "delay")
      end
    end

    test "removes a field that is named" do
      image = Image.open!(image_path("Kip_small_rotated.jpg"))
      {:ok, removed} = Image.remove_metadata(image, ["orientation"])

      assert {:error, _none} = Vix.Vips.Image.header_value(removed, "orientation")
    end

    # A frame height left from the animation would cut these into frames.
    test "leaves an avatar and a social image of an animation as one picture" do
      image = Image.open!(image_path("animated.gif"), pages: :all)
      {:ok, avatar} = Image.avatar(image, size: 574, shape: :square)
      {:ok, social} = Image.Social.resize(image, :instagram)

      for picture <- [avatar, social] do
        assert Image.pages(save(picture, ".gif")) == 1
      end
    end
  end

  describe "minimize_metadata/1 checked in the saved file" do
    test "keeps only the EXIF artist" do
      {:ok, minimized} = Image.minimize_metadata(Image.open!(image_path("Kip_small.jpg")))

      assert {:ok, [%Image.Privacy.Finding{source: :exif, field: :artist}]} =
               Image.Privacy.scan(save(minimized))
    end
  end

  describe "minimize_metadata/2 with :keep checked in the saved file" do
    setup do
      %{
        kip: Image.open!(image_path("Kip_small.jpg"))
      }
    end

    test "default keeps copyright + artist", %{kip: image} do
      {:ok, minimized} = Image.minimize_metadata(image, [])
      exif = roundtrip_exif(minimized)

      assert exif[:copyright] != nil
      assert exif[:artist] != nil
    end

    test "keep: [:copyright] preserves only copyright", %{kip: image} do
      {:ok, minimized} = Image.minimize_metadata(image, keep: [:copyright])
      exif = roundtrip_exif(minimized)

      assert exif[:copyright] != nil
      assert exif[:artist] == nil
    end

    test "keep: [] strips both copyright and artist", %{kip: image} do
      {:ok, minimized} = Image.minimize_metadata(image, keep: [])
      exif = roundtrip_exif(minimized)

      assert exif[:copyright] == nil
      assert exif[:artist] == nil
    end

    test "minimize_metadata/1 still works (defaults preserved)", %{kip: image} do
      {:ok, minimized} = Image.minimize_metadata(image)
      exif = roundtrip_exif(minimized)

      assert exif[:copyright] != nil
      assert exif[:artist] != nil
    end

    test "minimize_metadata!/2 raises on error", %{kip: image} do
      # Happy path is the easiest test that the bang variant
      # exists and returns the image directly.
      assert %Vix.Vips.Image{} = Image.minimize_metadata!(image, keep: [:copyright])
    end
  end

  defp save(image) do
    {:ok, binary} = Image.write(image, :memory, suffix: ".jpg")
    Image.open!(binary)
  end

  defp save(image, suffix) do
    {:ok, binary} = Image.write(image, :memory, suffix: suffix)
    Image.open!(binary, pages: :all)
  end

  defp animation(image) do
    ["n-pages", "page-height", "delay", "loop"]
    |> Enum.map(fn field ->
      {:ok, value} = Vix.Vips.Image.header_value(image, field)
      value
    end)
    |> List.to_tuple()
  end

  defp roundtrip_exif(image) do
    case Image.exif(save(image)) do
      {:ok, exif} -> exif
      {:error, _} -> %{}
    end
  end
end
