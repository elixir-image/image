if Code.ensure_loaded?(Evision) do
  defmodule Image.Evision.Test do
    use ExUnit.Case, async: true

    alias Vix.Vips.Image, as: Vimage

    test "an image round-trips through eVision" do
      image = Image.new!(4, 3, color: :red)

      assert {:ok, %Evision.Mat{} = mat} = Image.to_evision(image)
      assert {:ok, %Vimage{} = round_tripped} = Image.from_evision(mat)
      assert Image.shape(round_tripped) == {4, 3, 3}
      assert Image.get_pixel!(round_tripped, 0, 0) == [255, 0, 0]
    end

    test "to_evision/2 without BGR conversion keeps the RGB order" do
      image = Image.new!(2, 2, color: :red)

      assert {:ok, %Evision.Mat{} = mat} = Image.to_evision(image, false)
      pixel = Evision.Mat.to_nx(mat)[0][0]
      assert Nx.to_list(pixel) == [255, 0, 0]
    end

    test "to_evision/2 returns an error for an image without three bands" do
      image = Image.new!(2, 2, bands: 4)

      assert {:error, %Image.Error{reason: :wrong_band_count, operation: :to_evision}} =
               Image.to_evision(image)
    end

    test "from_evision/1 wraps an eVision failure in an Image.Error" do
      mat = Evision.Mat.zeros({4, 4, 2}, :u8)

      assert {:error, %Image.Error{operation: :from_evision, message: message}} =
               Image.from_evision(mat)

      assert message =~ "OpenCV"
    end
  end
end
