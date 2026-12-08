module Sensor
  module Query
    module Helpers
      module Sql
        # The price columns of the daily CTE (see CteBuilder): the amounts of
        # the prices, the tiers, the base fee, and the factor and the
        # surcharge of a dynamic price
        module PriceColumns
          PRICE_ALIASES = Sensor::Definitions::FinanceBase::PRICE_ALIASES
          private_constant :PRICE_ALIASES

          SPOT_TERMS = %w[spot_factor spot_surcharge].freeze
          private_constant :SPOT_TERMS

          private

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
            columns + spot_columns
          end

          # The amounts of the tiers of the electricity price, and of the grid
          # fee with its tier 1 (see FinanceBase#electricity_cost_sql)
          def tier_price_columns
            return [] unless tiers?

            columns = grid_fee? ? ['MAX(pg.money_per_kwh) AS pg_money_per_kwh'] : []
            columns + Sensor::SummaryTiers.in_use.keys.map do |name, tier|
              alias_name = PRICE_ALIASES[name]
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

          # The factor and the surcharge of a dynamic price (see PriceDynamic),
          # while a price is dynamic somewhere
          def spot_terms_sql
            "#{SPOT_TERMS.join(', ')}, " if Sensor::SummaryDynamic.in_use.any?
          end

          # The factor and the surcharge of each required price that is dynamic
          # somewhere (see FinanceBase#priced_sql)
          def spot_columns
            Sensor::SummaryDynamic.in_use.keys.select { required_prices.include?(it) }.flat_map do |name|
              SPOT_TERMS.map { "MAX(#{PRICE_ALIASES[name]}.#{it}) AS #{PRICE_ALIASES[name]}_#{it}" }
            end
          end
        end
      end
    end
  end
end
