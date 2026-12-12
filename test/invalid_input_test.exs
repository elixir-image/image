defmodule Image.InvalidInputTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  # Functions that return {:ok, _} | {:error, _} return an error for an
  # invalid argument instead of raising.

  alias Vix.Vips.Image, as: Vimage

  setup do
    {:ok, image: Image.new!(20, 20, color: :red)}
  end

  describe "an argument Vix rejects is returned as :invalid_argument" do
    test "a value outside the range libvips accepts", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_argument, operation: :getpoint}} =
               Image.get_pixel(image, -1, 2)

      assert {:error, %Image.Error{reason: :invalid_argument, operation: :max}} =
               Image.Math.top_n(image, 10_000_000)

      assert {:error, %Image.Error{reason: :invalid_argument, operation: :draw_rect}} =
               Image.Draw.point(image, 2_000_000_000_000, 1)
    end

    test "a value of the wrong type", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_argument, operation: :linear}} =
               Image.Math.add(image, [:a])

      assert {:error, %Image.Error{reason: :invalid_argument}} = Image.sharpen(:not_an_image)
      assert {:error, %Image.Error{reason: :invalid_argument}} = Image.band_and(:not_an_image)
    end

    test "the bang variant raises an Image.Error", %{image: image} do
      assert_raise Image.Error, ~r/Invalid argument to getpoint/, fn ->
        Image.get_pixel!(image, -1, 2)
      end
    end
  end

  describe "Image.Math" do
    test "divide/2 by zero returns an error", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_argument, operation: :divide}} =
               Image.Math.divide(image, 0)

      assert {:error, %Image.Error{reason: :invalid_argument}} =
               Image.Math.divide(image, [1, 0.0, 1])

      assert {:error, %Image.Error{reason: :invalid_argument}} = Image.Math.divide(6, 0)
    end

    test "divide/2 and subtract/2 with a list holding a non-number", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_argument, operation: :divide}} =
               Image.Math.divide(image, [1, "x", 1])

      assert {:error, %Image.Error{reason: :invalid_argument, operation: :subtract}} =
               Image.Math.subtract(image, [1, "x", 1])
    end
  end

  describe "Image" do
    test "embed/4 with a canvas size that is not two positive integers", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_argument, operation: :embed, value: {:x, 30}}} =
               Image.embed(image, :x, 30)
    end

    test "reduce_noise/2 with an invalid window size", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_argument, value: -1}} =
               Image.reduce_noise(image, -1)

      assert {:error, %Image.Error{reason: :invalid_argument, value: {1}}} =
               Image.reduce_noise(image, {1})
    end

    test "compose/3 with an unknown offset position", %{image: image} do
      assert {:error,
              %Image.Error{reason: :invalid_option, operation: :compose, value: {:x, :nope}}} =
               Image.compose(image, image, x: :nope)

      assert {:error, %Image.Error{reason: :invalid_option, value: {:y, "x"}}} =
               Image.compose(image, image, y: "x")
    end

    test "open/2 with a source that is not a path, binary or stream" do
      assert {:error, %Image.Error{reason: :invalid_argument, operation: :open}} = Image.open(nil)
      assert {:error, %Image.Error{reason: :invalid_argument}} = Image.open(%{})
    end

    test "mutate/2 with a callback that returns something unexpected", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_argument, operation: :mutate, value: :nope}} =
               Image.mutate(image, fn _mutable -> :nope end)
    end

    test "mutate/2 returns any {:ok, term} from the callback", %{image: image} do
      assert {:ok, {%Vimage{}, 5}} = Image.mutate(image, fn _mutable -> {:ok, 5} end)
    end

    test "mutate/2 with an image that cannot be read into memory returns an error" do
      whole = File.read!(Image.TestSupport.image_path("Hong-Kong-2015-07-1998.jpg"))
      truncated = binary_part(whole, 0, div(byte_size(whole), 2))
      image = Image.from_binary!(truncated, fail_on: :truncated)

      assert {:error, %Image.Error{operation: :copy_memory}} =
               Image.mutate(image, fn _mutable -> :ok end)
    end
  end

  describe "Image.Draw" do
    test "an invalid position or size returns :invalid_argument", %{image: image} do
      mask = Image.new!(2, 2, color: 255) |> Image.to_colorspace!(:bw)

      assert {:error, %Image.Error{operation: :point}} = Image.Draw.point(image, -1, 1)
      assert {:error, %Image.Error{operation: :rect}} = Image.Draw.rect(image, 1, 1, -5, 2)
      assert {:error, %Image.Error{operation: :circle}} = Image.Draw.circle(image, :a, 1, 1)
      assert {:error, %Image.Error{operation: :line}} = Image.Draw.line(image, 1, 1, 1.5, 2)
      assert {:error, %Image.Error{operation: :image}} = Image.Draw.image(image, image, -1, 0)
      assert {:error, %Image.Error{operation: :flood}} = Image.Draw.flood(image, -1, 0)
      assert {:error, %Image.Error{operation: :mask}} = Image.Draw.mask(image, mask, -1, 0)
      assert {:error, %Image.Error{operation: :smudge}} = Image.Draw.smudge(image, 0, 0, 0, 5)
    end
  end

  describe "Image.Shape" do
    test "an invalid size returns :invalid_argument" do
      assert {:error, %Image.Error{reason: :invalid_argument, operation: :rect}} =
               Image.Shape.rect(:a, 10)

      assert {:error, %Image.Error{reason: :invalid_argument, operation: :rect}} =
               Image.Shape.rect("10\" onload=\"x", 10)

      assert {:error, %Image.Error{operation: :circle}} = Image.Shape.circle(-1)
      assert {:error, %Image.Error{operation: :ellipse}} = Image.Shape.ellipse(5, 0)
      assert {:error, %Image.Error{operation: :line}} = Image.Shape.line(0, 0, -1, 5)
      assert {:error, %Image.Error{operation: :star}} = Image.Shape.star(2)
      assert {:error, %Image.Error{operation: :polygon}} = Image.Shape.polygon(2)
    end

    test "the bang variants raise an Image.Error" do
      assert_raise Image.Error, fn -> Image.Shape.circle!(-1) end
      assert_raise Image.Error, fn -> Image.Shape.line!(0, 0, -1, 5) end
    end
  end

  describe "Image.Text and Image.Iptc" do
    test "Text.text/2 with a value that cannot be escaped" do
      assert {:error, %Image.Error{reason: :invalid_argument, operation: :text}} =
               Image.Text.text(%{})

      assert {:error, %Image.Error{reason: :invalid_argument, operation: :text}} =
               Image.Text.text(["a", %{}])
    end

    test "Iptc.remove_datasets/2 with names that are not a list" do
      assert {:error, %Image.Error{reason: :invalid_argument, operation: :remove_datasets}} =
               Image.Iptc.remove_datasets("", nil)
    end
  end

  if Code.ensure_loaded?(Nx) do
    describe "Image.to_nx/2" do
      @describetag :nx

      test "an unknown option or backend returns :invalid_option", %{image: image} do
        assert {:error, %Image.Error{reason: :invalid_option, value: {:foo, 1}}} =
                 Image.to_nx(image, foo: 1)

        assert {:error, %Image.Error{reason: :invalid_option, value: {:backend, :nope}}} =
                 Image.to_nx(image, backend: :nope)
      end

      test "a valid backend is accepted", %{image: image} do
        assert {:ok, %Nx.Tensor{}} = Image.to_nx(image, backend: Nx.BinaryBackend)
        assert {:ok, %Nx.Tensor{}} = Image.to_nx(image, backend: {Nx.BinaryBackend, []})
      end
    end
  end

  describe "an image whose pixels cannot be read" do
    # A JPEG with a readable header but only half its data: it opens, and
    # fails when its pixels are read.
    setup do
      whole = File.read!(image_path("Hong-Kong-2015-07-1998.jpg"))
      broken = Image.from_binary!(binary_part(whole, 0, div(byte_size(whole), 2)))
      {:ok, broken: broken, broken_alpha: Image.add_alpha!(broken, :opaque)}
    end

    test "dominant_color/2 returns an error", %{broken: broken, broken_alpha: broken_alpha} do
      assert {:error, %Image.Error{}} = Image.dominant_color(broken)
      assert {:error, %Image.Error{}} = Image.dominant_color(broken_alpha)
      assert {:error, %Image.Error{}} = Image.dominant_color(broken_alpha, method: :imagequant)
    end

    test "delta_e/3 returns an error", %{broken: broken} do
      assert {:error, %Image.Error{}} = Image.delta_e(broken, :red)
      assert {:error, %Image.Error{}} = Image.delta_e(:red, broken)
    end

    test "dhash/2 returns an error", %{broken: broken} do
      assert {:error, %Image.Error{}} = Image.dhash(broken)
    end

    test "equalize/2 with :luminance returns an error", %{broken: broken} do
      assert {:error, %Image.Error{}} = Image.equalize(broken, :luminance)
    end
  end
end
