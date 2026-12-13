defmodule Image.EmbeddedPreview do
  @moduledoc false

  # A photo can hold small copies of itself: the EXIF thumbnail, the thumbnail
  # that Photoshop writes, the preview of an IPTC record and the thumbnails of
  # XMP. libvips copies them to the result of every operation and saves them,
  # so they show what a blur or a box drawn over the photo was meant to hide.
  # The operations that hide part of an image call `drop/1` on the result.
  #
  # A field is emptied rather than removed, since a field can be given a new
  # value without decoding the image but not removed. libvips writes no
  # thumbnail for an empty one.

  alias Vix.Vips.Image, as: Vimage
  alias Vix.Vips.MutableImage

  alias Image.Iptc
  alias Image.Vips.Image, as: VipsImage
  alias Image.Vips.MutableImage, as: VipsMutableImage
  alias Image.Xmp

  # A TIFF has the Photoshop data in a field of its own.
  @fields ["jpeg-thumbnail-data", "iptc-data", "photoshop-data", "xmp-data"]

  @xmp_thumbnails {"http://ns.adobe.com/xap/1.0/", "Thumbnails"}

  @doc false
  # Drops the previews from the result of an operation. An error result
  # passes through untouched.
  @spec drop(result :: {:ok, Vimage.t()} | {:error, term()}) ::
          {:ok, Vimage.t()} | {:error, term()}
  def drop({:ok, %Vimage{} = image}) do
    case emptied(&VipsImage.header_value(image, &1)) do
      [] -> {:ok, image}
      [_ | _] = fields -> VipsImage.put_fields(image, fields)
    end
  end

  def drop(result) do
    result
  end

  @doc false
  # Drops the previews of a mutable image in place.
  @spec remove(MutableImage.t()) :: :ok | {:error, Image.error()}
  def remove(%MutableImage{} = image) do
    fields = emptied(&mutable_value(image, &1))

    Enum.reduce_while(fields, :ok, fn {name, type, value}, :ok ->
      case VipsMutableImage.set(image, name, type, value) do
        :ok -> {:cont, :ok}
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end

  defp mutable_value(image, name) do
    case VipsMutableImage.get(image, name) do
      {:ok, {_type, value}} -> {:ok, value}
      other -> other
    end
  end

  # The fields that hold a preview, each with its value without one.
  defp emptied(get) do
    Enum.flat_map(@fields, fn name ->
      case get.(name) do
        {:ok, value} when is_binary(value) -> changed(name, value, without_preview(name, value))
        _no_value -> []
      end
    end)
  end

  defp changed(_name, value, value) do
    []
  end

  defp changed(name, _value, without_preview) do
    [{name, :VipsBlob, without_preview}]
  end

  defp without_preview("jpeg-thumbnail-data", _thumbnail) do
    <<>>
  end

  defp without_preview("xmp-data", xmp) do
    if String.contains?(xmp, "Thumbnails") do
      cut_thumbnails(xmp)
    else
      xmp
    end
  end

  defp without_preview(_iptc_or_photoshop, data) do
    Iptc.remove_previews(data)
  end

  # A packet that cannot be read may still hold a thumbnail, so it is dropped.
  defp cut_thumbnails(xmp) do
    case xmp_properties(xmp) do
      {:ok, properties} ->
        spans = for %{name: @xmp_thumbnails, span: span} <- properties, do: span
        Xmp.Edit.cut(xmp, spans)

      _unreadable ->
        <<>>
    end
  end

  defp xmp_properties(xmp) do
    with {:ok, _xmp} <- Xmp.extract_xmp(xmp) do
      Xmp.Edit.properties(xmp)
    end
  end
end
