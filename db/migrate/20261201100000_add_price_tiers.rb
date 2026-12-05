# Electricity prices with up to three tiers per day, such as HT and NT, and a
# grid fee with up to three tiers on top of them, each with amounts of their
# own in some months (#6250)
class AddPriceTiers < ActiveRecord::Migration[8.1]
  def change
    change_table :prices, bulk: true do |t|
      # Tier 1 keeps the column `value`, which an older version reads alone.
      # The amounts of tier 2 and up follow in order.
      t.decimal :tier_amounts, precision: 8, scale: 5, array: true, null: false, default: []
      t.string :tier_labels, array: true, null: false, default: []
      # The time windows of tier 2 and up (see Price::Window)
      t.jsonb :tier_windows, null: false, default: []
      # The days that count as a Sunday, as rules for every year (see
      # Price::Holiday)
      t.string :holidays, array: true, null: false, default: []
      # The amounts of some months, as { "month" => [amount of tier 1, of
      # tier 2, ...] }, nil for the amount of the price (see PriceSeasons)
      t.jsonb :season_amounts, null: false, default: {}
    end

    # The energy of a wallbox session in tier 2 and up, of all of it and of
    # its grid share, as { "sum_tier2" => kWh, ... }, so a change of a price
    # prices it again from stored data
    change_table :charging_sessions, bulk: true do |t|
      t.jsonb :kwh_tiers, null: false, default: {}
      t.jsonb :kwh_grid_tiers, null: false, default: {}
    end

    # The energy of tier 2 and up of a day, of the electricity price and of
    # the grid fee (see Sensor::SummaryTiers). An enum value cannot be removed
    # again.
    reversible do |direction|
      direction.up do
        %i[sum_tier2 sum_tier3 sum_grid_fee_tier2 sum_grid_fee_tier3].each do |value|
          add_enum_value :aggregation_enum, value, if_not_exists: true
        end
      end
    end
  end
end
