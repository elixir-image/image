defmodule Image.EmbeddedPreviewTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Image.EmbeddedPreview
  alias Vix.Vips.Image, as: Vimage
  alias Vix.Vips.MutableImage

  # It has an EXIF and a Photoshop thumbnail, an IPTC record, XMP and a profile.
  @photo "Singapore-2016-09-5887.jpg"

  @thumbnails ~s(<xmp:Thumbnails><rdf:Alt><rdf:li><g:image>AAAA</g:image></rdf:li></rdf:Alt></xmp:Thumbnails>)

  setup_all do
    photo = Image.open!(image_path(@photo))
    {:ok, image} = Image.thumbnail(photo, 200)
    {:ok, image} = Image.copy_memory(image)
    assert previews(image) == [:exif, :photoshop]
    {:ok, image: image}
  end

  describe "drop/1" do
    test "drops the previews and keeps the pixels and the other metadata", %{image: image} do
      {:ok, dropped} = EmbeddedPreview.drop({:ok, image})

      assert previews(dropped) == []
      assert Image.to_list(dropped) == Image.to_list(image)
      assert Image.iptc(dropped) == Image.iptc(image)

      for field <- ["xmp-data", "icc-profile-data", "xres", "yres", "interpretation"] do
        assert Vimage.header_value(dropped, field) == Vimage.header_value(image, field)
      end
    end

    test "writes no thumbnail to any format", %{image: image} do
      {:ok, dropped} = EmbeddedPreview.drop({:ok, image})

      for suffix <- [".jpg", ".webp", ".png", ".tif"] do
        {:ok, binary} = Image.write(dropped, :memory, suffix: suffix)
        assert previews(Image.from_binary!(binary)) == []
      end
    end

    test "leaves an image that can be read only once readable" do
      {:ok, image} = Image.thumbnail(image_path(@photo), 100)
      assert Vimage.header_value(image, "vips-sequential") == {:ok, 1}

      {:ok, _dropped} = EmbeddedPreview.drop({:ok, image})
      assert {:ok, _binary} = Image.write(image, :memory, suffix: ".jpg")
    end

    test "returns an image without a preview as it is, and passes an error through" do
      image = Image.new!(4, 4, color: :red)

      assert EmbeddedPreview.drop({:ok, image}) == {:ok, image}
      assert EmbeddedPreview.drop({:error, :reason}) == {:error, :reason}
    end

    test "cuts the thumbnails out of the XMP, and drops XMP that cannot be read" do
      rest = ~s(<xmp:CreatorTool>Image</xmp:CreatorTool>)

      assert xmp_without_preview(xmp(@thumbnails <> rest)) == xmp(rest)
      assert xmp_without_preview(xmp(rest)) == xmp(rest)
      assert xmp_without_preview("<broken" <> @thumbnails) == <<>>
    end
  end

  describe "xmp_thumbnails/1" do
    # Searching for image elements took time that grew with the square of
    # the length of text such as "<a<a<a": half a minute for these.
    @tag timeout: 5_000
    test "reads thumbnails among a long run of unfinished tags in good time" do
      comment = "<!--" <> String.duplicate("<a", 60_000) <> "-->"
      thumbnails = String.replace(@thumbnails, "<rdf:li>", "<rdf:li>" <> comment)

      assert EmbeddedPreview.xmp_thumbnails(xmp(thumbnails)) == [<<0, 0, 0>>]
    end
  end

  describe "remove/1" do
    test "drops the previews of a mutable image in place", %{image: image} do
      {:ok, changed} = Image.mutate(image, &EmbeddedPreview.remove/1)

      assert previews(changed) == []
      assert Image.iptc(changed) == Image.iptc(image)
    end
  end

  describe "an operation that hides part of an image" do
    test "leaves no preview of it in the saved file", %{image: image} do
      {width, height, _bands} = Image.shape(image)
      mask = Image.new!(width, height, bands: 1, color: 0)

      for {name, result} <- [
            blur: Image.blur(image, sigma: 20.0),
            pixelate: Image.pixelate(image, 0.05),
            reduce_noise: Image.reduce_noise(image, 9),
            dilate: Image.dilate(image, 3),
            erode: Image.erode(image, 3),
            rect: Image.Draw.rect(image, 0, 0, 50, 50, color: :black),
            smudge: Image.Draw.smudge(image, 0, 0, 50, 50),
            mutate: Image.mutate(image, &Image.Draw.rect!(&1, 0, 0, 50, 50, color: :black)),
            compose: Image.compose(image, Image.new!(50, 50, color: :black)),
            if_then_else: Image.if_then_else(mask, image, :black),
            replace_color: Image.replace_color(image, color: :white, replace_with: :black),
            chroma_key: Image.chroma_key(image, color: :white),
            rounded: Image.rounded(image),
            crop: Image.crop(image, 10, 10, 100, 50),
            center_crop: Image.center_crop(image, 100, 50),
            cropped_thumbnail: Image.thumbnail(image, "50x50", fit: :cover),
            cropped_thumbnail_of_a_path: Image.thumbnail(image_path(@photo), 50, crop: :center),
            translate: Image.translate(image, 50, 0),
            flatten: Image.flatten(Image.add_alpha!(image, :transparent))
          ] do
        assert {:ok, %Vimage{} = hidden} = result, "#{name}"
        assert previews(saved(hidden)) == [], "#{name}"
      end
    end

    test "has a preview when it hides nothing", %{image: image} do
      for {:ok, changed} <- [
            Image.brightness(image, 1.1),
            Image.sharpen(image),
            Image.thumbnail(image, "50x50"),
            Image.flip(image, :horizontal)
          ] do
        assert previews(saved(changed)) == [:exif, :photoshop]
      end
    end
  end

  defp previews(image) do
    exif =
      case Vimage.header_value(image, "jpeg-thumbnail-data") do
        {:ok, thumbnail} when byte_size(thumbnail) > 0 -> [:exif]
        _none -> []
      end

    case Vimage.header_value(image, "iptc-data") do
      {:ok, iptc} -> exif ++ if(iptc =~ <<"8BIM", 0x040C::16>>, do: [:photoshop], else: [])
      _none -> exif
    end
  end

  defp saved(image) do
    {:ok, binary} = Image.write(image, :memory, suffix: ".jpg")
    Image.from_binary!(binary)
  end

  defp xmp(properties) do
    ~s(<x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF ) <>
      ~s(xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"><rdf:Description ) <>
      ~s(xmlns:xmp="http://ns.adobe.com/xap/1.0/" ) <>
      ~s(xmlns:g="http://ns.adobe.com/xap/1.0/g/img/">) <>
      properties <> "</rdf:Description></rdf:RDF></x:xmpmeta>"
  end

  defp xmp_without_preview(xmp) do
    image = Image.new!(4, 4, color: :red)
    {:ok, image} = Vimage.mutate(image, &MutableImage.set(&1, "xmp-data", :VipsBlob, xmp))
    {:ok, dropped} = EmbeddedPreview.drop({:ok, image})
    {:ok, value} = Vimage.header_value(dropped, "xmp-data")
    value
  end
end
