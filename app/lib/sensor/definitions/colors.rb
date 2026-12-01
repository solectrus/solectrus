module Sensor
  module Definitions
    # The colors of a sensor: the token of its area, like `bg-sensor-pv`. The
    # text on that area picks dark or light by the lightness of the area
    # (see .segment-auto-text), so a sensor names a text color only when the
    # color means something, like the signal color of a value.
    class Colors
      def initialize(meta_data)
        @meta_data = meta_data
      end

      def color(background: nil, text: nil, border: nil, &block)
        if block
          validate_no_options!(background, text, border)
          return apply_dynamic_color(block)
        end

        return apply_gradient_color(background, text, border) if gradient?(background)
        return apply_static_color(background, text, border) if background

        raise ArgumentError, 'color requires either a block or a background'
      end

      def gradient(from: nil, to: nil, start: nil, stop: nil, stops: nil)
        return { type: :gradient, stops: } if stops

        {
          type: :gradient,
          from:,
          to:,
          start:,
          stop:,
        }
      end

      private

      attr_reader :meta_data

      def normalize_color_scale(scale)
        scale
          .map { |value, classes| [Float(value), classes] }
          .sort_by(&:first)
      rescue ArgumentError, TypeError
        raise ArgumentError, 'color scale must use numeric keys'
      end

      def apply_dynamic_color(block)
        # Block receives a value (e.g., percent) and must return hash with:
        # :background, :text, and optionally :border
        meta_data[:color_dynamic] = block
      end

      def apply_static_color(background, text_class, border_class)
        if !background.is_a?(String) || !(text_class.nil? || text_class.is_a?(String))
          raise ArgumentError, 'color requires background as a string, and text as a string if given'
        end

        meta_data[:color_background] = background
        meta_data[:color_text] = text_class if text_class
        meta_data[:color_border] = border_class if border_class
      end

      def apply_gradient_color(gradient, text, border)
        validate_gradient_options!(gradient, text, border)

        background_scale = build_gradient_scale(gradient)

        meta_data[:color_background_scale] = background_scale
        meta_data[:color_background] = background_scale.last.last
        meta_data[:color_text] = text if text
        meta_data[:color_border] = border if border
      end

      def build_gradient_scale(gradient)
        stops = gradient[:stops] || { gradient[:from] => gradient[:start], gradient[:to] => gradient[:stop] }
        normalize_color_scale(stops)
      end

      def gradient?(value)
        value.is_a?(Hash) && value[:type] == :gradient
      end

      def validate_no_options!(background, text_class, border_class)
        return unless background || text_class || border_class

        raise ArgumentError, 'color does not accept other options with a block'
      end

      def validate_gradient_options!(gradient, text, border)
        validate_gradient_text!(text)
        validate_gradient_border!(border)

        if gradient[:stops]
          validate_gradient_stops!(gradient[:stops])
        else
          validate_gradient_keys!(gradient)
          validate_gradient_classes!(gradient)
        end
      end

      def validate_gradient_stops!(stops)
        unless stops.is_a?(Hash) && stops.size >= 2
          raise ArgumentError, 'color gradient stops must be a Hash with at least two entries'
        end
        return if stops.all? { |key, value| key.is_a?(Numeric) && value.is_a?(String) }

        raise ArgumentError, 'color gradient stops must map numeric values to color class strings'
      end

      def validate_gradient_text!(text)
        return if text.nil? || text.is_a?(String)

        raise ArgumentError, 'color gradient takes text as a string'
      end

      def validate_gradient_border!(border)
        return if border.nil? || border.is_a?(String)

        raise ArgumentError, 'color gradient does not support border gradients'
      end

      def validate_gradient_keys!(gradient)
        values = gradient.values_at(:from, :to, :start, :stop)
        return if values.none?(&:nil?)

        raise ArgumentError, 'color gradient requires from, to, start, and stop'
      end

      def validate_gradient_classes!(gradient)
        start, stop = gradient.values_at(:start, :stop)
        return if start.is_a?(String) && stop.is_a?(String)

        raise ArgumentError, 'color gradient requires start and stop as strings'
      end
    end
  end
end
