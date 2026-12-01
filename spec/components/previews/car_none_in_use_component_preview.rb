# @label NoneInUse
# @logical_path features/car
# @display max_width 640px
#
# The note that no car is in use, in the live view and in a period. The
# admin also gets a link to the settings of the cars, which the preview
# without the admin login does not show.
class CarNoneInUseComponentPreview < ViewComponent::Preview
  # @label In a period
  def default
    render Car::NoneInUse::Component.new(text: I18n.t('data.car_none_in_use'))
  end

  # @label In the live view
  def now
    render Car::NoneInUse::Component.new(text: I18n.t('data.car_none_in_use_now'))
  end
end
