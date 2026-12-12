defmodule Image.LocalContrastTest do
  use ExUnit.Case, async: true

  alias Vix.Vips.Image, as: Vimage

  describe "local_contrast/2 and local_contrast!/2" do
    setup do
      {:ok, image: Image.open!("./test/support/images/Kip_small.jpg")}
    end

    test "adjusts an image in any colour space and band format", %{image: image} do
      # The photo is in Adobe RGB, and is converted from it only once here.
      image = Image.to_colorspace!(image, :srgb)
      reference = Image.local_contrast!(image, window_size: 31)

      for colorspace <- [:rgb16, :scrgb, :lab, :lch, :hsv, :oklab, :cmyk, :bw, :grey16] do
        converted = Image.to_colorspace!(image, colorspace)

        assert {:ok, %Vimage{} = adjusted} = Image.local_contrast(converted, window_size: 31)
        assert Image.colorspace(adjusted) == colorspace
        assert Image.band_format(adjusted) == Image.band_format(converted)
        assert Image.shape(adjusted) == Image.shape(converted)

        # Lightness is equalized the same way whatever the colour space,
        # within the differences of libvips' own conversions to Lab.
        unless colorspace == :cmyk do
          {:ok, difference} =
            adjusted
            |> Image.to_colorspace!(:srgb)
            |> Image.Math.subtract!(reference)
            |> Image.Math.abs()

          assert Vix.Vips.Operation.avg!(difference) < 3.0, "#{colorspace}"
        end
      end
    end

    test "keeps the alpha band unchanged", %{image: image} do
      {width, height, _bands} = Image.shape(image)

      alpha =
        Vix.Vips.Operation.xyz!(width, height)[0]
        |> Image.Math.divide!(width / 255)
        |> Image.cast!({:u, 8})

      with_alpha = Image.add_alpha!(image, alpha)

      assert {:ok, adjusted} = Image.local_contrast(with_alpha, window_size: 31)
      assert Image.bands(adjusted) == 4

      {:ok, difference} =
        with_alpha[3]
        |> Image.Math.subtract!(adjusted[3])
        |> Image.Math.abs()

      {maximum, _positions} = Vix.Vips.Operation.max!(difference)
      assert maximum == 0.0
    end

    test "adjusts lightness without shifting colour towards grey" do
      {:ok, noise} = Vix.Vips.Operation.gaussnoise(64, 64, sigma: 20.0, mean: 0.0)

      image =
        Image.new!(64, 64, color: [120, 100, 80])
        |> Image.Math.add!(noise)
        |> Image.cast!({:u, 8})

      assert {:ok, adjusted} = Image.local_contrast(image, window_size: 15)
      assert [red, green, blue] = Image.average!(adjusted)
      assert red - green > 15 and green - blue > 15
    end
  end
end
