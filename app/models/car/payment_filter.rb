# The filter of the list of the payments (see Car::Payment and CarListFilter):
# a car, some categories and a range of dates. The chevrons of the rows and
# the links of the comparison with a combustion car set it.
Car::PaymentFilter = Data.define(:car, :categories, :from, :to) do
  include CarListFilter

  def self.category_keys = Car::Payment.categories.keys
end
