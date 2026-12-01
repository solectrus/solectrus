# A button on the colored bar of the frame (the chrome), like the menu, the
# notifications, the way back or the arrows of a timeframe. Without `href:` it
# is a button, with `href:` a link. `label:` names an icon for a screen reader
# and in a tooltip. `tooltip: false` leaves the tooltip away, like on the menu.
# A button with a text, like a date, takes no `label:`, as its text names it.
# The content is the icon, with a dot or a count beside it, which the button
# carries as their `relative` parent, or the text. Every other option goes to
# the element, like `data:`, `title:` or `type: 'reset'`.
#
#   = render Ui::ChromeButton::Component.new(label: t('.settings'), href: settings_path) do
#     = icon 'gear', class: 'fa-xl'
class Ui::ChromeButton::Component < ViewComponent::Base
  CSS =
    'relative inline-flex shrink-0 items-center justify-center rounded-control p-2 text-on-chrome/85 ' \
    'hover:bg-chrome-control hover:text-on-chrome focus-ring-chrome'.freeze
  private_constant :CSS

  def initialize(label: nil, href: nil, tooltip: true, **html_options)
    super()
    @label = label
    @href = href
    @tooltip = tooltip
    @html_options = html_options
  end

  def call
    @href ? link_to(content, @href, **options) : tag.button(content, **options.reverse_merge(type: 'button'))
  end

  private

  def options
    options = @html_options.merge(class: [CSS, @html_options[:class]])
    return options unless @label

    options[:aria] = { label: @label, **@html_options.fetch(:aria, {}) }
    return options unless @tooltip

    options.merge(title: @label, data: { controller: 'tooltip', **@html_options.fetch(:data, {}) })
  end
end
