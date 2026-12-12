defmodule Image.Exif.Decode do
  @moduledoc false

  # Decode tags and (in some cases) their parameters.
  # Reference for tags: https://exiftool.org/TagNames/EXIF.html

  alias Image.Exif.Gps

  @comp_conf {"-", "Y", "Cb", "Cr", "R", "G", "B"}

  defguardp is_byte(value) when is_integer(value) and value in 0..255

  @doc "Returns the decoded and humanized tag out of raw exif representation."

  @spec tag(atom(), non_neg_integer(), value) :: {atom | <<_::64, _::_*8>>, value}
        when value: binary() | float() | non_neg_integer()

  def tag(:tiff, 0x0100, value) do
    {:image_width, value}
  end

  def tag(:tiff, 0x0101, value) do
    {:image_height, value}
  end

  def tag(:tiff, 0x010D, value) do
    {:document_name, value}
  end

  def tag(:tiff, 0x010E, value) do
    {:image_description, trim(value)}
  end

  def tag(:tiff, 0x010F, value) do
    {:make, trim(value)}
  end

  def tag(:tiff, 0x0110, value) do
    {:model, trim(value)}
  end

  def tag(:tiff, 0x0112, value) do
    {:orientation, orientation(value)}
  end

  def tag(:tiff, 0x011A, value) do
    {:x_resolution, value}
  end

  def tag(:tiff, 0x011B, value) do
    {:y_resolution, value}
  end

  def tag(:tiff, 0x0128, value) do
    {:resolution_units, resolution(value)}
  end

  def tag(:tiff, 0x0131, value) do
    {:software, trim(value)}
  end

  def tag(:tiff, 0x0132, value) do
    {:modify_date, date_time(value)}
  end

  def tag(:tiff, 0x0213, value) do
    {:YCbCr_positioning, ycbcr_positioning(value)}
  end

  def tag(:tiff, 0x8769, value) do
    {:exif, value}
  end

  def tag(:tiff, 0x8825, value) do
    {:gps, value}
  end

  def tag(:tiff, 0xC4A5, value) do
    {:print_image_matching, value}
  end

  def tag(:tiff, 0xC7A1, value) do
    {:camera_label, value}
  end

  def tag(:exif, 0x0201, value) do
    {:thumbnail_offset, value}
  end

  def tag(:exif, 0x0202, value) do
    {:thumbnail_size, value}
  end

  def tag(_, 0x013B, value) do
    {:artist, trim(value)}
  end

  def tag(_, 0x013C, value) do
    {:host_computer, trim(value)}
  end

  def tag(_, 0x8298, value) do
    {:copyright, trim(value)}
  end

  def tag(_, 0x829A, value) do
    {:exposure_time, value}
  end

  def tag(_, 0x829D, value) do
    {:f_number, value}
  end

  def tag(_, 0x8822, value) do
    {:exposure_program, exposure_program(value)}
  end

  def tag(_, 0x8824, value) do
    {:spectral_sensitivity, value}
  end

  def tag(_, 0x8827, value) do
    {:iso_speed_ratings, value}
  end

  def tag(_, 0x8828, value) do
    {:oecf, value}
  end

  def tag(_, 0x8830, value) do
    {:sensitivity_type, sensitivity_type(value)}
  end

  def tag(_, 0x8831, value) do
    {:standard_output_sensitivity, value}
  end

  def tag(_, 0x8832, value) do
    {:recommended_exposure, value}
  end

  def tag(_, 0x9000, value) do
    {:exif_version, version(value)}
  end

  def tag(_, 0x9003, value) do
    {:datetime_original, date_time(value)}
  end

  def tag(_, 0x9004, value) do
    {:datetime_digitized, date_time(value)}
  end

  def tag(_, 0x9010, value) do
    {:time_offset, value}
  end

  def tag(_, 0x9011, value) do
    {:datetime_original_offset, value}
  end

  def tag(_, 0x9012, value) do
    {:datetime_digitized_offset, value}
  end

  def tag(_, 0x9101, value) do
    {:component_configuration, component_configuration(value)}
  end

  def tag(_, 0x9102, value) do
    {:compressed_bits_per_pixel, value}
  end

  def tag(_, 0x9201, value) do
    {:shutter_speed_value, value}
  end

  def tag(_, 0x9202, value) do
    {:aperture_value, value}
  end

  def tag(_, 0x9203, value) do
    {:brightness_value, value}
  end

  def tag(_, 0x9204, value) do
    {:exposure_bias_value, value}
  end

  def tag(_, 0x9205, value) do
    {:max_aperture_value, value}
  end

  def tag(_, 0x9206, value) do
    {:subject_distance, value}
  end

  def tag(_, 0x9207, value) do
    {:metering_mode, metering_mode(value)}
  end

  def tag(_, 0x9208, value) do
    {:light_source, value}
  end

  def tag(_, 0x9209, value) do
    {:flash, flash(value)}
  end

  def tag(_, 0x920A, value) do
    {:focal_length, value}
  end

  def tag(_, 0x9211, value) do
    {:image_number, value}
  end

  def tag(_, 0x9214, value) do
    {:subject_area, value}
  end

  def tag(_, 0x927C, value) do
    {:maker_note, value}
  end

  def tag(_, 0x9286, value) do
    {:user_comment, user_comment(value)}
  end

  def tag(_, 0x9290, value) do
    {:subsec_time, value}
  end

  def tag(_, 0x9291, value) do
    {:subsec_time_original, value}
  end

  def tag(_, 0x9292, value) do
    {:subsec_time_digitized, value}
  end

  def tag(_, 0xA000, value) do
    {:flash_pix_version, version(value)}
  end

  def tag(_, 0xA001, value) do
    {:color_space, color_space(value)}
  end

  def tag(_, 0xA002, value) do
    {:exif_image_width, value}
  end

  def tag(_, 0xA003, value) do
    {:exif_image_height, value}
  end

  def tag(_, 0xA004, value) do
    {:related_sound_file, value}
  end

  def tag(_, 0xA005, value) do
    {:interopt_offset, value}
  end

  def tag(_, 0xA20B, value) do
    {:flash_energy, value}
  end

  def tag(_, 0xA20C, value) do
    {:spatial_frequency_response, value}
  end

  def tag(_, 0xA20E, value) do
    {:focal_plane_x_resolution, value}
  end

  def tag(_, 0xA20F, value) do
    {:focal_plane_y_resolution, value}
  end

  def tag(_, 0xA210, value) do
    {:focal_plane_resolution_unit, focal_plane_resolution_unit(value)}
  end

  def tag(_, 0xA214, value) do
    {:subject_location, value}
  end

  def tag(_, 0xA215, value) do
    {:exposure_index, value}
  end

  def tag(_, 0xA217, value) do
    {:sensing_method, sensing_method(value)}
  end

  def tag(_, 0xA300, value) do
    {:file_source, file_source(value)}
  end

  def tag(_, 0xA301, value) do
    {:scene_type, scene_type(value)}
  end

  def tag(_, 0xA302, value) do
    {:cfa_pattern, value}
  end

  def tag(_, 0xA401, value) do
    {:custom_rendered, custom_rendered(value)}
  end

  def tag(_, 0xA402, value) do
    {:exposure_mode, exposure_mode(value)}
  end

  def tag(_, 0xA403, value) do
    {:white_balance, white_balance(value)}
  end

  def tag(_, 0xA404, value) do
    {:digital_zoom_ratio, value}
  end

  def tag(_, 0xA405, value) do
    {:focal_length_in_35mm_film, value}
  end

  def tag(_, 0xA406, value) do
    {:scene_capture_type, scene_capture_type(value)}
  end

  def tag(_, 0xA407, value) do
    {:gain_control, gain_control(value)}
  end

  def tag(_, 0xA408, value) do
    {:contrast, contrast(value)}
  end

  def tag(_, 0xA409, value) do
    {:saturation, saturation(value)}
  end

  def tag(_, 0xA40A, value) do
    {:sharpness, sharpness(value)}
  end

  def tag(_, 0xA40B, value) do
    {:device_setting_description, value}
  end

  def tag(_, 0xA40C, value) do
    {:subject_distance_range, subject_distance_range(value)}
  end

  def tag(_, 0xA420, value) do
    {:image_unique_id, value}
  end

  def tag(_, 0xA430, value) do
    {:camera_owner_name, trim(value)}
  end

  def tag(_, 0xA431, value) do
    {:body_serial_number, value}
  end

  def tag(_, 0xA432, value) do
    {:lens_info, value}
  end

  def tag(_, 0xA433, value) do
    {:lens_make, value}
  end

  def tag(_, 0xA434, value) do
    {:lens_model, value}
  end

  def tag(_, 0xA435, value) do
    {:lens_serial_number, value}
  end

  def tag(_, 0xA436, value) do
    {:image_title, value}
  end

  def tag(_, 0xA437, value) do
    {:photographer, trim(value)}
  end

  def tag(_, 0xA438, value) do
    {:image_editor, trim(value)}
  end

  def tag(_, 0xFDEA, value) do
    {:lens, value}
  end

  def tag(_, 0xC62F, value) do
    {:camera_serial_number, trim(value)}
  end

  # Windows writes these as UTF-16LE text in BYTE tags.
  def tag(_, 0x9C9B, value) do
    {:xp_title, xp_text(value)}
  end

  def tag(_, 0x9C9C, value) do
    {:xp_comment, xp_text(value)}
  end

  def tag(_, 0x9C9D, value) do
    {:xp_author, xp_text(value)}
  end

  def tag(_, 0x9C9E, value) do
    {:xp_keywords, xp_text(value)}
  end

  def tag(_, 0x9C9F, value) do
    {:xp_subject, xp_text(value)}
  end

  # http://www.sno.phy.queensu.ca/~phil/exiftool/TagNames/GPS.html
  Gps.fields()
  |> Enum.with_index()
  |> Enum.each(fn {e, i} ->
    def tag(:gps, unquote(i), value) do
      {unquote(e), value}
    end
  end)

  def tag(type, tag, value) do
    {~s[#{type} tag(0x#{:io_lib.format("~.16B", [tag])})], inspect(value)}
  end

  # Value decodes

  # A nil value arrives when the tag's value offset was malformed
  # (Image.Exif.Tag decodes such tags to nil). A malformed file can also
  # store a date with another type, or with text that is not a date;
  # either is kept as it is rather than raising.
  @spec date_time(term()) :: NaiveDateTime.t() | term()
  defp date_time(date_time) when is_binary(date_time) do
    # Some devices produce datetimes with appended null bytes.
    # We trim those before decoding.
    date_time = String.trim_trailing(date_time, "\x00")
    parts = String.split(date_time, [":", "-", "T", " "])

    case naive_date_time(parts) do
      {:ok, naive_date_time} -> naive_date_time
      _invalid -> date_time
    end
  end

  defp date_time(other) do
    other
  end

  defp naive_date_time([_, _, _, _, _, _] = parts) do
    integers = Enum.map(parts, &whole_integer/1)

    if Enum.any?(integers, &is_nil/1) do
      :error
    else
      [year, month, day, hour, minute, second] = integers
      NaiveDateTime.new(year, month, day, hour, minute, second)
    end
  end

  defp naive_date_time(_parts) do
    :error
  end

  defp whole_integer(string) do
    case Integer.parse(string) do
      {integer, ""} -> integer
      _other -> nil
    end
  end

  # A nil value arrives when the tag's value offset was malformed. A
  # malformed file can also store a text tag with another type, so a
  # list of bytes is read as text and any other value is kept as it is.
  def trim(nil) do
    nil
  end

  def trim(value) when is_binary(value) do
    if <<0::size(byte_size(value) * 8)>> == value do
      nil
    else
      String.trim(value)
    end
  end

  def trim(value) when is_list(value) do
    case bytes_to_binary(value) do
      {:ok, binary} -> clean_text(binary)
      :error -> value
    end
  end

  def trim(value) do
    value
  end

  # UserComment starts with an eight-byte code naming its character set.
  # A comment with no code, or in JIS, is kept as it is.
  defp user_comment(value) when is_list(value) do
    case bytes_to_binary(value) do
      {:ok, binary} -> user_comment(binary)
      :error -> value
    end
  end

  defp user_comment(<<"ASCII", 0, 0, 0, text::binary>>) do
    clean_text(text)
  end

  defp user_comment(<<"UNICODE", 0, text::binary>>) do
    text
    |> utf16(utf16_byte_order(text))
    |> clean_text()
  end

  defp user_comment(<<0, 0, 0, 0, 0, 0, 0, 0, text::binary>>) do
    clean_text(text)
  end

  defp user_comment(value) do
    value
  end

  defp xp_text(value) when is_list(value) do
    case bytes_to_binary(value) do
      {:ok, binary} -> clean_text(utf16(binary, :little))
      :error -> value
    end
  end

  defp xp_text(value) do
    value
  end

  defp bytes_to_binary(bytes) do
    if Enum.all?(bytes, &(is_integer(&1) and &1 in 0..255)) do
      {:ok, :erlang.list_to_binary(bytes)}
    else
      :error
    end
  end

  # UNICODE comment text is in the file's byte order, which the tag
  # decoder does not have. Latin text has a zero high byte in most
  # characters, so the order with more zeros in the high byte wins.
  defp utf16_byte_order(text) do
    {big, little} =
      for <<first, second <- text>>, reduce: {0, 0} do
        {big, little} -> {big + zero(first), little + zero(second)}
      end

    if big > little do
      :big
    else
      :little
    end
  end

  defp zero(0) do
    1
  end

  defp zero(_byte) do
    0
  end

  # Keeps the text up to an incomplete or invalid code unit.
  defp utf16(binary, byte_order) do
    case :unicode.characters_to_binary(binary, {:utf16, byte_order}) do
      text when is_binary(text) -> text
      {_error, text, _rest} -> text
    end
  end

  # Removes the zero bytes and spaces writers pad text with, in any mix.
  # Text that is not UTF-8 is read as Latin-1, and empty text is nil.
  defp clean_text(binary) do
    text =
      binary
      |> binary_part(0, unpadded_size(binary, byte_size(binary)))
      |> to_utf8()
      |> String.trim()

    if text == "" do
      nil
    else
      text
    end
  end

  defp unpadded_size(_binary, 0) do
    0
  end

  defp unpadded_size(binary, size) do
    if :binary.at(binary, size - 1) in [0, ?\s, ?\t, ?\n, ?\r] do
      unpadded_size(binary, size - 1)
    else
      size
    end
  end

  defp to_utf8(text) do
    if String.valid?(text) do
      text
    else
      :unicode.characters_to_binary(text, :latin1)
    end
  end

  @spec orientation(term()) :: binary()
  defp orientation(1) do
    "Horizontal (normal)"
  end

  defp orientation(2) do
    "Mirror horizontal"
  end

  defp orientation(3) do
    "Rotate 180"
  end

  defp orientation(4) do
    "Mirror vertical"
  end

  defp orientation(5) do
    "Mirror horizontal and rotate 270 CW"
  end

  defp orientation(6) do
    "Rotate 90 CW"
  end

  defp orientation(7) do
    "Mirror horizontal and rotate 90 CW"
  end

  defp orientation(8) do
    "Rotate 270 CW"
  end

  defp orientation(other) do
    unknown(other)
  end

  @spec resolution(term()) :: binary()
  defp resolution(1) do
    "None"
  end

  defp resolution(2) do
    "Pixels/in"
  end

  defp resolution(3) do
    "Pixels/cm"
  end

  defp resolution(other) do
    unknown(other)
  end

  @spec exposure_program(term()) :: binary()
  defp exposure_program(1) do
    "Manual"
  end

  defp exposure_program(2) do
    "Program AE"
  end

  defp exposure_program(3) do
    "Aperture-priority AE"
  end

  defp exposure_program(4) do
    "Shutter speed priority AE"
  end

  defp exposure_program(5) do
    "Creative (Slow speed)"
  end

  defp exposure_program(6) do
    "Action (High speed)"
  end

  defp exposure_program(7) do
    "Portrait"
  end

  defp exposure_program(8) do
    "Landscape"
  end

  defp exposure_program(9) do
    "Bulb"
  end

  defp exposure_program(other) do
    unknown(other)
  end

  @spec sensitivity_type(term()) :: binary()
  defp sensitivity_type(1) do
    "Standard Output Sensitivity"
  end

  defp sensitivity_type(2) do
    "Recommended Exposure Index"
  end

  defp sensitivity_type(3) do
    "ISO Speed"
  end

  defp sensitivity_type(4) do
    "Standard Output Sensitivity and Recommended Exposure Index"
  end

  defp sensitivity_type(5) do
    "Standard Output Sensitivity and ISO Speed"
  end

  defp sensitivity_type(6) do
    "Recommended Exposure Index and ISO Speed"
  end

  defp sensitivity_type(7) do
    "Standard Output Sensitivity, Recommended Exposure Index and ISO Speed"
  end

  defp sensitivity_type(other) do
    unknown(other)
  end

  @spec component_configuration([non_neg_integer()]) :: binary()
  defp component_configuration(components) when is_list(components) do
    if Enum.all?(components, &(is_integer(&1) and &1 >= 0 and &1 < tuple_size(@comp_conf))) do
      Enum.map_join(components, ",", &elem(@comp_conf, &1))
    else
      "Unknown #{inspect(components)}"
    end
  end

  defp component_configuration(components) do
    "Unknown #{inspect(components)}"
  end

  @spec metering_mode(term()) :: binary()
  defp metering_mode(1) do
    "Average"
  end

  defp metering_mode(2) do
    "Center-weighted average"
  end

  defp metering_mode(3) do
    "Spot"
  end

  defp metering_mode(4) do
    "Multi-spot"
  end

  defp metering_mode(5) do
    "Multi-segment"
  end

  defp metering_mode(6) do
    "Partial"
  end

  defp metering_mode(other) do
    unknown(other)
  end

  @spec color_space(term()) :: binary()
  defp color_space(0x1) do
    "sRGB"
  end

  defp color_space(0x2) do
    "Adobe RGB"
  end

  defp color_space(0xFFFD) do
    "Wide Gamut RGB"
  end

  defp color_space(0xFFFE) do
    "ICC Profile"
  end

  defp color_space(0xFFFF) do
    "Uncalibrated"
  end

  defp color_space(other) do
    unknown(other)
  end

  @spec focal_plane_resolution_unit(term()) :: binary()
  defp focal_plane_resolution_unit(1) do
    "None"
  end

  defp focal_plane_resolution_unit(2) do
    "inches"
  end

  defp focal_plane_resolution_unit(3) do
    "cm"
  end

  defp focal_plane_resolution_unit(4) do
    "mm"
  end

  defp focal_plane_resolution_unit(5) do
    "um"
  end

  defp focal_plane_resolution_unit(other) do
    unknown(other)
  end

  @spec sensing_method(term()) :: binary()
  defp sensing_method(1) do
    "Not defined"
  end

  defp sensing_method(2) do
    "One-chip color area"
  end

  defp sensing_method(3) do
    "Two-chip color area"
  end

  defp sensing_method(4) do
    "Three-chip color area"
  end

  defp sensing_method(5) do
    "Color sequential area"
  end

  defp sensing_method(7) do
    "Trilinear"
  end

  defp sensing_method(8) do
    "Color sequential linear"
  end

  defp sensing_method(other) do
    unknown(other)
  end

  @spec file_source(term()) :: binary()
  defp file_source(1) do
    "Film Scanner"
  end

  defp file_source(2) do
    "Reflection Print Scanner"
  end

  defp file_source(3) do
    "Digital Camera"
  end

  defp file_source(0x03000000) do
    "Sigma Digital Camera"
  end

  defp file_source(other) do
    unknown(other)
  end

  @spec custom_rendered(term()) :: binary()
  defp custom_rendered(0) do
    "Normal"
  end

  defp custom_rendered(1) do
    "Custom"
  end

  defp custom_rendered(other) do
    unknown(other)
  end

  @spec scene_type(term()) :: binary()
  defp scene_type(1) do
    "Directly photographed"
  end

  defp scene_type(other) do
    unknown(other)
  end

  @spec exposure_mode(term()) :: binary()
  defp exposure_mode(0) do
    "Auto"
  end

  defp exposure_mode(1) do
    "Manual"
  end

  defp exposure_mode(2) do
    "Auto bracket"
  end

  defp exposure_mode(other) do
    unknown(other)
  end

  @spec white_balance(term()) :: binary()
  defp white_balance(0) do
    "Auto"
  end

  defp white_balance(1) do
    "Manual"
  end

  defp white_balance(other) do
    unknown(other)
  end

  @spec scene_capture_type(term()) :: binary()
  defp scene_capture_type(0) do
    "Standard"
  end

  defp scene_capture_type(1) do
    "Landscape"
  end

  defp scene_capture_type(2) do
    "Portrait"
  end

  defp scene_capture_type(3) do
    "Night"
  end

  defp scene_capture_type(other) do
    unknown(other)
  end

  @spec gain_control(term()) :: binary()
  defp gain_control(0) do
    "None"
  end

  defp gain_control(1) do
    "Low gain up"
  end

  defp gain_control(2) do
    "High gain up"
  end

  defp gain_control(3) do
    "Low gain down"
  end

  defp gain_control(4) do
    "High gain down"
  end

  defp gain_control(other) do
    unknown(other)
  end

  @spec contrast(term()) :: binary()
  defp contrast(0) do
    "Normal"
  end

  defp contrast(1) do
    "Low"
  end

  defp contrast(2) do
    "High"
  end

  defp contrast(other) do
    unknown(other)
  end

  @spec saturation(term()) :: binary()
  defp saturation(0) do
    "Normal"
  end

  defp saturation(1) do
    "Low"
  end

  defp saturation(2) do
    "High"
  end

  defp saturation(other) do
    unknown(other)
  end

  @spec sharpness(term()) :: binary()
  defp sharpness(0) do
    "Normal"
  end

  defp sharpness(1) do
    "Soft"
  end

  defp sharpness(2) do
    "Hard"
  end

  defp sharpness(other) do
    unknown(other)
  end

  @spec subject_distance_range(term()) :: binary()
  defp subject_distance_range(0) do
    "Unknown"
  end

  defp subject_distance_range(1) do
    "Macro"
  end

  defp subject_distance_range(2) do
    "Close"
  end

  defp subject_distance_range(3) do
    "Distant"
  end

  defp subject_distance_range(other) do
    unknown(other)
  end

  @spec flash(term()) :: binary()
  defp flash(0x0) do
    "No Flash"
  end

  defp flash(0x1) do
    "Fired"
  end

  defp flash(0x5) do
    "Fired, Return not detected"
  end

  defp flash(0x7) do
    "Fired, Return detected"
  end

  defp flash(0x8) do
    "On, Did not fire"
  end

  defp flash(0x9) do
    "On, Fired"
  end

  defp flash(0xD) do
    "On, Return not detected"
  end

  defp flash(0xF) do
    "On, Return detected"
  end

  defp flash(0x10) do
    "Off, Did not fire"
  end

  defp flash(0x14) do
    "Off, Did not fire, Return not detected"
  end

  defp flash(0x18) do
    "Auto, Did not fire"
  end

  defp flash(0x19) do
    "Auto, Fired"
  end

  defp flash(0x1D) do
    "Auto, Fired, Return not detected"
  end

  defp flash(0x1F) do
    "Auto, Fired, Return detected"
  end

  defp flash(0x20) do
    "No flash function"
  end

  defp flash(0x30) do
    "Off, No flash function"
  end

  defp flash(0x41) do
    "Fired, Red-eye reduction"
  end

  defp flash(0x45) do
    "Fired, Red-eye reduction, Return not detected"
  end

  defp flash(0x47) do
    "Fired, Red-eye reduction, Return detected"
  end

  defp flash(0x49) do
    "On, Red-eye reduction"
  end

  defp flash(0x4D) do
    "On, Red-eye reduction, Return not detected"
  end

  defp flash(0x4F) do
    "On, Red-eye reduction, Return detected"
  end

  defp flash(0x50) do
    "Off, Red-eye reduction"
  end

  defp flash(0x58) do
    "Auto, Did not fire, Red-eye reduction"
  end

  defp flash(0x59) do
    "Auto, Fired, Red-eye reduction"
  end

  defp flash(0x5D) do
    "Auto, Fired, Red-eye reduction, Return not detected"
  end

  defp flash(0x5F) do
    "Auto, Fired, Red-eye reduction, Return detected"
  end

  defp flash(other) do
    unknown(other)
  end

  defp ycbcr_positioning(1) do
    "Centered"
  end

  defp ycbcr_positioning(2) do
    "Co-sited"
  end

  defp ycbcr_positioning(other) do
    unknown(other)
  end

  @spec version(term()) :: binary()
  defp version([?0, major, minor1, minor2])
       when is_byte(major) and is_byte(minor1) and is_byte(minor2) do
    <<major, ?., minor1, minor2>>
  end

  defp version([major1, major2, minor1, minor2])
       when is_byte(major1) and is_byte(major2) and is_byte(minor1) and is_byte(minor2) do
    <<major1, major2, ?., minor1, minor2>>
  end

  defp version(<<?0, major, minor1, minor2>>) do
    <<major, ?., minor1, minor2>>
  end

  defp version(<<major1, major2, minor1, minor2>>) do
    <<major1, major2, ?., minor1, minor2>>
  end

  # Malformed or missing version values from a corrupt EXIF payload.
  defp version(other) do
    "Unknown #{inspect(other)}"
  end

  # An enum tag with a value outside its table. A malformed file can store
  # any type there, so only an integer or valid text is shown as it is.
  defp unknown(value) when is_integer(value) do
    "Unknown (#{value})"
  end

  defp unknown(value) when is_binary(value) do
    if String.valid?(value) do
      "Unknown (#{value})"
    else
      "Unknown (#{inspect(value)})"
    end
  end

  defp unknown(value) do
    "Unknown (#{inspect(value)})"
  end
end
