# @label Tabs
# @logical_path components/navigation
#
# The tabs below the head of a page, on the colored bar. A narrow pane shows
# the segmented control of a phone, a wide one in landscape the pills.
class TabsComponentPreview < ViewComponent::Preview
  # @display max_width 960px
  def default
    render_with_template
  end

  # @label With a menu
  # @display max_width 960px
  def with_menu
    render_with_template
  end
end
