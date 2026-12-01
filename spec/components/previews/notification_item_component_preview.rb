# @label NotificationItem
# @logical_path features/notifications
# @display ground canvas
# @display max_width 480px
#
# A row of the list of notifications, with a dot while it is unread
class NotificationItemComponentPreview < ViewComponent::Preview
  # Unread and read, a long title on two lines, and an older date with the
  # year
  # @label List
  def list_of_rows
    list(
      [
        notification(1, 'New version available', 2.days.ago),
        notification(2, 'Tips for the heat pump page', 3.weeks.ago, read: true),
        notification(
          3,
          'A notification with a long title, which the row cuts off after the second line so that the list stays even',
          2.months.ago,
        ),
        notification(4, 'Welcome', 8.months.ago, read: true),
      ],
    )
  end

  private

  # The rows stand in a white card, as on a phone
  def list(notifications)
    render_with_template(
      template: 'notification_item_component_preview/list',
      locals: { notifications: },
    )
  end

  def notification(id, title, published_at, read: false)
    Notification.new(id:, title:, body: 'Text', published_at:, read_at: (published_at + 1.hour if read))
  end
end
