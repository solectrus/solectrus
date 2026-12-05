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
        class RangeIntegrals
          # `ranges`: { key => [[from, to], ...] }
          def initialize(sensor_names, ranges)
            @sensor_names = sensor_names.select { Sensor::Config.configured?(it) }
            @ranges = ranges.transform_values { |list| list.reject { |from, to| from >= to } }.reject { |_, list| list.empty? }
          end

          # { key => { sensor_name => Wh } }, a key without a range is missing
          def call
            return {} if sensor_names.empty? || ranges.empty?

            rows = FluxProgram.query(flux, class_name: self.class.name, sensors: sensor_names)
            collect(rows)
          end

          private

          attr_reader :sensor_names, :ranges

          def keys = @keys ||= ranges.keys

          def collect(rows)
            lookup = SensorFilter.lookup(sensor_names)
            result = keys.index_with { sensor_names.index_with(0.0) }

            rows.each do |row|
              values = result[keys[row['key'].to_i]]
              lookup[[row['_measurement'], row['_field']]].each { values[it] += row['_value'].to_f }
            end

            result
          end

          def flux
            streams =
              keys.each_with_index.flat_map do |key, index|
                ranges[key].map do |from, to|
                  %(source(#{FluxProgram.range_args(from, to)}) |> integral(unit: 1h) |> tag(key: "#{index}"))
                end
              end
            names = Array.new(streams.size) { "r#{it}" }

            <<~FLUX
              #{FluxProgram.source(SensorFilter.predicate(sensor_names))}
              tag = (key, tables=<-) => tables
                |> set(key: "key", value: key)
                |> keep(columns: ["_value", "key", "_field", "_measurement"])

              #{names.zip(streams).map { |name, stream| "#{name} = #{stream}" }.join("\n")}
              #{FluxProgram.union(names)}
            FLUX
          end
        end
      end
    end
  end
end
