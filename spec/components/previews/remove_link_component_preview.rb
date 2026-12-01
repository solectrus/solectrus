# @label RemoveLink
# @logical_path components/actions
#
# The small x at the end of a pill of a filter that removes this part from
# the filter. Its tooltip names the action.
class RemoveLinkComponentPreview < ViewComponent::Preview
  # @label Alone
  # @display max_width 640px
  def default
    render Ui::RemoveLink::Component.new(href: '#')
  end

  # @label In pills
  # @display max_width 640px
  def in_pills
    render_with_template
  end
end
