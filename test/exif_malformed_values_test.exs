defmodule Image.ExifMalformedValuesTest do
  use ExUnit.Case, async: true

  # A malformed or hostile file can store any EXIF tag with any type, so
  # each decoder can be handed an integer out of its table, text that is
  # not what it expects, a list of numbers or code points, a rational,
  # nil or :infinity. None of these may raise.

  alias Image.Exif
  alias Image.Exif.Decode

  # Every tag the decoder names lies in one of these ranges; the rest
  # reach its fallback clause, which is swept too.
  @tags Enum.concat([0x0000..0x0300//1, 0x8000..0xA500//1, 0xC000..0xFFFF//1])

  @malformed_values [
    nil,
    :infinity,
    0xFFFF,
    -1,
    1.5,
    "",
    "abc",
    "1/3",
    "ab:cd:ef gh:ij:kl",
    "2020:01:01 10:00:0x",
    "2020::01 10:00:00",
    <<0xFF, 0xFE, 0x00>>,
    [],
    [1, 2],
    [0xD800, 1],
    [1.5, 2.5],
    ["1/3", "1/3"],
    [0x110000, 0, 0, 0],
    [?0, 0x1FF, ?2, ?3],
    ["a", "b", "c", "d"]
  ]

  describe "Image.Exif.Decode.tag/3" do
    test "never raises for a malformed value of any tag" do
      for type <- [:tiff, :exif, :gps],
          tag <- @tags,
          value <- @malformed_values do
        assert {_name, _decoded} = Decode.tag(type, tag, value)
      end
    end
  end

  describe "Image.Exif.extract_exif/1 and Image.exif/1 with malformed values" do
    test "a DateTime stored as a SHORT is kept as the number" do
      blob = tiff([{0x0132, 3, 1, <<132::little-16, 0::16>>}])

      assert {:ok, %{modify_date: 132}} = Exif.extract_exif(blob)
      assert {:ok, %{modify_date: 132}} = Image.exif(with_exif(blob))
    end

    test "a DateTime that is not digits is kept as the text" do
      blob = tiff_with_text(0x0132, "2020:01:01 10:00:0x")

      assert {:ok, %{modify_date: "2020:01:01 10:00:0x"}} = Exif.extract_exif(blob)
    end

    test "an orientation holding an invalid code point is reported as unknown" do
      blob = tiff([{0x0112, 3, 2, <<0xD800::little-16, 1::little-16>>}])

      assert {:ok, %{orientation: "Unknown ([55296, 1])"}} = Exif.extract_exif(blob)
    end

    test "Image.Privacy.scan/1 reads such an image" do
      blob = tiff([{0x0132, 3, 1, <<132::little-16, 0::16>>}])
      image = with_exif(blob)

      assert {:ok, _findings} = Image.Privacy.scan(image)
    end
  end

  # A little-endian TIFF with one IFD whose entries are
  # {tag, format, count, four value bytes}.
  defp tiff(entries) do
    count = length(entries)

    ifd =
      for {tag, format, value_count, value} <- entries, into: <<>> do
        <<tag::little-16, format::little-16, value_count::little-32, value::binary-size(4)>>
      end

    <<"II", 42::little-16, 8::little-32, count::little-16, ifd::binary, 0::little-32>>
  end

  # A TIFF whose one ASCII entry is stored after the IFD.
  defp tiff_with_text(tag, text) do
    text = text <> <<0>>
    offset = 8 + 2 + 12 + 4

    <<"II", 42::little-16, 8::little-32, 1::little-16, tag::little-16, 2::little-16,
      byte_size(text)::little-32, offset::little-32, 0::little-32, text::binary>>
  end

  defp with_exif(blob) do
    {:ok, image} =
      Vix.Vips.Image.mutate(Image.new!(4, 4), fn mutable ->
        Vix.Vips.MutableImage.set(mutable, "exif-data", :VipsBlob, "Exif" <> <<0, 0>> <> blob)
      end)

    image
  end
end
