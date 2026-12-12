defmodule Image.ShiftColor do
  @moduledoc false

  # The implementation of `Image.shift_color/2`.
  #
  # The distance d of a pixel from the color is measured in Lab a and b. With
  # u = (d / threshold)^2, a pixel with u < 1 moves by sqrt(1 - u) of the
  # difference between the two colors in a and b, and by 1 - u of it in L. Every
  # other pixel is taken from the original image, because converting it to Lab
  # and back would round it.

  alias Image.{ICCProfile, Pixel}
  alias Image.Vips.Image, as: VipsImage
  alias Image.Vips.Operation
  alias Vix.Vips.Image, as: Vimage

  # A smaller threshold is treated as this one, which still matches only the
  # color itself, so that dividing by it cannot overflow.
  @min_threshold 1.0e-6

  # A band taken from an image keeps the interpretation of that image.
  @grey_interpretations [:bw, :grey16, :srgb, :rgb, :rgb16, :scrgb, :multiband]

  @spec shift(image :: Vimage.t(), options :: map()) :: {:ok, Vimage.t()} | {:error, Image.error()}
  def shift(%Vimage{} = image, options) do
    {colors, alpha} = Image.split_alpha(image)

    with :ok <- check_bands(image, colors),
         {:ok, from} <- color_to_lab(colors, options.color, :color),
         {:ok, to} <- color_to_lab(colors, options.replace_with, :replace_with),
         {:ok, shifted} <- shift_bands(colors, from, to, options.threshold) do
      put_alpha(shifted, alpha)
    end
  end

  defp shift_bands(image, _from, _to, threshold) when threshold == 0 do
    {:ok, image}
  end

  defp shift_bands(image, from, to, threshold) do
    with {:ok, lab} <- to_lab(image),
         {:ok, remaining} <- remaining(lab, from, max(threshold, @min_threshold)),
         {:ok, shifted} <- shift_lab(lab, remaining, Enum.zip_with(to, from, &(&1 - &2))),
         {:ok, shifted} <- from_lab(shifted, image) do
      select(image, shifted, remaining)
    end
  end

  # 1 - u, or 0 outside the threshold.
  defp remaining(lab, [_lightness, a, b], threshold) do
    scale = 1 / threshold

    with {:ok, chroma} <- Operation.extract_band(lab, 1, n: 2),
         {:ok, offset} <- Operation.linear(chroma, [scale, scale], [-a * scale, -b * scale]),
         {:ok, squares} <- Operation.multiply(offset, offset),
         {:ok, mean} <- Operation.bandmean(squares),
         {:ok, remaining} <- Operation.linear(mean, [-2.0], [1.0]) do
      not_negative(remaining)
    end
  end

  defp shift_lab(lab, remaining, difference) do
    with {:ok, root} <- Operation.math2_const(remaining, :VIPS_OPERATION_MATH2_POW, [0.5]),
         {:ok, amounts} <- Operation.bandjoin([remaining, root, root]),
         {:ok, shift} <- Operation.linear(amounts, difference, [0.0, 0.0, 0.0]),
         {:ok, shifted} <- Operation.add(lab, shift),
         {:ok, lightness} <- not_negative(shifted[0]),
         {:ok, chroma} <- Operation.extract_band(shifted, 1, n: 2),
         {:ok, shifted} <- Operation.bandjoin([lightness, chroma]) do
      Operation.copy(shifted, interpretation: :VIPS_INTERPRETATION_LAB)
    end
  end

  defp not_negative(image) do
    with {:ok, absolute} <- Operation.abs(image),
         {:ok, sum} <- Operation.add(image, absolute) do
      Operation.linear(sum, [0.5], [0.0])
    end
  end

  # The mask comes from the Lab image, so it may have another ICC profile.
  defp select(image, shifted, remaining) do
    with {:ok, mask} <-
           Operation.relational_const(remaining, :VIPS_OPERATION_RELATIONAL_MORE, [0.0]),
         {:ok, selected} <- Operation.ifthenelse(mask, shifted, image),
         {:ok, selected} <-
           Operation.copy(selected, interpretation: Vimage.interpretation(image)) do
      ICCProfile.copy(selected, image)
    end
  end

  defp put_alpha(image, nil) do
    {:ok, image}
  end

  defp put_alpha(image, alpha) do
    Operation.bandjoin([image, alpha])
  end

  # A one band image is grey, so it has a lightness and nothing else.
  defp color_to_lab(image, color, key) do
    with {:ok, [lightness | _chroma] = lab} <- resolve(image, color, key) do
      if Vimage.bands(image) == 1 do
        {:ok, [lightness, 0.0, 0.0]}
      else
        {:ok, lab}
      end
    end
  end

  # In an image that needs its ICC profile, a color is the pixel that shows it.
  defp resolve(image, color, key) do
    if by_profile?(image) do
      case Pixel.to_pixel(image, color) do
        {:ok, pixel} -> pixel_to_lab(image, pixel)
        {:error, _reason} -> {:error, invalid_color(key, color)}
      end
    else
      resolve_srgb(image, color, key)
    end
  end

  # A list that is already a pixel of the image is converted as the image is,
  # so it matches the pixels it was read from. Any other color is converted
  # straight to Lab.
  defp resolve_srgb(image, color, key) when is_list(color) do
    pixel = Enum.take(color, Vimage.bands(image))

    if length(color) - length(pixel) <= 1 and Pixel.to_pixel(image, pixel) == {:ok, pixel} do
      pixel_to_lab(image, pixel)
    else
      color
      |> Color.new()
      |> new_color_to_lab(color, key)
    end
  end

  defp resolve_srgb(_image, color, key) do
    color_in_lab(color, color, key)
  end

  defp new_color_to_lab({:ok, new_color}, color, key) do
    color_in_lab(new_color, color, key)
  end

  defp new_color_to_lab({:error, _reason}, color, key) do
    {:error, invalid_color(key, color)}
  end

  defp color_in_lab(color, original, key) do
    with {:ok, lab} <- Image.new(1, 1, color: [0.0, 0.0, 0.0], colorspace: :lab) do
      case Pixel.to_pixel(lab, color) do
        {:ok, pixel} -> {:ok, pixel}
        {:error, _reason} -> {:error, invalid_color(key, original)}
      end
    end
  end

  defp pixel_to_lab(image, pixel) do
    with {:ok, constant} <- VipsImage.new_from_image(image, pixel),
         {:ok, constant} <- Operation.extract_area(constant, 0, 0, 1, 1),
         {:ok, constant} <- ICCProfile.copy(constant, image),
         {:ok, lab} <- to_lab(constant) do
      Image.get_pixel(lab, 0, 0)
    end
  end

  defp check_bands(image, colors) do
    interpretation = Image.colorspace(image)

    case Vimage.bands(colors) do
      1 when interpretation in @grey_interpretations -> :ok
      3 when interpretation != :cmyk -> :ok
      4 when interpretation in [:cmyk, :labq] -> :ok
      _other -> {:error, unsupported(image)}
    end
  end

  # libvips does not convert a one band scRGB image, so its band is used for all
  # three.
  defp to_lab(image) do
    cond do
      one_band_scrgb?(image) ->
        with {:ok, joined} <- Operation.bandjoin([image, image, image]) do
          Operation.colourspace(joined, :VIPS_INTERPRETATION_LAB)
        end

      by_profile?(image) ->
        ICCProfile.convert(image, :VIPS_INTERPRETATION_LAB)

      true ->
        Operation.colourspace(image, :VIPS_INTERPRETATION_LAB)
    end
  end

  # libvips converts CMYK by the profile of the image, but takes RGB and grey
  # to be sRGB.
  defp by_profile?(image) do
    Image.colorspace(image) != :cmyk and ICCProfile.required?(image)
  end

  defp from_lab(lab, image) do
    converted =
      if by_profile?(image) do
        ICCProfile.export(lab, ICCProfile.required(image), depth(image))
      else
        from_lab(lab, image, Image.colorspace(image))
      end

    with {:ok, converted} <- converted do
      round_to_format(converted, Vimage.format(image))
    end
  end

  # libvips converts to CMYK with a profile of its own. An image with another
  # profile must keep it, or the pixels that moved and the pixels that did not
  # would be in different inks.
  defp from_lab(lab, image, :cmyk) do
    case ICCProfile.embedded(image) do
      {:ok, _profile} ->
        with {:ok, xyz} <- Operation.colourspace(lab, :VIPS_INTERPRETATION_XYZ) do
          Operation.icc_export(xyz, pcs: :VIPS_PCS_XYZ, depth: depth(image))
        end

      {:error, _no_profile} ->
        Operation.colourspace(lab, :VIPS_INTERPRETATION_CMYK)
    end
  end

  defp from_lab(lab, image, interpretation) do
    cond do
      one_band_scrgb?(image) ->
        with {:ok, converted} <- Operation.colourspace(lab, :VIPS_INTERPRETATION_scRGB) do
          Operation.extract_band(converted, 0)
        end

      Vimage.bands(image) == 1 and depth(image) == 16 ->
        Operation.colourspace(lab, :VIPS_INTERPRETATION_GREY16)

      Vimage.bands(image) == 1 ->
        Operation.colourspace(lab, :VIPS_INTERPRETATION_B_W)

      interpretation in [:rgb, :multiband] and depth(image) == 16 ->
        Operation.colourspace(lab, :VIPS_INTERPRETATION_RGB16)

      interpretation in [:rgb, :multiband] ->
        Operation.colourspace(lab, :VIPS_INTERPRETATION_sRGB)

      true ->
        Operation.colourspace(lab, Vimage.interpretation(image))
    end
  end

  defp one_band_scrgb?(image) do
    Vimage.bands(image) == 1 and Image.colorspace(image) == :scrgb
  end

  defp depth(image) do
    if Vimage.format(image) == :VIPS_FORMAT_USHORT do
      16
    else
      8
    end
  end

  # libvips truncates when it casts a float to an integer format.
  defp round_to_format(image, format) do
    if Vimage.format(image) == format do
      {:ok, image}
    else
      with {:ok, rounded} <- round_for(image, format) do
        Operation.cast(rounded, format)
      end
    end
  end

  defp round_for(image, format) when format in [:VIPS_FORMAT_FLOAT, :VIPS_FORMAT_DOUBLE] do
    {:ok, image}
  end

  defp round_for(image, _format) do
    Operation.round(image, :VIPS_OPERATION_ROUND_RINT)
  end

  defp unsupported(image) do
    bands = Vimage.bands(image)
    interpretation = Image.colorspace(image)

    %Image.Error{
      reason: :unsupported_interpretation,
      operation: :shift_color,
      value: {interpretation, bands},
      message: "Cannot shift a color in a #{bands} band #{inspect(interpretation)} image"
    }
  end

  defp invalid_color(key, color) do
    %Image.Error{
      reason: :invalid_option,
      operation: :shift_color,
      value: {key, color},
      message: "Invalid option or option value: #{inspect({key, color})}"
    }
  end
end
