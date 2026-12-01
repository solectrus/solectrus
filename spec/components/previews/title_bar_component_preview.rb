# @label TitleBar
# @logical_path components/navigation
# @display max_width 100%
#
# The title bar of a page on a phone. It hides itself from lg up, so it shows
# in the frame of a phone.
class TitleBarComponentPreview < ViewComponent::Preview
  include PhoneFrames

  # @label Phones
  def phones
    phone_frames(
      { 'Title' => phone_frame(:phone), 'Back and action' => phone_frame(:phone, variant: 'back') },
      size: { width: 390, height: 200 },
    )
  end

  # @hidden
  # @display bare true
  # @display ground canvas
  def phone(variant: 'title')
    render_with_template(locals: { back: variant == 'back' })
  end
end
