module Sensor
  module Chart
    # The PV forecast of the outlook. Below each day it names the day and the
    # energy it brings (Sensor::Forecast::LabelBuilder).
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

      # Room below the chart for the labels of the days
      PADDING_BOTTOM = 70
      private_constant :PADDING_BOTTOM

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
          layout: { padding: { bottom: PADDING_BOTTOM } },
          plugins: { customXAxisLabels: { enabled: true, labels: label_builder.build_labels } },
        )
      end

      private

      # Above the chart of the temperature is the first chart of the outlook
      def first_chart? = !Sensor::Config.exists?(:outdoor_temp_forecast)

      def tooltip_options
        super.merge(
          position: 'fixedBottom',
          yAlign: 'top',
        )
      end

      def crosshair_options
        { zoom: { enabled: false }, sync: { enabled: false } }
      end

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
        @label_builder ||= Sensor::Forecast::LabelBuilder.new(forecast_data, today_analyzer)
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
