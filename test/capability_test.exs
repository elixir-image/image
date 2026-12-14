defmodule Image.CapabilityTest do
  use ExUnit.Case, async: true

  # CI and the default build use the libvips that Vix ships
  # precompiled, whose codecs are known. A platform-provided libvips
  # may have more.
  @precompiled System.get_env("VIX_COMPILATION_MODE", "PRECOMPILED_NIF_AND_LIBVIPS") in [
                 "PRECOMPILED_NIF_AND_LIBVIPS",
                 "PRECOMPILED_LIBVIPS"
               ]

  describe "capability_formats/0" do
    test "every format has a sample image" do
      extensions =
        Application.app_dir(:image, ["priv", "capability"])
        |> File.ls!()
        |> Enum.map(&Path.extname/1)
        |> Enum.sort()

      assert extensions ==
               Enum.sort(~w(.avif .gif .heic .jp2 .jpg .jxl .png .svg .tif .webp))

      assert length(extensions) == length(Image.capability_formats())
    end
  end

  describe "decodes?/1" do
    if @precompiled do
      test "the precompiled libvips decodes the common formats and AVIF" do
        for format <- [:jpeg, :png, :webp, :gif, :tiff, :avif, :svg] do
          assert Image.decodes?(format), "expected to decode #{format}"
        end
      end

      test "the precompiled libvips does not decode HEIC, JPEG XL or JPEG 2000" do
        for format <- [:heic, :jxl, :jp2] do
          refute Image.decodes?(format), "expected not to decode #{format}"
        end
      end
    end

    test "the HEIC sample opens, so only decoding its pixels tells" do
      path = Application.app_dir(:image, ["priv", "capability", "sample.heic"])
      {:ok, image} = Vix.Vips.Image.new_from_buffer(File.read!(path))

      assert Image.shape(image) == {16, 16, 3}
    end

    test "anything other than a known format is false" do
      for format <- [:bmp, :jpg, nil, :"", "png", 42, [png: true]] do
        refute Image.decodes?(format)
      end
    end
  end

  describe "encodes?/1" do
    if @precompiled do
      test "the precompiled libvips encodes the common formats and AVIF" do
        for format <- [:jpeg, :png, :webp, :gif, :tiff, :avif] do
          assert Image.encodes?(format), "expected to encode #{format}"
        end
      end

      test "the precompiled libvips does not encode HEIC, JPEG XL or JPEG 2000" do
        for format <- [:heic, :jxl, :jp2] do
          refute Image.encodes?(format), "expected not to encode #{format}"
        end
      end
    end

    test "SVG is never encoded" do
      refute Image.encodes?(:svg)
    end

    test "anything other than a known format is false" do
      for format <- [:bmp, :jpg, nil, :"", "webp", 42] do
        refute Image.encodes?(format)
      end
    end
  end
end
