defmodule Image.TestSupport.ICCProfileBuilder do
  @moduledoc false

  # Builds the RGB profiles in `priv/icc` from the published primaries,
  # white point and gamma of each color space, so that Image ships no
  # profile copied from another vendor. Each is an ICC version 2.1 display
  # profile with a matrix and one gamma per channel, as Adobe's and
  # Apple's are. `test/icc_profile_test.exs` checks that the files are
  # exactly what this module builds. To rebuild them:
  #
  #     MIX_ENV=test mix run -e 'Image.TestSupport.ICCProfileBuilder.write_all()'

  import Bitwise

  # The PCS illuminant, D50.
  @d50 {0.9642, 1.0, 0.8249}

  @bradford [
    [0.8951, 0.2664, -0.1614],
    [-0.7502, 1.7135, 0.0367],
    [0.0389, -0.0685, 1.0296]
  ]

  @copyright "Apache License 2.0, from the Image library for Elixir"

  # The CIE 1931 xy chromaticities of the red, green and blue primaries and
  # of the white point, and the gamma as an 8.8 fixed point number.
  # Apple's Generic RGB is not the older "Apple RGB" of a Trinitron
  # display, whose primaries are 0.625/0.340, 0.280/0.595, 0.155/0.070.
  @profiles %{
    "adobe_rgb_compatible.icc" => %{
      description: "Compatible with Adobe RGB (1998)",
      primaries: [{0.64, 0.33}, {0.21, 0.71}, {0.15, 0.06}],
      white: {0.3127, 0.3290},
      gamma: 563
    },
    "apple_rgb_compatible.icc" => %{
      description: "Compatible with Apple Generic RGB",
      primaries: [{0.630, 0.340}, {0.295, 0.605}, {0.155, 0.077}],
      white: {0.3127, 0.3290},
      gamma: 461
    }
  }

  def profiles do
    @profiles
  end

  def write_all do
    for {name, _spec} <- @profiles do
      path = Path.join(["priv", "icc", name])
      File.mkdir_p!(Path.dirname(path))
      File.write!(path, build(name))
    end
  end

  def build(name) do
    %{description: description, primaries: primaries, white: white, gamma: gamma} =
      Map.fetch!(@profiles, name)

    [red, green, blue] = adapted_colorants(primaries, white)
    curve = curve(gamma)

    tags = [
      {"desc", description(description)},
      {"cprt", text(@copyright)},
      {"wtpt", xyz(xyz_of(white))},
      {"rXYZ", xyz(red)},
      {"gXYZ", xyz(green)},
      {"bXYZ", xyz(blue)},
      {"rTRC", curve},
      {"gTRC", curve},
      {"bTRC", curve}
    ]

    assemble(tags)
  end

  # The tag data follows the header and the tag table, each tag starting
  # on a four byte boundary. The three curves are the same, so they share
  # one copy of the data.
  defp assemble(tags) do
    table_size = 4 + 12 * length(tags)

    {entries, data, _offsets} =
      Enum.reduce(tags, {[], <<>>, %{}}, fn {signature, bytes}, {entries, data, offsets} ->
        case Map.fetch(offsets, bytes) do
          {:ok, offset} ->
            {[{signature, offset, byte_size(bytes)} | entries], data, offsets}

          :error ->
            offset = 128 + table_size + byte_size(data)
            padded = pad(bytes)
            offsets = Map.put(offsets, bytes, offset)
            {[{signature, offset, byte_size(bytes)} | entries], data <> padded, offsets}
        end
      end)

    table =
      for {signature, offset, size} <- Enum.reverse(entries), into: <<length(tags)::32>> do
        <<signature::binary-4, offset::32, size::32>>
      end

    size = 128 + byte_size(table) + byte_size(data)
    header(size) <> table <> data
  end

  defp header(size) do
    {x, y, z} = @d50

    <<size::32, 0::32, 0x02100000::32, "mntr", "RGB ", "XYZ ", 2026::16, 12::16, 13::16, 0::16,
      0::16, 0::16, "acsp", 0::32, 0::32, 0::32, 0::32, 0::64, 0::32, s15_fixed16(x)::binary,
      s15_fixed16(y)::binary, s15_fixed16(z)::binary, 0::32, 0::128, 0::224>>
  end

  defp description(text) do
    ascii = text <> <<0>>

    <<"desc", 0::32, byte_size(ascii)::32, ascii::binary, 0::32, 0::32, 0::16, 0::8, 0::536>>
  end

  defp text(text) do
    <<"text", 0::32, text::binary, 0>>
  end

  defp xyz({x, y, z}) do
    <<"XYZ ", 0::32, s15_fixed16(x)::binary, s15_fixed16(y)::binary, s15_fixed16(z)::binary>>
  end

  defp curve(gamma) do
    <<"curv", 0::32, 1::32, gamma::16>>
  end

  defp pad(bytes) do
    case rem(byte_size(bytes), 4) do
      0 -> bytes
      remainder -> bytes <> :binary.copy(<<0>>, 4 - remainder)
    end
  end

  defp s15_fixed16(value) do
    fixed = round(value * 65_536)
    <<fixed &&& 0xFFFFFFFF::32>>
  end

  # The XYZ of each primary under the white point, scaled so that the
  # three sum to the white, then adapted to D50 by the Bradford transform.
  defp adapted_colorants(primaries, white) do
    {wx, wy, wz} = xyz_of(white)
    columns = Enum.map(primaries, &xyz_of/1)
    [sr, sg, sb] = solve(transpose(Enum.map(columns, &Tuple.to_list/1)), [wx, wy, wz])

    adaptation = adaptation(xyz_of(white), @d50)

    columns
    |> Enum.zip([sr, sg, sb])
    |> Enum.map(fn {{x, y, z}, scale} ->
      [ax, ay, az] = multiply(adaptation, [x * scale, y * scale, z * scale])
      {ax, ay, az}
    end)
  end

  defp xyz_of({x, y}) do
    {x / y, 1.0, (1.0 - x - y) / y}
  end

  defp adaptation({sx, sy, sz}, {dx, dy, dz}) do
    [ps, gs, bs] = multiply(@bradford, [sx, sy, sz])
    [pd, gd, bd] = multiply(@bradford, [dx, dy, dz])
    scale = [[pd / ps, 0.0, 0.0], [0.0, gd / gs, 0.0], [0.0, 0.0, bd / bs]]

    @bradford
    |> inverse()
    |> product(scale)
    |> product(@bradford)
  end

  defp multiply(matrix, vector) do
    for row <- matrix do
      row
      |> Enum.zip(vector)
      |> Enum.map(fn {a, b} -> a * b end)
      |> Enum.sum()
    end
  end

  defp product(left, right) do
    columns = transpose(right)

    for row <- left do
      for column <- columns do
        row
        |> Enum.zip(column)
        |> Enum.map(fn {a, b} -> a * b end)
        |> Enum.sum()
      end
    end
  end

  defp transpose(matrix) do
    matrix
    |> Enum.zip()
    |> Enum.map(&Tuple.to_list/1)
  end

  defp solve(matrix, vector) do
    multiply(inverse(matrix), vector)
  end

  defp inverse([[a, b, c], [d, e, f], [g, h, i]]) do
    determinant = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g)

    [
      [e * i - f * h, c * h - b * i, b * f - c * e],
      [f * g - d * i, a * i - c * g, c * d - a * f],
      [d * h - e * g, b * g - a * h, a * e - b * d]
    ]
    |> Enum.map(fn row -> Enum.map(row, &(&1 / determinant)) end)
  end
end
