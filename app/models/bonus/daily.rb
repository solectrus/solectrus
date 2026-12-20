# The bonuses of the consumers on each day. A bonus (see Bonus) falls on the days
# of its period by the grid energy of its consumer, so each kWh gets the same
# discount, and the days add up to the amount. Without grid energy in the whole
# period, each day gets the same part.
#
# The grid energy comes from the daily summaries. A bonus counts only with a
# summary for each day of its period, because the days that are there would
# share the whole amount otherwise.
#
# The SQL queries of the finance sensors join these days (see
# Sensor::Query::Helpers::Sql::CteBuilder).
class Bonus::Daily
  class << self
    # The SQL of one row for each day and bonus, with the columns date,
    # category and amount, on the given dates
    def sql(dates)
      ApplicationRecord.sanitize_sql_array(
        [
          <<~SQL.squish,
            SELECT date, category,
              CASE WHEN period_energy > 0 THEN amount * energy / period_energy ELSE amount / period_days END AS amount
            FROM (
              SELECT s.date, b.period_start, b.period_end, b.category, b.amount,
                COALESCE(sv.value, 0) AS energy,
                SUM(sv.value) OVER same_bonus AS period_energy,
                COUNT(*) OVER same_bonus AS period_days
              FROM (
                SELECT id, category, amount::double precision AS amount, GREATEST(period_start, :installation::date) AS period_start, period_end
                FROM bonuses
                WHERE category IN (:categories) AND period_start <= :last_day AND period_end >= :first_day
              ) b
              JOIN summaries s ON s.date BETWEEN b.period_start AND b.period_end
              LEFT JOIN summary_values sv ON sv.date = s.date AND sv.aggregation = 'sum' AND sv.field IN (:fields) AND sv.field = #{field_sql}
              WINDOW same_bonus AS (PARTITION BY b.id)
            ) bonus_period_days
            WHERE period_days = period_end - period_start + 1
              AND date BETWEEN :first_day AND :last_day
          SQL
          {
            first_day: dates.begin,
            last_day: dates.end,
            installation: Rails.configuration.x.installation_date,
            # The CASE gives one of them, but only a plain list can use the index
            fields: Bonus::ENERGY_SENSORS.values,
            categories: Bonus::ENERGY_SENSORS.keys,
          },
        ],
      )
    end

    private

    def field_sql
      cases = Bonus::ENERGY_SENSORS.map { |category, sensor_name| "WHEN '#{category}' THEN '#{sensor_name}'::field_enum" }
      "CASE b.category #{cases.join(' ')} END"
    end
  end
end
