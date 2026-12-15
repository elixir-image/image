defmodule Image.TextTest do
  use ExUnit.Case, async: true

  import Image.TestSupport

  alias Image.Shape
  alias Image.Text
  alias Vix.Vips.Image, as: Vimage

  # The doctests and the reference-image tests render with the test fonts,
  # so they are tagged `:text` and run only when those are configured.
  doctest Image.Text, tags: [:text]

  @markup ~s(<span color="red">Red</span> <span color="blue">Blue</span>)
  @red [255, 0, 0]
  @blue [0, 0, 255]
  @black [0, 0, 0]
  @white [255, 255, 255]

  @points [[0, 0], [0, 100], [70, 100], [90, 0]]
  @polygon_color [116, 214, 245]

  describe "Image.Text.text/2" do
    test "renders text with default options as an image with alpha" do
      assert {:ok, %Vimage{} = image} = Image.Text.text("hello", font_size: 20)
      assert Image.bands(image) == 4
      assert Image.has_alpha?(image)
    end

    test "renders text with an explicit font and weight" do
      assert {:ok, %Vimage{}} =
               Image.Text.text("hello", font: "Helvetica", font_size: 20, font_weight: :bold)
    end

    # Each character is drawn in the first family of the list that has it,
    # and a family that is not found is passed over.
    @tag :text
    test "takes a comma-separated list of font families" do
      draw = fn font -> Text.text!("Hello", font: font, font_size: 40) end

      assert {:ok, +0.0, _} = Image.compare(draw.("No Such Family, Inter"), draw.("Inter"))
      assert {:ok, +0.0, _} = Image.compare(draw.("Anton, Inter"), draw.("Anton"))
      refute Image.shape(draw.("Anton, Inter")) == Image.shape(draw.("Inter, Anton"))
    end

    test "renders text with a fill color" do
      assert {:ok, %Vimage{}} =
               Image.Text.text("hello", font_size: 20, text_fill_color: "red")
    end

    test "a background fill color and padding expands the image" do
      assert {:ok, plain} = Image.Text.text("hello", font_size: 20)

      assert {:ok, padded} =
               Image.Text.text("hello",
                 font_size: 20,
                 background_fill_color: "blue",
                 padding: 10
               )

      assert Image.width(padded) == Image.width(plain) + 20
      assert Image.height(padded) == Image.height(plain) + 20
    end

    test "padding can be expressed as a two-element list" do
      assert {:ok, plain} = Image.Text.text("hello", font_size: 20)

      assert {:ok, padded} =
               Image.Text.text("hello",
                 font_size: 20,
                 background_fill_color: "blue",
                 padding: [10, 5]
               )

      assert Image.width(padded) == Image.width(plain) + 20
      assert Image.height(padded) == Image.height(plain) + 10
    end

    test "a background stroke draws a border" do
      assert {:ok, %Vimage{}} =
               Image.Text.text("hello",
                 font_size: 20,
                 background_fill_color: "blue",
                 background_stroke_color: "red",
                 background_stroke_width: 2,
                 padding: 5
               )
    end

    test "transparent text forces a background" do
      assert {:ok, %Vimage{} = image} =
               Image.Text.text("hello", font_size: 20, text_fill_color: :transparent)

      assert Image.has_alpha?(image)
    end

    test "text can be positioned on a sized background" do
      assert {:ok, %Vimage{} = image} =
               Image.Text.text("hi",
                 font_size: 20,
                 width: 200,
                 height: 100,
                 x: :center,
                 y: :middle,
                 background_fill_color: "green"
               )

      assert Image.width(image) == 200
      assert Image.height(image) == 100
    end

    test "letter spacing is accepted" do
      assert {:ok, %Vimage{}} =
               Image.Text.text("hello", font_size: 20, letter_spacing: 5)
    end

    test "returns an error for an invalid option" do
      assert {:error, _reason} = Image.Text.text("hello", align: :bogus)
    end

    test "returns an error when :height is given without :width" do
      assert {:error, %Image.Error{}} = Image.Text.text("hello", height: 100)
    end

    test "x and y locations :right and :bottom with canvas dimensions" do
      assert {:ok, _} =
               Image.Text.text("hi", x: :right, y: :bottom, width: 300, height: 200)
    end
  end

  describe "Image.Text.text!/2" do
    test "returns an image" do
      assert %Vimage{} = Image.Text.text!("hello", font_size: 20)
    end

    test "raises on an invalid option" do
      assert_raise Image.Error, fn ->
        Image.Text.text!("hello", align: :bogus)
      end
    end
  end

  describe "Image.Text.simple_text/2" do
    test "renders text without background or padding" do
      assert {:ok, %Vimage{} = image} = Image.Text.simple_text("hey", font_size: 20)
      assert Image.bands(image) == 4
    end

    test "returns an error for an invalid option" do
      assert {:error, _reason} = Image.Text.simple_text("hey", align: :bogus)
    end

    test "simple_text!/2 returns an image" do
      assert %Vimage{} = Image.Text.simple_text!("hey", font_size: 20)
    end

    test "simple_text!/2 raises on an invalid option" do
      assert_raise Image.Error, fn ->
        Image.Text.simple_text!("hey", align: :bogus)
      end
    end

    test "a pango span string is passed through unescaped" do
      assert {:ok, _} = Image.Text.simple_text("<span foreground=\"red\">hi</span>")
    end
  end

  describe "Image.Text markup colors" do
    test "text_fill_color: :markup takes each color from the Pango markup" do
      assert {:ok, image} =
               Image.Text.simple_text({:safe, @markup},
                 font_size: 20,
                 text_fill_color: :markup
               )

      colors = opaque_colors(image)

      assert MapSet.member?(colors, @red)
      assert MapSet.member?(colors, @blue)
    end

    test "the rendered image keeps the shape the other fill colors produce" do
      assert {:ok, image} =
               Image.Text.simple_text({:safe, @markup},
                 font_size: 20,
                 text_fill_color: :markup
               )

      assert Image.bands(image) == 4
      assert Image.has_alpha?(image)
      assert Image.colorspace(image) == :srgb
    end

    test "markup colors are ignored without the option, so the default is unchanged" do
      assert {:ok, image} = Image.Text.simple_text({:safe, @markup}, font_size: 20)

      assert opaque_colors(image) == MapSet.new([@white])
    end

    test "text with no color in the markup renders black" do
      assert {:ok, image} =
               Image.Text.simple_text("plain", font_size: 20, text_fill_color: :markup)

      assert opaque_colors(image) == MapSet.new([@black])
    end

    test "text/2 keeps the markup colors through background, padding and border" do
      assert {:ok, image} =
               Image.Text.text({:safe, @markup},
                 font_size: 20,
                 text_fill_color: :markup,
                 background_fill_color: :white,
                 padding: 10,
                 background_stroke_color: :black
               )

      colors = opaque_colors(image)

      assert MapSet.member?(colors, @red)
      assert MapSet.member?(colors, @blue)
    end

    test ":markup validates, and an unknown fill color still does not" do
      assert {:ok, _options} = Image.Options.Text.validate_options(text_fill_color: :markup)

      assert {:error, _reason} =
               Image.Options.Text.validate_options(text_fill_color: :not_a_color)
    end

    test ":transparent still renders a single band mask" do
      assert {:ok, image} =
               Image.Text.simple_text("hey", font_size: 20, text_fill_color: :transparent)

      assert Image.bands(image) == 1
    end
  end

  describe "Image.Text.add_background/2" do
    setup do
      {:ok, text} = Image.Text.simple_text("hey", font_size: 20)
      {:ok, %{text: text}}
    end

    test "adds a background color", %{text: text} do
      assert {:ok, %Vimage{} = with_background} =
               Image.Text.add_background(text, background_fill_color: "blue")

      assert Image.shape(with_background) == Image.shape(text)
    end

    test "default options preserve the image shape", %{text: text} do
      assert {:ok, unchanged} = Image.Text.add_background(text)
      assert Image.shape(unchanged) == Image.shape(text)
    end

    test "add_background!/2 returns an image", %{text: text} do
      assert %Vimage{} = Image.Text.add_background!(text, background_fill_color: "blue")
    end

    test "add_background with :none background is a no-op" do
      {:ok, text} = Image.Text.simple_text("hi")

      assert {:ok, ^text} =
               Image.Text.add_background(text, %{background_fill_color: :none})
    end
  end

  describe "Image.Text.add_background_padding/2" do
    setup do
      {:ok, text} = Image.Text.simple_text("hey", font_size: 20)
      {:ok, %{text: text}}
    end

    test "expands the image by the padding", %{text: text} do
      assert {:ok, padded} =
               Image.Text.add_background_padding(text,
                 background_fill_color: "blue",
                 padding: 10
               )

      assert Image.width(padded) == Image.width(text) + 20
      assert Image.height(padded) == Image.height(text) + 20
    end

    test "add_background_padding!/2 returns an image", %{text: text} do
      assert %Vimage{} =
               Image.Text.add_background_padding!(text,
                 background_fill_color: "blue",
                 padding: 5
               )
    end

    test "an invalid colour in validated-map form returns an error", %{text: text} do
      options = %{
        padding: [5, 5],
        background_fill_color: :not_a_colour,
        background_fill_opacity: 1.0
      }

      assert {:error, %Image.Error{}} = Image.Text.add_background_padding(text, options)
    end
  end

  describe "Image.Text.add_background_border/2" do
    setup do
      {:ok, text} = Image.Text.simple_text("hey", font_size: 20)
      {:ok, %{text: text}}
    end

    test "adds a border when a stroke color and padding are provided", %{text: text} do
      assert {:ok, %Vimage{}} =
               Image.Text.add_background_border(text,
                 background_stroke_color: "red",
                 padding: 5
               )
    end

    test "default options preserve the image shape", %{text: text} do
      assert {:ok, unchanged} = Image.Text.add_background_border(text)
      assert Image.shape(unchanged) == Image.shape(text)
    end

    test "add_background_border!/2 returns an image", %{text: text} do
      assert %Vimage{} =
               Image.Text.add_background_border!(text,
                 background_stroke_color: "red",
                 padding: 5
               )
    end

    test "add_background_border with :none stroke or zero padding is a no-op" do
      {:ok, text} = Image.Text.simple_text("hi")

      assert {:ok, ^text} =
               Image.Text.add_background_border(text, %{background_stroke_color: :none})

      assert {:ok, ^text} =
               Image.Text.add_background_border(text, %{
                 background_stroke_color: :blue,
                 padding: 0
               })
    end
  end

  describe "Image.Text fitting to lines" do
    @long "The quick brown fox jumps over the lazy dog and keeps on running far beyond the hills"

    test "uses the largest size when the text fits at it" do
      {:ok, fitted} =
        Image.Text.simple_text("Short", font_size: [60, 44], width: 600, max_lines: 1)

      {:ok, at_largest} = Image.Text.simple_text("Short", font_size: 60, width: 600)

      assert Image.shape(fitted) == Image.shape(at_largest)
    end

    test "steps down to the first size at which the text fits" do
      {:ok, fitted} = Image.Text.simple_text(@long, font_size: [60, 20], width: 600, max_lines: 2)
      {:ok, at_smaller} = Image.Text.simple_text(@long, font_size: 20, width: 600)

      assert Image.shape(fitted) == Image.shape(at_smaller)
    end

    test "shortens the text at the smallest size when it fits at none" do
      {:ok, unfitted} = Image.Text.simple_text(@long, font_size: 30, width: 300)
      {:ok, one_line} = Image.Text.simple_text(@long, font_size: 30)

      {:ok, fitted} = Image.Text.simple_text(@long, font_size: [30], width: 300, max_lines: 1)

      assert Image.width(fitted) <= 300
      assert Image.height(fitted) <= Image.height(one_line)
      assert Image.height(fitted) < Image.height(unfitted)
    end

    test "a single size with :max_lines is fitted" do
      {:ok, fitted} = Image.Text.simple_text(@long, font_size: 30, width: 300, max_lines: 2)
      {:ok, unfitted} = Image.Text.simple_text(@long, font_size: 30, width: 300)
      {:ok, two_lines} = Image.Text.simple_text(@long <> "\n" <> @long, font_size: 30)

      assert Image.height(fitted) <= Image.height(two_lines)
      assert Image.height(fitted) < Image.height(unfitted)
    end

    test "the ellipsis is the one given" do
      options = [font_size: [30], width: 300, max_lines: 1]

      {:ok, with_ellipsis} = Image.Text.simple_text(@long, options)
      {:ok, without} = Image.Text.simple_text(@long, Keyword.put(options, :ellipsis, ""))

      assert Image.width(without) < Image.width(with_ellipsis)
    end

    test "a word wider than :width counts as not fitting" do
      word = "Supercalifragilisticexpialidocious"
      {:ok, unfitted} = Image.Text.simple_text(word, font_size: 30)
      assert Image.width(unfitted) > 150

      {:ok, fitted} = Image.Text.simple_text(word, font_size: [30], width: 150, max_lines: 1)
      assert Image.width(fitted) <= 150
    end

    test "fits within :height and is placed on a :width by :height canvas" do
      {:ok, fitted} =
        Image.Text.simple_text(@long, font_size: [60, 44, 30], width: 600, height: 100)

      assert {600, 100, 4} = Image.shape(fitted)
    end

    test "markup is clipped to the lines rather than shortened" do
      markup = {:safe, "<b>Bold</b> " <> @long}
      {:ok, one_line} = Image.Text.simple_text(@long, font_size: 30)

      {:ok, fitted} = Image.Text.simple_text(markup, font_size: [30], width: 300, max_lines: 1)

      assert Image.width(fitted) <= 300
      assert Image.height(fitted) <= Image.height(one_line)
    end

    test "a box too small for any text is clipped to the box" do
      {:ok, fitted} = Image.Text.simple_text(@long, font_size: [40], width: 20, max_lines: 1)

      assert Image.width(fitted) <= 20
    end

    test "text/2 adds its background to fitted text" do
      assert {:ok, %Vimage{} = image} =
               Image.Text.text(@long,
                 font_size: [60, 44],
                 width: 600,
                 max_lines: 2,
                 background_fill_color: :blue,
                 padding: 10
               )

      assert Image.width(image) <= 620
    end

    test "a list of sizes needs a :width" do
      assert {:error, %Image.Error{reason: :invalid_option}} =
               Image.Text.simple_text(@long, font_size: [60, 44])
    end

    test ":max_lines needs a :width" do
      assert {:error, %Image.Error{reason: :invalid_option}} =
               Image.Text.simple_text(@long, max_lines: 2)
    end

    test ":max_lines needs a font size other than 0" do
      assert {:error, %Image.Error{reason: :invalid_option}} =
               Image.Text.simple_text(@long, font_size: 0, width: 300, max_lines: 2)
    end

    test "invalid sizes, line counts and ellipses are errors" do
      for options <- [
            [font_size: []],
            [font_size: [40, 0]],
            [font_size: [40, 2.5]],
            [max_lines: 0],
            [max_lines: :two],
            [ellipsis: :dots]
          ] do
        assert {:error, %Image.Error{}} =
                 Image.Text.simple_text(@long, Keyword.put(options, :width, 300))
      end
    end
  end

  describe "Image.Text.text_with_fit/2" do
    @sentences "One two. Three four five. Six seven eight nine ten eleven twelve."

    test "reports the font size and text of unfitted text" do
      assert {:ok, {%Vimage{}, fit}} = Image.Text.text_with_fit("Hello", font_size: 24)
      assert fit == %{font_size: 24, text: "Hello", truncated?: false}
    end

    test "draws the same image as text/2" do
      options = [font_size: [40, 20], width: 120, max_lines: 2]
      {:ok, image} = Image.Text.text(@sentences, options)
      {:ok, {fitted, _fit}} = Image.Text.text_with_fit(@sentences, options)

      assert Image.shape(image) == Image.shape(fitted)
      assert Vimage.write_to_binary(image) == Vimage.write_to_binary(fitted)
    end

    test "reports the largest size from the list at which the text fits" do
      {:ok, {_image, fit}} =
        Image.Text.text_with_fit("Hi", font_size: [40, 20], width: 400, max_lines: 1)

      assert fit == %{font_size: 40, text: "Hi", truncated?: false}
    end

    test "reports a smaller size when the larger one does not fit" do
      {:ok, {_image, fit}} =
        Image.Text.text_with_fit("Several words here",
          font_size: [400, 10],
          width: 400,
          max_lines: 1
        )

      assert fit == %{font_size: 10, text: "Several words here", truncated?: false}
    end

    test "reports text shortened at a word, with the ellipsis" do
      {:ok, {_image, fit}} =
        Image.Text.text_with_fit(@sentences, font_size: 20, width: 150, max_lines: 1)

      assert fit.truncated?
      assert String.ends_with?(fit.text, "…")
      kept = String.trim_trailing(fit.text, "…")
      assert String.starts_with?(@sentences, kept)
      assert String.at(@sentences, String.length(kept)) in [" ", "."]
    end

    test ":shorten_at :sentence keeps whole sentences" do
      {:ok, {_image, fit}} =
        Image.Text.text_with_fit(@sentences,
          font_size: 20,
          width: 400,
          max_lines: 1,
          shorten_at: :sentence,
          ellipsis: ""
        )

      assert fit.truncated?
      assert fit.text in ["One two.", "One two. Three four five."]
    end

    test ":shorten_at :sentence falls back to words when no sentence fits" do
      text = "One long first sentence with many words in it. Two."

      {:ok, {_image, fit}} =
        Image.Text.text_with_fit(text,
          font_size: 20,
          width: 150,
          max_lines: 1,
          shorten_at: :sentence
        )

      assert fit.truncated?
      assert String.ends_with?(fit.text, "…")
      refute String.contains?(fit.text, ".")
    end

    test "a full stop inside a number does not end a sentence" do
      text = "Pi is 3.14 or so. More words follow this one."

      {:ok, {_image, fit}} =
        Image.Text.text_with_fit(text,
          font_size: 20,
          width: 250,
          max_lines: 1,
          shorten_at: :sentence,
          ellipsis: ""
        )

      assert fit.text == "Pi is 3.14 or so."
    end

    test "reports markup that is cut to the box as truncated and whole" do
      markup = "<b>Bold</b> text that is long enough to need cutting off"

      {:ok, {image, fit}} =
        Image.Text.text_with_fit({:safe, markup}, font_size: 20, width: 100, max_lines: 1)

      assert Image.width(image) <= 100
      assert fit == %{font_size: 20, text: markup, truncated?: true}
    end

    test "rejects an invalid :shorten_at" do
      assert {:error, %Image.Error{reason: :invalid_option}} =
               Image.Text.text_with_fit("Hello", shorten_at: :paragraph)
    end
  end

  describe "Image.Text.text_with_fit/2 with text much longer than fits" do
    test "is shortened as a shorter text is, however long it is" do
      for piece <- ["word ", "x"], options <- [[max_lines: 2], [height: 50]] do
        options = [font_size: [40, 20, 10], width: 100] ++ options

        {:ok, {short, short_fit}} =
          Image.Text.text_with_fit(String.duplicate(piece, 200), options)

        {:ok, {long, long_fit}} =
          Image.Text.text_with_fit(String.duplicate(piece, 20_000), options)

        assert long_fit == short_fit
        assert long_fit.truncated?
        assert Image.shape(long) == Image.shape(short)
      end
    end

    test "text with more different characters than can be drawn on one line is shortened" do
      text = Enum.map_join(0x4E00..0x55FF, &<<&1::utf8>>)

      assert {:ok, {image, %{truncated?: true}}} =
               Image.Text.text_with_fit(text, font_size: 40, width: 400, max_lines: 2)

      assert Image.width(image) <= 400
    end

    test "markup too large to draw is cropped to the lines asked for" do
      markup = "<b>" <> String.duplicate("word <i>&amp;</i> ", 20_000) <> "</b>"
      options = [font_size: [40, 20], width: 400, max_lines: 2]

      assert {:ok, {image, %{font_size: 20, text: ^markup, truncated?: true}}} =
               Image.Text.text_with_fit({:safe, markup}, options)

      assert Image.width(image) <= 400
      assert Image.height(image) <= 80
    end

    test "long invalid markup returns an error" do
      for markup <- ["<b>word ", "this & that ", "<nope>word</nope> "] do
        markup = String.duplicate(markup, 10_000)

        assert {:error, %Image.Error{}} =
                 Image.Text.text_with_fit({:safe, markup}, font_size: 20, width: 99, max_lines: 2)
      end
    end

    # Looking for the end of each of these in turn takes minutes.
    @tag timeout: 20_000
    test "markup with many unfinished tags, comments or entities returns an error in good time" do
      for markup <- ["<a ", "<!-- ", "<a \"", "&", "&a"] do
        markup = String.duplicate(markup, 40_000)

        assert {:error, %Image.Error{}} =
                 Image.Text.text_with_fit({:safe, markup}, font_size: 20, width: 99, max_lines: 2)
      end
    end

    test "blank lines in the middle of the text count as lines" do
      text = "a" <> String.duplicate("\n", 100_000) <> "b"

      assert {:ok, {_image, %{text: "a…", truncated?: true}}} =
               Image.Text.text_with_fit(text, font_size: 20, width: 100, max_lines: 2)
    end

    test "blank space around text that otherwise fits is dropped, not the text" do
      options = [font_size: [40, 20], width: 400, max_lines: 2]

      for text <- ["Hello\n\n\n", "\n\n\nHello", String.duplicate("\n", 100_000) <> "Hello"] do
        assert {:ok, {_image, %{font_size: 40, text: "Hello", truncated?: false}}} =
                 Image.Text.text_with_fit(text, options)
      end

      assert {:ok, {_image, %{text: "\nHello"}}} = Image.Text.text_with_fit("\nHello", options)
    end

    test "a :max_lines taller than can be drawn sets no limit" do
      for max_lines <- [1_000, 1_000_000] do
        assert {:ok, {_image, %{text: "Hello", truncated?: false}}} =
                 Image.Text.text_with_fit("Hello", font_size: 40, width: 400, max_lines: max_lines)
      end
    end

    test "leading blank space does not hide the text" do
      for blank <- [" ", "\n"] do
        text = String.duplicate(blank, 100) <> "Hello"

        assert {:ok, {_image, %{text: ^text}}} =
                 Image.Text.text_with_fit(text, font_size: [20], width: 3000)
      end
    end

    test "text that starts with punctuation is cut after it" do
      text = "--- " <> String.duplicate("word ", 50)

      assert {:ok, {_image, %{text: "--- word" <> _rest, truncated?: true}}} =
               Image.Text.text_with_fit(text,
                 font_size: 20,
                 width: 150,
                 max_lines: 1,
                 ellipsis: ""
               )
    end

    test "a number or an atom is fitted as its string" do
      for {text, string} <- [{123, "123"}, {1.5, "1.5"}, {:abc, "abc"}] do
        assert {:ok, {_image, %{text: ^string}}} =
                 Image.Text.text_with_fit(text, font_size: 20, width: 100, max_lines: 1)
      end
    end
  end

  describe "Image.Text.text_with_fit!/2" do
    test "returns the image and the fit" do
      assert {%Vimage{}, %{font_size: 24}} = Image.Text.text_with_fit!("Hello", font_size: 24)
    end

    test "raises on an invalid option" do
      assert_raise Image.Error, fn -> Image.Text.text_with_fit!("Hello", shorten_at: :paragraph) end
    end
  end

  describe "Image.Text text set wider than :width" do
    @word "Supercalifragilisticexpialidocious words"
    @persian "سلام دنیا این یک عنوان طولانی است که باید کوتاه شود تا در کارت جا بگیرد و بیشتر"

    test "a word wider than :width is broken between characters" do
      {:ok, unwrapped} = Image.Text.simple_text(@word, font_size: 30)
      {:ok, wrapped} = Image.Text.simple_text(@word, font_size: 30, width: 200)

      assert Image.width(unwrapped) > 200
      assert Image.width(wrapped) <= 200
      assert Image.height(wrapped) > Image.height(unwrapped)
    end

    test "a word wider than :width is broken at an integer :x" do
      assert {:ok, image} = Image.Text.simple_text(@word, font_size: 30, width: 200, x: 0)
      assert Image.width(image) <= 200
    end

    test "a word wider than :width is broken on a :width by :height canvas" do
      assert {:ok, image} = Image.Text.simple_text(@word, font_size: 30, width: 200, height: 150)
      assert {200, 150, 4} = Image.shape(image)
    end

    test "text/2 adds its background to text with a broken word" do
      assert {:ok, image} =
               Image.Text.text(@word, font_size: 30, width: 200, background_fill_color: :blue)

      assert Image.width(image) <= 200
    end

    test "right-to-left text is kept within :width" do
      for options <- [[], [align: :right], [height: 400]] do
        options = Keyword.merge([font_size: 60, width: 500], options)

        assert {:ok, image} = Image.Text.simple_text(@persian, options)
        assert Image.width(image) <= 500
      end
    end

    test "fitting steps a long word down a size rather than breaking it" do
      # A width between the long word's width at each size, whatever the font.
      {:ok, at_30} = Image.Text.simple_text("Supercalifragilisticexpialidocious", font_size: 30)
      {:ok, at_20} = Image.Text.simple_text("Supercalifragilisticexpialidocious", font_size: 20)
      width = div(Image.width(at_30) + Image.width(at_20), 2)

      {:ok, fitted} =
        Image.Text.simple_text(@word, font_size: [30, 20], width: width, max_lines: 2)

      {:ok, at_smaller} = Image.Text.simple_text(@word, font_size: 20, width: width)

      assert Image.shape(fitted) == Image.shape(at_smaller)
    end

    test "fitting keeps a size whose only excess is a glyph overhang" do
      {:ok, fitted} =
        Image.Text.simple_text(@persian, font_size: [60, 44], width: 500, max_lines: 20)

      {:ok, at_largest} = Image.Text.simple_text(@persian, font_size: 60, width: 500)

      assert Image.shape(fitted) == Image.shape(at_largest)
    end
  end

  # The distinct fully opaque colors in a four band image, read straight from
  # the pixel data. This is what the Pango markup determines.
  describe "Image.Text default arguments" do
    test "text and simple_text with default options" do
      assert {:ok, _} = Image.Text.text("hi")
      assert %Vix.Vips.Image{} = Image.Text.text!("hi")
      assert {:ok, _} = Image.Text.simple_text("hi")
      assert %Vix.Vips.Image{} = Image.Text.simple_text!("hi")
    end

    test "add_background and friends with default options" do
      {:ok, text} = Image.Text.simple_text("hi")

      assert {:ok, _} = Image.Text.add_background(text)
      assert %Vix.Vips.Image{} = Image.Text.add_background!(text)
      assert {:ok, _} = Image.Text.add_background_padding(text)
      assert %Vix.Vips.Image{} = Image.Text.add_background_padding!(text)
      assert {:ok, _} = Image.Text.add_background_border(text)
      assert %Vix.Vips.Image{} = Image.Text.add_background_border!(text)
    end
  end

  describe "Image.Options.Text" do
    test "integer x and y positions validate" do
      assert {:ok, options} = Image.Options.Text.validate_options(x: 3, y: 4)
      assert options.x == 3
      assert options.y == 4
    end

    test "out-of-bounds x and y return an error struct" do
      assert {:error, %Image.Error{reason: :out_of_bounds, value: {90, 4}, message: message}} =
               Image.Text.text("hello world", x: 90, y: 4, width: 100, height: 50)

      assert message =~ "outside the image bounds"
    end

    test "explicit nil width and height" do
      assert {:ok, _} = Image.Text.text("hi", width: nil, height: nil)
    end

    test "integer font weight and dpi" do
      assert {:ok, _} = Image.Text.text("hi", font_weight: 700, dpi: 100)
    end

    test "deprecated :font_file key is renamed and nil is removed" do
      assert {:ok, _} = Image.Text.text("hi", font_file: nil)
    end

    test ":fontfile as a binary is accepted" do
      # The font file does not need to exist for option validation;
      # pango falls back to the default font.
      assert {:ok, options} = Image.Options.Text.validate_options(fontfile: "/no/such/font.ttf")
      assert options.fontfile == "/no/such/font.ttf"
    end

    test "align :right, :center and raw vips atoms" do
      assert {:ok, _} = Image.Text.text("hi", align: :right, width: 100)
      assert {:ok, _} = Image.Text.text("hi", align: :center, width: 100)
      assert {:ok, _} = Image.Text.text("hi", align: :VIPS_ALIGN_LOW, width: 100)
    end

    test "transparent text applies the default black background" do
      assert {:ok, options} =
               Image.Options.Text.validate_options(text_fill_color: :transparent)

      assert options.background_fill_color == "#000000"
    end

    test "any Image.Pixel color is accepted" do
      for color <- [0.5, [0.5, 0.5, 0.5], 128, [128, 128, 128], :gray, "hsl(0 0% 50%)"] do
        assert {:ok, options} =
                 Image.Options.Text.validate_options(
                   text_fill_color: color,
                   background_fill_color: color,
                   background_stroke_color: color
                 )

        assert options.text_fill_color == "#808080"
        assert options.background_fill_color == "#808080"
        assert options.background_stroke_color == "#808080"
      end
    end

    test "a padded background is filled with the color times the opacity" do
      for {color, expected} <- [{0.5, [128, 128, 128, 179]}, {[255, 0, 0, 128], [255, 0, 0, 90]}] do
        assert {:ok, image} = Image.Text.text("Hi", background_fill_color: color, padding: 10)
        assert Image.get_pixel(image, 1, 1) == {:ok, expected}
      end
    end

    test "a text fill color with alpha makes the text that transparent" do
      assert {:ok, image} = Image.Text.text("Hi", font_size: 40, text_fill_color: [255, 0, 0, 128])
      {_bands, alpha} = Image.split_alpha(image)
      assert {:ok, 128.0} = Image.Math.max(alpha)

      assert {:ok, opaque} = Image.Text.text("Hi", font_size: 40, text_fill_color: [255, 0, 0])
      {_bands, alpha} = Image.split_alpha(opaque)
      assert {:ok, 255.0} = Image.Math.max(alpha)
    end

    test "height without width is an error" do
      assert {:error, _} = Image.Options.Text.validate_options(height: 50, width: nil)
    end
  end

  describe "Image.Text invalid text and options" do
    test "text that is not a string or safe markup returns :invalid_argument" do
      for text <- [
            nil,
            %{},
            ["a", %{}],
            {1, 2},
            {:a, :b, :c},
            {:safe, 7},
            {:safe, {1}},
            {:safe, ["ok", 9_999_999]}
          ] do
        assert {:error, %Image.Error{reason: :invalid_argument, value: ^text}} =
                 Image.Text.text(text)

        assert {:error, %Image.Error{reason: :invalid_argument, value: ^text}} =
                 Image.Text.simple_text(text)
      end

      assert {:ok, _image} = Image.Text.text({:safe, ["H", ?i, ["!" | "!"]]})
    end

    test "options that are not a keyword list or a validated map return :invalid_argument" do
      for options <- [:nope, [1, 2], %{}, %{font: "Helvetica"}] do
        assert {:error, %Image.Error{reason: :invalid_argument, value: ^options} = error} =
                 Image.Text.text("Hi", options)

        assert error.message =~ "Expected options to be a keyword list"

        assert {:error, %Image.Error{reason: :invalid_argument, value: ^options}} =
                 Image.Options.Text.validate_options(options)

        assert {:error, %Image.Error{reason: :invalid_argument, value: ^options}} =
                 Image.Text.simple_text("Hi", options)
      end
    end

    test "the background functions return :invalid_argument for a partial map" do
      {:ok, image} = Image.Text.simple_text("Hi")

      {:ok, validated} =
        Image.Options.Text.validate_options(background_fill_color: :red, padding: 4)

      for {function, operation} <- [
            {&Image.Text.add_background/2, :add_background},
            {&Image.Text.add_background_padding/2, :add_background_padding},
            {&Image.Text.add_background_border/2, :add_background_border}
          ] do
        for options <- [%{background_fill_color: :red}, :nope] do
          assert {:error,
                  %Image.Error{reason: :invalid_argument, value: ^options, operation: ^operation}} =
                   function.(image, options)
        end

        assert {:error, %Image.Error{reason: :invalid_argument, value: :x}} = function.(:x, [])
        assert {:ok, _image} = function.(image, validated)
      end
    end

    test "text that is not valid UTF-8 returns :invalid_argument with the text" do
      for text <- [<<255, 254>>, {:safe, [<<255>>]}] do
        assert {:error, %Image.Error{reason: :invalid_argument, value: ^text} = error} =
                 Image.Text.text(text)

        assert error.message =~ "not valid UTF-8"
      end
    end

    test "a :dpi of 0 returns :invalid_option" do
      assert {:error, %Image.Error{reason: :invalid_option, value: {:dpi, 0}}} =
               Image.Text.text("a", dpi: 0)
    end

    test "an unknown :font_weight returns :invalid_option" do
      for weight <- [:foo, "zz", "", nil, "bold'", "b-old", "extra--bold", <<255>>, 0, 1001] do
        assert {:error, %Image.Error{reason: :invalid_option, value: {:font_weight, ^weight}}} =
                 Image.Text.text("a", font_weight: weight)
      end
    end

    test "every font weight name Pango has renders, as an atom or a string" do
      weights = ~w(thin ultralight extralight light semilight demilight book normal regular
        medium semibold demibold bold ultrabold extrabold heavy black ultraheavy extraheavy
        ultrablack extrablack)a

      for weight <- weights do
        assert {:ok, from_atom} = Image.Text.text("a", font_weight: weight)
        assert {:ok, from_string} = Image.Text.text("a", font_weight: Atom.to_string(weight))
        assert Vimage.write_to_binary(from_atom) == Vimage.write_to_binary(from_string)
      end
    end

    test "a font weight given as a string is applied" do
      {:ok, bold} = Image.Text.text("Hello", font_weight: :bold)
      {:ok, normal} = Image.Text.text("Hello", font_weight: :normal)
      refute Vimage.write_to_binary(bold) == Vimage.write_to_binary(normal)

      for weight <- ["bold", "Bold", :Bold] do
        {:ok, image} = Image.Text.text("Hello", font_weight: weight)
        assert Vimage.write_to_binary(image) == Vimage.write_to_binary(bold)
      end

      assert {:ok, %{font_weight: :semibold}} =
               Image.Options.Text.validate_options(font_weight: "Semi-Bold")
    end
  end

  defp opaque_colors(image) do
    {:ok, binary} = Vimage.write_to_binary(image)

    for <<red::8, green::8, blue::8, alpha::8 <- binary>>, alpha == 255, into: MapSet.new() do
      [red, green, blue]
    end
  end

  describe "Image.Text :width and :height" do
    test "zero or a negative number returns :invalid_option" do
      for width <- [0, -5] do
        assert {:error, %Image.Error{reason: :invalid_option, value: {:width, ^width}}} =
                 Image.Text.text("a", width: width)
      end

      for height <- [0, -1] do
        assert {:error, %Image.Error{reason: :invalid_option, value: {:height, ^height}}} =
                 Image.Text.text("a", width: 100, height: height)
      end
    end
  end

  describe "rendering against reference images" do
    @describetag :text

    setup do
      image = image_path("Singapore-2016-09-5887.jpg")
      {:ok, image} = Image.open(image, access: :random)

      {:ok, %{image: image}}
    end

    test "compositing several images in a pipeline", %{image: base_image} do
      validate_path = validate_path("compose/composition_1.tif")

      {:ok, polygon} =
        Shape.polygon(@points,
          fill_color: @polygon_color,
          stroke_color: "none",
          height: Image.height(base_image),
          opacity: 0.8
        )

      {:ok, explore_new} = Text.text("EXPLORE NEW", font_size: 70, font: "DIN Alternate")
      {:ok, places} = Text.text("PLACES", font_size: 70, font: "DIN Alternate")
      {:ok, blowout} = Text.text("BLOWOUT SINGAPORE SALE", font_size: 30, font: "DIN Alternate")

      {:ok, start_saving} =
        Text.text("START SAVING",
          font_size: 30,
          padding: 20,
          background_fill_color: "none",
          background_stroke_color: "white",
          background_stroke_width: 5
        )

      final_image =
        base_image
        |> Image.compose!(polygon, x: :middle, y: :top)
        |> Image.compose!(explore_new, x: 260, y: 200)
        |> Image.compose!(places, x: 260, y: 260)
        |> Image.compose!(blowout, x: 260, y: 340)
        |> Image.compose!(start_saving, x: 260, y: 400)

      # |> Image.preview()

      # Image.write(final_image, validate_path)
      assert_images_equal(final_image, validate_path)
    end

    test "Transparent text on a full image background", %{image: base_image} do
      validate_path = validate_path("compose/composition_2.png")

      {:ok, singapore} =
        Text.text("SINGAPORE",
          font_size: 160,
          font: "DIN Alternate",
          padding: base_image,
          text_fill_color: :transparent,
          background_fill_color: "black",
          background_fill_opacity: 0.6
        )

      {:ok, final_image} = Image.compose(base_image, singapore, x: :center, y: :middle)

      # Image.write(final_image, validate_path)
      assert_images_equal(final_image, validate_path)
    end

    test "Large letter spacing isn't clipped" do
      validate_path = validate_path("text/large_letter_spacing.tif")

      {:ok, spacing} = Text.text("Hello", letter_spacing: 50)

      # Image.write(spacing, validate_path)
      assert_images_equal(spacing, validate_path)
    end

    test "Autofit text with letter spacing" do
      validate_path = validate_path("text/autofit_letter_spacing.tif")

      {:ok, text} =
        Image.Text.text("This is some text",
          width: 100,
          height: 50,
          align: :left,
          letter_spacing: 6
        )

      # Image.preview text
      # Image.preview Image.open!(validate_path)

      # Image.write(text, validate_path)
      assert_images_equal(text, validate_path, 2300.0)
    end

    test "Text centered on a base image", %{image: base_image} do
      validate_path = validate_path("compose/composition_3.tif")

      {:ok, singapore} = Text.text("Singapore", font_size: 100, font: "DIN Alternate")
      final_image = Image.compose!(base_image, singapore, x: :center, y: :middle)

      # Image.preview final_image
      # Image.preview Image.open!(validate_path)

      # Image.write(final_image, validate_path)
      assert_images_equal(final_image, validate_path)
    end

    test "compositing several images in a composition list", %{image: base_image} do
      validate_path = validate_path("compose/composition_4.tif")

      {:ok, polygon} =
        Shape.polygon(@points,
          fill_color: @polygon_color,
          stroke_color: "none",
          height: Image.height(base_image),
          opacity: 0.8
        )

      {:ok, explore_new} = Text.text("EXPLORE NEW", font_size: 70, font: "DIN Alternate")
      {:ok, places} = Text.text("PLACES", font_size: 70, font: "DIN Alternate")
      {:ok, blowout} = Text.text("BLOWOUT SINGAPORE SALE", font_size: 30, font: "DIN Alternate")

      {:ok, start_saving} =
        Text.text("START SAVING",
          font_size: 30,
          padding: 20,
          background_fill_color: "none",
          background_stroke_color: "white",
          background_stroke_width: 5
        )

      final_image =
        base_image
        |> Image.compose!([
          {polygon, x: :center, y: :top},
          {explore_new, y_baseline: :top, x_baseline: :left, dx: 20, dy: 200},
          {places, dy: 10},
          {blowout, dy: 20},
          {start_saving, dy: 50}
        ])

      # Image.preview final_image
      # Image.preview Image.open!(validate_path)

      # Image.write(final_image, validate_path)
      assert_images_equal(final_image, validate_path)
    end

    test "Autofit text default colors" do
      validate_path = validate_path("text/autofit_default.tif")

      {:ok, image} =
        Image.Text.text("This is some multiline text", height: 300, width: 300)

      # Image.preview image
      # Image.preview Image.open!(validate_path)

      assert {300, 300, 4} = Image.shape(image)
      assert_images_equal(image, validate_path)
    end

    test "Autofit text default colors and justification" do
      validate_path = validate_path("text/autofit_default_with_justify.tif")

      {:ok, image} =
        Image.Text.text("This is some multiline text",
          height: 300,
          width: 300,
          justify: true
        )

      # Image.preview image
      # Image.preview Image.open!(validate_path)

      # Image.write(image, validate_path)
      assert {300, 300, 4} = Image.shape(image)
      assert_images_equal(image, validate_path)
    end

    test "Autofit text alternate colors" do
      validate_path = validate_path("text/autofit_default_with_alternate_color.tif")

      {:ok, image} =
        Image.Text.text("This is some multiline text",
          height: 300,
          width: 300,
          text_fill_color: :green
        )

      # Image.write(image, validate_path)
      assert {300, 300, 4} = Image.shape(image)
      assert_images_equal(image, validate_path)
    end

    test "Autofit text composed over a base image", %{image: base_image} do
      validate_path = validate_path("text/autofit_default_composed_on_base_image.tif")

      {:ok, text_image} =
        Image.Text.text("Singapore skyline text in a 300x300 centred box",
          height: 300,
          width: 300,
          text_fill_color: :white
        )

      {:ok, final_image} = Image.compose(base_image, text_image, x: :middle, y: :center)

      # Image.preview final_image
      # Image.preview Image.open!(validate_path)

      # Image.write(final_image, validate_path)
      assert_images_equal(final_image, validate_path)
    end

    test "simple text generation" do
      assert Image.Text.simple_text("name",
               width: 290,
               height: 50,
               text_fill_color: "#A15B35"
             )
    end

    test "Adding background padding to an image that has no alpha" do
      image_file = "jose.png"
      validate_file = "jose_with_border.png"

      image_path = image_path(image_file)
      validate_path = validate_path(validate_file)

      image = Image.open!(image_path)

      {:ok, padded} =
        Image.Text.add_background_padding(image, background_fill_color: :blue, padding: 50)

      # Image.preview padded
      # Image.preview Image.open!(validate_path)

      # {:ok, _image} = Image.write(padded, validate_path)
      assert_images_equal(padded, validate_path)
    end

    test "Image.Text.text with a :height option but no :width option is an error" do
      assert {:error, _} = Image.Text.text("This is the text", height: 200)
    end

    test "Image.Text.text with :font_weight" do
      for weight <- [:normal, :bold, :ultrabold, :light, :ultralight] do
        validate_path = validate_path("text/font_weight_#{weight}.tif")

        {:ok, image} = Image.Text.text("Some text", font_weight: weight)
        # {:ok, _image} = Image.write(image, validate_path)

        assert_images_equal(image, validate_path)
      end
    end
  end
end
