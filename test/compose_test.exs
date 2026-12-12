defmodule Image.ComposeTest do
  use ExUnit.Case, async: true

  alias Vix.Vips.Image, as: Vimage

  describe "compose/3 with a composition list" do
    setup do
      base = Image.new!(50, 50, color: :white)
      overlay = Image.new!(10, 10, color: :red)
      {:ok, %{base: base, overlay: overlay}}
    end

    test "composes a valid list of overlays", %{base: base, overlay: overlay} do
      assert {:ok, %Vix.Vips.Image{}} =
               Image.compose(base, [{overlay, x: 5, y: 5}, {overlay, x: 20, y: 20}])
    end

    test "returns an error for an invalid composition option", %{base: base, overlay: overlay} do
      # Regression: an invalid option halted the reduction with the unwrapped
      # error, raising CaseClauseError instead of returning {:error, _}.
      assert {:error, %Image.Error{}} = Image.compose(base, [{overlay, x: "10"}])
    end

    test "returns a single-wrapped error for an unknown blend mode", %{
      base: base,
      overlay: overlay
    } do
      # Regression: unknown blend modes were double-wrapped as
      # {:error, {:error, %Image.Error{}}}.
      assert {:error, %Image.Error{reason: :unknown_blend_mode, value: :bogus, message: message}} =
               Image.compose(base, [{overlay, blend_mode: :bogus}])

      assert message =~ "Unknown blend mode"
    end

    test "applies top-level options as defaults for each composition", %{
      base: base,
      overlay: overlay
    } do
      # Regression: options were silently ignored for composition lists.
      # An invalid top-level option must now surface as an error because
      # it applies to each composition.
      assert {:error, %Image.Error{}} =
               Image.compose(base, [overlay], blend_mode: :bogus)

      # And a valid top-level option is inherited by list entries.
      assert {:ok, %Vix.Vips.Image{}} =
               Image.compose(base, [overlay, overlay], blend_mode: :multiply, x: 1, y: 1)
    end
  end

  describe "Image.compose/3 with a single overlay" do
    setup do
      base = Image.new!(40, 40, color: :green)
      overlay = Image.new!(10, 10, color: :red)
      {:ok, %{base: base, overlay: overlay}}
    end

    test "composes at integer offsets", %{base: base, overlay: overlay} do
      assert {:ok, composed} = Image.compose(base, overlay, x: 15, y: 15)
      assert Image.get_pixel!(composed, 20, 20) == [255, 0, 0, 255]
      assert Image.get_pixel!(composed, 0, 0) == [0, 128, 0, 255]
    end

    test "composes with keyword positions", %{base: base, overlay: overlay} do
      assert {:ok, composed} = Image.compose(base, overlay, x: :left, y: :top)
      assert Image.get_pixel!(composed, 0, 0) == [255, 0, 0, 255]

      assert {:ok, composed} = Image.compose(base, overlay, x: :right, y: :bottom)
      assert Image.get_pixel!(composed, 39, 39) == [255, 0, 0, 255]
    end

    test "centers the overlay by default", %{base: base, overlay: overlay} do
      assert {:ok, composed} = Image.compose(base, overlay)
      assert Image.get_pixel!(composed, 20, 20) == [255, 0, 0, 255]
      assert Image.get_pixel!(composed, 5, 5) == [0, 128, 0, 255]
    end

    test "negative offsets are relative to the right and bottom", %{
      base: base,
      overlay: overlay
    } do
      # x = base_width - overlay_width + x, so the overlay is
      # placed at {20, 20} for a -10 offset.
      assert {:ok, composed} = Image.compose(base, overlay, x: -10, y: -10)
      assert Image.get_pixel!(composed, 25, 25) == [255, 0, 0, 255]
      assert Image.get_pixel!(composed, 35, 35) == [0, 128, 0, 255]
    end

    test "accepts a :blend_mode", %{base: base, overlay: overlay} do
      assert {:ok, %Vimage{}} = Image.compose(base, overlay, blend_mode: :multiply)
    end

    test "returns an error for an unknown blend mode", %{base: base, overlay: overlay} do
      assert {:error,
              %Image.Error{
                reason: :unknown_blend_mode,
                value: :bogus,
                message: "Unknown blend mode. Found :bogus"
              }} =
               Image.compose(base, overlay, blend_mode: :bogus)
    end

    test "compose!/3 returns an image", %{base: base, overlay: overlay} do
      assert %Vimage{} = Image.compose!(base, overlay, x: 1, y: 1)
    end

    test "compose!/3 raises for an unknown blend mode", %{base: base, overlay: overlay} do
      assert_raise Image.Error, fn ->
        Image.compose!(base, overlay, blend_mode: :bogus)
      end
    end
  end

  describe "compose/3 with an invalid offset" do
    test "returns :invalid_option" do
      image = Image.new!(20, 20, color: :red)

      assert {:error,
              %Image.Error{reason: :invalid_option, operation: :compose, value: {:x, :nope}}} =
               Image.compose(image, image, x: :nope)

      assert {:error, %Image.Error{reason: :invalid_option, value: {:y, "x"}}} =
               Image.compose(image, image, y: "x")
    end
  end
end
