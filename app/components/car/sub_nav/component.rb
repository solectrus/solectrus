# The header of a page below the car page: the lists of the charging sessions
# and of the places, and the savings. The views render it into
# `content_for :sub_nav`.
#
# The desktop starts with the way back, and then the pages as pills (`tabs`),
# or the title of the page. At the right stand the select of the car and
# the timeframe. A phone has the title bar with the way back (`back`, see
# Ui::TitleBar::Component) and the button for a new entry (`add`), which the
# desktop has in the head of the list (see Car::ListBox::Component). Its
# period and the cars as chips stand at the top of the content, as on the car
# page (see Timeframe::Pager::Component).
class Car::SubNav::Component < ViewComponent::Base
  # The timeframe of the desktop, for example in its frame
  renders_one :timeframe

  # `back` takes the options of the way back of Ui::TitleBar::Component.
  # `desktop_back` is the way back of the desktop, which has no page More,
  # and `desktop_back_label` names the page it leads to, the car page by
  # default (see Car::BackLink::Component). `add` is a hash with :href and
  # :label, or nil. `car_select` is the select of the car of the desktop (see
  # Car::Select::Component), or nil. The comparison of the heat pump has the
  # same head (see heatpump/savings/index.html.slim).
  def initialize(title:, back:, desktop_back: back[:back_href], desktop_back_label: nil, tabs: [], add: nil, car_select: nil) # rubocop:disable Metrics/ParameterLists
    super()
    @title = title
    @back = back
    @desktop_back = desktop_back
    @desktop_back_label = desktop_back_label
    @tabs = tabs
    @add = add
    @car_select = car_select
  end

  attr_reader :title, :back, :desktop_back, :desktop_back_label, :tabs, :add

  def car_select? = !@car_select.nil?

  def header_car_select = render(@car_select)
end
