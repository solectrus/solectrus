module Sensor
  module Query
    module Helpers
      module Influx
        # The energy of sensors over sets of time ranges, in one Flux program:
        # the integral of each range, summed per key. Each range is a stream
        # of its own with an explicit range, so the pushdown stays.
        #
        # The summaries (see DailyTiers), the hourly totals (see Total) and the
        # charging sessions (see ChargingSession::Detection) read the energy of
        # the tiers of the tariff with it.
        #
        # The integral of a range covers its samples alone, so the segment
        # between the last sample before an edge of a range and the first
        # sample after it belongs to no range. With `within`, the program also
        # reads these two samples for each edge inside `within`, and splits
        # the segment at the edge: the value at the edge is the linear
        # interpolation of the two samples, as integral() connects them. The
        # samples come from `within` alone, like the integral of `within`.
        # `within` can also be a list of windows, like the charging sessions
        # of a chunk: an edge then counts inside its window, for the ranges
        # inside that window. The hourly timeframes and the sessions have few
        # edges, the summaries have too many for it.
        class RangeIntegrals
          # `ranges`: { key => [[from, to], ...] }, `within`: a range of times
          # or a list of them
          def initialize(sensor_names, ranges, within: nil)
            @sensor_names = sensor_names.select { Sensor::Config.configured?(it) }
            @ranges = ranges.transform_values { |list| list.reject { |from, to| from >= to } }.reject { |_, list| list.empty? }
            @windows = Array.wrap(within)
          end

          # { key => { sensor_name => Wh } }, a key without a range is missing
          def call
            return {} if sensor_names.empty? || ranges.empty?

            rows = FluxProgram.query(flux, class_name: self.class.name, sensors: sensor_names)
            collect(rows)
          end

          private

          attr_reader :sensor_names, :ranges, :windows

          def keys = @keys ||= ranges.keys

          def lookup = @lookup ||= SensorFilter.lookup(sensor_names)

          # [[edge, window], ...], the edges of the ranges inside each window
          def edges
            @edges ||= windows.flat_map do |window|
              ranges.values.flatten.uniq.select { window.begin < it && it < window.end }.sort.map { [it, window] }
            end
          end

          def collect(rows)
            samples, integrals = rows.partition { it['side'] }
            result = keys.index_with { sensor_names.index_with(0.0) }

            integrals.each do |row|
              values = result[keys[row['key'].to_i]]
              lookup[[row['_measurement'], row['_field']]].each { values[it] += row['_value'].to_f }
            end
            add_edges(result, samples)

            result
          end

          # Adds the parts of the segment around each edge to the keys whose
          # range ends or starts there
          def add_edges(result, rows)
            samples = edge_samples(rows)

            edges.each_with_index do |(edge, window), index|
              ending, starting = keys_at(edge, window)

              lookup.each do |(measurement, field), names|
                before, after = split(edge, samples[[index, 'before', measurement, field]], samples[[index, 'after', measurement, field]])
                names.each do |name|
                  ending.each { result[it][name] += before }
                  starting.each { result[it][name] += after }
                end
              end
            end
          end

          # The keys whose range inside the window ends at the edge, and those
          # whose range starts there
          def keys_at(edge, window)
            inside = ranges.transform_values { |list| list.select { |from, to| window.begin <= from && to <= window.end } }
            [keys.select { |key| inside[key].any? { it.last == edge } }, keys.select { |key| inside[key].any? { it.first == edge } }]
          end

          # { [edge index, side, measurement, field] => [time, value] }
          def edge_samples(rows)
            rows.to_h { [[it['edge'].to_i, it['side'], it['_measurement'], it['_field']], [Time.zone.parse(it['_time']), it['_value'].to_f]] }
          end

          # [Wh before the edge, Wh after it] of the segment between two
          # samples, nothing without one of them
          def split(edge, before, after)
            return [0.0, 0.0] unless before && after

            (time1, value1), (time2, value2) = before, after
            value = value1 + ((value2 - value1) * (edge - time1) / (time2 - time1))
            [(value1 + value) / 2 * (edge - time1) / 3600, (value + value2) / 2 * (time2 - edge) / 3600]
          end

          def flux
            streams =
              keys.each_with_index.flat_map do |key, index|
                ranges[key].map do |from, to|
                  %(source(#{FluxProgram.range_args(from, to)}) |> integral(unit: 1h) |> tag(key: "#{index}"))
                end
              end
            streams += edge_streams
            names = Array.new(streams.size) { "r#{it}" }

            <<~FLUX
              #{FluxProgram.source(SensorFilter.predicate(sensor_names))}
              tag = (key, tables=<-) => tables
                |> set(key: "key", value: key)
                |> keep(columns: ["_value", "key", "_field", "_measurement"])
              sample = (edge, side, tables=<-) => tables
                |> toFloat()
                |> set(key: "edge", value: edge)
                |> set(key: "side", value: side)
                |> keep(columns: ["_time", "_value", "edge", "side", "_field", "_measurement"])

              #{names.zip(streams).map { |name, stream| "#{name} = #{stream}" }.join("\n")}
              #{FluxProgram.union(names)}
            FLUX
          end

          # The last sample before each edge and the first one from it. A
          # sample can be an integer, so `sample` turns it into a float, the
          # type of the integrals: a union does not take both.
          def edge_streams
            edges.each_with_index.flat_map do |(edge, window), index|
              [
                %(source(#{FluxProgram.range_args(window.begin, edge)}) |> last() |> sample(edge: "#{index}", side: "before")),
                %(source(#{FluxProgram.range_args(edge, window.end)}) |> first() |> sample(edge: "#{index}", side: "after")),
              ]
            end
          end
        end
      end
    end
  end
end
