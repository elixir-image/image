defmodule Image.MixProject do
  use Mix.Project

  @version "1.2.0"
  @app_name "image"

  def project do
    [
      app: String.to_atom(@app_name),
      version: @version,
      elixir: "~> 1.17",
      deps: deps(),
      elixirc_paths: elixirc_paths(Mix.env()),
      source_url: "https://github.com/elixir-image/image",
      docs: docs(),
      build_embedded: Mix.env() == :prod,
      start_permanent: Mix.env() == :prod,
      description: description(),
      package: package(),
      aliases: aliases(),
      test_coverage: [
        summary: [threshold: 90],
        # Generated one-line passthroughs over Vix, Livebook rendering
        # glue, protocol implementations and test support are excluded
        # from coverage measurement: they contain no library logic.
        ignore_modules: [
          Image.Vips.Operation,
          Image.Vips.MutableOperation,
          Image.Kino,
          Image.TestSupport,
          String.Chars.Image.Exif.Gps,
          String.Chars.Image.Exif.Thumbnail,
          # Dialyzer-only support module under mix/.
          ForDialyzer
        ]
      ],
      dialyzer: [
        plt_add_apps: ~w(mix nx plug evision ex_unit)a
      ],
      compilers: Mix.compilers()
    ]
    |> Keyword.merge(maybe_add_preferred_cli())
  end

  defp maybe_add_preferred_cli() do
    if Version.compare(System.version(), "1.19.0-dev") == :lt do
      [preferred_cli_env: cli()]
    else
      []
    end
  end

  defp description do
    """
    An approachable image processing library primarily based upon Vix and libvips that
    is NIF-based, fast, multi-threaded, pipelined and has a low memory
    footprint.
    """
  end

  def application do
    [
      mod: {Image.Application, []},
      extra_applications: [:logger, :inets, :crypto, :xmerl]
    ]
  end

  # The lowest version each requirement allows is tested by the
  # minimum-dependencies CI row: change a floor here together with its pin
  # in .github/scripts/pin_minimum_dependencies.exs.
  defp deps do
    [
      # libvips bindings
      {:vix, "~> 0.45"},
      # {:vix, github: "akash-akya/vix", branch: "dev"},
      # {:vix, github: "akash-akya/vix"},
      # {:vix, path: "../vix"},

      # Color science: conversions, gamut mapping, parsing,
      # palette generation, and the k-means and Cluster
      # primitives used by Image.k_means/2, Image.reduce_colors/2
      # and Image.Palette.
      {:color, "~> 1.3"},

      # FFmpeg bindings, used by Image.Video for video frame
      # extraction, seeking, and streaming. Releases before 0.12 do not
      # build against FFmpeg 8.
      {:xav, "~> 0.12", optional: true},

      # eVision OpenCV bindings. Use for
      # Image.to_evision/1 / Image.from_evision/1 interop helpers.
      {:evision, "~> 1.1", optional: true},
      # {:evision, github: "cocoa-xu/evision"},

      # For SVG text generation (HTML safety). Releases before 2.14 do
      # not load on the supported Elixir versions.
      {:phoenix_html, "~> 4.0 or ~> 3.2 or ~> 2.14"},

      # For streaming writes
      # color, a required dependency, needs Plug 1.15 or later.
      {:plug, "~> 1.15", optional: true},

      # For streaming images via Req. Releases before 0.6.1 carry
      # EEF-CVE-2026-49755 (decompression bomb in auto-decoded bodies).
      {:req, "~> 0.6 and >= 0.6.1", optional: true},

      # Kino for rendering in Livebook
      {:kino, "~> 0.13", optional: true},

      # For Nx interchange (Image.to_nx/2, Image.from_nx/1).
      # Image classification and image generation moved to the
      # `:image_vision` package along with the `:bumblebee`
      # dependency.
      # eVision needs Nx 0.12.1 or later.
      {:nx, "~> 0.12.1 or ~> 0.13 or ~> 1.0", optional: true},

      # For testing and benchmarking
      {:temp, "~> 0.4", only: [:test, :dev], runtime: false},
      {:benchee, "~> 1.0", only: :dev, runtime: false, optional: true},

      # For release management
      {:ex_doc, "~> 0.18", only: [:release, :dev, :docs]},
      {:dialyxir, "~> 1.0", only: [:dev, :test], runtime: false, optional: true},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false, optional: true},

      # For testing HTTP streaming
      {:ex_aws_s3, "~> 2.3", optional: true, only: [:dev, :test]},
      # ExAws.S3 parses multipart-upload responses with SweetXml. Image
      # itself does not use it.
      {:sweet_xml, "~> 0.7", optional: true, only: [:dev, :test]}
    ] ++ maybe_json_polyfill()
  end

  # json_polyfill (the EEP 68 :json module for OTP 26) is for this
  # project's own builds only; OTP 26 consumers add it themselves (see
  # README), as for Localize. Image does not call :json, but color does.
  # Unscoped, a project using Image as a path or git dependency on OTP 26
  # fails with "Unknown dependency json_polyfill": this file is read again
  # once the polyfill is loaded, and the condition then drops it.
  defp maybe_json_polyfill do
    if Code.ensure_loaded?(:json) do
      []
    else
      [{:json_polyfill, "~> 0.2 or ~> 1.0", only: [:dev, :test]}]
    end
  end

  defp package do
    [
      maintainers: ["Kip Cole", "Håvard Lindset"],
      licenses: ["Apache-2.0", "OFL-1.1"],
      links: links(),
      files: [
        "lib",
        "priv/fonts",
        "priv/icc",
        "priv/capability",
        "mix.exs",
        "README*",
        "CHANGELOG*",
        "LICENSE*"
      ]
    ]
  end

  def links do
    %{
      "GitHub" => "https://github.com/elixir-image/image",
      "Readme" => "https://github.com/elixir-image/image/blob/v#{@version}/README.md",
      "Changelog" => "https://github.com/elixir-image/image/blob/v#{@version}/CHANGELOG.md",
      "Vix" => "https://github.com/akash-akya/vix",
      "libvips" => "https://www.libvips.org",
      "eVision (OpenCV)" => "https://github.com/cocoa-xu/evision"
    }
  end

  def docs do
    [
      source_ref: "v#{@version}",
      main: "readme",
      logo: "logo.jpg",
      assets: %{"guides/assets" => "assets"},
      extra_section: "Guides",
      extras: [
        "README.md",
        "guides/thumbnailing.md",
        "guides/hdr_and_gain_maps.md",
        "guides/privacy.md",
        "guides/performance.md",
        "guides/lqip_css.md",
        "guides/development.md",
        "livebook/image_edge_masking.livemd",
        "livebook/color_clustering.livemd",
        "LICENSE.md",
        "CHANGELOG.md"
      ],
      formatters: ["html", "markdown"],
      groups_for_modules: groups_for_modules(),
      groups_for_docs: groups_for_docs(),
      skip_undefined_reference_warnings_on: ["changelog", "CHANGELOG.md"]
    ]
  end

  @enum_modules [
    Image.BandFormat,
    Image.BlendMode,
    Image.CombineMode,
    Image.Interpretation,
    Image.Kernel,
    Image.ExtendMode
  ]

  defp groups_for_modules do
    [
      Errors: [Image.Error],
      Supervision: [Image.Supervisor],
      Pixels: [Image.Pixel, Image.ICCProfile, Image.Pixels],
      Drawing: [Image.Draw, Image.Shape],
      Text: [Image.Text],
      Color: [Image.BackgroundColor, Image.Palette, Image.ColorHistogram],
      HDR: [Image.GainMap],
      Histogram: [Image.Histogram],
      Math: [Image.Math],
      Video: [Image.Video, Image.YUV],
      Placeholders: [Image.Blurhash, Image.Lqip.Css],
      Social: [Image.Social],
      Exif: [Image.Exif],
      Xmp: [Image.Xmp],
      Iptc: [Image.Iptc],
      Privacy: [Image.Privacy, Image.Privacy.Finding],
      Kino: [Image.Kino],
      Options: ~r/Image.Options.*/,
      Enums: @enum_modules
    ]
  end

  defp groups_for_docs do
    [
      "Files and streams": &(&1[:subject] == "Load and save"),
      "Basic Adjustments": &(&1[:subject] == "Basic Adjustments"),
      Operations: &(&1[:subject] == "Operation"),
      Resize: &(&1[:subject] == "Resize"),
      Crop: &(&1[:subject] == "Crop"),
      Transforms: &(&1[:subject] == "Generator"),
      Distortion: &(&1[:subject] == "Distortion"),
      "Split & Join": &(&1[:subject] == "Split and join"),
      Color: &(&1[:subject] == "Color"),
      Introspection: &(&1[:subject] == "Image info"),
      Histogram: &(&1[:subject] == "Histogram"),
      Clusters: &(&1[:subject] == "Clusters"),
      "Color Difference": &(&1[:subject] == "Color Difference"),
      Masks: &(&1[:subject] == "Mask"),
      Metadata: &(&1[:subject] == "Metadata"),
      "Nx & Evision": &(&1[:subject] == "Matrix"),
      Preview: &(&1[:subject] == "Display"),
      Kino: &(&1[:subject] == "Kino"),
      Guards: &(&1[:subject] == "Guard"),
      "libvips Configuration": &(&1[:subject] == "Configuration")
    ]
  end

  @doc false
  def cli() do
    []
  end

  def aliases do
    []
  end

  defp elixirc_paths(:test), do: ["lib", "src", "mix", "test"]
  defp elixirc_paths(:dev), do: ["lib", "src", "mix", "bench"]
  defp elixirc_paths(:release), do: ["lib", "src"]
  defp elixirc_paths(_), do: ["lib", "src"]
end
