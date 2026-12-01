# @label Notice
# @logical_path components/feedback
#
# A hint that informs, asks to review something, warns, confirms a good
# state or names a state
class NoticeComponentPreview < ViewComponent::Preview
  # @label Tones
  # @display max_width 560px
  def tones
    render_with_template
  end

  # @label Banner with an action
  # @display bare true
  def banner
    render_with_template
  end

  # @label Playground
  # @param text textarea
  # @param tone select [info, attention, danger, positive, neutral]
  # @param banner select [no, yes, desktop]
  # @display max_width 560px
  def playground(text: 'The request comes from this device.', tone: 'info', banner: 'no')
    render Ui::Notice::Component.new(tone: tone.to_sym, banner: { 'no' => false, 'yes' => true, 'desktop' => :desktop }[banner]).with_content(text)
  end
end
