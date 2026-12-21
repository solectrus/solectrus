# A hint on a soft ground: `tone: :info` informs, `:attention` asks to review
# something, `:danger` warns about a loss or an error. `:positive` confirms a
# good state, like an active sponsorship, and `:neutral` names a state without
# a judgment, like the development mode. Each tone brings its
# icon, `icon:` takes another one. `:attention` colors its icon alone, on a
# neutral ground. `banner: true` spans the full width without
# corners, above the content of a page. `banner: :desktop` does so only on a
# wide screen, and a phone keeps the corners. The `action` slot stands at the right,
# like a link to the settings.
#
#   = render Ui::Notice::Component.new(tone: :attention) { t('.days_left_out') }
class Ui::Notice::Component < ViewComponent::Base
  TONES = {
    info: { css: 'bg-selected text-on-selected', icon: 'circle-info' },
    attention: { css: 'bg-fill text-fg', icon: 'triangle-exclamation', icon_css: 'text-attention-strong' },
    danger: { css: 'bg-signal-negative-soft text-signal-negative-strong', icon: 'circle-exclamation' },
    positive: { css: 'bg-signal-positive-soft text-signal-positive-strong', icon: 'circle-check' },
    neutral: { css: 'bg-fill-strong text-fg-secondary', icon: 'circle-info' },
  }.freeze
  private_constant :TONES

  # The soft ground and the text of a tone, for a part in the same tone, like
  # the icon circle of a Ui::Card
  def self.tone_classes(tone) = TONES[tone][:css]

  # The color of the icon, if it differs from the text of the tone
  def self.tone_icon_class(tone) = TONES[tone][:icon_css]

  # The icon of a tone, for a message in the same tone (see Ui::Flash)
  def self.tone_icon(tone) = TONES[tone][:icon]

  BANNERS = {
    false => 'rounded-tile',
    true => '',
    desktop: 'rounded-tile lg:rounded-none lg:px-6 lg:py-4',
  }.freeze
  private_constant :BANNERS

  renders_one :action

  def initialize(tone: :info, icon: nil, banner: false, **html_options)
    super()
    @tone = TONES[tone]
    @icon = icon || @tone[:icon]
    @banner = banner
    @html_options = html_options
  end

  def call
    tag.div(**@html_options, role: @html_options[:role] || 'status', class: [css_class, @html_options[:class]]) do
      safe_join(
        [
          icon(@icon, class: ['mt-0.5 shrink-0', @tone[:icon_css]]),
          tag.div(content, class: 'min-w-0 flex-1'),
          (tag.div(action, class: 'shrink-0') if action?),
        ].compact,
      )
    end
  end

  private

  def css_class
    ['flex items-start gap-3 px-4 py-3 text-subhead', @tone[:css], BANNERS[@banner]]
  end
end
