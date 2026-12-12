defmodule Image.ToneCurveTest do
  use ExUnit.Case, async: true

  alias Vix.Vips.Image, as: Vimage

  describe "apply_tone_curve/2 and apply_tone_curve!/2" do
    setup do
      image =
        "./test/support/images/Hong-Kong-2015-07-1998.jpg"
        |> Image.open!()
        |> Image.thumbnail!(300)

      {:ok, image: image, options: [shadows: 20, highlights: -15]}
    end

    test "curves an image in any colour space as it curves sRGB", %{image: image, options: options} do
      reference = Image.apply_tone_curve!(image, options)

      for colorspace <- [:rgb16, :hsv, :lab, :lch, :scrgb, :xyz, :oklab, :labs, :cmyk] do
        converted = Image.to_colorspace!(image, colorspace)

        assert {:ok, %Vimage{} = curved} = Image.apply_tone_curve(converted, options)
        assert Image.colorspace(curved) == colorspace
        assert Image.band_format(curved) == Image.band_format(converted)

        {:ok, difference} =
          curved
          |> Image.to_colorspace!(:srgb)
          |> Image.Math.subtract!(reference)
          |> Image.Math.abs()

        # CMYK goes through an ICC profile each way, which alone moves
        # sRGB by about eight levels.
        limit =
          if colorspace == :cmyk do
            12.0
          else
            1.5
          end

        assert Vix.Vips.Operation.avg!(difference) < limit, "#{colorspace}"
      end
    end

    test "curves a greyscale image in its own colour space", %{image: image, options: options} do
      for grey <- [:bw, :grey16] do
        converted = Image.to_colorspace!(image, grey)

        assert {:ok, curved} = Image.apply_tone_curve(converted, options)
        assert Image.colorspace(curved) == grey
        assert Image.shape(curved) == Image.shape(converted)
        refute Image.get_pixel!(curved, 150, 100) == Image.get_pixel!(converted, 150, 100)
      end
    end

    test "keeps the alpha band of an image in another colour space", %{
      image: image,
      options: options
    } do
      lab = image |> Image.add_alpha!(100) |> Image.to_colorspace!(:lab)

      assert {:ok, curved} = Image.apply_tone_curve(lab, options)
      assert Image.bands(curved) == 4
      assert_in_delta List.last(Image.get_pixel!(curved, 5, 5)), 100, 0.01
    end

    test "returns an invalid option error for an image in another colour space", %{image: image} do
      lab = Image.to_colorspace!(image, :lab)

      assert {:error, %Image.Error{reason: :invalid_option}} =
               Image.apply_tone_curve(lab, shadows: 99)
    end
  end
end
