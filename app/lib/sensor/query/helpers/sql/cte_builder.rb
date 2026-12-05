module Sensor
  module Query
    module Helpers
      module Sql
        # Builds SQL Common Table Expressions (CTEs) for sensor queries
        class CteBuilder
          # The alias of each price in the daily CTE, in the order of the joins
          PRICE_ALIASES = { electricity: 'pb', grid_fee: 'pg', feed_in: 'pf' }.freeze
          private_constant :PRICE_ALIASES

          def initialize(
            sensor_requests:,
            timeframe:,
            required_prices:,
            required_fields:,
            required_aggregations:
          )
            @sensor_requests = sensor_requests
            @timeframe = timeframe
            @required_prices = required_prices
            @required_fields = required_fields
            @required_aggregations = required_aggregations
          end

          attr_reader :sensor_requests,
                      :timeframe,
                      :required_prices,
                      :required_fields,
                      :required_aggregations

          def build_price_cte
            return unless needs_prices?

            price_names = price_names_of_cte.map { |p| "'#{p}'" }.join(',')

            <<~SQL.squish
              WITH price_ranges AS (
                SELECT
                  name,
                  starts_at,
                  LEAD(starts_at, 1, 'infinity'::date) OVER (PARTITION BY name#{', month' if seasons?} ORDER BY starts_at) AS next_start,
                  #{'month, ' if seasons?}#{season_amount(0, 'value')} AS money_per_kwh,
                  #{tier_amounts_sql}amount_per_month::numeric AS money_per_month
                FROM prices#{' CROSS JOIN generate_series(1, 12) AS months(month)' if seasons?}
                WHERE name IN (#{price_names})
              ),
            SQL
          end

          def build_daily_cte
            cte_start = needs_prices? ? 'daily AS' : 'WITH daily AS'
            columns = build_daily_columns
            joins = build_join_clauses
            joins_clause = joins.present? ? "\n  #{joins}\n" : nil
            where_clause = build_where_clause

            <<~SQL.squish
              #{cte_start} (
                SELECT
                  #{columns.join(",\n        ")}
                FROM summary_values sv
                #{joins_clause}
                #{where_clause}
                GROUP BY sv.date
              )
            SQL
          end

          private

          def needs_prices?
            required_prices.any?
          end

          # The grid fee is a layer of tiers on the electricity price (see
          # PriceTiers), so a query with the electricity price reads it while
          # a grid fee has tiers
          def grid_fee?
            tiers? && Sensor::SummaryTiers.in_use.keys.any? { |name, _| name == :grid_fee }
          end

          def price_names_of_cte = grid_fee? ? [*required_prices, :grid_fee] : required_prices

          def build_daily_columns
            columns = ['sv.date']
            columns.concat(build_sensor_filter_columns)
            columns.concat(build_price_columns) if needs_prices?
            columns
          end

          # The energy of tier 2 and up of the electricity price and of the
          # grid fee (see Sensor::SummaryTiers). Only a query with the
          # electricity price reads it, and only while a price has tiers, so
          # the queries of a tariff without tiers stay as they were.
          def tiers? = required_prices.include?(:electricity) && Price.tiers_in_use?

          def tier_fields
            @tier_fields ||= tiers? ? required_fields.to_a & Sensor::SummaryBuilder.tier_sensor_names : []
          end

          def tier_aggregations = Sensor::SummaryTiers.in_use.values

          # A PostgreSQL array counts from 1, and tier_amounts starts at tier 2
          def tier_amounts_sql
            return unless tiers?

            Sensor::SummaryTiers.in_use.keys.map(&:last).uniq.map { "#{season_amount(it - 1, "tier_amounts[#{it - 1}]")} AS money_per_kwh_#{it}, " }.join
          end

          # A price with amounts of its own in some months (see PriceSeasons)
          # has a row for each month, so a day joins the amounts of its month.
          # Without such a price, the query stays as it was.
          def seasons? = tiers? && Price.seasons_in_use?

          # The amount at the given place of the list of a month, else the
          # column of the price
          def season_amount(index, column)
            return "#{column}::numeric" unless seasons?

            "COALESCE((season_amounts -> month::text ->> #{index})::numeric, #{column}::numeric)"
          end

          def build_sensor_filter_columns
            field_agg_combinations = collect_field_aggregation_combinations.to_a
            field_agg_combinations += tier_fields.product(tier_aggregations) if tier_fields.any?

            field_agg_combinations.map do |field_name, base_agg|
              column_name = "#{field_name}_#{base_agg}"
              filter_clause =
                "WHERE sv.aggregation = '#{base_agg}' AND sv.field = '#{field_name}'"
              "#{tier_fields.any? && tier_aggregations.include?(base_agg) ? 'SUM' : base_agg.to_s.upcase}(sv.value) FILTER (#{filter_clause}) AS #{column_name}"
            end
          end

          def collect_field_aggregation_combinations
            combinations = Set.new

            # Use required_fields (which are already resolved to storable fields)
            # combined with required_aggregations
            required_fields.each do |field_name|
              required_aggregations.each do |agg|
                combinations << [field_name, agg]
              end
            end

            combinations
          end

          def build_price_columns
            columns = []
            if required_prices.include?(:electricity)
              columns << 'MAX(pb.money_per_kwh) AS pb_money_per_kwh'
              columns.concat(tier_price_columns)
              columns << base_fee_column
            end
            if required_prices.include?(:feed_in)
              columns << 'MAX(pf.money_per_kwh) AS pf_money_per_kwh'
            end
            columns
          end

          # The amounts of the tiers of the electricity price, and of the grid
          # fee with its tier 1 (see FinanceBase#electricity_cost_sql)
          def tier_price_columns
            return [] unless tiers?

            columns = grid_fee? ? ['MAX(pg.money_per_kwh) AS pg_money_per_kwh'] : []
            columns + Sensor::SummaryTiers.in_use.keys.map do |name, tier|
              alias_name = name == :grid_fee ? 'pg' : 'pb'
              "MAX(#{alias_name}.money_per_kwh_#{tier}) AS #{alias_name}_money_per_kwh_#{tier}"
            end
          end

          # The share of the monthly base fee that falls on this day: the
          # monthly amount divided by the length of its month. Over a full
          # month the shares add up to exactly the monthly amount, over a
          # partial one they prorate by day. BaseFee applies the same rule in the
          # InfluxDB path.
          #
          # MAX is no maximum: join and GROUP BY share the key sv.date, so a
          # group holds one price row only. PostgreSQL just wants an aggregate
          # around a column outside the GROUP BY, as the money_per_kwh line
          # above does.
          def base_fee_column
            <<~SQL.squish
              MAX(pb.money_per_month)
                / EXTRACT(DAY FROM (date_trunc('month', sv.date) + INTERVAL '1 month - 1 day'))
                AS #{Sensor::Definitions::FinanceBase::BASE_FEE_COLUMN}
            SQL
          end

          # The prices of the CTE, each joined under its alias
          def build_join_clauses
            return unless needs_prices?

            PRICE_ALIASES.slice(*price_names_of_cte).map do |name, alias_name|
              <<~SQL.squish
                LEFT JOIN price_ranges #{alias_name}
                  ON #{alias_name}.name = '#{name}'
                 AND sv.date >= #{alias_name}.starts_at
                 AND sv.date < #{alias_name}.next_start
                 #{"AND #{alias_name}.month = EXTRACT(MONTH FROM sv.date)" if seasons?}
              SQL
            end.join("\n\n")
          end

          def build_where_clause
            conditions = []

            # Date range condition. Use the effective bounds (clamped to
            # installation date and today) rather than the raw period, so an
            # open/current period does not reach into future days without data.
            # Consistent with every other query path (Summary, ranking, ...).
            start_date = timeframe.effective_beginning_date
            end_date = timeframe.effective_ending_date
            conditions << "sv.date BETWEEN DATE '#{start_date}' AND DATE '#{end_date}'"

            # Aggregation filter
            if required_aggregations.any?
              aggregations = required_aggregations.to_a + (tier_fields.any? ? tier_aggregations : [])
              agg_list = aggregations.map { |agg| "'#{agg}'" }.join(',')
              conditions << "sv.aggregation IN (#{agg_list})"
            end

            # Field filter
            if required_fields.any?
              field_list =
                required_fields.map { |field| "'#{field}'" }.join(',')
              conditions << "sv.field IN (#{field_list})"
            end

            "WHERE #{conditions.join("\n    AND ")}"
          end
        end
      end
    end
  end
end
