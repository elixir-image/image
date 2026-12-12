defmodule Image.Error do
  @moduledoc """
  The structured exception raised by `Image.*!/_arity` functions and
  returned in the error half of every `{:ok, _} | {:error, _}` tuple
  in the library.

  Every fallible function in `Image` returns either `{:ok, value}` or
  `{:error, %Image.Error{}}`. Bang variants raise the same struct.

  ## Fields

  * `:message` — a human-readable description. Always present.

  * `:reason` — a structured discriminator. Every error `Image` raises
    or returns itself has an atom reason (`:enoent`, `:invalid_option`,
    `:invalid_color`, …). The reason is a binary only when the error is
    a libvips or eVision message, which has no structured form. A parameterised
    error keeps its parameter in `:value` rather than in `:reason`, so
    the reason stays a single atom to match on.

  * `:operation` — the `Image` function that was called (e.g. `:open`,
    `:write`, `:resize`), or the libvips operation that failed (e.g.
    `:hist_find_indexed`) for a libvips failure a function passes on,
    or `nil` when not known.

  * `:path` — the file system path involved, when applicable.

  * `:value` — the offending input value, when applicable.

  ## Example

      iex> {:error, %Image.Error{reason: :enoent}} = Image.open("/no/such/file.jpg")
      iex> :ok
      :ok

  ## Pattern matching

  Callers should match on `:reason` rather than scraping `:message`:

      case Image.open(path) do
        {:ok, image} -> ...
        {:error, %Image.Error{reason: :enoent}} -> not_found_handler()
        {:error, %Image.Error{reason: :invalid_option, value: value}} -> ...
        {:error, %Image.Error{} = err} -> raise err
      end

  A reason that is a binary is a libvips or eVision message. Those messages are
  not stable enough to match on, so let them fall through to a
  catch-all clause. libvips also keeps one error buffer for the whole
  process, so when operations fail at the same time on different threads
  one failure's message can be empty or carry another's text. The error
  is still returned, with its `:operation` set.

  ## Constructing

  Use the standard `defexception` callback (`exception/1`) via
  `raise` or by passing structured input:

      raise Image.Error, reason: :enoent, path: "/tmp/foo.jpg"

      raise Image.Error, "free form message"

  A bare string becomes both the `:message` and the `:reason`, as a
  libvips message does.

  Or convert a raw `{:error, raw}` tuple coming from libvips with
  `Image.Error.wrap/2`:

      with {:error, raw} <- Vix.Vips.Operation.thumbnail(path, 256) do
        {:error, Image.Error.wrap(raw, operation: :thumbnail)}
      end

  """

  @typedoc """
  A structured `Image.Error`. The `:reason` field is the canonical
  discriminator; `:message` is always derivable from `:reason` plus
  `:operation`/`:path`/`:value`.
  """
  @type t :: %__MODULE__{
          message: String.t(),
          reason: atom() | {atom(), any()} | String.t() | nil,
          operation: atom() | nil,
          path: Path.t() | nil,
          value: any() | nil
        }

  defexception message: "Unknown image error",
               reason: nil,
               operation: nil,
               path: nil,
               value: nil

  @impl true

  # ---- raise Image.Error, reason: ..., path: ..., ... ---------------------

  def exception(opts) when is_list(opts) do
    fields = Keyword.take(opts, [:message, :reason, :operation, :path, :value])
    struct = struct!(__MODULE__, fields)
    %{struct | message: Keyword.get(opts, :message) || format_message(struct)}
  end

  # ---- raise Image.Error, "free form" -------------------------------------

  def exception(message) when is_binary(message) do
    %__MODULE__{message: message, reason: message}
  end

  # ---- raise Image.Error, %Image.Error{} ----------------------------------

  def exception(%__MODULE__{} = error) do
    error
  end

  # ---- raise Image.Error, atom --------------------------------------------

  def exception(reason) when is_atom(reason) and not is_nil(reason) do
    %__MODULE__{reason: reason, message: Atom.to_string(reason)}
  end

  # ---- safe fallback for unknown shapes -----------------------------------
  #
  # The previous implementation returned `other` unchanged from
  # exception/1, which made `raise Image.Error, %{}` evaluate to
  # `raise %{}` and crash with BadStructError. Wrap unknown shapes in a
  # real struct so the raise always succeeds.

  def exception(other) do
    %__MODULE__{
      reason: other,
      message: "Image error: #{inspect(other)}"
    }
  end

  @doc """
  Wraps a raw `{:error, _}` payload from libvips, the colour library,
  or another underlying source as an `%Image.Error{}`.

  Used at the boundary between Vix and `Image` to attach
  high-level context (`:operation`, `:path`, `:value`) before the
  error propagates to the caller.

  ### Arguments

  * `raw` is the inner value of the error tuple — typically a
    string from libvips, an atom from `File.*`, or another struct
    that already implements `Exception.message/1`.

  * `context` is a keyword list of context fields to attach. The
    accepted keys are `:operation`, `:path`, `:value`, and
    `:reason` (to override the auto-derived reason). When `raw` is
    already an `Image.Error` with a libvips message as its reason,
    the message is derived again from the merged context.

  ### Returns

  * a `t:Image.Error.t/0`. This function always returns a struct and
    never an error tuple, since its purpose is to build the error.

  ### Examples

      iex> Image.Error.wrap("operation build: bad seek", operation: :open, path: "/tmp/x.jpg")
      %Image.Error{
        reason: "operation build: bad seek",
        operation: :open,
        path: "/tmp/x.jpg",
        message: "open /tmp/x.jpg: operation build: bad seek",
        value: nil
      }

      iex> Image.Error.wrap(:enoent, path: "/tmp/x.jpg")
      %Image.Error{
        reason: :enoent,
        path: "/tmp/x.jpg",
        operation: nil,
        message: "The image file \\"/tmp/x.jpg\\" was not found or could not be opened",
        value: nil
      }

  """
  @spec wrap(term(), keyword()) :: t()
  def wrap(raw, context \\ [])

  # A libvips message names the low-level operation that failed. When a
  # higher-level function adds its own context, the message is derived
  # again so that it names that function and path, just as wrapping the
  # raw message with the same context would.
  def wrap(%__MODULE__{reason: reason} = error, context) when is_binary(reason) do
    error = merge_context(error, context)
    %{error | message: format_message(error)}
  end

  def wrap(%__MODULE__{} = error, context) do
    merge_context(error, context)
  end

  # Build with exception/1 so that one function derives the message
  # for every construction route.
  def wrap(raw, context) do
    exception(
      reason: Keyword.get(context, :reason, raw),
      operation: Keyword.get(context, :operation),
      path: Keyword.get(context, :path),
      value: Keyword.get(context, :value)
    )
  end

  # Vix raises ArgumentError for an argument of the wrong type or outside
  # the range libvips accepts; the proxies in Image.Vips return it as this.
  @doc false
  @spec invalid_argument(Exception.t(), atom()) :: t()
  def invalid_argument(%ArgumentError{message: message}, operation) do
    %__MODULE__{
      reason: :invalid_argument,
      operation: operation,
      message: "Invalid argument to #{operation}: #{message}"
    }
  end

  # An options validator that several functions share names one of them in
  # its errors; each caller puts its own name in their place.
  @doc false
  # Any other result, such as `{:ok, image, response}`, is returned
  # unchanged, so the spec keeps the caller's shape.
  @spec put_operation(result, atom()) :: result when result: term()
  def put_operation({:error, %__MODULE__{} = error}, operation) do
    {:error, %{error | operation: operation}}
  end

  def put_operation(result, _operation) do
    result
  end

  # For a function whose options are read directly rather than through an
  # Options module: rejects options that are not a keyword list, and the
  # first option that is not one of `known`, so a misspelled option is an
  # error instead of being ignored.
  @doc false
  @spec check_known_options(term(), [atom()], atom()) :: {:ok, Keyword.t()} | {:error, t()}
  def check_known_options(options, known, operation) do
    if Keyword.keyword?(options) do
      find_unknown_option(options, known, operation)
    else
      {:error,
       %__MODULE__{
         reason: :invalid_argument,
         operation: operation,
         value: options,
         message: "Expected options to be a keyword list. Found #{inspect(options)}"
       }}
    end
  end

  defp find_unknown_option(options, known, operation) do
    case Enum.find(options, fn {key, _value} -> key not in known end) do
      nil ->
        {:ok, options}

      {key, value} ->
        {:error,
         %__MODULE__{
           reason: :invalid_option,
           operation: operation,
           value: {key, value},
           message: "Unknown option #{inspect(key)}. Valid options are #{inspect(known)}"
         }}
    end
  end

  ## Internals --------------------------------------------------------------

  defp merge_context(error, context) do
    Enum.reduce(context, error, fn
      {_key, nil}, acc -> acc
      {key, value}, acc when key in [:reason, :operation, :path, :value] -> Map.put(acc, key, value)
      _, acc -> acc
    end)
  end

  defp format_message(%__MODULE__{} = error) do
    cond do
      is_binary(error.reason) ->
        format_libvips(error.operation, error.path, error.reason)

      error.reason == :enoent and error.path ->
        "The image file #{inspect(error.path)} was not found or could not be opened"

      is_atom(error.reason) and not is_nil(error.reason) ->
        Atom.to_string(error.reason)

      true ->
        "Image error: #{inspect(error.reason)}"
    end
  end

  defp format_libvips(nil, nil, reason) do
    reason
  end

  defp format_libvips(nil, path, reason) do
    "#{path}: #{reason}"
  end

  defp format_libvips(op, nil, reason) do
    "#{op}: #{reason}"
  end

  defp format_libvips(op, path, reason) do
    "#{op} #{path}: #{reason}"
  end
end
