if match?({:module, _module}, Code.ensure_compiled(Kino)) do
  defmodule Image.Kino do
    @moduledoc """
    Helper functions to simplify rendering images in Kino.

    ### Note

    This module is only available if the optional dependency
    [Kino](https://hex.pm/packages/kino) is configured in
    `mix.exs`.

    """

    alias Image.Vips.Operation
    alias Vix.Vips.Image, as: Vimage
    alias Image.Vips.Image, as: VipsImage

    @default_max_height 200

    @doc """
    Renders an image in [Kino](https://hex.pm/packages/kino).

    ### Arguments

    * `image` is any `t:Vix.Vips.Image.t/0`.

    * `options` is a keyword list of options.

    ### Options

    * `:max_height` determines the maximum height for the
      rendered image. The aspect ratio of the rendered
      image is unchanged.  The default is `#{inspect(@default_max_height)}`.

    ### Returns

    * `maybe_resized_image` of type `t:Kino.Image.t/0`, or

    * `{:error, %Image.Error{}}` when `:max_height` is not a positive
      number or the image cannot be resized or encoded.

    ### Examples

    The return value is a Kino widget rendered by the Livebook
    runtime, so these are shown as code rather than as doctests.

        # Render at the default maximum height
        Image.Kino.show(image)

        # Render no taller than 200 pixels, keeping the aspect ratio
        Image.Kino.show(image, max_height: 200)

    """
    @doc since: "0.18.0"

    @spec show(image :: Vimage.t(), options :: Keyword.t()) ::
            Kino.Image.t() | {:error, Image.error()}

    def show(%Vimage{} = image, options \\ []) do
      max_height = Keyword.get(options, :max_height, @default_max_height)

      with {:ok, image} <- maybe_resize_image(image, max_height),
           {:ok, image_bin} <- VipsImage.write_to_buffer(image, ".png") do
        Kino.Image.new(image_bin, "image/png")
      end
    end

    # Scales the image down when it is taller than max_height.
    defp maybe_resize_image(image, max_height) when is_number(max_height) and max_height > 0 do
      height = Image.height(image)

      if height > max_height do
        Operation.resize(image, max_height / height)
      else
        {:ok, image}
      end
    end

    defp maybe_resize_image(_image, max_height) do
      {:error,
       %Image.Error{
         reason: :invalid_option,
         operation: :show,
         value: {:max_height, max_height},
         message: ":max_height must be a positive number. Found #{inspect(max_height)}"
       }}
    end
  end
end
