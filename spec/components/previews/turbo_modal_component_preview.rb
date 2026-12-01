# @label TurboModal
# @logical_path components/containers
#
# The page of a link that opens in the modal. A request of the modal frame
# shows it in a Ui::BottomSheet, with the title in the head of the sheet, and
# the sheet closes after a save. The preview makes no such request, so it
# shows the content as a plain page with the title as its heading, as a
# visit of the address does.
class TurboModalComponentPreview < ViewComponent::Preview
  # @label Title as text
  # @display max_width 640px
  def default
    render_with_template
  end

  # @label Title as a slot
  # @display max_width 640px
  def title_slot
    render_with_template
  end
end
