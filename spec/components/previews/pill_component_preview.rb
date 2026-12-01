# @label Pill
# @logical_path components/content
#
# A short piece of information in normal case
class PillComponentPreview < ViewComponent::Preview
  # @label Tones
  def tones
    render_with_template
  end

  # @label Playground
  # @param text
  # @param tone select [neutral, attention]
  # @display max_width 320px
  def playground(text: '2 days ago', tone: 'neutral')
    render Ui::Pill::Component.new(tone: tone.to_sym).with_content(text)
  end
end
