# A crossed out icon and a text in the place of a value or a chart that a day
# or a period does not have, like the charging sessions or the state of charge
class Car::EmptyNote::Component < ViewComponent::Base
  def initialize(icon:, text:)
    super()
    @icon_name = icon
    @text = text
  end

  attr_reader :icon_name, :text
end
