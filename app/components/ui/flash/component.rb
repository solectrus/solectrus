# The message after an action, like "Saved". It slides in at the lower edge
# of the screen and goes away after two seconds (see component_controller.ts).
# A notice is green, an alert is red. A screen reader reads the message, an
# alert at once.
#
#   = render Ui::Flash::Component.new(notice: 'Saved')
class Ui::Flash::Component < ViewComponent::Base
  # A notice takes the positive tone of Ui::Notice, an alert the danger tone,
  # with a line in the color of the sign above it
  KINDS = {
    notice: { role: 'status', tone: :positive, line: 'border-signal-positive-mark' },
    alert: { role: 'alert', tone: :danger, line: 'border-signal-negative-mark' },
  }.freeze
  private_constant :KINDS

  def initialize(alert: nil, notice: nil)
    super()
    @text = notice || alert
    @kind = KINDS[notice ? :notice : :alert]
  end

  attr_reader :text

  def render? = text.present?

  def role = @kind[:role]

  def icon_name = Ui::Notice::Component.tone_icon(@kind[:tone])

  def background_class = [Ui::Notice::Component.tone_classes(@kind[:tone]), @kind[:line]]
end
