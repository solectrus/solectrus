# @label AdminOnlyDay
# @logical_path features/car
# @display bare true
#
# Shown to a visitor in place of a day that only the admin sees: why the day
# is hidden, and the login
class CarAdminOnlyDayComponentPreview < ViewComponent::Preview
  # @label Default
  def default
    render Car::AdminOnlyDay::Component.new
  end
end
