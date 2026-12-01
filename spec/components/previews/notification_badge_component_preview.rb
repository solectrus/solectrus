# @label NotificationBadge
# @logical_path features/notifications
# @display max_width 640px
#
# The icon of the notifications in the bar of a wide screen, with the number
# of the unread ones. It shows only while one is unread. A visitor goes to
# the list, the admin with a single unread notification straight into it.
class NotificationBadgeComponentPreview < ViewComponent::Preview
  # The badge grows with a number of two or three digits
  # @label Counts
  def counts
    bar([1, 12, 128])
  end

  private

  def bar(counts)
    render_with_template(template: 'notification_badge_component_preview/bar', locals: { counts: })
  end
end
