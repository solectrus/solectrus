# The flat reduction of the grid fee in a year (section 14a EnWG, module 1),
# for the entries of the grid fee (see Price)
class AddReductionPerYearToPrices < ActiveRecord::Migration[8.1]
  def change
    add_column :prices, :reduction_per_year, :decimal, precision: 8, scale: 2
  end
end
