# @label BottomSheet
# @logical_path components/containers
# @display max_width 100%
#
# A sheet that slides up from the lower edge of a phone and stands in the
# middle as a dialog from md up. In the app, utils/bottomSheet.ts opens it
# and closes it on a swipe down, on a tap beside it and on Escape. The
# preview opens it with a small script and shows its look alone.
class BottomSheetComponentPreview < ViewComponent::Preview
  include PhoneFrames

  VARIANTS = {
    'title' => 'With a title',
    'untitled' => 'Without a title',
    'tall' => 'Tall',
  }.freeze
  private_constant :VARIANTS

  # @label Phones
  def phones
    phone_frames(
      VARIANTS.to_h { |variant, label| [label, phone_frame(:sheet, variant:)] },
      size: { width: 390, height: 700 },
    )
  end

  # A pane from md up shows the dialog in the middle, in the width of the
  # parameter
  # @label Dialog
  # @display bare true
  # @param width select [narrow, medium, wide, extra_wide]
  def dialog(width: 'wide')
    render_with_template(
      template: 'bottom_sheet_component_preview/sheet',
      locals: { variant: 'title', width: width.to_sym },
    )
  end

  # @hidden
  # @display bare true
  # @display ground canvas
  def sheet(variant: 'title')
    render_with_template(locals: { variant:, width: :wide })
  end
end
