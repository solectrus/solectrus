# @label AdminOnlyDay
# @logical_path features/car
# @display bare true
#
# Shown to a visitor in place of the days that only the admin sees, for a
# whole page and for a single chart
class CarAdminOnlyDayComponentPreview < ViewComponent::Preview
  # @label Default
  def default
    render Car::AdminOnlyDay::Component.new
  end
end
