# The bonuses of the electricity supplier (see Bonus): an amount for a period
# of a consumer or of the contract. Only a bonus for a car can name one. It
# needs none, because a wallbox can stand without a configured car.
class CreateBonuses < ActiveRecord::Migration[8.1]
  def change
    create_table :bonuses do |t|
      t.string :category, null: false
      t.references :car, foreign_key: true, type: :integer
      t.date :period_start, null: false
      t.date :period_end, null: false
      t.decimal :amount, precision: 10, scale: 2, null: false
      t.string :note
      t.string :origin, null: false, default: 'user'

      t.timestamps

      t.check_constraint 'amount > 0', name: 'bonuses_amount'
      t.check_constraint 'period_end >= period_start', name: 'bonuses_period'
      t.check_constraint "car_id IS NULL OR category = 'car'", name: 'bonuses_car'
    end
  end
end
