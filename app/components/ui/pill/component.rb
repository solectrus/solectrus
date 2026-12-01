# A short piece of information in a pill, in normal case, like the car of a
# charging session or "2 days ago". `tone: :neutral` is a soft fill,
# `tone: :attention` the amber of something to review. `leading` comes
# before the content, like an icon or a car in its color. A category with a
# color of its own takes Ui::Badge instead.
#
#   = render Ui::Pill::Component.new(tone: :attention, title: 'Not assigned') { '?' }
class Ui::Pill::Component < ViewComponent::Base
  BASE =
    'inline-flex max-w-full items-center gap-1.5 rounded-full px-2 py-0.5 text-caption sm:text-callout'.freeze
  private_constant :BASE

  TONES = {
    neutral: 'bg-fill text-fg-secondary',
    attention: 'bg-attention text-on-attention',
  }.freeze
  private_constant :TONES

  renders_one :leading

  def initialize(tone: :neutral, **html_options)
    super()
    @tone = TONES[tone]
    @html_options = html_options
  end

  def call
    tag.span(**@html_options, class: [BASE, @tone, @html_options[:class]]) do
      safe_join([leading, (tag.span(content, class: 'truncate') if content?)].compact)
    end
  end
end
