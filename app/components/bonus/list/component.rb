# The bonuses of the electricity supplier (see Bonus): a grid on the desktop,
# whose rows open the form in the modal, and a grouped list on a phone, whose
# rows open the form on a page of its own (see Ui::TableRow::Component). A
# header names the year above its bonuses and narrows the list to it, unless
# the filter holds a single year (see Ui::YearGroups). The car has a column
# only with more than one car. The total is the sum of the bonuses of the
# filter.
class Bonus::List::Component < ViewComponent::Base
  # `car_column` adds the column of the car
  def initialize(bonuses:, car_column:, filter: Bonus::Filter.new)
    super()
    @bonuses = bonuses
    @car_column = car_column
    @filter = filter
  end

  attr_reader :bonuses, :filter

  def car_column? = @car_column

  def total = bonuses.sum(&:amount)

  # The columns of the grid: the period, the category, the car, the note and
  # the amount
  def grid_columns
    car_column? ? 'grid-cols-[auto_auto_auto_minmax(0,1fr)_auto]' : 'grid-cols-[auto_auto_minmax(0,1fr)_auto]'
  end

  # A header above the bonuses of each year
  def groups = (@groups ||= Ui::YearGroups.new(bonuses))

  # A list of a single year needs no header
  def grouped? = filter.year.nil?

  # The header of a year narrows the list to it
  def year_path(year) = helpers.filter_path(filter.with_year(Date.new(year)))

  # An empty list without a filter introduces the bonuses. With a filter, it
  # only says that nothing matches.
  def empty_state
    if filter.active?
      Ui::EmptyState::Component.new(icon: 'filter', title: t('.empty_filtered'))
    else
      Ui::EmptyState::Component.new(icon: 'gift', title: t('.empty_title'), text: t('.empty'))
    end
  end
end
