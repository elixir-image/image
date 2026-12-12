defmodule Image.BlurTest do
  use ExUnit.Case, async: true

  alias Vix.Vips.Image, as: Vimage

  describe "blur/2 and blur!/2" do
    test "blur!/2 with default options" do
      image = Image.new!(8, 8, color: :red)
      assert %Vimage{} = Image.blur!(image)
    end
  end
end
