module Sensor
  module Chart
    module Concerns
      module Forecast # rubocop:disable Metrics/ModuleLength
        extend ActiveSupport::Concern

        BOUNDARY_INTERVAL = 15.minutes
        NOON_HOUR = 12
        MS_PER_SECOND = 1000

        # The step of the time series in both forecast charts
        SERIES_INTERVAL = 15.minutes

        # The charts of the outlook form one group: their y-axes take the
        # width of the widest one, so the time lines up (see
        # ElectricityRateForecast), and a hover moves all of them (HOVER_SYNC)
        GROUP = 'outlook'.freeze

        # A shade behind the time after now (chartPluginNowShade.ts), from the
        # start of the current step. There the measured values end and the band
        # begins, so the shade meets them.
        NOW_SHADE = { enabled: true, step: SERIES_INTERVAL.in_milliseconds }.freeze

        # Room above the first chart for the label of now
        NOW_LABEL_ROOM = 22

        # Room above the other charts, for half of their top label. A fixed
        # room puts the top of the chart area where Outlook::Component expects
        # it for the zoom buttons.
        TOP_ROOM = 12

        # Few ticks, as the charts are low
        MAX_TICKS = 4

        # The time axis of the forecast
        TIME_OPTIONS = { tooltipFormat: 'cccc, HH:mm', unit: 'day' }.freeze

        # The crosshair of the charts of the outlook, without its zoom and its
        # sync, which fails with Chart.js 4 (see chartPluginHoverSync.ts)
        CROSSHAIR = { zoom: { enabled: false }, sync: { enabled: false } }.freeze

        # A hover over one chart of the outlook moves the crosshair and the
        # tooltip of the others to the same time, so the price, the sun and the
        # temperature read together (chartPluginHoverSync.ts)
        HOVER_SYNC = { group: GROUP }.freeze

        public_constant :BOUNDARY_INTERVAL, :NOON_HOUR, :MS_PER_SECOND, :SERIES_INTERVAL, :GROUP, :TIME_OPTIONS, :NOW_SHADE, :NOW_LABEL_ROOM, :TOP_ROOM, :MAX_TICKS
        public_constant :CROSSHAIR, :HOVER_SYNC

        def type
          'line'
        end

        def use_sql_for_timeframe?
          false # Always use InfluxDB for forecast data
        end

        def options
          return super unless forecast_sensor_data

          super.deep_merge(
            interaction: {
              intersect: false,
              mode: 'index',
            },
            layout: { padding: { top: first_chart? ? NOW_LABEL_ROOM : TOP_ROOM } },
            plugins: { hoverSync: HOVER_SYNC },
          )
        end

        def chart_sensor_names
          Sensor::Config.sensors.filter_map do |sensor|
            sensor.name if sensor.name.in?(self.class::FORECAST_SENSOR_NAMES)
          end
        end

        def unit
          return if chart_sensors.none?

          @unit ||= Sensor::UnitFormatter.format(unit: chart_sensors.first.unit)
        end

        private

        # The first chart of the outlook names now above the start of the shade
        def now_shade_options
          return unless forecast_sensor_data

          first_chart? ? NOW_SHADE.merge(label: I18n.t('outlook.now')) : NOW_SHADE
        end

        def build_influx_series
          Sensor::Query::Series
            .new(
              chart_sensor_names,
              timeframe,
              timestamp_method: :to_time,
              interval: SERIES_INTERVAL,
            )
            .call(interpolate: true)
            &.tap { |result| add_series_boundaries!(result.raw_data) }
        end

        def x_time_options = TIME_OPTIONS

        def x_scale_options
          return super unless forecast_sensor_data

          super.merge(
            min: timeframe.beginning.beginning_of_day,
            max: timeframe.ending.to_date.tomorrow.beginning_of_day,
            bounds: 'data',
            grid: {
              drawOnChartArea: false,
              drawTicks: false,
            },
            offset: false,
            ticks: {
              maxRotation: 0,
              autoSkip: false,
              display: false,
            },
          )
        end

        def y_scale_options
          return super unless forecast_sensor_data

          super.deep_merge(
            widthGroup: GROUP,
            # The unit in place of the top tick, and no tick marks, so the
            # axis keeps narrow
            ticks: { maxTicksLimit: MAX_TICKS, callback: 'formatUnitAtTop' },
            grid: { drawTicks: false },
            border: { display: false },
          )
        end

        def forecast_data
          @forecast_data ||= build_forecast_data
        end

        def forecast_sensor_data
          @forecast_sensor_data ||= extract_sensor_data(forecast_sensor_name)
        end

        def today_analyzer
          @today_analyzer ||=
            Sensor::Forecast::TodayAnalyzer.new(forecast_sensor_data)
        end

        # Extract sensor data by sensor name
        def extract_sensor_data(sensor_name)
          series&.raw_for(sensor_name)
        end

        # Build forecast data from sensor data
        def build_forecast_data
          return {} unless forecast_sensor_data

          grouped_by_date =
            forecast_sensor_data.group_by do |timestamp, _|
              timestamp.to_date
            end

          filtered_entries =
            grouped_by_date.filter_map do |date, entries|
              build_forecast_entry(date, entries)
            end

          raw_forecast_data =
            filtered_entries
              .reject { |date, _| exclude_today?(date) }
              .to_h

          # Pad with empty days if needed to match timeframe
          pad_forecast_data_to_timeframe(raw_forecast_data)
        end

        def build_forecast_entry(date, entries)
          return if entries.empty?

          aggregation_data = build_day_aggregation(date, entries)
          return unless aggregation_data

          [date, aggregation_data]
        end

        def exclude_today?(date)
          date == Date.current && !today_analyzer.show_today?
        end

        # Pad forecast data with empty days to match timeframe
        def pad_forecast_data_to_timeframe(data)
          # Determine date range from timeframe
          start_date = data.keys.min || timeframe.beginning.to_date
          end_date = timeframe.ending.to_date

          # Fill all days in range
          (start_date..end_date).index_with do |date|
            if data.key?(date)
              data[date]
            else
              # Create empty placeholder with noon timestamp for consistent X-axis
              noon_time = date.in_time_zone.change(hour: NOON_HOUR)
              { noon_timestamp: noon_time.to_i * MS_PER_SECOND }
            end
          end
        end

        # Whether the chart is the first of the outlook, the one at its top
        def first_chart? = false

        # Template methods: Subclasses must implement
        def forecast_sensor_name
          raise NotImplementedError,
                "#{self.class} must implement #forecast_sensor_name"
        end

        def build_day_aggregation(_date, _entries)
          raise NotImplementedError,
                "#{self.class} must implement #build_day_aggregation"
        end

        # Template method: Subclasses can override
        def add_series_boundaries!(_series_raw_data)
          # Default: no boundary adjustment
        end
      end
    end
  end
end
