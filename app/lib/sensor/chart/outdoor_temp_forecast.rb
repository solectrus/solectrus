module Sensor
  module Chart
    # The temperature of the outlook, above the PV forecast: the measured
    # values up to now, the forecast after them. Without its lowest and its
    # highest value of a day, which the curve shows anyway.
    class OutdoorTempForecast < Base
      include Concerns::Forecast

      FORECAST_SENSOR_NAMES = %i[outdoor_temp outdoor_temp_forecast].freeze
      public_constant :FORECAST_SENSOR_NAMES

      # The steps of the axis in degrees, round ones only, and how many of
      # them it spans at most
      TICK_STEPS = [1, 2, 5, 10, 20].freeze
      TICK_INTERVALS = 4
      private_constant :TICK_STEPS, :TICK_INTERVALS

      # On the dark theme, the line mixes this share of white into the
      # colors of its temperatures, whose tokens are dark there
      DARK_LINE_LIGHTEN = 0.4
      private_constant :DARK_LINE_LIGHTEN

      # Room in degrees above and below the curve
      MARGIN = 1
      private_constant :MARGIN

      # The coldest and the warmest time of the curve, each marked with its
      # temperature (chartPluginExtremes.ts)
      def options
        return super unless curve_dataset

        super.deep_merge(plugins: { extremes: { dataset: curve_dataset[:id] } })
      end

      private

      # The temperature as a line with the color of its value: measured up to
      # now, the forecast after it. The line of now and the shade after it
      # mark the forecast. Nil without a point.
      def curve_dataset
        return @curve_dataset if defined?(@curve_dataset)

        now = Time.current
        points = curve_points(now)
        @curve_dataset =
          if points.present?
            sensor = Sensor::Registry[:outdoor_temp_forecast]
            {
              id: "#{sensor.name}_curve",
              # This builder skips #style_for_sensor, so it names the unit
              unit: sensor.unit,
              label: sensor.display_name,
              data: points,
              type: 'line',
              fill: false,
              tension: 0.4,
              borderWidth: 2,
              spanGaps: true,
              pointRadius: 0,
              pointHitRadius: 6,
              colorScale: sensor.color_scale,
              darkLineLighten: DARK_LINE_LIGHTEN,
            }
          end
      end

      # Always at the top of the outlook
      def first_chart? = true

      def crosshair_options = CROSSHAIR

      def build_data
        { datasets: [area_dataset, curve_dataset] } if curve_dataset
      end

      # A faint area below the curve, in the colors of its temperatures. A
      # dataset of its own without a line: the colors of the line change from
      # piece to piece, and Chart.js would fill each piece apart, with seams.
      def area_dataset
        curve_dataset.slice(:data, :type, :tension, :spanGaps, :colorScale).merge(
          id: "#{curve_dataset[:id]}_area",
          fill: 'start',
          borderWidth: 0,
          pointRadius: 0,
          pointHitRadius: 0,
          pointHoverRadius: 0,
          tooltip: false,
          order: 1,
        )
      end

      # The axis spans the temperatures in whole degrees, not from zero, so the
      # curve takes the height of the chart. Chart.js would round its ends to
      # a step that may reach zero, so the ends come from here. Both ends lie
      # on a multiple of the step, so the ticks stand at round degrees, and the
      # top tick, which shows the unit, at the top.
      def y_scale_options
        values = curve_dataset&.dig(:data)&.pluck(:y)
        return super if values.blank?

        min = values.min.floor - MARGIN
        max = values.max.ceil + MARGIN
        step = TICK_STEPS.find { |candidate| tick_intervals(min, max, candidate) <= TICK_INTERVALS } || TICK_STEPS.last
        min = min.fdiv(step).floor * step
        max = max.fdiv(step).ceil * step
        options = super.except(:suggestedMin, :suggestedMax)
        options.merge(min:, max:, ticks: options[:ticks].except(:maxTicksLimit, :beginAtZero).merge(stepSize: step))
      end

      def tick_intervals(min, max, step)
        max.fdiv(step).ceil - min.fdiv(step).floor
      end

      def forecast_sensor_name
        :outdoor_temp_forecast
      end

      def add_series_boundaries!(series_raw_data)
        Sensor::Forecast::BoundaryAdjuster.add_edge_boundaries!(series_raw_data)
      end

      # The measured values of today up to now, the forecast after them
      def curve_points(now)
        actual = extract_sensor_data(:outdoor_temp)
        forecast = extract_sensor_data(:outdoor_temp_forecast)

        points =
          curve_points_of(actual) { |time| time.to_date == Date.current && time <= now } +
          curve_points_of(forecast) { |time| time.to_date != Date.current || time > now }
        points.sort_by { |point| point[:x] }
      end

      def curve_points_of(source)
        return [] if source.blank?

        source.filter_map do |timestamp, value|
          next if value.nil?

          time = normalize_timestamp(timestamp)
          { x: timestamp_to_ms(time), y: value } if yield(time)
        end
      end
    end
  end
end
