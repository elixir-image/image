defmodule Image.CombineMode do
  @moduledoc """
  Functions to define and validate the combine
  modes that can be applied when composing images.

  """

  # libvips' VIPS_COMBINE_MODE_LAST only marks the end of its list of
  # modes. It is not a mode, and Vix rejects it.
  @type t :: :VIPS_COMBINE_MODE_SET | :VIPS_COMBINE_MODE_ADD

  @doc """
  Normalizes and validates a combine mode.

  ### Arguments

  * `mode` is `:set` or `:add`, or the matching libvips
    value `:VIPS_COMBINE_MODE_SET` or `:VIPS_COMBINE_MODE_ADD`.

  ### Returns

  * `{:ok, combine_mode}` where `combine_mode` is a
    `t:Image.CombineMode.t/0`, or

  * `{:error, reason}`.

  ### Examples

      iex> Image.CombineMode.validate(:add)
      {:ok, :VIPS_COMBINE_MODE_ADD}

      iex> Image.CombineMode.validate(:VIPS_COMBINE_MODE_SET)
      {:ok, :VIPS_COMBINE_MODE_SET}

  """
  @spec validate(:set | :add | t()) :: {:ok, t()} | {:error, Image.error()}
  def validate(mode) when mode in [:VIPS_COMBINE_MODE_SET, :VIPS_COMBINE_MODE_ADD] do
    {:ok, mode}
  end

  def validate(:set) do
    {:ok, :VIPS_COMBINE_MODE_SET}
  end

  def validate(:add) do
    {:ok, :VIPS_COMBINE_MODE_ADD}
  end

  def validate(other) do
    {:error,
     %Image.Error{
       reason: :unknown_combine_mode,
       operation: :validate_combine_mode,
       value: other,
       message: "Invalid combine mode #{inspect(other)}. The valid modes are :set and :add"
     }}
  end
end
