module Sensor
  module Query
    module Helpers
      module Sql
        # The price columns of the daily CTE (see CteBuilder): the amounts of
        # the prices, the tiers, the base fee, the bonuses of the supplier,
        # and the factor and the surcharge of a dynamic price
        module PriceColumns
          PRICE_ALIASES = Sensor::Definitions::FinanceBase::PRICE_ALIASES
          private_constant :PRICE_ALIASES

          SPOT_TERMS = %w[spot_factor spot_surcharge].freeze
          private_constant :SPOT_TERMS

          private

          def build_price_columns
            columns = []
            if required_prices.include?(:electricity)
              columns << 'pb.money_per_kwh AS pb_money_per_kwh'
              columns.concat(tier_price_columns)
              columns << base_fee_column
              columns << "contract.amount AS #{Sensor::Definitions::ContractBonus::COLUMN}" if contract_bonus?
              columns << "#{reduction_share} AS #{Sensor::Definitions::GridFeeReduction::COLUMN}" if reduction?
              columns.concat(Bonus::ENERGY_SENSORS.keys.map { "bonus_#{it}" }) if bonus?
            end
            if required_prices.include?(:feed_in)
              columns << 'pf.money_per_kwh AS pf_money_per_kwh'
            end
            columns + spot_columns
          end

          # The amounts of the tiers of the electricity price, and of the grid
          # fee with its tier 1 (see FinanceBase#electricity_cost_sql)
          def tier_price_columns
            return [] unless tiers?

            columns = grid_fee_tiers? ? ['pg.money_per_kwh AS pg_money_per_kwh'] : []
            columns + Sensor::SummaryTiers.in_use.keys.map do |name, tier|
              alias_name = PRICE_ALIASES[name]
              "#{alias_name}.money_per_kwh_#{tier} AS #{alias_name}_money_per_kwh_#{tier}"
            end
          end

          # The share of the monthly base fee that falls on this day: the
          # monthly amount divided by the length of its month. Over a full
          # month the shares add up to exactly the monthly amount, over a
          # partial one they prorate by day. A bonus of the contract takes its
          # part off, also on a day without a fee, and so does the flat reduction
          # of the grid fee. BaseFee applies the same rules in the InfluxDB path.
          def base_fee_column
            fee = fee_share
            credits = [('contract.amount' if contract_bonus?), (reduction_share if reduction?)].compact
            credits.each { fee = "COALESCE(#{fee} - #{it}, #{fee}, -#{it})" }
            "#{fee} AS #{Sensor::Definitions::FinanceBase::BASE_FEE_COLUMN}"
          end

          # The part of the monthly fee that falls on the day
          def fee_share
            "pb.money_per_month / EXTRACT(DAY FROM (date_trunc('month', dv.date) + INTERVAL '1 month - 1 day'))"
          end

          # The part of the yearly reduction that falls on the day
          def reduction_share
            "pg.reduction_per_year / EXTRACT(DOY FROM (date_trunc('year', dv.date) + INTERVAL '1 year - 1 day'))"
          end

          # The flat reduction of the grid fee (see Price), while there is one
          def reduction? = required_prices.include?(:electricity) && Price.reduction_in_use?

          def reduction_sql
            'reduction_per_year, ' if reduction?
          end

          def contract_bonus? = required_prices.include?(:electricity) && Bonus.contract_in_use?

          # The part of the bonuses of the contract (see Bonus) that falls on this day,
          # NULL without one. Each bonus gives a row for each of its days, so the
          # query reads the bonuses once and not for each day. PostgreSQL drops
          # the join from a query without the base fee.
          def contract_bonus_join
            return unless contract_bonus?

            dates = timeframe.effective_dates
            first_day = "GREATEST(period_start, DATE '#{dates.begin}')"
            last_day = "LEAST(period_end, DATE '#{dates.end}')"
            <<~SQL.squish
              LEFT JOIN (
                SELECT #{first_day} + day AS date, SUM(amount / (period_end - period_start + 1)) AS amount
                FROM bonuses
                CROSS JOIN LATERAL generate_series(0, #{last_day} - #{first_day}) AS day
                WHERE category = 'contract'
                GROUP BY 1
              ) contract ON contract.date = dv.date
            SQL
          end

          # The bonuses (see Bonus) belong to the grid costs, so a query with
          # the electricity price reads them, while there is one
          def bonus? = required_prices.include?(:electricity) && Bonus.in_use?

          # One row per day with a bonus, with a column for each consumer
          def bonus_join
            return unless bonus?

            columns = Bonus::ENERGY_SENSORS.keys.map { "SUM(amount) FILTER (WHERE category = '#{it}') AS bonus_#{it}" }
            <<~SQL.squish
              LEFT JOIN (
                SELECT date, #{columns.join(', ')}
                FROM (#{Bonus::Daily.sql(timeframe.effective_dates)}) bonus_amounts
                GROUP BY date
              ) bonus_days ON bonus_days.date = dv.date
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
              SPOT_TERMS.map { "#{PRICE_ALIASES[name]}.#{it} AS #{PRICE_ALIASES[name]}_#{it}" }
            end
          end
        end
      end
    end
  end
end
