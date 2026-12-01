# The note that no car is in use, in the live view and in a period, as a
# Ui::EmptyState. The admin gets a link to the settings of the cars, where the
# period of use of each car lives.
class Car::NoneInUse::Component < ViewComponent::Base
  def initialize(text:)
    super()
    @text = text
  end

  attr_reader :text

  def edit_link
    return unless helpers.admin?

    render Ui::Button::Component.new(href: helpers.settings_cars_path, label: t('data.car_edit_periods'), icon: 'pencil', data: { turbo_frame: '_top' })
  end
end
