defmodule Image.HasMetadataTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Vix.Vips.MutableImage

  describe "has_metadata?/1" do
    test "is true for a photo with EXIF, XMP and IPTC" do
      assert Image.has_metadata?(Image.open!(image_path("Kip_small.jpg")))
      assert Image.has_metadata?(Image.open!(image_path("facebook_fbmd.jpg")))
    end

    test "is false for images with no metadata" do
      for file <- ["penguin_with_alpha.png", "animated.gif", "example.webp"] do
        refute Image.has_metadata?(Image.open!(image_path(file))), file
      end
    end

    test "is true for each kind of describing metadata on its own" do
      image = Image.new!(4, 4, color: :white)

      for {field, type, value} <- [
            {"exif-data", :VipsBlob, "Exif"},
            {"exif-ifd0-Artist", :gchararray, "Someone"},
            {"jpeg-thumbnail-data", :VipsBlob, "thumbnail"},
            {"xmp-data", :VipsBlob, "<x:xmpmeta/>"},
            {"iptc-data", :VipsBlob, "iptc"},
            {"png-comment-0-Author", :gchararray, "Someone"},
            {"gif-comment", :gchararray, "Made by someone"}
          ] do
        assert Image.has_metadata?(with_field(image, field, type, value)), field
      end
    end

    test "does not count what the image needs to be shown" do
      image =
        Image.new!(4, 4, color: :white)
        |> with_field("orientation", :gint, 6)
        |> with_field("page-height", :gint, 2)

      refute Image.has_metadata?(image)
      refute Image.has_metadata?(Image.open!(image_path("animated.webp"), pages: :all))
    end

    test "is false once metadata is removed or stripped" do
      photo = Image.open!(image_path("Kip_small.jpg"))

      assert {:ok, removed} = Image.remove_metadata(photo)
      refute Image.has_metadata?(removed)

      assert {:ok, stripped} = Image.write(photo, :memory, suffix: ".jpg", strip_metadata: true)
      refute Image.has_metadata?(Image.open!(stripped))
    end
  end

  defp with_field(image, field, type, value) do
    {:ok, image} = Image.mutate(image, &MutableImage.set(&1, field, type, value))
    image
  end
end
