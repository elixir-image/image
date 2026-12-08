# `Image.Kino` is compiled only when the optional `:kino` dependency is
# available, so the tests are defined only when it exists.
if Code.ensure_loaded?(Image.Kino) do
  defmodule Image.KinoTest do
    use ExUnit.Case, async: true

    @moduletag :kino

    setup do
      {:ok, image: Image.new!(40, 300, color: :red)}
    end

    test "show/2 scales a tall image down to :max_height", %{image: image} do
      assert %Kino.Image{} = Image.Kino.show(image, max_height: 100)
    end

    test "show/2 leaves a short image unscaled", %{image: image} do
      assert %Kino.Image{} = Image.Kino.show(image, max_height: 1000)
    end

    test "show/2 returns an error for a :max_height that is not a positive number",
         %{image: image} do
      for max_height <- [0, -5, "100", nil] do
        assert {:error, %Image.Error{reason: :invalid_option, value: {:max_height, ^max_height}}} =
                 Image.Kino.show(image, max_height: max_height)
      end
    end
  end
end
