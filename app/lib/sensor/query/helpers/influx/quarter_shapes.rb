module Sensor
  module Query
    module Helpers
      module Influx
        # The shape of the energy of sensors over the quarter hours, for the
        # money of a dynamic price (see Price::QuarterMoney): the 15-minute
        # mean of each quarter hour times its seconds within the range asked.
        # The build of the summaries reads whole days (see
        # Sensor::SummaryDynamic), the hourly totals their timeframe (see
        # FinanceCalculation) and the charging sessions their days (see
        # ChargingSession::Detection::Dynamic).
        #
        # A sum of other sensors, like the generation of several inverters,
        # adds the means of its parts. The house leaves out the consumers that
        # the configuration excludes from it, as its total does.
        #
        # The means come in one Flux program. A pivot turns the rows into one
        # row per quarter hour with a column per sensor, so the time and the
        # names of the sensors do not repeat in each row. Ruby parses less
        # than half of it then. The money is not calculated in Flux: map() and
        # reduce() do not run in the storage, so InfluxDB takes several times
        # longer.
        #
        # The pivot joins the measurement and the field with "_" to the name
        # of a column. Two sensors can then share a column, like "pv" with
        # "grid_power" and "pv_grid" with "power". They go into groups of
        # their own then, each read, pivoted and yielded alone. So InfluxDB
        # reads the same series, and only the rows of the second group are
        # added. Without such names, there is one group.
        class QuarterShapes
          # The sensors of InfluxDB that make up a sensor: itself, or the parts
          # of a sum that the configuration does not measure. An unmeasured
          # house lists itself among its parts and has none.
          def self.leaves(sensor_name)
            return [sensor_name] if Sensor::Config.configured?(sensor_name)

            Sensor::Registry[sensor_name].dependencies(context: :influx).excluding(sensor_name).flat_map { leaves(it) }
          end

          # `sensor_names`: the sensors whose shape is asked, `ranges`:
          # [[from, to], ...] of the means
          def initialize(sensor_names, ranges)
            names = sensor_names.flat_map { self.class.leaves(it) }.uniq | Sensor::SummaryTiers.excluded_sensor_names(sensor_names)
            @sensor_names = names.select { Sensor::Config.configured?(it) }
            @ranges = ranges.reject { |from, to| from >= to }
            @quarters = {}
          end

          # Reads the means, in one program
          def call
            @means = sensor_names.empty? || ranges.empty? ? {} : parse(FluxProgram.query(flux, class_name: self.class.name, sensors: sensor_names))
            self
          end

          # { quarter start in seconds => weight } of a sensor from `from` to
          # `to`, without the quarter hours without a mean
          def shape(sensor_name, from, to)
            shape = sum_of(self.class.leaves(sensor_name), quarters(from, to))
            shape = without_excluded(shape) if sensor_name == :house_power
            shape.to_h { |quarter, mean| [quarter, mean * overlap(quarter, from, to)] }
          end

          # The starts of the quarter hours from `from` to `to` in seconds
          # (see Price::SpotPrices.seconds_between). The sensors of a range
          # share them.
          def quarters(from, to)
            @quarters[[from, to]] ||= Price::SpotPrices.seconds_between(from, to).to_a
          end

          # The money of the energy of a sensor from `from` to `to`, spread
          # over the quarter hours by its shape (see Price::QuarterMoney.call).
          # The block gives the amount of a quarter hour.
          def money(sensor_name, energy, from, to, &)
            Price::QuarterMoney.call(energy, shape(sensor_name, from, to), quarters(from, to), &)
          end

          # { quarter start in seconds => { name => value } }: each value of a
          # sensor from `from` to `to`, spread over the quarter hours by its
          # shape (see Price::QuarterMoney.split)
          def split(values, from, to)
            quarters = quarters(from, to)
            parts = values.to_h { |name, value| [name, value && Price::QuarterMoney.split(value, shape(name, from, to), quarters)] }
            quarters.index_with { |quarter| parts.transform_values { it && (it[quarter] || 0.0) } }
          end

          private

          QUARTER = Price::SpotPrices::QUARTER.to_i
          private_constant :QUARTER

          attr_reader :sensor_names, :ranges, :means

          def sum_of(names, quarters)
            parts = names.map { means.fetch(it, {}) }
            quarters.select { |quarter| parts.any? { it.key?(quarter) } }.index_with { |quarter| parts.sum { it[quarter] || 0.0 } }
          end

          def without_excluded(shape)
            excluded = Sensor::Config.house_power_excluded_sensors.map(&:name)
            shape.to_h do |quarter, mean|
              values = excluded.index_with { means.dig(it, quarter) }.merge(house_power: mean)
              [quarter, Sensor::SummaryTiers.without_excluded(values)[:house_power]]
            end
          end

          # The seconds of a quarter hour within the range
          def overlap(quarter, from, to) = [quarter + QUARTER, to.to_f].min - [quarter, from.to_f].max

          # { sensor_name => { quarter start in seconds => W } }. A quarter
          # hour without a reading is missing. A quarter hour at the edge of a
          # range holds the mean of its part in the range. The starts are
          # seconds since the epoch, like the amounts of Price::SpotPrices,
          # which compare faster than a time.
          def parse(rows)
            result = sensor_names.index_with { {} }
            groups = column_groups.each_with_index.to_h { |columns, index| [group_name(index), columns] }

            rows.each do |row|
              quarter = Price::SpotPrices.quarter_seconds(Time.new(row['_time']).to_i)
              groups[row['result']].each do |column, names|
                value = row[column]
                names.each { result[it][quarter] = value.to_f } unless value.nil?
              end
            end
            result
          end

          # [{ column => [sensor_name, ...] }, ...]: the sensors split, so that
          # no two of a group share a column
          def column_groups
            @column_groups ||=
              SensorFilter.lookup(sensor_names).each_with_object([]) do |((measurement, field), names), groups|
                column = "#{measurement}_#{field}"
                group = groups.find { !it.key?(column) } || (groups << {}).last
                group[column] = names
              end
          end

          def group_name(index) = "g#{index}"

          def flux
            column_groups.each_with_index.map { |columns, index| group_flux(columns.values.flatten, index) }.join("\n")
          end

          # A window at the start of a range that does not start on a quarter
          # hour gets the start of the range as its time, which Ruby moves to
          # its quarter hour
          def group_flux(names, index)
            streams = ranges.map do |from, to|
              "source#{index}(#{FluxProgram.range_args(from, to)}) |> aggregateWindow(every: 15m, fn: mean, createEmpty: false, timeSrc: \"_start\")"
            end
            stream_names = Array.new(streams.size) { "q#{index}_#{it}" }

            <<~FLUX
              #{FluxProgram.source(SensorFilter.predicate(names), suffix: index)}
              #{stream_names.zip(streams).map { |name, stream| "#{name} = #{stream}" }.join("\n")}
              #{FluxProgram.union(stream_names)}
                |> keep(columns: ["_time", "_value", "_field", "_measurement"])
                |> group()
                |> pivot(rowKey: ["_time"], columnKey: ["_measurement", "_field"], valueColumn: "_value")
                |> yield(name: "#{group_name(index)}")
            FLUX
          end
        end
      end
    end
  end
end
