defmodule Image.FadeTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  describe "fade/2 and fade!/2" do
    setup do
      %{
        hk: Image.open!(image_path("Hong-Kong-2015-07-1998.jpg"))
      }
    end

    test "default :bottom fade leaves the top opaque and the bottom transparent", %{hk: image} do
      {:ok, faded} = Image.fade(image, length: 0.2)
      h = Image.height(image)

      [_, _, _, a_top] = Image.get_pixel!(faded, 100, 10)
      [_, _, _, a_bot] = Image.get_pixel!(faded, 100, h - 10)

      assert a_top == 255
      assert a_bot < 10
    end

    test ":all edges produces transparent corners and opaque centre", %{hk: image} do
      {:ok, faded} = Image.fade(image, edges: :all, length: 0.1)
      w = Image.width(image)
      h = Image.height(image)

      [_, _, _, a_corner] = Image.get_pixel!(faded, 5, 5)
      [_, _, _, a_centre] = Image.get_pixel!(faded, div(w, 2), div(h, 2))

      assert a_corner < 10
      assert a_centre == 255
    end

    test ":length accepts both float fractions and integer pixels", %{hk: image} do
      {:ok, frac} = Image.fade(image, edges: :bottom, length: 0.2)
      {:ok, px} = Image.fade(image, edges: :bottom, length: round(Image.height(image) * 0.2))

      h = Image.height(image)
      [_, _, _, a_frac] = Image.get_pixel!(frac, 100, h - 10)
      [_, _, _, a_px] = Image.get_pixel!(px, 100, h - 10)

      # Both representations of "20% of height" should land within
      # one pixel of each other after the gradient is rasterised.
      assert_in_delta a_frac, a_px, 5
    end

    test "adds an alpha band to images without one, then fades", %{hk: image} do
      refute Image.has_alpha?(image)
      {:ok, faded} = Image.fade(image, edges: :bottom, length: 0.2)
      assert Image.has_alpha?(faded)
    end

    test "rejects unknown edge atoms", %{hk: image} do
      assert {:error, %Image.Error{}} = Image.fade(image, edges: :diagonal)
    end

    test "rejects mixed valid + invalid edges", %{hk: image} do
      assert {:error, %Image.Error{}} = Image.fade(image, edges: [:top, :diagonal])
    end

    test "the gradient scales to the interpretation, not to 8 bits" do
      base = Image.new!(20, 20, color: [10, 20, 30])

      # The fade profile as a fraction of full opacity, sampled down the
      # faded edge. It is a property of the gradient, so it must be the
      # same for every interpretation.
      profile = [{5, 1.0}, {12, 0.749}, {15, 0.451}, {19, 0.051}]

      for interpretation <- [:srgb, :rgb16, :scrgb] do
        image = Image.to_colorspace!(base, interpretation)
        alpha_max = Image.Pixel.alpha_for!(image, :opaque)

        {:ok, faded} = Image.fade(image, edges: :bottom, length: 10)

        for {y, fraction} <- profile do
          alpha = faded |> Image.get_pixel!(10, y) |> List.last()

          assert_in_delta alpha / alpha_max,
                          fraction,
                          0.01,
                          "#{interpretation} alpha at y=#{y} was #{alpha} of #{alpha_max}"
        end
      end
    end
  end
end
