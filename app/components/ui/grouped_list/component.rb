# A grouped list: cells on a card with round corners, with an optional
# header above the card and a footer below it. Each cell is a
# Ui::GroupedList::Cell::Component: a link, a button, or a row that holds
# a control at the right, like a segmented control. `bare: true` leaves out
# the card, for a cell that only shows a state and must not look like a
# button, like the state of the sponsorship.
class Ui::GroupedList::Component < ViewComponent::Base
  renders_many :cells, Ui::GroupedList::Cell::Component

  def initialize(header: nil, footer: nil, bare: false)
    super()
    @header = header
    @footer = footer
    @bare = bare
  end

  attr_reader :header, :footer

  def card_class = ('ui-card lg:bg-fill' unless @bare)

  def render?
    cells?
  end
end
