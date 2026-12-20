# The filter of the list of the bonuses (see Bonus and CarListFilter): a car,
# some kinds and a range of dates. The chevrons of the rows set it.
Bonus::Filter = Data.define(:car, :categories, :from, :to) do
  include CarListFilter

  def self.category_keys = Bonus.categories.keys
end
