defmodule Image.Colorspace.ICC.Test do
  @moduledoc """
  Tests for the ICC-profile-driven `Image.to_colorspace/3`
  variant added in 0.67.0.
  """
  use ExUnit.Case, async: true
  import Image.TestSupport

  setup do
    %{hk: Image.open!(image_path("Hong-Kong-2015-07-1998.jpg"))}
  end

  describe "Image.to_colorspace/3" do
    test "converts via a libvips built-in profile (:srgb)", %{hk: image} do
      assert {:ok, converted} = Image.to_colorspace(image, :srgb, intent: :perceptual)
      assert Image.width(converted) == Image.width(image)
      assert Image.height(converted) == Image.height(image)
    end

    test ":depth: 16 produces a deeper output", %{hk: image} do
      assert {:ok, converted} = Image.to_colorspace(image, :srgb, depth: 16)
      band_format = Vix.Vips.Image.format(converted)
      assert band_format in [:VIPS_FORMAT_USHORT, :VIPS_FORMAT_SHORT]
    end

    test "all four intents are accepted", %{hk: image} do
      for intent <- [:relative, :perceptual, :saturation, :absolute] do
        assert {:ok, _} = Image.to_colorspace(image, :srgb, intent: intent)
      end
    end

    test "rejects an unknown ICC profile", %{hk: image} do
      assert {:error, %Image.Error{reason: :unknown_icc_profile}} =
               Image.to_colorspace(image, :not_a_profile, [])
    end

    test "rejects an unknown intent", %{hk: image} do
      assert {:error, %Image.Error{reason: :invalid_option, value: {:intent, :bogus}}} =
               Image.to_colorspace(image, :srgb, intent: :bogus)
    end

    test "rejects an invalid depth", %{hk: image} do
      assert {:error, %Image.Error{reason: :invalid_option, value: {:depth, 12}}} =
               Image.to_colorspace(image, :srgb, depth: 12)
    end
  end

  describe "to_colorspace/2 and to_colorspace!/2" do
    setup do
      {:ok, image: Image.new!(10, 10, color: [200, 50, 50])}
    end

    test "converts to :lab and back to :srgb", %{image: image} do
      assert {:ok, lab} = Image.to_colorspace(image, :lab)
      assert Image.colorspace(lab) == :lab

      assert {:ok, srgb} = Image.to_colorspace(lab, :srgb)
      assert Image.colorspace(srgb) == :srgb

      [red, green, blue] = Image.get_pixel!(srgb, 5, 5)
      assert_in_delta red, 200, 2
      assert_in_delta green, 50, 2
      assert_in_delta blue, 50, 2
    end

    test "converts to :lch", %{image: image} do
      assert {:ok, lch} = Image.to_colorspace(image, :lch)
      assert Image.colorspace(lch) == :lch
    end

    test "converts to :labs", %{image: image} do
      assert {:ok, labs} = Image.to_colorspace(image, :labs)
      assert Image.colorspace(labs) == :labs
    end

    test "converts to :scrgb", %{image: image} do
      assert {:ok, scrgb} = Image.to_colorspace(image, :scrgb)
      assert Image.colorspace(scrgb) == :scrgb
      assert {:f, _} = Image.band_format(scrgb)
    end

    test "converts to :rgb16", %{image: image} do
      assert {:ok, rgb16} = Image.to_colorspace(image, :rgb16)
      assert Image.colorspace(rgb16) == :rgb16
      assert Image.band_format(rgb16) == {:u, 16}
    end

    test "converts to :cmyk", %{image: image} do
      assert {:ok, cmyk} = Image.to_colorspace(image, :cmyk)
      assert Image.colorspace(cmyk) == :cmyk
      assert Image.bands(cmyk) == 4
    end

    test "converts to :bw", %{image: image} do
      assert {:ok, bw} = Image.to_colorspace(image, :bw)
      assert Image.colorspace(bw) == :bw
      assert Image.bands(bw) == 1
    end

    test "returns an error for an unknown colorspace", %{image: image} do
      assert {:error,
              %Image.Error{
                reason: :unknown_interpretation,
                value: :not_a_colorspace,
                message: message
              }} = Image.to_colorspace(image, :not_a_colorspace)

      assert message =~ "Unknown interpretation"
    end

    test "to_colorspace!/2 returns an image", %{image: image} do
      bw = Image.to_colorspace!(image, :bw)
      assert Image.colorspace(bw) == :bw
    end

    test "to_colorspace!/2 raises for an unknown colorspace", %{image: image} do
      assert_raise Image.Error, fn ->
        Image.to_colorspace!(image, :not_a_colorspace)
      end
    end
  end
end
