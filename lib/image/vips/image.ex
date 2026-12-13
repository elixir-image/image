defmodule Image.Vips.Image do
  @moduledoc false

  # A thin proxy over the fallible functions of `Vix.Vips.Image` that
  # normalizes errors at the libvips boundary, mirroring
  # `Image.Vips.Operation`. See that module for the rationale.
  #
  # The struct, the type and the infallible accessors (`width/1`,
  # `format/1` and so on) stay with `Vix.Vips.Image`, so callers alias
  # this module separately (`VipsImage`) and keep `Vimage` for
  # `%Vimage{}` patterns and `Vimage.t()`.
  #
  # An error that is already an `Image.Error` is returned unchanged:
  # `mutate/2` (defined below) returns whatever its callback returned, and wrapping
  # that again would replace the operation it names.

  alias Image.Vips.Operation

  @fallible [
    :build_image,
    :build_image!,
    :copy_memory,
    :get_pixel,
    :get_pixel!,
    :header_field_names,
    :header_value,
    :header_value_as_string,
    :new_from_binary,
    :new_from_buffer,
    :new_from_enum,
    :new_from_file,
    :new_from_image,
    :new_from_list,
    :new_matrix_from_array,
    :new_temp_file,
    :to_list,
    :to_list!,
    :write_to_binary,
    :write_to_buffer,
    :write_to_file,
    :write_to_tensor
  ]

  for {name, arity} <- Vix.Vips.Image.__info__(:functions), name in @fallible do
    args = Macro.generate_arguments(arity, __MODULE__)

    if String.ends_with?(Atom.to_string(name), "!") do
      base_name =
        name
        |> Atom.to_string()
        |> String.trim_trailing("!")
        |> String.to_atom()

      def unquote(name)(unquote_splicing(args)) do
        Vix.Vips.Image.unquote(name)(unquote_splicing(args))
      rescue
        error in [Vix.Vips.Operation.Error, Vix.Vips.Image.Error] ->
          reraise Image.Error.wrap(error.message, operation: unquote(base_name)),
                  __STACKTRACE__

        error in ArgumentError ->
          reraise Image.Error.invalid_argument(error, unquote(base_name)), __STACKTRACE__
      end
    else
      def unquote(name)(unquote_splicing(args)) do
        case Vix.Vips.Image.unquote(name)(unquote_splicing(args)) do
          {:error, %Image.Error{}} = error -> error
          {:error, reason} -> {:error, Image.Error.wrap(reason, operation: unquote(name))}
          other -> other
        end
      rescue
        # Vix raises when an argument has the wrong type or is outside
        # the range libvips accepts.
        error in ArgumentError ->
          {:error, Image.Error.invalid_argument(error, unquote(name))}
      end
    end
  end

  # `Vix.Vips.MutableImage.new/1` starts its server with `start_link`,
  # and the server stops when it cannot copy the image into memory, so
  # the link takes the caller down (vix 0.44.1). Copying the image into
  # memory here first turns that failure into an error naming
  # `:copy_memory`, the libvips operation that failed.
  #
  # `copy_memory/1` only takes a reference to an image that is already in
  # memory, whose pixels and metadata the server would then change in place,
  # for every holder of the image and for the binary it was made from. The
  # `copy` operation first gives the image memory of its own. The server's
  # own copy then only takes a reference to that.
  #
  # The callback runs inside mutate/2, so an ArgumentError raised by the
  # caller's own code is not rescued here. `Image.mutate/2` checks the
  # value the callback returns instead.
  def mutate(image, callback) do
    with {:ok, copy} <- Operation.copy(image),
         {:ok, in_memory} <- copy_memory(copy) do
      do_mutate(in_memory, callback)
    end
  end

  # Gives metadata fields new values without decoding the image, as
  # `mutate/2` would, so an image that can be read only once is still whole
  # afterwards. libvips takes each field from the first image of an operation
  # that has it, so the image is inserted over a single pixel that carries
  # them. A field cannot be removed in this way. Each is
  # `{name, type, value}`, as `Vix.Vips.MutableImage.set/4` takes them.
  def put_fields(image, fields) do
    with {:ok, pixel} <- pixel_like(image),
         {:ok, pixel} <- mutate(pixel, &set_fields(&1, fields)),
         {:ok, inserted} <- Operation.insert(pixel, image, 0, 0, expand: true) do
      Operation.copy(inserted,
        xoffset: Vix.Vips.Image.xoffset(image),
        yoffset: Vix.Vips.Image.yoffset(image)
      )
    end
  end

  defp pixel_like(image) do
    with {:ok, pixel} <- Operation.black(1, 1, bands: Vix.Vips.Image.bands(image)),
         {:ok, pixel} <- Operation.cast(pixel, Vix.Vips.Image.format(image)) do
      Operation.copy(pixel,
        interpretation: Vix.Vips.Image.interpretation(image),
        xres: Vix.Vips.Image.xres(image),
        yres: Vix.Vips.Image.yres(image)
      )
    end
  end

  defp set_fields(mutable, fields) do
    Enum.reduce_while(fields, :ok, fn {name, type, value}, :ok ->
      case Vix.Vips.MutableImage.set(mutable, name, type, value) do
        :ok -> {:cont, :ok}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp do_mutate(image, callback) do
    case Vix.Vips.Image.mutate(image, callback) do
      {:error, %Image.Error{}} = error -> error
      {:error, reason} -> {:error, Image.Error.wrap(reason, operation: :mutate)}
      other -> other
    end
  end
end
