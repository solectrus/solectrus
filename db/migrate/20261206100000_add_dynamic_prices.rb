# Dynamic prices from the spot market (#2150, #4947): an electricity price or
# a feed-in price whose amount comes from a price sensor for each quarter
# hour. Its rate is the spot price times the factor plus the surcharge per
# kWh. An entry reads the exchange price (number 0, the default) or one of the
# numbered price sensors of a supplier (see PriceDynamic).
class AddDynamicPrices < ActiveRecord::Migration[8.1]
  def change
    change_table :prices, bulk: true do |t|
      t.boolean :dynamic, null: false, default: false
      # A dynamic entry has no amount. Nil, never zero, because zero is a
      # real spot price.
      t.change_null :value, true
      t.decimal :spot_factor, precision: 6, scale: 4, null: false, default: 1
      t.decimal :spot_surcharge, precision: 8, scale: 5, null: false, default: 0
      t.integer :spot_sensor, null: false, default: 0
    end

    # The energy of a dynamic day at its prices, of the electricity price and
    # of the feed-in price (see Sensor::SummaryDynamic). An enum value cannot
    # be removed again.
    reversible do |direction|
      direction.up do
        %i[sum_dynamic sum_feed_in_dynamic].each do |value|
          add_enum_value :aggregation_enum, value, if_not_exists: true
        end
      end
    end
  end
end
