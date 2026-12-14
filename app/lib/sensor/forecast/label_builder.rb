module Sensor
  module Forecast
    # The labels below the days of the outlook (chartPluginCustomXAxis.ts): the
    # name of the day, and below it the energy it brings, in the color of the
    # PV forecast, above its unit in grey. The colors are CSS variables, for
    # light and dark mode. Without the names (day_names: false), the energy
    # moves up, as the names stand below the chart of the price. A day without
    # its energy (total_wh: nil) gets its name alone.
    class LabelBuilder
      DAY_FONT = '600 14px Inter Variable, sans-serif'.freeze
      DAY_FONT_LARGE = '600 17px Inter Variable, sans-serif'.freeze
      ENERGY_FONT = '600 16px Inter Variable, sans-serif'.freeze
      ENERGY_FONT_LARGE = '600 20px Inter Variable, sans-serif'.freeze
      UNIT_FONT = '11px Inter Variable, sans-serif'.freeze
      UNIT_FONT_LARGE = '12px Inter Variable, sans-serif'.freeze
      private_constant :DAY_FONT, :DAY_FONT_LARGE, :ENERGY_FONT, :ENERGY_FONT_LARGE, :UNIT_FONT, :UNIT_FONT_LARGE

      # How far the energy moves up without the name of the day above it, on
      # a narrow and on a wide chart
      NAMELESS_SHIFT = 20
      NAMELESS_SHIFT_LARGE = 22
      private_constant :NAMELESS_SHIFT, :NAMELESS_SHIFT_LARGE

      # More days than this take the short names on a narrow chart
      LONG_NAMES_DAYS = 3
      private_constant :LONG_NAMES_DAYS

      def initialize(forecast_data, today_analyzer = nil, day_names: true)
        @forecast_data = forecast_data
        @today_analyzer = today_analyzer
        @day_names = day_names
      end

      attr_reader :forecast_data, :today_analyzer, :day_names

      def build_labels
        forecast_data.map do |date, data|
          lines = energy_labels(date, data[:total_wh])
          lines.unshift(day_label(date)) if day_names
          { x: data[:noon_timestamp], lines: }
        end
      end

      private

      def day_label(date)
        long = { text: long_name(date), font: DAY_FONT_LARGE, colorVar: '--color-fg', offsetY: 14 }
        return long if forecast_data.size <= LONG_NAMES_DAYS

        { text: I18n.l(date, format: '%a'), font: DAY_FONT, colorVar: '--color-fg', offsetY: 12, md: long }
      end

      def long_name(date)
        case date
        when Date.current then I18n.t('forecast.today')
        when Date.tomorrow then I18n.t('forecast.tomorrow')
        else I18n.l(date, format: '%A')
        end
      end

      # The energy stands out above its unit, which is small and grey
      def energy_labels(date, total_wh)
        return [] unless total_wh

        text = format_energy(display_energy(date, total_wh))
        shift, shift_large = day_names ? [0, 0] : [NAMELESS_SHIFT, NAMELESS_SHIFT_LARGE]
        [
          { text:, font: ENERGY_FONT, colorVar: '--color-signal-positive', offsetY: 36 - shift, md: { text:, font: ENERGY_FONT_LARGE, colorVar: '--color-signal-positive', offsetY: 42 - shift_large } },
          { text: 'kWh', font: UNIT_FONT, colorVar: '--color-fg-secondary', offsetY: 54 - shift, md: { text: 'kWh', font: UNIT_FONT_LARGE, colorVar: '--color-fg-secondary', offsetY: 62 - shift_large } },
        ]
      end

      # Today, once the sun has produced, the whole day: the measured energy
      # and the forecast of the rest
      def display_energy(date, total_wh)
        show_total_for_today?(date) ? today_analyzer.total_wh : total_wh
      end

      def show_total_for_today?(date)
        date == Date.current && today_analyzer.past_production? && today_analyzer.show_today?
      end

      def format_energy(value)
        ActiveSupport::NumberHelper.number_to_rounded(value.to_f / 1000, precision: 0)
      end
    end
  end
end
