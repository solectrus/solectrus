# @label AdminOnlyNotice
# @logical_path features/car
#
# A note for a visitor that the page leaves out the days that only the admin
# sees, with the login
class CarAdminOnlyNoticeComponentPreview < ViewComponent::Preview
  # With corners, as in the card of a phone
  # @label Default
  # @display max_width 640px
  def default
    render Car::AdminOnlyNotice::Component.new(text: I18n.t('car_breakdown.admin_only_days_left_out'))
  end

  # Across the full width of a desktop page, without corners
  # @label Banner
  # @display bare true
  def banner
    render Car::AdminOnlyNotice::Component.new(text: I18n.t('car_breakdown.admin_only_days_left_out'), banner: true)
  end
end
