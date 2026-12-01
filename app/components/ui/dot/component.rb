# A small round mark without text: `tone: :attention` says that something
# waits for the user, `:count` that something is new, `:unread` that an entry
# is not read yet. Without a tone, the classes of the caller paint it, like
# the color of a car. `size: :small` with `inline: true` fits behind a word.
#
# On the colored bar or on a vivid ground (`vivid: true`), the amber takes its
# light step, as the strong step is for a light ground. `cut_out: true` sets
# it on an icon of the bar: a ring in the color of the bar cuts it free, and
# the amber turns light as on any colored ground. The caller places it. The
# mark is decoration, so the element around it names what it means.
#
#   = render Ui::Dot::Component.new(tone: :attention, cut_out: true, class: 'absolute -top-1 -right-1')
class Ui::Dot::Component < ViewComponent::Base
  TONES = {
    attention: { light: 'bg-attention-strong', vivid: 'bg-attention' },
    count: { light: 'bg-danger', vivid: 'bg-danger' },
    unread: { light: 'bg-link', vivid: 'bg-link' },
  }.freeze
  private_constant :TONES

  SIZES = { small: 'size-1.5', medium: 'size-2.5' }.freeze
  private_constant :SIZES

  # The classes of the dot, for a caller that builds its own tag without a
  # view, like Ui::MenuItem
  def self.classes(tone: nil, size: :medium, inline: false, vivid: false, cut_out: false)
    [
      (inline ? 'inline-block align-middle' : 'block'),
      'shrink-0 rounded-full',
      SIZES[size],
      (TONES[tone][vivid || cut_out ? :vivid : :light] if tone),
      ('ring-2 ring-chrome' if cut_out),
    ]
  end

  def initialize(tone: nil, size: :medium, inline: false, vivid: false, cut_out: false, **html_options)
    super()
    @look = { tone:, size:, inline:, vivid:, cut_out: }
    @html_options = html_options
  end

  def call
    tag.span(**@html_options, class: [self.class.classes(**@look), @html_options[:class]], aria: { hidden: true })
  end
end
