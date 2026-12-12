defmodule Image.MutateTest do
  use ExUnit.Case, async: true

  alias Vix.Vips.Image, as: Vimage

  describe "mutate/2" do
    test "returns a mutated image" do
      image = Image.new!(20, 20, color: :white)

      assert {:ok, %Vimage{} = mutated} =
               Image.mutate(image, fn mutable ->
                 {:ok, _} = Image.Draw.rect(mutable, 0, 0, 10, 10, color: :black)
               end)

      assert Image.shape(mutated) == {20, 20, 3}
      assert Image.get_pixel!(mutated, 5, 5) == [0, 0, 0]
      assert Image.get_pixel!(mutated, 15, 15) == [255, 255, 255]
    end
  end
end
