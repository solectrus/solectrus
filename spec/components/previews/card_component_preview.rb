# @label Card
# @logical_path components/containers
#
# A card of its own for a page outside the app, on the chrome of the blank
# layout
class CardComponentPreview < ViewComponent::Preview
  # @display bare true
  def default
    render_with_template
  end
end
