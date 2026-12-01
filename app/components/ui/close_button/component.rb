# The round x that closes a panel, a map or a page. Without `href:` it is a
# button, and `data:` names its action. With `href:` it is a link. `label:`
# names it for a screen reader and as its title.
#
#   = render Ui::CloseButton::Component.new(label: t('ui.close'), data: { action: 'sheet#close' })
class Ui::CloseButton::Component < ViewComponent::Base
  CSS =
    'relative flex size-10 shrink-0 items-center justify-center rounded-full bg-fill text-fg-secondary hover:bg-fill-strong touch-target focus-ring click-animation'.freeze
  private_constant :CSS

  def initialize(label:, href: nil, **html_options)
    super()
    @label = label
    @href = href
    @html_options = html_options
  end

  def call
    options = @html_options.merge(class: [CSS, @html_options[:class]], title: @label, aria: { label: @label })
    mark = icon('xmark', class: 'text-lg')

    @href ? link_to(mark, @href, **options) : tag.button(mark, type: 'button', **options)
  end
end
