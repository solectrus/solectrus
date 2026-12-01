# @label CountBadge
# @logical_path components/content
#
# The count of new entries. Nothing for zero.
class CountBadgeComponentPreview < ViewComponent::Preview
  # @param count number
  def small(count: 3)
    render Ui::CountBadge::Component.new(count:)
  end

  # @param count number
  def medium(count: 12)
    render Ui::CountBadge::Component.new(count:, size: :medium)
  end
end
