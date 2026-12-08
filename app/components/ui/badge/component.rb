# A short label in a colored pill, like the category of an entry. `color:`
# names the hue. The content is the label. With `remove_path:`, a small x
# follows it, which removes the pill from a filter (see Ui::RemoveLink).
# `caps: false` keeps the case of a label that is a sentence, like a status.
#
# Each hue is a token `tag-*`, from which the utility `ui-tag` derives the
# fill, the text and the ring (application.css). Literal class strings (not
# built from parts) so Tailwind's scanner keeps them.
class Ui::Badge::Component < ViewComponent::Base
  BASE =
    'inline-flex items-center gap-1 rounded-full px-2 py-0.5 text-caption ' \
    'font-semibold whitespace-nowrap ring-1 ring-inset'.freeze
  private_constant :BASE

  CAPS = 'uppercase tracking-wide'.freeze
  private_constant :CAPS

  COLORS = {
    indigo: 'ui-tag [--tag:var(--color-tag-indigo)]',
    lime: 'ui-tag [--tag:var(--color-tag-lime)]',
    green: 'ui-tag [--tag:var(--color-tag-green)]',
    teal: 'ui-tag [--tag:var(--color-tag-teal)]',
    emerald: 'ui-tag [--tag:var(--color-tag-emerald)]',
    red: 'ui-tag [--tag:var(--color-tag-red)]',
    orange: 'ui-tag [--tag:var(--color-tag-orange)]',
    amber: 'ui-tag [--tag:var(--color-tag-amber)]',
    gray: 'ui-tag [--tag:var(--color-tag-gray)]',
  }.freeze
  private_constant :COLORS

  def initialize(color:, remove_path: nil, caps: true)
    super()
    @color = color
    @remove_path = remove_path
    @caps = caps
  end

  def call
    tag.span(class: [BASE, (CAPS if @caps), COLORS[@color]]) do
      safe_join([content, (render Ui::RemoveLink::Component.new(href: @remove_path) if @remove_path)].compact)
    end
  end
end
