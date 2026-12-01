# The way back to the car page, before the title of a page below it in the
# header (see Car::SubNav::Component). `label` names the page that it leads
# to. `css_class` adds the classes of its place in the header.
class Car::BackLink::Component < ViewComponent::Base
  def initialize(path:, label: nil, css_class: nil)
    super()
    @path = path
    @label = label
    @css_class = css_class
  end

  attr_reader :path, :css_class

  def label = @label || t('.label')
end
