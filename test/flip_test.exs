defmodule Image.FlipTest do
  use ExUnit.Case, async: true

  alias Vix.Vips.Image, as: Vimage

  describe "flip/2 and flip!/2" do
    setup do
      base = Image.new!(20, 20, color: :white)

      {:ok, marked} =
        Image.mutate(base, fn mutable ->
          {:ok, _} = Image.Draw.rect(mutable, 0, 0, 10, 10, color: :black)
        end)

      {:ok, image: marked}
    end

    test "flips horizontally", %{image: image} do
      assert {:ok, flipped} = Image.flip(image, :horizontal)
      assert Image.get_pixel!(flipped, 15, 5) == [0, 0, 0]
      assert Image.get_pixel!(flipped, 5, 5) == [255, 255, 255]
    end

    test "flips vertically", %{image: image} do
      assert {:ok, flipped} = Image.flip(image, :vertical)
      assert Image.get_pixel!(flipped, 5, 15) == [0, 0, 0]
      assert Image.get_pixel!(flipped, 5, 5) == [255, 255, 255]
    end

    test "returns an error for an invalid direction", %{image: image} do
      assert {:error, %Image.Error{reason: :invalid_argument, value: :diagonal, message: message}} =
               Image.flip(image, :diagonal)

      assert message =~ "Invalid flip direction"
    end

    test "flip!/2 returns an image", %{image: image} do
      assert %Vimage{} = Image.flip!(image, :horizontal)
    end

    test "flip!/2 raises for an invalid direction", %{image: image} do
      # Constructed at runtime so the compiler's type checker does not
      # flag the deliberately invalid direction argument.
      invalid_direction = String.to_atom("diagonal")

      assert_raise Image.Error, fn ->
        Image.flip!(image, invalid_direction)
      end
    end
  end
end
