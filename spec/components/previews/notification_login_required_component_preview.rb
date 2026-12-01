# @label LoginRequired
# @logical_path features/notifications
# @display bare true
#
# The notifications page for a visitor without the admin login: why the
# notifications stay closed, and the login
class NotificationLoginRequiredComponentPreview < ViewComponent::Preview
  # Unread notifications carry a count on the icon, and the text says that
  # the mark stays
  # @label Default
  def default
    render Notification::LoginRequired::Component.new(unread_count: 3)
  end

  # @label Nothing unread
  def nothing_unread
    render Notification::LoginRequired::Component.new(unread_count: 0)
  end
end
