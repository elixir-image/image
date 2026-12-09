defmodule Image.GuardsTest do
  @moduledoc """
  Tests for the guards `Image` defines: `is_image/1`, `is_box/4`,
  `is_rectangle/4`, `is_size/1`, `is_pixel/1`, `is_percent/1`,
  `is_positive_percent/1` and `is_multiplier/1`.

  """
  use ExUnit.Case, async: true

  require Image

  test "is_image/1" do
    assert Image.is_image(Vix.Vips.Image)
    assert Image.is_image(Vix.Vips.MutableImage)
    refute Image.is_image(Kernel)
  end

  test "is_box/4" do
    assert Image.is_box(0, 0, 10, 10)
    refute Image.is_box(0, 0, 0, 10)
  end

  test "is_rectangle/4" do
    assert Image.is_rectangle({0, 0}, {10, 0}, {10, 10}, {0, 10})
    refute Image.is_rectangle({0, 0}, {10, 1}, {10, 10}, {0, 10})
  end

  test "is_size/1" do
    assert Image.is_size(10)
    refute Image.is_size(0)
  end

  test "is_pixel/1" do
    assert Image.is_pixel(:red)
    assert Image.is_pixel([1, 2, 3])
    refute Image.is_pixel(nil)
  end

  test "is_percent/1, is_positive_percent/1 and is_multiplier/1" do
    assert Image.is_percent(0.5)
    refute Image.is_percent(2.0)
    assert Image.is_positive_percent(0.5)
    refute Image.is_positive_percent(-0.5)
    assert Image.is_multiplier(1.5)
    refute Image.is_multiplier(-1)
  end
end
