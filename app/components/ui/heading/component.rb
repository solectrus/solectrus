# The title of a page, of a section, or a small label above a group. Each
# level has its style of the type scale and its tag: `:page` is an h1 in
# `text-title`, `:section` an h2 in `text-title-2`, `:subsection` an h3 in
# `text-headline`, `:label` an h3 in `ui-caption`. `tag:` takes another
# tag.
#
#   = render Ui::Heading::Component.new(level: :section) { t('.comparison') }
class Ui::Heading::Component < ViewComponent::Base
  LEVELS = {
    page: { tag: :h1, css: 'text-title text-fg' },
    section: { tag: :h2, css: 'text-title-2 text-fg' },
    subsection: { tag: :h3, css: 'text-headline font-semibold text-fg' },
    label: { tag: :h3, css: 'ui-caption' },
  }.freeze
  private_constant :LEVELS

  def initialize(level: :page, tag: nil, **html_options)
    super()
    @level = LEVELS[level]
    @tag = tag || @level[:tag]
    @html_options = html_options
  end

  def call
    content_tag(@tag, content, **@html_options, class: ['text-balance', @level[:css], @html_options[:class]])
  end
end
