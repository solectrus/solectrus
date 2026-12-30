module Sensor
  module Query
    # Fetches time series data for charts. The aggregation interval defaults
    # to 30s for the P1H (last hour) timeframe and 5m otherwise; callers can
    # override `interval:` to drive forecast, scatter and similar charts.
    class Series < Helpers::Influx::Base # rubocop:disable Metrics/ClassLength
      # Turns power into money per data point (grid_costs, savings, ...), so the
      # finance charts don't have to redo the calculation for short timeframes.
      include Helpers::Influx::FinanceCalculation
      include Helpers::Influx::ExcludedConsumerHold

      # Maps the requested aggregation to the Flux `aggregateWindow` function.
      AGGREGATION_FLUX_FUNCTIONS = {
        avg: 'mean',
        sum: 'sum',
        min: 'min',
        max: 'max',
      }.freeze
      private_constant :AGGREGATION_FLUX_FUNCTIONS

      def initialize(
        sensor_names,
        timeframe,
        timestamp_method: nil,
        interval: nil,
        aggregation: :avg
      )
        super(sensor_names, timeframe)

        unless AGGREGATION_FLUX_FUNCTIONS.key?(aggregation)
          raise ArgumentError, "Unsupported aggregation: #{aggregation.inspect}"
        end

        @timestamp_method =
          timestamp_method || (timeframe.short? ? :to_time : :to_date)
        @interval = interval || (timeframe.p1h? ? 30.seconds : 5.minutes)
        @aggregation = aggregation
      end

      # Serialises the interval back into a Flux duration literal, e.g.
      # `5.minutes` becomes `"5m"`. Picks the largest unit that divides
      # cleanly so 3600 seconds renders as `1h`, not `60m` or `3600s`.
      def interval
        seconds = @interval.to_i
        return "#{seconds / 3600}h" if (seconds % 3600).zero?
        return "#{seconds / 60}m" if (seconds % 60).zero?

        "#{seconds}s"
      end

      def call(interpolate: false)
        return empty_result if available_sensors.empty?
        return empty_result if @timeframe.now?

        raw_data = fetch_aggregated_series(interpolate:)
        hold_excluded_values(raw_data)

        create_data_instance(raw_data, @timeframe).tap do |data|
          ensure_sensor_accessors(data)
          process_calculated_sensors(data)
        end
      end

      protected

      def create_data_instance(raw_data, timeframe)
        Sensor::Data::Series.new(raw_data, timeframe:)
      end

      private

      # A point carries the end of its bucket, so the middle of the bucket
      # names its tier of the tariff
      def point_offset = @interval / 2

      # A data point here is a power reading, which the finance sensors turn
      # into a rate (watt times money per kWh gives money per hour), so the
      # base fee joins them as a rate as well.
      def base_fee_for(timeframe)
        BaseFee.per_hour(timeframe)
      end

      def base_fee_credit_for(name, timeframe)
        BaseFee.new(timeframe).credit_per_hour(name)
      end

      def fetch_aggregated_series(interpolate: false)
        query_string = build_series_flux_query(interpolate:)
        result = query(query_string)
        parse_series_result(result)
      end

      def build_series_flux_query(interpolate: false)
        forecast, other = available_sensors.partition { |name| Sensor::Registry[name]&.forecast? }

        # plain-query is fine when there is no forecast at all, or when only
        # forecast samples are queried with interpolation: provider samples
        # already sit on the requested grid, so neither alignment with a
        # dense sensor nor a cadence-shift is needed.
        if forecast.empty? || (interpolate && other.empty?)
          build_plain_query(interpolate:)
        else
          build_forecast_shifted_query(forecast, other, interpolate:)
        end
      end

      def build_plain_query(interpolate:)
        pipeline = base_pipeline
        pipeline = densify(pipeline) if interpolate

        [*script_prefix(interpolate:), pipeline, *aggregation_tail].join("\n")
      end

      # Imports and script options every query path shares.
      def script_prefix(interpolate:)
        [*('import "interpolate"' if interpolate), *location_option]
      end

      # `location` makes aggregateWindow cut its buckets on the configured
      # timezone instead of UTC: a `1d` bucket is then a local day (23 or 25
      # hours around a DST switch), not a UTC one that would split every local
      # day in two.
      #
      # Only calendar-sized buckets need it: anything below a day is a
      # fixed-length window whose boundaries carry no calendar meaning. That
      # also leaves every chart query - an hour at most - byte for byte the one
      # it was before.
      def location_option
        return [] if @interval.to_i < 1.day

        [
          'import "timezone"',
          %(option location = timezone.location(name: "#{Time.zone.tzinfo.identifier}")),
        ]
      end

      # Forecast providers store each sample at the end of its aggregation
      # window (PVNode 15m, Solcast 30m, forecast.solar 60m). Without a shift
      # they lag other sensors by half a window. Forecast sensors are grouped
      # by measurement (= same provider = same cadence), and per group we
      # derive the cadence from the median gap between consecutive samples
      # and apply a timeShift of -cadence/2 - preserving every sample
      # including the sunrise/sunset 0-boundaries that sparse providers emit
      # at irregular offsets outside the normal cadence. Per-measurement
      # grouping is required because providers with different cadences may
      # be mixed (e.g. a 15m power forecast next to a 60m temperature
      # forecast), while multiple fields from the same provider share one
      # scan. When `interpolate:` is set, forecast streams are densified to
      # `interval` before the shift so sparse providers (Solcast 30m,
      # forecast.solar 60m) render without gaps; non-forecast streams stay
      # un-interpolated so aggregateWindow yields true window means rather
      # than instant samples picked at bucket edges.
      def build_forecast_shifted_query(forecast, other, interpolate:)
        groups = forecast.group_by { |name| Sensor::Config.measurement(name) }.values
        definitions = groups.each_with_index.map { |sensors, i| forecast_stream(sensors, i, interpolate:) }
        names = Array.new(groups.size) { |i| "fc_#{i}" }

        if other.any?
          definitions << other_stream(other)
          names << 'other'
        else
          definitions << bounds_stream
          names << 'bounds'
        end

        # Reset the range on the union so every group shares the same
        # `_start`/`_stop` annotations - the cadence-shifted forecast samples
        # would otherwise pull `_start` earlier than the live streams. With
        # aligned bounds, `aggregateWindow` emits the same bucket grid
        # (including null-filled empty buckets, by default) for every sensor,
        # which keeps Chart.js index-mode tooltips paired at the correct
        # timestamp.
        range_reset = "|> range(start: #{query_beginning.iso8601}, stop: #{@timeframe.ending.iso8601})"
        [
          *script_prefix(interpolate:),
          *definitions,
          "union(tables: [#{names.join(', ')}])",
          range_reset,
          *aggregation_tail,
        ].join("\n")
      end

      # An empty table carrying the untouched request window.
      #
      # The range reset above cannot restore the bounds on its own: Flux's
      # `range` only ever NARROWS the bounds it is handed, and `timeShift`
      # moves `_stop` back by half a forecast window along with the samples. So
      # a request for forecast sensors alone used to end its last bucket half a
      # window early (23:52:29 instead of 23:59:59 for a 15m provider),
      # contradicting the rule that the last bucket carries the end of the
      # requested timeframe. `union` takes the WIDEST bounds of its inputs, so
      # this stream restores them - which is exactly what a non-forecast stream
      # does by accident when one is part of the request. Filtering an existing
      # definition keeps it free of a second bucket scan.
      def bounds_stream
        'bounds = fc_0_raw |> filter(fn: (r) => false)'
      end

      def base_pipeline(sensors: available_sensors)
        <<~FLUX.chomp
          #{from_bucket}
          |> #{range(start: query_beginning, stop: @timeframe.ending)}
          |> #{filter(selected_sensors: sensors)}
        FLUX
      end

      # Emits a per-measurement Flux block of the shape:
      #
      #   fc_N_raw       = <bucket+filter pipeline>
      #   fc_N_rec       = (fc_N_raw |> elapsed |> median |> findRecord)
      #   fc_N_shift_ns  = if exists fc_N_rec.elapsed then ... else 0
      #   [fc_N_interp   = fc_N_raw |> densify(every: interval)]
      #   fc_N           = <source> |> timeShift(duration: -shift_ns/2)
      #
      # `if exists` guards against empty forecast data: findRecord on an
      # empty table returns a record without `elapsed`, and `int(v: invalid)`
      # would fail the whole query. The cadence is derived from the raw
      # samples (before optional interpolation) so a densified Solcast 30m
      # stream still yields a 30m median - the basis for the -cadence/2
      # shift. Aggregation happens on the unioned output so the resulting
      # bucket grid spans the cadence-shifted samples and stays aligned
      # across forecast and live streams.
      def forecast_stream(sensors, index, interpolate: false)
        name = "fc_#{index}"
        source = interpolate ? "#{name}_interp" : "#{name}_raw"

        parts = [
          "#{name}_raw = #{base_pipeline(sensors:)}",
          <<~FLUX.chomp,
            #{name}_rec = (#{name}_raw
              |> elapsed(unit: 1ns)
              |> median(column: "elapsed")
              |> findRecord(fn: (key) => true, idx: 0))
            #{name}_shift_ns = if exists #{name}_rec.elapsed then int(v: #{name}_rec.elapsed) else 0
          FLUX
        ]
        parts << "#{name}_interp = #{densify("#{name}_raw")}" if interpolate
        parts << "#{name} = #{source} |> timeShift(duration: duration(v: #{name}_shift_ns / -2))"
        parts.join("\n")
      end

      def other_stream(other)
        "other = #{base_pipeline(sensors: other)}"
      end

      def densify(stream_expr)
        <<~FLUX.chomp
          #{stream_expr}
            |> map(fn:(r) => ({ r with _value: float(v: r._value) }))
            |> interpolate.linear(every: #{interval})
        FLUX
      end

      def aggregation_tail
        # aggregateWindow's default createEmpty: true emits null buckets
        # across the window range, so mixed forecast/live streams share a
        # common x-axis grid (Chart.js index-mode tooltips need that to pair
        # values correctly).
        [
          "|> aggregateWindow(every: #{interval}, fn: #{AGGREGATION_FLUX_FUNCTIONS[@aggregation]})",
          '|> keep(columns: ["_time","_field","_measurement","_value"])',
        ]
      end

      # Folds Flux records directly into the result shape consumed by
      # Sensor::Data::Series (`{[sensor, :avg, :avg] => {time_key => value}}`).
      # `:avg` reflects the aggregateWindow(fn: mean) used upstream. Empty
      # buckets keep their `_value = null` so Chart.js renders real data
      # gaps as visible breaks instead of bridging them. A value keeps the
      # decimals of its unit (see Sensor::Units#base_precision), which keeps
      # the JSON of a chart small.
      def parse_series_result(flux_result)
        result = Hash.new { |h, k| h[k] = {} }
        # Memoise per raw `_time` string: each timestamp typically appears
        # once per sensor in the union, so this halves Time.zone.parse calls
        # in the mixed forecast/other path.
        time_cache = {}

        flux_result.each do |record|
          # Skip rows whose measurement/field don't map to a configured
          # sensor (e.g. stray fields shared in the same Influx series).
          sensors = sensors_by_measurement_and_field(record['_measurement'], record['_field'])
          next if sensors.empty?

          raw_time = record['_time']
          time_key = time_cache[raw_time] ||=
            Time.zone.parse(raw_time).public_send(@timestamp_method)
          value = record['_value']
          sensors.each do |sensor|
            result[[sensor, @aggregation, @aggregation]][time_key] = round(value, sensor)
          end
        end

        result
      end

      # A float stays a float with 0 decimals, so a calculated sensor never
      # divides integers.
      def round(value, sensor)
        value&.round(base_precisions[sensor])&.to_f
      end

      def base_precisions
        @base_precisions ||=
          available_sensors.index_with { |name| Sensor::Units[Sensor::Registry[name].unit].base_precision }
      end
    end
  end
end
