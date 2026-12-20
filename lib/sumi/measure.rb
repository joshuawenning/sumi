module Sumi
  # Reads pixel size from an image file. Unknown formats return nil.
  module Measure
    module_function

    def size(path)
      data = File.binread(path)
      png(data) || gif(data) || jpeg(data) || webp(data) || svg(data)
    rescue Errno::ENOENT
      nil
    end

    def png(data)
      return unless data.start_with?("\x89PNG\r\n\x1a\n".b) && data.bytesize >= 24

      data.byteslice(16, 8).unpack("NN")
    end

    def gif(data)
      return unless data.bytesize >= 10 && (data.start_with?("GIF87a") || data.start_with?("GIF89a"))

      data.byteslice(6, 4).unpack("vv")
    end

    def jpeg(data)
      return unless data.start_with?("\xFF\xD8".b)

      index = 2
      while index < data.bytesize - 8
        return unless data.getbyte(index) == 0xFF

        marker = data.getbyte(index + 1)
        index += 2
        next if marker == 0xD8 || marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)

        length = data.byteslice(index, 2)&.unpack1("n")
        return unless length && length >= 2

        if start_of_frame?(marker)
          height, width = data.byteslice(index + 3, 4).unpack("nn")
          return [width, height]
        end

        index += length
      end
      nil
    end

    def start_of_frame?(marker)
      [0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF].include?(marker)
    end

    def webp(data)
      return unless data.bytesize >= 30 && data.start_with?("RIFF") && data.byteslice(8, 4) == "WEBP"

      kind = data.byteslice(12, 4)
      case kind
      when "VP8X"
        width = 1 + data.byteslice(24, 3).unpack1("V") & 0xFFFFFF
        height = 1 + data.byteslice(27, 3).unpack1("V") & 0xFFFFFF
        [width, height]
      when "VP8L"
        bits = data.byteslice(21, 4).unpack1("V")
        [(bits & 0x3FFF) + 1, ((bits >> 14) & 0x3FFF) + 1]
      when "VP8 "
        return unless data.bytesize >= 30

        width, height = data.byteslice(26, 4).unpack("vv")
        [width & 0x3FFF, height & 0x3FFF]
      end
    end

    def svg(data)
      text = data.dup.force_encoding("UTF-8")
      return unless text.valid_encoding? && text.include?("<svg")

      width = text[/\bwidth="([\d.]+)/, 1]
      height = text[/\bheight="([\d.]+)/, 1]
      return [width.to_i, height.to_i] if width && height

      box = text[/\bviewBox="[\d.\-]+\s+[\d.\-]+\s+([\d.]+)\s+([\d.]+)"/, 1]
      return unless box

      [Regexp.last_match(1).to_i, Regexp.last_match(2).to_i]
    end
  end
end
