module Sensor
  module Chart
    # The PV forecast of the outlook. Below each day it names the day and the
    # energy it brings (Sensor::Forecast::LabelBuilder). With the chart of the
    # price below, the names of the days stand below that chart instead, but
    # in the whole window (Ui::ZoomFrame) below this chart again.
    class InverterPowerForecast < Base
      include Concerns::Forecast
      prepend Concerns::ForecastBand

      FORECAST_SENSOR_NAMES = [
        :inverter_power,
        :inverter_power_forecast,
        :inverter_power_forecast_clearsky,
        *BAND_SENSOR_NAMES,
      ].freeze
      public_constant :FORECAST_SENSOR_NAMES

      # Room below the chart for the labels of the days, and for the energy
      # alone
      PADDING_BOTTOM = 76
      PADDING_BOTTOM_NAMELESS = 54
      private_constant :PADDING_BOTTOM, :PADDING_BOTTOM_NAMELESS

      def unit
        return if chart_sensors.none?

        @unit ||=
          Sensor::UnitFormatter.format(
            unit: chart_sensors.first.unit,
            context: :rate, # Always show as rate (kW), not total (kWh)
          )
      end

      def actual_days
        forecast_data.size.clamp(1, 14)
      end

      def options
        return super unless forecast_sensor_data

        super.deep_merge(
          layout: { padding: { bottom: price_chart_below? ? PADDING_BOTTOM_NAMELESS : PADDING_BOTTOM } },
          plugins: { customXAxisLabels: { enabled: true, labels: label_builder.build_labels, **zoomed_labels } },
        )
      end

      private

      # Above the chart of the temperature is the first chart of the outlook
      def first_chart? = !Sensor::Config.exists?(:outdoor_temp_forecast)

      # The chart of the price, which shows the names of the days, stands
      # below (Outlook::Component#show_price_chart?)
      def price_chart_below?
        return @price_chart_below if defined?(@price_chart_below)

        @price_chart_below = ElectricityRateForecast.new(timeframe:).supported?
      end

      def tooltip_options
        super.merge(
          position: 'fixedBottom',
          yAlign: 'top',
        )
      end

      def crosshair_options = CROSSHAIR

      def forecast_sensor_name
        :inverter_power_forecast
      end

      def add_series_boundaries!(series_raw_data)
        Sensor::Forecast::BoundaryAdjuster.add_zero_boundaries!(series_raw_data)
      end

      def build_day_aggregation(date, entries)
        day_forecast = Sensor::Forecast::Day.new(date, entries)
        return unless day_forecast.valid?

        {
          noon_timestamp: day_forecast.noon_timestamp_ms,
          total_wh: day_forecast.total_wh,
        }
      end

      def label_builder
        @label_builder ||=
          Sensor::Forecast::LabelBuilder.new(forecast_data, today_analyzer, day_names: !price_chart_below?)
      end

      # The chart of the price is out of sight in the whole window, so there
      # the days take their names below this chart (chartPluginCustomXAxis.ts)
      def zoomed_labels
        return {} unless price_chart_below?

        labels = Sensor::Forecast::LabelBuilder.new(forecast_data, today_analyzer).build_labels
        { zoomed: { labels:, paddingBottom: PADDING_BOTTOM } }
      end

      def style_for_sensor(sensor)
        case sensor.name
        when :inverter_power_forecast_clearsky
          {
            borderWidth: 1,
            borderDash: [2, 3],
            fill: false,
            colorClass: sensor.color_background,
            tooltip: false,
            pointHoverRadius: 0,
          }
        when :inverter_power
          # Actual power: solid line with fill
          super.merge(fill: true)
        when :inverter_power_forecast
          super.merge(forecast_line_style)
        else
          super
        end
      end
    end
  end
end
