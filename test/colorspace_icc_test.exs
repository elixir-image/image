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

    test "gives a pixel the inks that a color drawn on a CMYK image has" do
      profile = cmyk_profile()

      # A conversion in one step is 10 or more levels off for the dark colors.
      for color <- [[0, 0, 30], [30, 0, 30], [0, 30, 0], [45, 30, 30], [216, 76, 86]],
          output <- [:cmyk, profile] do
        image = Image.new!(8, 8, color: color)
        {:ok, converted} = Image.to_colorspace(image, output, [])
        {:ok, deep} = Image.to_colorspace(image, output, depth: 16)

        drawn = Image.Draw.rect!(converted, 0, 0, 4, 4, color: color)
        inks = Image.get_pixel!(drawn, 1, 1)

        assert Image.colorspace(converted) == :cmyk
        assert_close(Image.get_pixel!(converted, 6, 6), inks, 2)
        assert_close(Enum.map(Image.get_pixel!(deep, 6, 6), &(&1 / 257)), inks, 2)
      end
    end

    test "converts a CMYK image as to_colorspace/2 does", %{hk: image} do
      {:ok, image} = Image.thumbnail(image, 200)
      {:ok, cmyk} = Image.to_colorspace(image, :cmyk, [])
      {:ok, cmyk} = Image.copy_memory(cmyk)
      {:ok, untagged} = Image.ICCProfile.remove(cmyk)
      assert {:error, _no_profile} = Image.ICCProfile.embedded(untagged)

      for source <- [cmyk, untagged, Image.add_alpha!(cmyk, 128)],
          options <- [[], [intent: :relative], [input_profile: :cmyk]] do
        {:ok, expected} = Image.to_colorspace(source, :srgb)
        {:ok, converted} = Image.to_colorspace(source, :srgb, options)

        assert Image.shape(converted) == Image.shape(expected)
        assert largest_difference(converted, expected) <= 4
      end
    end

    test "converts to CMYK from the profile of the image, unless one is given" do
      color = [200, 50, 20]
      {:ok, p3} = Image.to_colorspace(Image.new!(4, 4, color: color), :p3, [])
      untagged = Image.new!(4, 4, color: Image.get_pixel!(p3, 0, 0))

      inks = fn image, options ->
        {:ok, converted} = Image.to_colorspace(image, :cmyk, options)
        Image.get_pixel!(converted, 0, 0)
      end

      assert_close(inks.(p3, []), inks.(Image.new!(4, 4, color: color), []), 3)
      assert inks.(p3, input_profile: :p3) == inks.(p3, [])
      assert inks.(untagged, input_profile: :p3) == inks.(p3, [])
      assert inks.(p3, input_profile: :srgb) == inks.(untagged, [])
      refute inks.(untagged, []) == inks.(p3, [])
    end

    test "converts to CMYK with every intent, and keeps an alpha band", %{hk: image} do
      {:ok, image} = Image.thumbnail(image, 100)

      for intent <- [:relative, :perceptual, :saturation, :absolute] do
        assert {:ok, converted} = Image.to_colorspace(image, :cmyk, intent: intent)
        assert {:ok, _binary} = Image.write(converted, :memory, suffix: ".jpg")
      end

      {:ok, converted} = Image.to_colorspace(Image.add_alpha!(image, 128), :cmyk, [])
      assert Image.bands(converted) == 5
      assert List.last(Image.get_pixel!(converted, 5, 5)) == 128
    end

    test "rejects an invalid depth", %{hk: image} do
      assert {:error, %Image.Error{reason: :invalid_option, value: {:depth, 12}}} =
               Image.to_colorspace(image, :srgb, depth: 12)
    end
  end

  # A CMYK profile in a file, which is the one that libvips has built in.
  defp cmyk_profile do
    {:ok, profile} = Vix.Vips.Operation.profile_load("cmyk")
    path = Path.join(System.tmp_dir!(), "image-cmyk-#{System.unique_integer([:positive])}.icc")
    File.write!(path, profile)
    on_exit(fn -> File.rm(path) end)
    path
  end

  defp largest_difference(image, other) do
    {:ok, difference} = Image.Math.subtract(image, other)
    {:ok, size} = Vix.Vips.Operation.abs(difference)
    {:ok, {largest, _position}} = Vix.Vips.Operation.max(size)
    largest
  end

  defp assert_close(actual, expected, tolerance) do
    for {one, other} <- Enum.zip(actual, expected) do
      assert_in_delta one, other, tolerance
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
