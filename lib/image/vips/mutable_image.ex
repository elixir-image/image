defmodule Image.Vips.MutableImage do
  @moduledoc false

  # A thin proxy over the fallible functions of `Vix.Vips.MutableImage`
  # that normalizes errors at the libvips boundary, mirroring
  # `Image.Vips.Operation`. See that module for the rationale.
  #
  # The struct, the type and the GenServer callbacks stay with
  # `Vix.Vips.MutableImage`, so callers alias this module separately
  # (`VipsMutableImage`) and keep `MutableImage` for `%MutableImage{}`
  # patterns and `MutableImage.t()`.

  @fallible [:get, :remove, :set, :update]

  for {name, arity} <- Vix.Vips.MutableImage.__info__(:functions), name in @fallible do
    args = Macro.generate_arguments(arity, __MODULE__)

    def unquote(name)(unquote_splicing(args)) do
      case Vix.Vips.MutableImage.unquote(name)(unquote_splicing(args)) do
        {:error, %Image.Error{}} = error -> error
        {:error, reason} -> {:error, Image.Error.wrap(reason, operation: unquote(name))}
        other -> other
      end
    end
  end
end
