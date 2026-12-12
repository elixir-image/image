defmodule Image.GammaTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Vix.Vips.Image, as: Vimage

  describe "gamma/2 and gamma!/2" do
    setup do
      %{
        cat: Image.open!(image_path("cat.png"))
      }
    end

    test "gamma greater than 1.0 brightens midtones" do
      image = Image.new!(10, 10, color: [100, 100, 100])

      assert {:ok, adjusted} = Image.gamma(image, 2.2)
      [red, _green, _blue] = Image.get_pixel!(adjusted, 5, 5)
      assert red > 100
    end

    test "gamma less than 1.0 darkens midtones" do
      image = Image.new!(10, 10, color: [100, 100, 100])

      assert {:ok, adjusted} = Image.gamma(image, 0.5)
      [red, _green, _blue] = Image.get_pixel!(adjusted, 5, 5)
      assert red < 100
    end

    test "gamma!/2 returns an image" do
      image = Image.new!(10, 10, color: [100, 100, 100])

      assert %Vimage{} = Image.gamma!(image, 2.2)
    end

    test "is a no-op at exponent 1.0", %{cat: image} do
      orig_pixel = Image.get_pixel!(image, 270, 180)
      {:ok, same} = Image.gamma(image, 1.0)
      assert Image.get_pixel!(same, 270, 180) == orig_pixel
    end

    test "exponent > 1.0 brightens the image", %{cat: image} do
      [r, _, _, _] = Image.get_pixel!(image, 270, 180)
      {:ok, brighter} = Image.gamma(image, 1.5)
      [r2, _, _, _] = Image.get_pixel!(brighter, 270, 180)
      assert r2 > r
    end

    test "exponent < 1.0 darkens the image", %{cat: image} do
      [r, _, _, _] = Image.get_pixel!(image, 270, 180)
      {:ok, darker} = Image.gamma(image, 0.6)
      [r2, _, _, _] = Image.get_pixel!(darker, 270, 180)
      assert r2 < r
    end

    test "returns an error for non-positive exponents", %{cat: image} do
      assert {:error, %Image.Error{reason: :invalid_argument, value: +0.0}} =
               Image.gamma(image, 0.0)

      assert {:error, %Image.Error{reason: :invalid_argument, value: -0.5}} =
               Image.gamma(image, -0.5)
    end

    test "returns an error for an exponent of the wrong type", %{cat: image} do
      for exponent <- [nil, "", :"", :bad, [1], %{}] do
        assert {:error, %Image.Error{reason: :invalid_argument, value: ^exponent}} =
                 Image.gamma(image, exponent),
               "#{inspect(exponent)} was not rejected"
      end
    end

    test "gamma!/2 raises Image.Error, not FunctionClauseError", %{cat: image} do
      assert_raise Image.Error, fn -> Image.gamma!(image, 0.0) end
    end

    test "gamma! raises only on invalid input", %{cat: image} do
      assert %Vix.Vips.Image{} = Image.gamma!(image, 1.4)
    end
  end
end
