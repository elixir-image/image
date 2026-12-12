defmodule Image.DeltaETest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  describe "Image.delta_e/3" do
    test "identical colors have zero difference in all versions" do
      for version <- [:de00, :de76, :decmc] do
        assert {:ok, +0.0} = Image.delta_e([0, 0, 0], [0, 0, 0], version)
      end
    end

    test "black and white are completely different" do
      assert {:ok, 100.0} = Image.delta_e([0, 0, 0], [255, 255, 255])
      assert {:ok, 100.0} = Image.delta_e([0, 0, 0], [255, 255, 255], :de76)
    end

    test "different versions return different distances" do
      assert {:ok, de00} = Image.delta_e(:green, :misty_rose, :de00)
      assert {:ok, de76} = Image.delta_e(:green, :misty_rose, :de76)
      assert {:ok, decmc} = Image.delta_e(:green, :misty_rose, :decmc)

      assert de00 != de76
      assert de76 != decmc
    end

    test "colors can be expressed as names or hex strings" do
      assert {:ok, distance} = Image.delta_e(:misty_rose, "#ffe4e1")
      assert_in_delta distance, 0.0, 0.001
    end

    test "images can be used in place of colors" do
      red = Image.new!(1, 1, color: :red)
      blue = Image.new!(1, 1, color: :blue)

      assert {:ok, distance} = Image.delta_e(red, blue)
      assert distance > 0

      assert {:ok, ^distance} = Image.delta_e(red, :blue)
      assert {:ok, ^distance} = Image.delta_e(:red, blue)
    end

    test "returns an error for an invalid version" do
      assert {:error,
              %Image.Error{reason: :invalid_argument, operation: :delta_e, value: :de99} = error} =
               Image.delta_e([0, 0, 0], [255, 255, 255], :de99)

      assert Exception.message(error) =~ "Invalid delta_e version :de99"
    end

    test "delta_e!/3 returns the distance" do
      assert Image.delta_e!([0, 0, 0], [255, 255, 255]) == 100.0
    end

    test "delta_e!/3 raises for an invalid version" do
      assert_raise Image.Error, fn ->
        Image.delta_e!([0, 0, 0], [255, 255, 255], :de99)
      end
    end
  end

  describe "an image whose pixels cannot be read" do
    test "delta_e/3 returns an error" do
      broken = broken_image()

      assert {:error, %Image.Error{}} = Image.delta_e(broken, :red)
      assert {:error, %Image.Error{}} = Image.delta_e(:red, broken)
    end
  end
end
